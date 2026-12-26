// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
#if canImport(Android)
import Android
#endif

public enum TVError: Error, Equatable {
    /// A 32-bit box: libretro's cores and RetroTV's own libraries are 64-bit only.
    case unsupportedProcessor(String)
    case unknownSystem(String)
}

/// What RetroTV (the Android TV app in tv/) asks of the core. RetroTV is the player as well as the menu,
/// so "installing a console" is downloading its libretro core into the app's own folder.
public struct TVService: Sendable {
    /// Android's names for the processors libretro builds cores for and RetroTV ships libraries for.
    public static let processors: Set<String> = ["arm64-v8a", "x86_64"]

    public let paths: Paths
    public let manifest: Manifest
    let downloader: any Downloader
    let runner: any CommandRunner
    /// Android's name for the device's processor: the folder its cores come from.
    let abi: String

    /// `home` is the app's private files folder; `abi` is the device's first supported processor.
    public init(home: URL, abi: String, manifest: Manifest? = nil, downloader: any Downloader = URLSessionDownloader(),
                runner: any CommandRunner = ProcessRunner()) throws {
        self.paths = Paths(home: home, platform: .android)
        self.manifest = try Self.manifest(try manifest ?? .bundled(platform: .android), abi: abi)
        self.downloader = downloader
        self.abi = abi
        self.runner = runner
    }

    /// The manifest names the TV boxes' processor (ARM64). An emulator on a PC asks for its own: same
    /// cores, same server, the neighbouring folder.
    static func manifest(_ manifest: Manifest, abi: String) throws -> Manifest {
        guard processors.contains(abi) else { throw TVError.unsupportedProcessor(abi) }
        var out = manifest
        for index in out.cores.indices {
            let url = out.cores[index].url
            guard url.pathComponents.contains("arm64-v8a"),
                  let swapped = URL(string: url.absoluteString.replacingOccurrences(of: "/arm64-v8a/", with: "/\(abi)/")) else { continue }
            out.cores[index].url = swapped
        }
        return out
    }

    public struct System: Equatable, Sendable {
        public var id: SystemID
        public var installed: Bool
        /// The core's file once installed: what the player loads.
        public var core: URL?
        /// For a console played by a separate Android app (Dolphin): that app's package name.
        public var app: String? = nil
    }

    /// The separate app that plays `system`, if one does. Its `appName` is its Android package name.
    public func app(for system: SystemID) -> AppEntry? {
        manifest.apps.first { $0.systems?.contains(system) == true }
    }

    /// Every console with a folder in a library: those RetroTV plays itself, then those an app plays.
    var consoles: [SystemID] {
        SystemID.allCases.filter { manifest.core(for: $0) != nil || app(for: $0) != nil }
    }

    /// Every console RetroTV can play, in the order the other apps list them. `packages` are the Android
    /// apps installed on the box, which only the Android side can see.
    public func systems(packages: Set<String> = []) -> [System] {
        let state = (try? InstallState.load(from: paths.state)) ?? .empty
        return SystemID.allCases.compactMap { id in
            if let core = manifest.core(for: id) {
                let file = paths.retroarchCores.appending(path: core.file)
                let installed = state.cores[core.id] != nil && FileManager.default.fileExists(atPath: file.path)
                return System(id: id, installed: installed, core: installed ? file : nil)
            }
            guard let app = app(for: id) else { return nil }
            return System(id: id, installed: packages.contains(app.appName), core: nil, app: app.appName)
        }
    }

    /// Downloads the installer file (APK) of the app that plays `system`, checked against the manifest's
    /// checksum, and returns it for Android to install: only Android can, and it asks the user first.
    public func fetchApp(for system: SystemID) async throws -> URL {
        guard let app = app(for: system) else { throw TVError.unknownSystem(system.rawValue) }
        return try await fetchInstaller(id: app.id, version: app.version, url: app.url, sha256: app.sha256)
    }

    /// RetroTV's own newer build, if the latest release has one for Android. A release without one (or
    /// none at all) is no news, not a failure.
    public func newerRelease(_ releases: ReleaseClient, than version: String = RetroPC.version) async throws -> SelfEntry? {
        let latest: LatestRelease
        do { latest = try await releases.latest(platform: .android) } catch UpdateError.noManifestAsset { return nil }
        guard let entry = latest.manifest.retromac, SemVer.compare(entry.version, version) == .orderedDescending else { return nil }
        return entry
    }

    /// Downloads that build's installer file, checked against the release manifest's checksum.
    public func fetchSelf(_ entry: SelfEntry) async throws -> URL {
        try await fetchInstaller(id: "retrotv", version: entry.version, url: entry.url, sha256: entry.sha256)
    }

    private func fetchInstaller(id: String, version: String, url: URL, sha256: String) async throws -> URL {
        let fm = FileManager.default
        let folder = paths.root.appending(path: "downloads")
        let apk = folder.appending(path: "\(id)-\(version).apk")
        if (try? SHA256File.hex(of: apk)) == sha256 { return apk }
        // Earlier versions and half-finished downloads go: the box is short of space.
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let installer = Installer(manifest: manifest, paths: paths, downloader: downloader, runner: runner)
        let download = try await installer.fetch(url, id: id, sha256: sha256, into: folder)
        try fm.moveItem(at: download, to: apk)
        return apk
    }

    /// Downloads one console's core. Already there: nothing happens.
    public func install(_ system: SystemID) async throws {
        guard manifest.core(for: system) != nil else { throw TVError.unknownSystem(system.rawValue) }
        _ = try await Installer(manifest: manifest, paths: paths, downloader: downloader, runner: runner).install(systems: [system])
    }

    /// libretro's list of its current builds for this device's processor.
    var coreIndex: URL {
        URL(string: CoreIndex.url(platform: .android).absoluteString.replacingOccurrences(of: "/arm64-v8a/", with: "/\(abi)/"))!
    }

    /// Downloads again every installed core libretro has rebuilt since, and returns their consoles. A new
    /// file takes the old one's place in one step, so a game starting meanwhile finds one or the other.
    public func updateCores() async throws -> [SystemID] {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appending(path: "retrotv-update-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let list = tmp.appending(path: "index")
        try await downloader.download(coreIndex, to: list)
        let index = CoreIndex.parse(String(decoding: try Data(contentsOf: list), as: UTF8.self))

        var state = try InstallState.load(from: paths.state)
        let installer = Installer(manifest: manifest, paths: paths, downloader: downloader, runner: runner)
        var updated: [SystemID] = []
        for core in manifest.cores {
            guard let installed = state.cores[core.id], let entry = index.entries["\(core.file).zip"],
                  entry.crc32 != installed.crc32 else { continue }
            let staged = try await installer.stageCore(core, in: tmp)
            // Not the build the list names (a damaged download, or a rebuild in between): the installed
            // core stays, and the next check tries again. A consistency check, not proof of origin: the
            // list and the file come from the same server.
            guard staged.crc32 == entry.crc32 else { continue }
            let target = paths.retroarchCores.appending(path: core.file)
            if rename(staged.dylib.path, target.path) != 0 {
                // Not on the same disk as the temporary folder: a copy, then the same one-step swap.
                let beside = target.appendingPathExtension("new")
                try? fm.removeItem(at: beside)
                try fm.copyItem(at: staged.dylib, to: beside)
                guard rename(beside.path, target.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
            }
            state.cores[core.id] = .init(version: core.version, sha256: staged.sha256, file: core.file, crc32: staged.crc32,
                                         libraryName: core.libraryName)
            try state.save(to: paths.state)
            updated.append(core.system)
        }
        return updated
    }

    public struct Game: Equatable, Sendable {
        public var system: SystemID
        /// The file's name without its extension: what the menu shows.
        public var name: String
        public var file: URL
        /// The core that plays it, or nil when a separate app does.
        public var core: URL?
        /// That app's package name. The game is listed even before the app is installed.
        public var app: String? = nil
    }

    /// Makes a folder per console in `library`, so there is somewhere to copy games to.
    public func prepare(library: URL) {
        for console in consoles {
            try? FileManager.default.createDirectory(at: library.appending(path: console.rawValue), withIntermediateDirectories: true)
        }
    }

    /// The libraries on storage `volumes` (the box's own shared storage, USB drives): a volume, or a folder
    /// at its top, that holds a folder named after a console RetroTV plays. That is retromac's layout, so a
    /// drive the Mac or PC app filled is found wherever its library sits.
    public func libraries(on volumes: [URL]) -> [URL] {
        let fm = FileManager.default
        let consoles = self.consoles.map(\.rawValue)
        func isFolder(_ url: URL) -> Bool {
            var directory: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &directory) && directory.boolValue
        }
        return volumes.flatMap { volume -> [URL] in
            let inside = ((try? fm.contentsOfDirectory(at: volume, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
                .filter { $0.lastPathComponent != "Android" && isFolder($0) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            return ([volume] + inside).filter { folder in consoles.contains { isFolder(folder.appending(path: $0)) } }
        }
    }

    /// The games in `libraries` (each a folder per console) that RetroTV can play now, by name.
    public func games(in libraries: [URL]) -> [Game] {
        systems().flatMap { system -> [Game] in
            guard system.core != nil || system.app != nil else { return [] }
            return libraries.flatMap { LibraryStats.games(in: $0.appending(path: system.id.rawValue)) }
                .map { Game(system: system.id, name: $0.deletingPathExtension().lastPathComponent, file: $0, core: system.core, app: system.app) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}
