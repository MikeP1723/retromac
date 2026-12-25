// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum InstallError: Error, Equatable {
    case checksumMismatch(id: String, expected: String, actual: String)
    case commandFailed(String, Int32, String)
    case appNotFoundInImage(String)
    case fileNotFoundInArchive(String)
    case policy([String])
}

public struct InstallReport: Equatable, Sendable {
    public var installed: [String] = []
    public var skipped: [String] = []
    /// Cores the manifest replaced or dropped, deleted along with their remap files.
    public var removed: [String] = []
    public var warnings: [String] = []
}

/// What retromac has installed; `managed == false` marks apps that were already present.
public struct InstallState: Codable, Equatable, Sendable {
    public struct App: Codable, Equatable, Sendable {
        public var version: String
        public var sha256: String?
        public var managed: Bool
    }

    public struct Core: Codable, Equatable, Sendable {
        public var version: String
        public var sha256: String
        public var file: String
        /// CRC32 of the installed dylib, compared against libretro's .index-extended.
        public var crc32: String?
        /// Names the core's remap folder, so a replaced core's remap can be removed; nil for older installs.
        public var libraryName: String? = nil
    }

    public var manifestVersion: Int
    public var apps: [String: App]
    public var cores: [String: Core]
    /// One rollback generation, written by the updater.
    public var previousApps: [String: App]?
    public var previousCores: [String: Core]?
    /// 2 once everything lives under Application Support (see Migrator); nil for earlier installs.
    public var layoutVersion: Int?

    public static let empty = InstallState(manifestVersion: 0, apps: [:], cores: [:])

    public static func load(from url: URL) throws -> InstallState {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return InstallState(manifestVersion: 0, apps: [:], cores: [:])
        }
        return try JSONDecoder().decode(InstallState.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

public struct Installer: Sendable {
    let manifest: Manifest
    let paths: Paths
    let downloader: any Downloader
    let runner: any CommandRunner
    let rosettaInstalled: @Sendable () -> Bool

    public init(manifest: Manifest, paths: Paths, downloader: any Downloader, runner: any CommandRunner,
                rosettaInstalled: (@Sendable () -> Bool)? = nil) {
        self.manifest = manifest
        self.paths = paths
        self.downloader = downloader
        self.runner = runner
        self.rosettaInstalled = rosettaInstalled ?? { Rosetta(runner: runner).isInstalled }
    }

    public func install(systems: Set<SystemID>) async throws -> InstallReport {
        let violations = ManifestPolicy.violations(manifest, platform: paths.platform)
        guard violations.isEmpty else { throw InstallError.policy(violations) }
        var state = try InstallState.load(from: paths.state)
        // Anything this installer writes is in the Application Support layout, never a legacy one.
        state.layoutVersion = Migrator.layoutVersion
        var report = InstallReport()
        let fm = FileManager.default
        removeStaleStaging()

        try await installTools()

        for app in manifest.apps where app.systems.map({ !systems.isDisjoint(with: $0) }) ?? true {
            let target = paths.applications.appending(path: app.appName)
            if fm.fileExists(atPath: target.path) {
                let installed = Self.bundleVersion(of: target) ?? "unknown"
                report.skipped.append(app.id)
                if installed != app.version {
                    report.warnings.append("\(app.id): installed \(installed), manifest pins \(app.version); leaving installed copy")
                }
                if state.apps[app.id] == nil {
                    state.apps[app.id] = .init(version: installed, sha256: nil, managed: false)
                }
                continue
            }
            // The wizard asks for Rosetta first; without it, this app is skipped and everything else installs.
            if app.rosetta, !rosettaInstalled() {
                report.warnings.append("\(app.id): needs Rosetta")
                continue
            }
            let staged = try await stageApp(app)
            defer { try? fm.removeItem(at: staged.deletingLastPathComponent()) }
            try fm.moveItem(at: staged, to: target)
            state.apps[app.id] = .init(version: app.version, sha256: app.sha256, managed: true)
            try state.save(to: paths.state)
            report.installed.append(app.id)
        }

        try extractRetroArchAssets()

        for core in manifest.cores where systems.contains(core.system) {
            let target = paths.retroarchCores.appending(path: core.file)
            if let installed = state.cores[core.id], fm.fileExists(atPath: target.path),
               core.sha256 == nil || core.sha256 == installed.sha256 {
                report.skipped.append(core.id)
                continue
            }
            var staged: (dylib: URL, sha256: String, crc32: String)?
            try await withTempDir { tmp in
                let result = try await stageCore(core, in: tmp)
                try fm.createDirectory(at: paths.retroarchCores, withIntermediateDirectories: true)
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.moveItem(at: result.dylib, to: target)
                staged = result
            }
            guard let staged else { continue }
            state.cores[core.id] = .init(version: core.version, sha256: staged.sha256, file: core.file, crc32: staged.crc32, libraryName: core.libraryName)
            try state.save(to: paths.state)
            report.installed.append(core.id)
        }

        let current = Set(manifest.cores.map(\.id)), files = Set(manifest.cores.map(\.file))
        let names = Set(manifest.cores.map(\.libraryName))
        for (id, old) in state.cores.sorted(by: { $0.key < $1.key }) where !current.contains(id) {
            if !files.contains(old.file) { try? fm.removeItem(at: paths.retroarchCores.appending(path: old.file)) }
            if let name = old.libraryName, !names.contains(name) {
                // Only the .rmp retromac wrote; the folder may hold the user's per-game remaps, and removeItem
                // on a folder is recursive, so it goes only when nothing else is left in it.
                let remap = paths.coreRemap(libraryName: name), folder = remap.deletingLastPathComponent()
                try? fm.removeItem(at: remap)
                if (try? fm.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try? fm.removeItem(at: folder) }
            }
            state.cores[id] = nil
            state.previousCores?[id] = nil
            try state.save(to: paths.state)
            report.removed.append(id)
        }

        // Data an emulator needs, installed once: xemu's hard disk image holds the user's saves.
        for asset in manifest.assets where systems.contains(asset.system) {
            let target = paths.assetTarget(asset)
            guard !fm.fileExists(atPath: target.path) else { continue }
            try await withTempDir { tmp in
                let zip = try await fetch(asset.url, id: asset.id, sha256: asset.sha256, into: tmp)
                let out = tmp.appending(path: "out")
                try Archive(runner: runner).unzip(zip, to: out)
                guard let file = Self.find(asset.fileName, under: out) else { throw InstallError.fileNotFoundInArchive(asset.fileName) }
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: file, to: target)
            }
            report.installed.append(asset.id)
        }

        state.manifestVersion = manifest.manifestVersion
        try state.save(to: paths.state)
        return report
    }

    /// Downloads, verifies and copies the app into a staging dir beside its target, so moving it
    /// into place is a same-volume rename. The caller removes the staging dir after the move.
    public func stageApp(_ app: AppEntry) async throws -> URL {
        let fm = FileManager.default
        let staging = paths.applications.appending(path: ".retromac-staging-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            try await withTempDir { tmp in
                if paths.platform != .macos {
                    try await stagePCApp(app, staging: staging, tmp: tmp)
                    return
                }
                let dmg = try await fetch(app.url, id: app.id, sha256: app.sha256, into: tmp)
                let path = app.url.path.lowercased()
                if path.hasSuffix(".zip") || path.hasSuffix(".tar.xz") {
                    // xemu ships a zip, PCSX2 a tar.xz (bsdtar refuses ".." and absolute paths), each with the app
                    // at the top level or one folder down; it's installed as appName whatever it's called inside.
                    let out = tmp.appending(path: "out")
                    if path.hasSuffix(".zip") {
                        try Archive(runner: runner).unzip(dmg, to: out)
                    } else {
                        try fm.createDirectory(at: out, withIntermediateDirectories: true)
                        try Archive(runner: runner).extract(dmg, to: out)
                    }
                    let name = app.archiveAppName ?? app.appName
                    let source = [out.appending(path: name)]
                        + ((try? fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)) ?? []).map { $0.appending(path: name) }
                    // A new release may rename the app (PCSX2-v2.8.3.app); the archive's only top-level app is it.
                    let apps = ((try? fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)) ?? [])
                        .filter { $0.pathExtension == "app" && (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true }
                    guard let found = source.first(where: { fm.fileExists(atPath: $0.path) }) ?? (apps.count == 1 ? apps[0] : nil) else {
                        throw InstallError.appNotFoundInImage(name)
                    }
                    try Archive(runner: runner).copy(found, to: staging.appending(path: app.appName))
                    return
                }
                let mount = tmp.appending(path: "mnt")
                // No -quiet: it silently declines a dmg license agreement (ES-DE ships one).
                // Choosing to install the app is the acceptance; answer the prompt with Y.
                try runner.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-mountpoint", mount.path, dmg.path],
                               input: String(repeating: "Y\n", count: 64))
                // A plain detach fails while Spotlight or Finder still holds the volume; force it rather than leave it mounted.
                defer {
                    if (try? runner.run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path])) == nil {
                        _ = try? runner.run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path])
                    }
                }
                let source = mount.appending(path: app.appName)
                guard fm.fileExists(atPath: source.path) else { throw InstallError.appNotFoundInImage(app.appName) }
                try Archive(runner: runner).copy(source, to: staging.appending(path: app.appName))
            }
            return staging.appending(path: app.appName)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    /// Tools the rest of the install needs, replaced whenever the file isn't the one the manifest pins.
    func installTools() async throws {
        let fm = FileManager.default
        for tool in manifest.tools ?? [] {
            let target = paths.tool(fileName: tool.fileName)
            if fm.fileExists(atPath: target.path), (try? SHA256File.hex(of: target)) == tool.sha256 { continue }
            try await withTempDir { tmp in
                let download = try await fetch(tool.url, id: tool.id, sha256: tool.sha256, into: tmp)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.moveItem(at: download, to: target)
            }
        }
    }

    /// Opens .7z downloads with the manifest's 7-Zip when it's installed, and everything else as before.
    var archive: Archive {
        let sevenZip = paths.sevenZip
        return Archive(runner: runner, sevenZip: FileManager.default.fileExists(atPath: sevenZip.path) ? sevenZip : nil)
    }

    /// RetroPC's apps: an AppImage (downloaded as one, or inside an archive) or a folder of program files
    /// (a zip or 7z whose contents are at the top level or in one folder).
    func stagePCApp(_ app: AppEntry, staging: URL, tmp: URL) async throws {
        let fm = FileManager.default
        let download = try await fetch(app.url, id: app.id, sha256: app.sha256, into: tmp)
        let target = staging.appending(path: app.appName)
        let isAppImage = { (name: String) in name.lowercased().hasSuffix(".appimage") }
        if isAppImage(app.url.lastPathComponent) {
            try fm.moveItem(at: download, to: target)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
            return
        }
        // Under its own extension: bsdtar reads any format, but the unzip and 7z fallbacks choose by name.
        let archive = tmp.appending(path: "archive." + app.url.pathExtension.lowercased())
        try fm.moveItem(at: download, to: archive)
        let out = tmp.appending(path: "out")
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
        try self.archive.extract(archive, to: out)
        let dataRoot: URL
        if isAppImage(app.appName) {
            guard let image = Self.find(app.archiveAppName ?? app.appName, under: out) else {
                throw InstallError.appNotFoundInImage(app.archiveAppName ?? app.appName)
            }
            try fm.moveItem(at: image, to: target)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
            dataRoot = out
        } else {
            let top = (try? fm.contentsOfDirectory(at: out, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            let source: URL
            if let name = app.archiveAppName {
                source = out.appending(path: name)
            } else if top.count == 1, (try? top[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                source = top[0]
            } else {
                source = out
            }
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: source.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw InstallError.appNotFoundInImage(app.archiveAppName ?? app.appName)
            }
            try fm.moveItem(at: source, to: target)
            dataRoot = target
        }
        if app.id == "retroarch" { try moveRetroArchData(from: dataRoot) }
    }

    /// RetroArch's shaders, controller profiles and menu assets ship beside the program (Windows) or in a
    /// portable home folder (Linux). RetroPC keeps RetroArch's data in its own folder, so they move there,
    /// unless a copy is already in place.
    static let retroArchDataFolders = ["assets", "autoconfig", "database", "filters", "info", "overlays", "shaders"]

    func moveRetroArchData(from root: URL) throws {
        let fm = FileManager.default
        let isFolder = { (url: URL) -> Bool in
            var isDirectory: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
        var source: URL?
        if isFolder(root.appending(path: "autoconfig")) {
            source = root
        } else if let walker = fm.enumerator(at: root, includingPropertiesForKeys: nil) {
            // Linux: <name>.AppImage.home/.config/retroarch, three hidden levels down.
            while let url = walker.nextObject() as? URL {
                if url.lastPathComponent == "autoconfig", isFolder(url) { source = url.deletingLastPathComponent(); break }
            }
        }
        guard let source else { return }
        try fm.createDirectory(at: paths.retroarchSupport, withIntermediateDirectories: true)
        for name in Self.retroArchDataFolders where isFolder(source.appending(path: name)) {
            let destination = paths.retroarchSupport.appending(path: name)
            if !fm.fileExists(atPath: destination.path) { try fm.moveItem(at: source.appending(path: name), to: destination) }
        }
    }

    /// Downloads (verifying the sha when pinned) and extracts a core under `dir`.
    public func stageCore(_ core: CoreEntry, in dir: URL) async throws -> (dylib: URL, sha256: String, crc32: String) {
        let work = dir.appending(path: core.id)
        let extracted = work.appending(path: "x")
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        let archive = try await fetch(core.url, id: core.id, sha256: core.sha256, into: work)
        let sha = try SHA256File.hex(of: archive)
        try self.archive.extract(archive, to: extracted)
        guard let found = Self.find(core.file, under: extracted) else {
            throw InstallError.fileNotFoundInArchive(core.file)
        }
        return (found, sha, try CRC32.hex(of: found))
    }

    /// Downloads into `dir` and verifies the checksum (when pinned) before anything else sees the file.
    func fetch(_ url: URL, id: String, sha256: String?, into dir: URL) async throws -> URL {
        let dest = dir.appending(path: "download")
        try await downloader.download(url, to: dest)
        if let sha256 {
            let actual = try SHA256File.hex(of: dest)
            guard actual == sha256 else {
                throw InstallError.checksumMismatch(id: id, expected: sha256, actual: actual)
            }
        }
        return dest
    }

    func withTempDir(_ body: (URL) async throws -> Void) async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "retromac-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await body(dir)
    }

    /// RetroArch unpacks assets.zip (shaders, controller autoconfig) only on its own first launch,
    /// which is usually the user's first game; unpack it now so that game has both.
    func extractRetroArchAssets() throws {
        guard paths.platform == .macos else { return }
        let fm = FileManager.default
        let zip = paths.applications.appending(path: "RetroArch.app/Contents/Resources/assets.zip")
        guard fm.fileExists(atPath: zip.path), !fm.fileExists(atPath: paths.retroarchShadersSlang.path) else { return }
        try fm.createDirectory(at: paths.retroarchSupport, withIntermediateDirectories: true)
        try Archive(runner: runner).unzip(zip, to: paths.retroarchSupport)
    }

    /// Leftovers from a run that was killed mid-copy.
    func removeStaleStaging() {
        let fm = FileManager.default
        let entries = (try? fm.contentsOfDirectory(atPath: paths.applications.path)) ?? []
        for name in entries where name.hasPrefix(".retromac-staging-") {
            try? fm.removeItem(at: paths.applications.appending(path: name))
        }
    }

    static func bundleVersion(of app: URL) -> String? {
        let plist = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
        return plist?["CFBundleShortVersionString"] as? String
    }

    /// Finds a regular file (never a symlink) named `name` anywhere under `dir`.
    static func find(_ name: String, under dir: URL) -> URL? {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        let walker = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys)
        while let url = walker?.nextObject() as? URL {
            guard url.lastPathComponent == name,
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            return url
        }
        return nil
    }
}
