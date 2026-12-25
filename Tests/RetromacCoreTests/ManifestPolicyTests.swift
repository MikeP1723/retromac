// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RetromacCore

@Test func compliantManifestHasNoViolations() {
    #expect(ManifestPolicy.violations(.fixture()).isEmpty)
}
@Test func rejectsNonFreeLicense() {
    var m = Manifest.fixture(); m.cores[0].license = "LicenseRef-NonCommercial"
    #expect(ManifestPolicy.violations(m) == ["mesen: license LicenseRef-NonCommercial not in runtime allowlist"])
}
@Test func rejectsUnmarkedX86() {
    var m = Manifest.fixture(); m.apps[0].arch = .x86_64
    #expect(ManifestPolicy.violations(m) == ["retroarch: x86_64 requires rosetta: true"])
}
@Test func allowsMarkedX86() {
    var m = Manifest.fixture(); m.apps[0].arch = .x86_64; m.apps[0].rosetta = true
    #expect(ManifestPolicy.violations(m).isEmpty)
}
@Test func rejectsBadSha() {
    var m = Manifest.fixture(); m.cores[0].sha256 = "UNPINNED"
    #expect(ManifestPolicy.violations(m) == ["mesen: sha256 must be 64 lowercase hex chars"])
}
@Test func rejectsNonHTTPS() {
    var m = Manifest.fixture(); m.apps[0].url = URL(string: "http://buildbot.libretro.com/a.dmg")!
    #expect(ManifestPolicy.violations(m) == ["retroarch: url must be https"])
}
@Test func rejectsUnlistedHost() {
    var m = Manifest.fixture(); m.cores[0].url = URL(string: "https://evil.example/mesen.zip")!
    #expect(ManifestPolicy.violations(m) == ["mesen: host evil.example not in allowlist"])
}
@Test func vendoredAllowlistExcludesGPL2Only() {
    #expect(!LicensePolicy.vendoredAllowed.contains("GPL-2.0-only"))
    #expect(LicensePolicy.runtimeAllowed.contains("GPL-2.0-only"))
}
@Test func allowsUnpinnedCoreOnBuildbot() {
    var m = Manifest.fixture(); m.cores[0].sha256 = nil
    #expect(ManifestPolicy.violations(m).isEmpty)
}
@Test func rejectsUnpinnedCoreOffBuildbot() {
    var m = Manifest.fixture(); m.cores[0].sha256 = nil
    m.cores[0].url = URL(string: "https://github.com/x/mesen.zip")!
    #expect(ManifestPolicy.violations(m) == ["mesen: sha256 may be omitted only for cores on buildbot.libretro.com"])
}
@Test func rejectsUnsafePathComponents() {
    var m = Manifest.fixture()
    m.cores[0].file = "../evil.dylib"
    m.cores[1].libraryName = "a/b"
    m.apps[0].appName = ".hidden.app"
    #expect(ManifestPolicy.violations(m) == [
        "retroarch: appName .hidden.app is not a single path component",
        "mesen: file ../evil.dylib is not a single path component",
        "bsnes: libraryName a/b is not a single path component",
    ])
}
@Test func rejectsUnsafeIds() {
    var m = Manifest.fixture(); m.cores[0].id = "../../x"
    #expect(ManifestPolicy.violations(m).contains("../../x: id ../../x is not a single path component"))
}
@Test func selfEntryMustComeFromThisRepo() {
    var m = Manifest.fixture()
    m.retromac = SelfEntry(version: "0.2.0", url: URL(string: "https://github.com/someone/else/releases/download/v0.2.0/retromac.zip")!,
                           sha256: String(repeating: "d", count: 64))
    #expect(ManifestPolicy.violations(m) == ["retromac: url must be a MikeP1723/retromac release asset"])
    m.retromac?.url = URL(string: "https://github.com/MikeP1723/retromac/releases/download/v0.2.0/retromac.zip")!
    #expect(ManifestPolicy.violations(m).isEmpty)
}

@Test func assetFromUnlistedHostIsRejected() {
    var m = manifest()
    m.assets = [AssetEntry(id: "x", version: "1", url: URL(string: "https://evil.example/x.zip")!, sha256: String(repeating: "0", count: 64),
                           license: "MIT", system: .xbox, fileName: "x")]
    #expect(ManifestPolicy.violations(m).contains { $0.contains("evil.example") })
}

@Test func toolsArePinnedAndFromAllowedHosts() throws {
    var m = Manifest.fixture()
    let sha = String(repeating: "a", count: 64)
    m.tools = [ToolEntry(id: "7zr", version: "1", url: URL(string: "https://github.com/ip7z/7zip/releases/download/1/7zr.exe")!,
                         sha256: sha, license: "LGPL-2.1-or-later", fileName: "7zr.exe")]
    #expect(ManifestPolicy.violations(m).isEmpty)
    m.tools?[0].sha256 = "nope"
    m.tools?[0].url = URL(string: "http://example.com/7zr.exe")!
    m.tools?[0].fileName = "../7zr.exe"
    #expect(ManifestPolicy.violations(m).count == 4)
    // Only Windows needs one; a manifest without the key still decodes, and the Mac's has none.
    #expect(try Manifest.bundled().tools == nil)
    #expect(try Manifest.bundled(platform: .linux).tools == nil)
    #expect(try Manifest.bundled(platform: .windows).tools?.map(\.fileName) == ["7zr.exe"])
}
