// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum UpdateError: Error, Equatable {
    /// retromac's own entry in the release manifest failed ManifestPolicy; nothing from it is offered.
    case policy([String])
    case noManifestAsset
    case appRunning(String)
    case notManaged(String)
    case nothingToRollBack(String)
    case badSelfBundle(String)
}

public struct LatestRelease: Equatable, Sendable {
    public var tag: String
    public var manifest: Manifest
}

/// Reads the update channel: the latest GitHub release's manifest.json, and libretro's core index.
public struct ReleaseClient: Sendable {
    public static let defaultAPIBase = URL(string: "https://api.github.com/repos/MikeP1723/retromac")!

    let apiBase: URL
    let downloader: any Downloader

    public init(apiBase: URL = defaultAPIBase,
                downloader: any Downloader = URLSessionDownloader(headers: ["Accept": "application/vnd.github+json"])) {
        self.apiBase = apiBase
        self.downloader = downloader
    }

    struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }

        let tag_name: String
        let assets: [Asset]
    }

    public func latest() async throws -> LatestRelease {
        let release = try JSONDecoder().decode(Release.self, from: await fetch(apiBase.appending(path: "releases/latest")))
        guard let asset = release.assets.first(where: { $0.name == "manifest.json" }) else {
            throw UpdateError.noManifestAsset
        }
        return LatestRelease(tag: release.tag_name, manifest: try Self.vetted(await fetch(asset.browser_download_url)))
    }

    /// The release manifest minus any app, core or asset this build can't read or that fails policy,
    /// so one entry in a newer format, or on a host this build doesn't know, doesn't block every
    /// other update. retromac's own entry must pass, or nothing is offered.
    static func vetted(_ data: Data) throws -> Manifest {
        let raw = try JSONDecoder().decode(RawManifest.self, from: data)
        let empty = Manifest(schemaVersion: raw.schemaVersion, manifestVersion: raw.manifestVersion, minAppVersion: raw.minAppVersion,
                             apps: [], cores: [])
        func passes(_ entry: Manifest) -> Bool { ManifestPolicy.violations(entry).isEmpty }
        var m = empty
        m.retromac = raw.retromac
        let violations = ManifestPolicy.violations(m)
        guard violations.isEmpty else { throw UpdateError.policy(violations) }
        m.apps = raw.apps.compactMap(\.value).filter { var e = empty; e.apps = [$0]; return passes(e) }
        m.cores = raw.cores.compactMap(\.value).filter { var e = empty; e.cores = [$0]; return passes(e) }
        m.assets = (raw.assets ?? []).compactMap(\.value).filter { var e = empty; e.assets = [$0]; return passes(e) }
        return m
    }

    private struct RawManifest: Decodable {
        let schemaVersion: Int
        let manifestVersion: Int
        let minAppVersion: String
        let apps: [Lenient<AppEntry>]
        let cores: [Lenient<CoreEntry>]
        let assets: [Lenient<AssetEntry>]?
        let retromac: SelfEntry?
    }

    /// An array element that decodes to nil instead of failing the whole array.
    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: any Decoder) { value = try? T(from: decoder) }
    }

    public func coreIndex() async throws -> CoreIndex {
        CoreIndex.parse(String(decoding: try await fetch(CoreIndex.url), as: UTF8.self))
    }

    func fetch(_ url: URL) async throws -> Data {
        let dest = FileManager.default.temporaryDirectory.appending(path: "retromac-fetch-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dest) }
        try await downloader.download(url, to: dest)
        return try Data(contentsOf: dest)
    }
}
