// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum Look: String, Codable, CaseIterable, Sendable {
    case crisp, crt, smooth
}

public enum FacePolicy: String, Codable, CaseIterable, Sendable {
    case position, label
}

public enum SleepBehavior: String, Codable, Sendable {
    /// Screen off, Mac awake; any controller button brings it back.
    case standby
    /// Real sleep; only the power button or a keyboard wakes it.
    case trueSleep
}

/// Console mode: an opt-in setup for a Mac dedicated to the TV.
public struct ConsoleSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var sleep: SleepBehavior

    public init(enabled: Bool, sleep: SleepBehavior) {
        self.enabled = enabled
        self.sleep = sleep
    }

    public static let `default` = ConsoleSettings(enabled: false, sleep: .standby)
}

public struct DisplayProfile: Codable, Equatable, Sendable {
    public var widthPx: Int
    public var heightPx: Int
    public var refreshHz: Double
    public var hdr: Bool
    public var vrr: Bool
    public var diagonalInches: Double
    public var distanceInches: Double

    public init(widthPx: Int, heightPx: Int, refreshHz: Double, hdr: Bool, vrr: Bool,
                diagonalInches: Double, distanceInches: Double) {
        self.widthPx = widthPx; self.heightPx = heightPx; self.refreshHz = refreshHz
        self.hdr = hdr; self.vrr = vrr
        self.diagonalInches = diagonalInches; self.distanceInches = distanceInches
    }
}

/// The guided Switch setup: whether the user clicked Done, and the games folder retromac added to
/// Ryubing, so a moved library replaces it instead of leaving it behind.
public struct SwitchSetup: Codable, Equatable, Sendable {
    public var confirmed: Bool
    public var gameDir: String?

    public init(confirmed: Bool, gameDir: String? = nil) {
        self.confirmed = confirmed; self.gameDir = gameDir
    }
}

/// Everything the wizard asks or detects; the single source of truth for rendering.
public struct Profile: Codable, Equatable, Sendable {
    public var display: DisplayProfile
    public var look: Look
    public var systems: Set<SystemID>
    public var controllers: [ControllerProfile]
    public var facePolicy: FacePolicy
    public var libraryRoot: URL
    /// nil (or disabled) means console mode is off; profiles from before it existed decode as nil.
    public var console: ConsoleSettings?
    /// A server share used as the library instead of the local one; nil for the local library.
    public var networkLibrary: NetworkLibrary?
    /// Progress through the guided Switch setup; nil until the user starts it.
    public var switchSetup: SwitchSetup?
    /// Exchange A/B and X/Y in the emulators, for Switch-style pads that send buttons by printed label
    /// (8BitDo Ultimate C): macOS sees them as a Switch Pro controller, so positions come out swapped.
    /// nil in profiles from before it existed.
    public var swapFaceButtons: Bool?

    public var swapsFaceButtons: Bool { swapFaceButtons == true }

    /// A network library is never written to: no imports, conversions, organizing or created folders.
    public var isLibraryReadOnly: Bool { networkLibrary != nil }

    /// Uses the share mounted at `folder`. The local library is remembered once, so switching between
    /// shares still returns to it.
    public mutating func useNetworkLibrary(_ url: URL, at folder: URL) {
        networkLibrary = NetworkLibrary(url: url, localLibrary: networkLibrary?.localLibrary ?? libraryRoot)
        libraryRoot = folder
    }

    /// A missing library, or one still in a legacy folder, goes back to retromac's own. A network library is
    /// never reset: a share that isn't mounted yet shows "isn't connected" instead of an empty library.
    public func resolvingLibrary(paths: Paths) -> Profile {
        guard !isLibraryReadOnly else { return self }
        var p = self
        if !FileManager.default.fileExists(atPath: libraryRoot.path)
            || libraryRoot.path.hasPrefix(LegacyPaths(home: paths.home).root.path + "/") {
            p.libraryRoot = paths.defaultLibraryRoot
        }
        return p
    }

    /// Whether the library is `folder` (ignoring a trailing slash, which mount points vary in).
    public func libraryIs(_ folder: URL) -> Bool {
        libraryRoot.standardizedFileURL.path(percentEncoded: false).trimmingSuffix("/")
            == folder.standardizedFileURL.path(percentEncoded: false).trimmingSuffix("/")
    }

    /// Back to the local library the network library replaced.
    public mutating func useLocalLibrary() {
        guard let network = networkLibrary else { return }
        libraryRoot = network.localLibrary
        networkLibrary = nil
    }

    public init(display: DisplayProfile, look: Look, systems: Set<SystemID>,
                controllers: [ControllerProfile], facePolicy: FacePolicy, libraryRoot: URL) {
        self.display = display; self.look = look; self.systems = systems
        self.controllers = controllers; self.facePolicy = facePolicy; self.libraryRoot = libraryRoot
    }

    public static func load(from url: URL) throws -> Profile {
        try JSONDecoder().decode(Profile.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) && count > suffix.count ? String(dropLast(suffix.count)) : self
    }
}
