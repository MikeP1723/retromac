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
    // Dolphin is a separate app: its installer file is pinned, and its name is its Android package.
    #expect(m.apps.map(\.id) == ["dolphin"] && m.apps[0].appName == "org.dolphinemu.dolphinemu")
    #expect(m.apps[0].systems == [.gc, .wii] && m.apps[0].url.pathExtension == "apk")
}

@Test func aCoreRetroTVCannotLinkIsRefusedOnAndroidOnly() throws {
    var m = try Manifest.bundled(platform: .android)
    m.cores[0].license = "GPL-2.0-only"
    #expect(ManifestPolicy.violations(m, platform: .android) == ["fceumm: license GPL-2.0-only can't be loaded into RetroTV"])
    #expect(ManifestPolicy.violations(m, platform: .linux) == [])
}

@Test func anEmulatorAsksForItsOwnProcessorsCores() throws {
    let bundled = try Manifest.bundled(platform: .android)
    #expect(try TVService.manifest(bundled, abi: "arm64-v8a") == bundled)
    let pc = try TVService.manifest(bundled, abi: "x86_64")
    #expect(pc.cores[0].url.absoluteString == "https://buildbot.libretro.com/nightly/android/latest/x86_64/fceumm_libretro_android.so.zip")
    #expect(ManifestPolicy.violations(pc, platform: .android) == [])
    #expect(throws: TVError.unsupportedProcessor("armeabi-v7a")) { try TVService.manifest(bundled, abi: "armeabi-v7a") }
}

@Test func installingAConsoleDownloadsItsCoreAndNoOther() async throws {
    let home = try makeTempDir()
    let service = try TVService(home: home, abi: "x86_64", downloader: host)
    #expect(service.systems().map(\.id) == [.nes, .snes, .genesis, .n64, .psx, .gc, .wii])
    #expect(service.systems().allSatisfy { !$0.installed && $0.core == nil })

    let nes = try #require(service.manifest.core(for: .nes))
    host.serve(try makeCoreZip(in: home, name: nes.file), at: nes.url)
    try await service.install(.nes)

    let systems = service.systems()
    #expect(systems.filter(\.installed).map(\.id) == [.nes])
    #expect(systems[0].core?.path == home.appending(path: "retrotv/RetroArch/cores/fceumm_libretro_android.so").path)
    #expect(try String(contentsOf: #require(systems[0].core), encoding: .utf8) == "core")
    // Again: nothing to fetch, so a server with nothing to offer is not a failure.
    try await TVService(home: home, abi: "x86_64", downloader: FixtureDownloader()).install(.nes)
}

@Test func gamesAreListedOnlyForConsolesThatCanPlayThem() async throws {
    let home = try makeTempDir(), library = home.appending(path: "Library")
    let service = try TVService(home: home, abi: "arm64-v8a", downloader: host)
    service.prepare(library: library)
    #expect(try FileManager.default.contentsOfDirectory(atPath: library.path).sorted() == ["gc", "genesis", "n64", "nes", "psx", "snes", "wii"])

    try write("rom", to: library.appending(path: "nes/Zelda.nes"))
    try write("rom", to: library.appending(path: "nes/Battletoads.nes"))
    try write("notes", to: library.appending(path: "nes/readme.txt"))
    try write("rom", to: library.appending(path: "snes/Mario.sfc"))
    try write("cue", to: library.appending(path: "psx/Solo.cue"))
    try write("bin", to: library.appending(path: "psx/Solo.bin"))
    try write("list", to: library.appending(path: "psx/Epic.m3u/Epic.m3u"))
    try write("chd", to: library.appending(path: "psx/Epic.m3u/Epic (Disc 1).chd"))
    #expect(service.games(in: [library]) == [])

    for system in [SystemID.nes, .psx] {
        let core = try #require(service.manifest.core(for: system))
        host.serve(try makeCoreZip(in: home, name: core.file), at: core.url)
        try await service.install(system)
    }
    let games = service.games(in: [library])
    #expect(games.map(\.name) == ["Battletoads", "Zelda", "Epic", "Solo"])
    #expect(games.map(\.system) == [.nes, .nes, .psx, .psx])
    #expect(games[2].file.path.hasSuffix("/Library/psx/Epic.m3u/Epic.m3u"))
    #expect(games[3].file.lastPathComponent == "Solo.cue")
    #expect(games[0].core?.lastPathComponent == "fceumm_libretro_android.so")
    // The same count the Mac and PC report for those two folders.
    #expect(LibraryStats.scan(library).bySystem[.nes] == 2 && LibraryStats.scan(library).bySystem[.psx] == 2)
}

@Test func aDrivesLibraryIsFoundAtItsTopOrOneFolderDown() async throws {
    let home = try makeTempDir(), usb = home.appending(path: "usb"), shared = home.appending(path: "shared")
    let service = try TVService(home: home, abi: "arm64-v8a", downloader: host)
    let nes = try #require(service.manifest.core(for: .nes))
    host.serve(try makeCoreZip(in: home, name: nes.file), at: nes.url)
    try await service.install(.nes)

    try write("rom", to: usb.appending(path: "nes/Metroid.nes"))                    // the drive is the library
    try write("rom", to: shared.appending(path: "Games/nes/Contra.nes"))            // a folder on it is
    try write("rom", to: shared.appending(path: "Android/nes/Hidden.nes"))          // other apps' data: never
    try write("rom", to: shared.appending(path: "Deep/er/nes/TooDeep.nes"))         // two down: not looked for
    try write("photo", to: shared.appending(path: "Pictures/cat.jpg"))
    try write("xbox", to: shared.appending(path: "Other/xbox/Halo.iso"))            // a console RetroTV can't play

    let found = service.libraries(on: [usb, shared, home.appending(path: "unplugged")])
    #expect(found.map(\.lastPathComponent) == ["usb", "Games"])
    #expect(service.games(in: found).map(\.name) == ["Contra", "Metroid"])
}

@Test func aCoreLibretroRebuiltIsDownloadedAgainAndOthersAreLeft() async throws {
    let home = try makeTempDir()
    let service = try TVService(home: home, abi: "x86_64", downloader: host)
    let nes = try #require(service.manifest.core(for: .nes)), snes = try #require(service.manifest.core(for: .snes))
    host.serve(try makeCoreZip(in: home, name: nes.file), at: nes.url)
    host.serve(try makeCoreZip(in: home, name: snes.file), at: snes.url)
    try await service.install(.nes)
    try await service.install(.snes)
    let before = try InstallState.load(from: service.paths.state)
    let nesCRC = try #require(before.cores[nes.id]?.crc32), snesCRC = try #require(before.cores[snes.id]?.crc32)

    #expect(service.coreIndex.absoluteString == "https://buildbot.libretro.com/nightly/android/latest/x86_64/.index-extended")
    func serveIndex(_ lines: [String]) throws {
        let file = home.appending(path: "index-\(UUID().uuidString)")
        try Data(lines.joined(separator: "\n").utf8).write(to: file)
        host.serve(file, at: service.coreIndex)
    }
    // Nothing rebuilt: nothing fetched. A core the list doesn't name is left alone too.
    try serveIndex(["2026-12-25 \(nesCRC) \(nes.file).zip"])
    #expect(try await service.updateCores() == [])

    // libretro rebuilt the SNES core: its file changes, the NES one doesn't.
    host.serve(try makeCoreZip(in: home, name: snes.file, bytes: "newer build"), at: snes.url)
    // A download that isn't the build the list names is not installed.
    try serveIndex(["2026-12-25 \(nesCRC) \(nes.file).zip", "2026-12-26 0badf00d \(snes.file).zip"])
    #expect(try await service.updateCores() == [])
    #expect(try InstallState.load(from: service.paths.state) == before)
    let newer = home.appending(path: "newer")
    try Data("newer build".utf8).write(to: newer)
    try serveIndex(["2026-12-25 \(nesCRC) \(nes.file).zip", "2026-12-26 \(try CRC32.hex(of: newer)) \(snes.file).zip"])
    #expect(try await service.updateCores() == [.snes])
    let after = try InstallState.load(from: service.paths.state)
    #expect(after.cores[nes.id] == before.cores[nes.id])
    #expect(after.cores[snes.id]?.crc32 != snesCRC)
    let file = service.paths.retroarchCores.appending(path: snes.file)
    #expect(try String(contentsOf: file, encoding: .utf8) == "newer build")
    #expect(service.systems().allSatisfy { $0.installed == [.nes, .snes].contains($0.id) })
}

@Test func gameCubeAndWiiArePlayedByDolphinOnceTheBoxHasIt() async throws {
    let home = try makeTempDir()
    let service = try TVService(home: home, abi: "arm64-v8a", downloader: host)
    let dolphin = try #require(service.app(for: .wii))
    #expect(service.systems().suffix(2) == [
        .init(id: .gc, installed: false, core: nil, app: "org.dolphinemu.dolphinemu"),
        .init(id: .wii, installed: false, core: nil, app: "org.dolphinemu.dolphinemu"),
    ])
    #expect(service.systems(packages: ["org.dolphinemu.dolphinemu"]).suffix(2).allSatisfy { $0.installed })
    #expect(service.systems(packages: ["org.dolphinemu.dolphinemu"]).prefix(5).allSatisfy { !$0.installed })

    // Its games are listed before it is installed, so choosing one can offer to get it.
    let library = home.appending(path: "Library")
    service.prepare(library: library)
    try Data("disc".utf8).write(to: library.appending(path: "gc/Melee.rvz"))
    #expect(service.libraries(on: [home]).map(\.lastPathComponent) == ["Library"])
    let games = service.games(in: [library])
    #expect(games.map(\.name) == ["Melee"] && games[0].system == .gc && games[0].core == nil)
    #expect(games[0].app == "org.dolphinemu.dolphinemu" && games[0].file.path.hasSuffix("/Library/gc/Melee.rvz"))
    #expect(games[0].discs.isEmpty)

    // A game on several discs is one entry, with its discs in order: named by "(Disc 2)", or by a playlist.
    let extra = ["Tales (USA) (Disc 2).rvz", "Tales (USA) (Disc 1).rvz", "Tales (USA) (Disc 1).iso", "Lone (Disc 1).iso",
                 "Gear.m3u", "gear-a.iso", "gear-b.iso", "Empty.m3u"]
    for name in extra {
        let text = name == "Gear.m3u" ? "# both discs\r\ngear-b.iso\n\ngear-a.iso\nmissing.iso\n" : name == "Empty.m3u" ? "gone.iso\n" : "disc"
        try Data(text.utf8).write(to: library.appending(path: "gc/\(name)"))
    }
    let sets = service.games(in: [library])
    #expect(sets.map(\.name) == ["Gear", "Lone (Disc 1)", "Melee", "Tales (USA)"])
    #expect(sets[0].discs.map(\.lastPathComponent) == ["gear-b.iso", "gear-a.iso"] && sets[0].file.lastPathComponent == "gear-b.iso")
    #expect(sets[1].discs.isEmpty && sets[1].file.lastPathComponent == "Lone (Disc 1).iso")
    #expect(sets[3].discs.map(\.lastPathComponent) == ["Tales (USA) (Disc 1).iso", "Tales (USA) (Disc 2).rvz"])
    #expect(sets[3].file == sets[3].discs[0])
    for name in extra { try FileManager.default.removeItem(at: library.appending(path: "gc/\(name)")) }

    // The installer file is refused unless it is the one the manifest names.
    let wrong = home.appending(path: "wrong.apk"), right = home.appending(path: "right.apk")
    try Data("not dolphin".utf8).write(to: wrong)
    host.serve(wrong, at: dolphin.url)
    await #expect(throws: InstallError.self) { try await service.fetchApp(for: .gc) }
    var pinned = service.manifest
    try Data("dolphin".utf8).write(to: right)
    pinned.apps[0].sha256 = try SHA256File.hex(of: right)
    let trusting = try TVService(home: home, abi: "arm64-v8a", manifest: pinned, downloader: host)
    host.serve(right, at: dolphin.url)
    let apk = try await trusting.fetchApp(for: .wii)
    #expect(apk.lastPathComponent == "dolphin-2609.apk")
    #expect(try String(contentsOf: apk, encoding: .utf8) == "dolphin")
    // Already there and intact: not downloaded again.
    host.serve(wrong, at: dolphin.url)
    #expect(try await trusting.fetchApp(for: .gc) == apk)
    await #expect(throws: TVError.unknownSystem("nes")) { try await service.fetchApp(for: .nes) }
}

@Test func retroTVOffersItsOwnNewerReleaseAndChecksTheDownload() async throws {
    let home = try makeTempDir()
    let service = try TVService(home: home, abi: "arm64-v8a", downloader: host)
    let apk = home.appending(path: "RetroTV.apk")
    try Data("newer retrotv".utf8).write(to: apk)
    var manifest = try Manifest.bundled(platform: .android)
    let url = URL(string: "https://github.com/MikeP1723/retromac/releases/download/v9.0.0/RetroTV.apk?\(UUID().uuidString)")!
    manifest.retromac = SelfEntry(version: "9.0.0", url: url, sha256: try SHA256File.hex(of: apk))
    host.serve(apk, at: url)

    let releases = ReleaseClient(apiBase: try serveRelease(tag: "v9.0.0", manifest: manifest, assetName: "manifest-android.json"), downloader: host)
    let entry = try #require(try await service.newerRelease(releases, than: "0.11.0"))
    #expect(entry.version == "9.0.0")
    #expect(try await service.newerRelease(releases, than: "9.0.0") == nil)
    let fetched = try await service.fetchSelf(entry)
    #expect(fetched.lastPathComponent == "retrotv-9.0.0.apk")
    #expect(try String(contentsOf: fetched, encoding: .utf8) == "newer retrotv")

    // A file that isn't the one the release names is refused.
    let other = home.appending(path: "other.apk")
    try Data("something else".utf8).write(to: other)
    var wrong = entry
    wrong.version = "9.0.1"
    wrong.url = URL(string: url.absoluteString + "x")!
    host.serve(other, at: wrong.url)
    await #expect(throws: InstallError.self) { try await service.fetchSelf(wrong) }

    // A release with nothing for Android (today's, for the Mac alone) is no news.
    let macOnly = ReleaseClient(apiBase: try serveRelease(tag: "v9.0.0", manifest: try Manifest.bundled(), assetName: "manifest.json"), downloader: host)
    #expect(try await service.newerRelease(macOnly, than: "0.11.0") == nil)
}
