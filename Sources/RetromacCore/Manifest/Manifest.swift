// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum Arch: String, Codable, Sendable {
    case arm64, universal, x86_64
}

/// Where `retromac-tool check-upstream` looks for newer builds.
public struct Upstream: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case githubRelease, gitlabRelease, libretroStable, pageLink
    }

    public var kind: Kind
    public var project: String
    /// A regex over asset names (GitHub/GitLab), a URL template with `{version}` (libretro), or a regex
    /// over the page at `project` whose first capture is the version (pageLink).
    public var assetPattern: String

    public init(kind: Kind, project: String, assetPattern: String) {
        self.kind = kind; self.project = project; self.assetPattern = assetPattern
    }
}

/// retromac's own build, present only in release manifests.
public struct SelfEntry: Codable, Equatable, Sendable {
    public var version: String
    public var url: URL
    public var sha256: String

    public init(version: String, url: URL, sha256: String) {
        self.version = version; self.url = url; self.sha256 = sha256
    }
}

/// An app installed from a dmg into /Applications.
public struct AppEntry: Codable, Equatable, Sendable {
    public var id: String
    public var version: String
    public var url: URL
    public var sha256: String
    public var license: String
    public var arch: Arch
    public var rosetta: Bool
    public var appName: String
    public var upstream: Upstream?
    /// A standalone emulator's systems: installed only when one of them is selected. nil = always.
    public var systems: [SystemID]?
    /// The app's name inside the archive when it differs from `appName` (PCSX2 puts the version in it);
    /// it's always installed as `appName`.
    public var archiveAppName: String?

    public init(id: String, version: String, url: URL, sha256: String, license: String,
                arch: Arch, rosetta: Bool, appName: String, upstream: Upstream? = nil, systems: [SystemID]? = nil,
                archiveAppName: String? = nil) {
        self.id = id; self.version = version; self.url = url; self.sha256 = sha256
        self.license = license; self.arch = arch; self.rosetta = rosetta
        self.appName = appName; self.upstream = upstream; self.systems = systems; self.archiveAppName = archiveAppName
    }
}

/// A data file an emulator needs (a .zip at `url` holding `fileName`), installed once and never replaced.
public struct AssetEntry: Codable, Equatable, Sendable {
    public var id: String
    public var version: String
    public var url: URL
    public var sha256: String
    public var license: String
    public var system: SystemID
    public var fileName: String

    public init(id: String, version: String, url: URL, sha256: String, license: String, system: SystemID, fileName: String) {
        self.id = id; self.version = version; self.url = url; self.sha256 = sha256
        self.license = license; self.system = system; self.fileName = fileName
    }
}

/// A program RetroPC itself needs to install the rest (7-Zip's `7zr.exe` on Windows): one file,
/// downloaded as is and kept under RetroPC's own folder.
public struct ToolEntry: Codable, Equatable, Sendable {
    public var id: String
    public var version: String
    public var url: URL
    public var sha256: String
    public var license: String
    public var fileName: String

    public init(id: String, version: String, url: URL, sha256: String, license: String, fileName: String) {
        self.id = id; self.version = version; self.url = url; self.sha256 = sha256
        self.license = license; self.fileName = fileName
    }
}

/// A libretro core; `file` is the dylib inside the .zip/.7z at `url`.
/// `sha256` is nil for cores libretro publishes only at a mutable `latest/` URL.
public struct CoreEntry: Codable, Equatable, Sendable {
    public var id: String
    public var version: String
    public var system: SystemID
    public var libraryName: String
    public var file: String
    public var url: URL
    public var sha256: String?
    public var license: String
    public var arch: Arch
    public var rosetta: Bool
    public var upstream: Upstream?

    public init(id: String, version: String, system: SystemID, libraryName: String, file: String,
                url: URL, sha256: String?, license: String, arch: Arch, rosetta: Bool, upstream: Upstream? = nil) {
        self.id = id; self.version = version; self.system = system; self.libraryName = libraryName
        self.file = file; self.url = url; self.sha256 = sha256; self.license = license
        self.arch = arch; self.rosetta = rosetta; self.upstream = upstream
    }
}

public struct Manifest: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var manifestVersion: Int
    public var minAppVersion: String
    public var apps: [AppEntry]
    public var cores: [CoreEntry]
    public var assets: [AssetEntry]
    /// Absent from the Mac's manifest, and from its JSON when empty.
    public var tools: [ToolEntry]?
    public var retromac: SelfEntry?

    public init(schemaVersion: Int, manifestVersion: Int, minAppVersion: String,
                apps: [AppEntry], cores: [CoreEntry], assets: [AssetEntry] = [], tools: [ToolEntry]? = nil,
                retromac: SelfEntry? = nil) {
        self.schemaVersion = schemaVersion; self.manifestVersion = manifestVersion
        self.minAppVersion = minAppVersion; self.apps = apps; self.cores = cores; self.assets = assets; self.tools = tools; self.retromac = retromac
    }

    /// `assets` is optional in JSON, so manifests from before it keep decoding.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        manifestVersion = try c.decode(Int.self, forKey: .manifestVersion)
        minAppVersion = try c.decode(String.self, forKey: .minAppVersion)
        apps = try c.decode([AppEntry].self, forKey: .apps)
        cores = try c.decode([CoreEntry].self, forKey: .cores)
        assets = try c.decodeIfPresent([AssetEntry].self, forKey: .assets) ?? []
        tools = try c.decodeIfPresent([ToolEntry].self, forKey: .tools)
        retromac = try c.decodeIfPresent(SelfEntry.self, forKey: .retromac)
    }

    /// The Mac's manifest by default; RetroPC's are separate files, so a shipped retromac never meets one.
    public static func bundled(platform: Platform = .macos) throws -> Manifest {
        // Not "manifest-linux": Foundation's bundle lookup reads a "-linux" suffix as "the Linux variant of
        // manifest.json" and would hand RetroPC's manifest to anything asking for the Mac's.
        guard let url = Resources.url(platform == .macos ? "manifest" : "\(platform.rawValue)-manifest", ext: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url))
    }

    public func core(for system: SystemID) -> CoreEntry? {
        cores.first { $0.system == system }
    }

    /// The standalone emulator for a system that has no core.
    public func app(for system: SystemID) -> AppEntry? {
        apps.first { $0.systems?.contains(system) == true }
    }

    /// The manifest file a release publishes for `platform`.
    public static func releaseAssetName(platform: Platform) -> String {
        platform == .macos ? "manifest.json" : "manifest-\(platform.rawValue).json"
    }

    /// A system whose only emulator is x86_64 and runs under Rosetta.
    public func needsRosetta(_ system: SystemID) -> Bool {
        core(for: system) == nil && app(for: system)?.rosetta == true
    }

    /// Systems retromac can set up an emulator for; others are only recognized and filed. Rosetta-tier
    /// systems are hidden on a macOS without Rosetta.
    public func installableSystems(osMajor: Int) -> [SystemID] {
        SystemID.allCases.filter { (core(for: $0) != nil || app(for: $0) != nil) && (!needsRosetta($0) || Rosetta.isSupported(osMajor: osMajor)) }
    }

    public var installableSystems: [SystemID] {
        installableSystems(osMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    /// A new user's selection: everything native. Rosetta-tier systems are opt-in, so first setup never
    /// asks for an admin password.
    public func defaultSystems(osMajor: Int) -> [SystemID] {
        installableSystems(osMajor: osMajor).filter { !needsRosetta($0) }
    }
}
