// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RetromacCore

/// Serves a GitHub "latest release" response whose only asset is `manifest` (if given).
func serveRelease(tag: String = "v0.2.0", manifest: Manifest?, assetName: String = "manifest.json") throws -> URL {
    try serveRelease(tag: tag, manifestJSON: manifest.map { try JSONEncoder().encode($0) }, assetName: assetName)
}
func serveRelease(tag: String = "v0.2.0", manifestJSON: Data?, assetName: String = "manifest.json") throws -> URL {
    let dir = try makeTempDir()
    let base = URL(string: "https://api.github.com/repos/test-\(UUID().uuidString)/retromac")!
    var assets: [[String: String]] = []
    if let manifestJSON {
        let file = dir.appending(path: assetName)
        try manifestJSON.write(to: file)
        let url = URL(string: "https://github.com/test/retromac/releases/download/\(tag)/\(assetName)?\(UUID().uuidString)")!
        host.serve(file, at: url)
        assets.append(["name": assetName, "browser_download_url": url.absoluteString])
    }
    let release = dir.appending(path: "latest.json")
    try JSONSerialization.data(withJSONObject: ["tag_name": tag, "assets": assets]).write(to: release)
    host.serve(release, at: base.appending(path: "releases/latest"))
    return base
}

@Test func returnsValidatedManifest() async throws {
    let base = try serveRelease(manifest: .fixture())
    let latest = try await ReleaseClient(apiBase: base, downloader: host).latest()
    #expect(latest == LatestRelease(tag: "v0.2.0", manifest: .fixture()))
}
@Test func skipsAnEntryThatFailsPolicy() async throws {
    var m = Manifest.fixture(); m.cores[0].url = URL(string: "https://evil.example/mesen.zip")!
    let base = try serveRelease(manifest: m)
    var expected = Manifest.fixture(); expected.cores.removeFirst()
    #expect(try await ReleaseClient(apiBase: base, downloader: host).latest().manifest == expected)
}
@Test func skipsAnEntryInANewerFormat() async throws {
    // A later release may add an upstream kind (or system, or arch) this build doesn't know.
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Manifest.fixture())) as! [String: Any]
    var apps = json["apps"] as! [[String: Any]]
    apps[0]["upstream"] = ["kind": "somethingNew", "project": "x", "assetPattern": "y"]
    json["apps"] = apps
    let base = try serveRelease(manifestJSON: JSONSerialization.data(withJSONObject: json))
    var expected = Manifest.fixture(); expected.apps.removeFirst()
    #expect(try await ReleaseClient(apiBase: base, downloader: host).latest().manifest == expected)
}
@Test func rejectsABadSelfUpdate() async throws {
    var m = Manifest.fixture()
    m.retromac = SelfEntry(version: "9.9.9", url: URL(string: "https://evil.example/retromac.zip")!, sha256: String(repeating: "a", count: 64))
    let base = try serveRelease(manifest: m)
    await #expect(throws: UpdateError.policy(["retromac: host evil.example not in allowlist", "retromac: url host must be github.com"])) {
        try await ReleaseClient(apiBase: base, downloader: host).latest()
    }
}
@Test func missingManifestAsset() async throws {
    let base = try serveRelease(manifest: nil)
    await #expect(throws: UpdateError.noManifestAsset) {
        try await ReleaseClient(apiBase: base, downloader: host).latest()
    }
}
@Test func coreIndexIsDownloadedAndParsed() async throws {
    let file = try makeTempDir().appending(path: "index")
    try Data("2026-11-13 4a3d52b1 mesen_libretro.dylib.zip\n".utf8).write(to: file)
    let downloader = FixtureDownloader()
    downloader.serve(file, at: CoreIndex.url)
    #expect(try await ReleaseClient(downloader: downloader).coreIndex().entries["mesen_libretro.dylib.zip"]?.crc32 == "4a3d52b1")
}
