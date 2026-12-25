// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RetromacCore

@Test func androidManifestIsCompliant() throws {
    let m = try Manifest.bundled(platform: .android)
    #expect(ManifestPolicy.violations(m, platform: .android) == [])
    #expect(m.cores.map(\.system) == [.nes, .snes, .genesis, .n64, .psx])
    #expect(m.cores.allSatisfy { $0.file.hasSuffix("_libretro_android.so") && $0.url.path.contains("/android/latest/arm64-v8a/") })
    #expect(m.cores.allSatisfy { $0.url.lastPathComponent == $0.file + ".zip" })
    #expect(m.apps.isEmpty)
}

@Test func aCoreRetroTVCannotLinkIsRefusedOnAndroidOnly() throws {
    var m = try Manifest.bundled(platform: .android)
    m.cores[0].license = "GPL-2.0-only"
    #expect(ManifestPolicy.violations(m, platform: .android) == ["mesen: license GPL-2.0-only can't be loaded into RetroTV"])
    #expect(ManifestPolicy.violations(m, platform: .linux) == [])
}

@Test func anEmulatorAsksForItsOwnProcessorsCores() throws {
    let bundled = try Manifest.bundled(platform: .android)
    #expect(try TVService.manifest(bundled, abi: "arm64-v8a") == bundled)
    let pc = try TVService.manifest(bundled, abi: "x86_64")
    #expect(pc.cores[0].url.absoluteString == "https://buildbot.libretro.com/nightly/android/latest/x86_64/mesen_libretro_android.so.zip")
    #expect(ManifestPolicy.violations(pc, platform: .android) == [])
    #expect(throws: TVError.unsupportedProcessor("armeabi-v7a")) { try TVService.manifest(bundled, abi: "armeabi-v7a") }
}

@Test func installingAConsoleDownloadsItsCoreAndNoOther() async throws {
    let home = try makeTempDir()
    let service = try TVService(home: home, abi: "x86_64", downloader: host)
    #expect(service.systems().map(\.id) == [.nes, .snes, .genesis, .n64, .psx])
    #expect(service.systems().allSatisfy { !$0.installed && $0.core == nil })

    let nes = try #require(service.manifest.core(for: .nes))
    host.serve(try makeCoreZip(in: home, name: nes.file), at: nes.url)
    try await service.install(.nes)

    let systems = service.systems()
    #expect(systems.filter(\.installed).map(\.id) == [.nes])
    #expect(systems[0].core?.path == home.appending(path: "retrotv/RetroArch/cores/mesen_libretro_android.so").path)
    #expect(try String(contentsOf: #require(systems[0].core), encoding: .utf8) == "core")
    // Again: nothing to fetch, so a server with nothing to offer is not a failure.
    try await TVService(home: home, abi: "x86_64", downloader: FixtureDownloader()).install(.nes)
}
