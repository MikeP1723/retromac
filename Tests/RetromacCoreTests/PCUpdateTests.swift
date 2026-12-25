// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RetromacCore

/// A RetroPC with one NES core installed, and a release that offers `latest`.
private func updatingService(home: URL, platform: Platform = .linux, wire: Wire, latest: Manifest?, assetName: String? = nil,
                             running: Set<String> = [], appImage: URL? = nil) throws -> PCService {
    let paths = Paths(home: home, platform: platform)
    let base = try serveRelease(manifest: latest, assetName: assetName ?? Manifest.releaseAssetName(platform: platform))
    return PCService(paths: paths, manifest: try .bundled(platform: platform), rules: try .bundled(),
                     downloader: host, runner: ProcessRunner(), isRunning: { running.contains($0.lastPathComponent) },
                     launch: wire.launch, emit: wire.emit, releases: ReleaseClient(apiBase: base, downloader: host),
                     appImage: appImage, windowPID: 4242)
}

private func installOldCore(_ paths: Paths) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: paths.retroarchCores, withIntermediateDirectories: true)
    try Data("old core".utf8).write(to: paths.retroarchCores.appending(path: "mesen_libretro.so"))
    var state = InstallState.empty
    state.cores["mesen"] = .init(version: "1.0", sha256: String(repeating: "0", count: 64), file: "mesen_libretro.so", crc32: "00000000", libraryName: "Mesen")
    try state.save(to: paths.state)
}

private func release(core zip: URL? = nil, app: SelfEntry? = nil, minAppVersion: String = "0.11.0") throws -> Manifest {
    var cores: [CoreEntry] = []
    if let zip {
        cores = [CoreEntry(id: "mesen", version: "2.0", system: .nes, libraryName: "Mesen", file: "mesen_libretro.so", url: host.serve(zip),
                           sha256: try SHA256File.hex(of: zip), license: "GPL-3.0-or-later", arch: .x86_64, rosetta: false)]
    }
    return Manifest(schemaVersion: 1, manifestVersion: 2, minAppVersion: minAppVersion, apps: [], cores: cores, retromac: app)
}

private func selfEntry(_ file: URL, name: String, version: String = "9.9.9", sha256: String? = nil) throws -> SelfEntry {
    let url = URL(string: "https://github.com/MikeP1723/retromac/releases/download/v\(version)/\(name)?\(UUID().uuidString)")!
    host.serve(file, at: url)
    return SelfEntry(version: version, url: url, sha256: try sha256 ?? SHA256File.hex(of: file))
}

@Test func pcOffersAndInstallsANewerCore() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let paths = Paths(home: home, platform: .linux)
    try installOldCore(paths)
    let zip = try makeCoreZip(in: try makeTempDir(), name: "mesen_libretro.so", bytes: "new core")
    let service = try updatingService(home: home, wire: wire, latest: try release(core: zip))

    await service.handle(request(1, "checkUpdates"))
    let offered = try #require(wire.result(1)?["updates"] as? [[String: Any]])
    #expect(offered.map { $0["id"] as? String } == ["mesen"])
    #expect(offered.first?["name"] as? String == "Nintendo Entertainment System emulator")
    #expect(wire.result(1)?["app"] is NSNull)

    await service.handle(request(2, "applyUpdates"))
    let result = try #require(wire.result(2))
    #expect(result["updated"] as? Int == 1)
    #expect((result["updates"] as? [[String: Any]])?.isEmpty == true)
    #expect(try String(contentsOf: paths.retroarchCores.appending(path: "mesen_libretro.so"), encoding: .utf8) == "new core")
    // The one before is kept, as on the Mac.
    #expect(try String(contentsOf: paths.previous.appending(path: "mesen_libretro.so"), encoding: .utf8) == "old core")
}

@Test func pcUpdateWaitsForAnOpenEmulator() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let paths = Paths(home: home, platform: .linux)
    try installOldCore(paths)
    let zip = try makeCoreZip(in: try makeTempDir(), name: "mesen_libretro.so", bytes: "new core")
    var latest = try release(core: zip)
    latest.apps = try Manifest.bundled(platform: .linux).apps.filter { $0.id == "retroarch" }
    let service = try updatingService(home: home, wire: wire, latest: latest, running: ["RetroArch.AppImage"])
    await service.handle(request(1, "checkUpdates"))
    await service.handle(request(2, "applyUpdates"))
    #expect(wire.error(2) == "Close RetroArch, then try again.")
    #expect(try String(contentsOf: paths.retroarchCores.appending(path: "mesen_libretro.so"), encoding: .utf8) == "old core")
}

@Test func pcSaysNothingWhenTheReleaseHasNoManifestForThisPlatform() async throws {
    let home = try makeTempDir(); let wire = Wire()
    try installOldCore(Paths(home: home, platform: .linux))
    // A Mac-only release, which is every release so far.
    let service = try updatingService(home: home, wire: wire, latest: .fixture(), assetName: "manifest.json")
    await service.handle(request(1, "checkUpdates", ["force": true]))
    let result = try #require(wire.result(1))
    #expect((result["updates"] as? [[String: Any]])?.isEmpty == true)
    #expect(result["app"] is NSNull)
    await service.handle(request(2, "applyUpdates"))
    #expect(wire.error(2) == "Check for updates first.")
}

@Test func pcAnswersFromTheLastCheckWithinADay() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let paths = Paths(home: home, platform: .linux)
    try installOldCore(paths)
    let zip = try makeCoreZip(in: try makeTempDir(), name: "mesen_libretro.so", bytes: "new core")
    try UpdateCache(paths: paths).save(manifest: try release(core: zip), coreIndex: nil)
    // Nothing is served: the network isn't asked.
    let service = try pcService(home: home, wire: wire)
    await service.handle(request(1, "checkUpdates"))
    #expect((wire.result(1)?["updates"] as? [[String: Any]])?.count == 1)
}

@Test func pcNeedsANewerRetroPCBeforeNewerEmulators() async throws {
    let home = try makeTempDir(); let wire = Wire()
    try installOldCore(Paths(home: home, platform: .linux))
    let zip = try makeCoreZip(in: try makeTempDir(), name: "mesen_libretro.so", bytes: "new core")
    let service = try updatingService(home: home, wire: wire, latest: try release(core: zip, minAppVersion: "99.0.0"))
    await service.handle(request(1, "checkUpdates"))
    #expect(wire.result(1)?["needsNewerApp"] as? Bool == true)
    #expect((wire.result(1)?["updates"] as? [[String: Any]])?.isEmpty == true)
}

@Test func pcReplacesItsAppImageAndOpensTheNewOne() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let folder = try makeTempDir()
    let appImage = folder.appending(path: "RetroPC.AppImage")
    try Data("old RetroPC".utf8).write(to: appImage)
    let new = try makeTempDir().appending(path: "new.AppImage")
    try Data("new RetroPC".utf8).write(to: new)
    let service = try updatingService(home: home, wire: wire, latest: try release(app: try selfEntry(new, name: "RetroPC.AppImage")), appImage: appImage)

    await service.handle(request(1, "checkUpdates"))
    #expect((wire.result(1)?["app"] as? [String: Any])?["version"] as? String == "9.9.9")
    await service.handle(request(2, "updateApp"))
    #expect(wire.result(2)?["restart"] as? Bool == true)
    #expect(try String(contentsOf: appImage, encoding: .utf8) == "new RetroPC")
    #expect(FileManager.default.isExecutableFile(atPath: appImage.path))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["RetroPC.AppImage"])
    let started = try #require(wire.launched.last)
    #expect(started.0.path == "/bin/sh")
    #expect(started.1 == ["-c", "while kill -0 4242 2>/dev/null; do sleep 0.2; done\nexec '\(appImage.path)'\n"])
}

@Test func pcKeepsItsAppImageWhenTheDownloadIsNotThePinnedFile() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let appImage = try makeTempDir().appending(path: "RetroPC.AppImage")
    try Data("old RetroPC".utf8).write(to: appImage)
    let new = try makeTempDir().appending(path: "new.AppImage")
    try Data("someone else's file".utf8).write(to: new)
    let entry = try selfEntry(new, name: "RetroPC.AppImage", sha256: String(repeating: "c", count: 64))
    let service = try updatingService(home: home, wire: wire, latest: try release(app: entry), appImage: appImage)
    await service.handle(request(1, "checkUpdates"))
    await service.handle(request(2, "updateApp"))
    #expect(wire.error(2) == "The download was damaged. Try again later.")
    #expect(try String(contentsOf: appImage, encoding: .utf8) == "old RetroPC")
    #expect(wire.launched.isEmpty)
}

@Test func pcOnWindowsRunsTheNewInstaller() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let setup = try makeTempDir().appending(path: "setup.exe")
    try Data("installer".utf8).write(to: setup)
    let service = try updatingService(home: home, platform: .windows, wire: wire,
                                      latest: try release(app: try selfEntry(setup, name: "RetroPC-setup.exe")))
    await service.handle(request(1, "checkUpdates"))
    await service.handle(request(2, "updateApp"))
    #expect(wire.result(2)?["restart"] as? Bool == true)
    let started = try #require(wire.launched.last)
    #expect(started.0.lastPathComponent == "RetroPC-setup.exe")
    #expect(started.1 == ["/P", "/R"])
    #expect(try String(contentsOf: started.0, encoding: .utf8) == "installer")
}

@Test func pcCannotUpdateItselfOutsideAnAppImage() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let new = try makeTempDir().appending(path: "new.AppImage")
    try Data("new RetroPC".utf8).write(to: new)
    let service = try updatingService(home: home, wire: wire, latest: try release(app: try selfEntry(new, name: "RetroPC.AppImage")))
    await service.handle(request(1, "checkUpdates"))
    await service.handle(request(2, "updateApp"))
    #expect(wire.error(2)?.hasPrefix("This copy of RetroPC can't update itself.") == true)
    // No window to wait for: the new copy opens straight away.
    #expect(PCSelfUpdater.relaunchScript(pid: 0, appImage: URL(filePath: "/a/RetroPC.AppImage")) == "exec '/a/RetroPC.AppImage'\n")
}

@Test func programsStartedFromTheAppImageDoNotInheritItsLibraries() {
    let inside = ["APPDIR": "/tmp/.mount_Retro1", "APPIMAGE": "/home/u/RetroPC.AppImage", "ARGV0": "RetroPC", "OWD": "/home/u",
                  "LD_LIBRARY_PATH": "/tmp/.mount_Retro1/usr/lib:/opt/lib", "GTK_PATH": "/tmp/.mount_Retro1/usr/lib/gtk-3.0",
                  "PATH": "/tmp/.mount_Retro1/usr/bin:/usr/bin", "HOME": "/home/u"]
    #expect(PCApps.withoutAppImage(inside) == ["LD_LIBRARY_PATH": "/opt/lib", "PATH": "/usr/bin", "HOME": "/home/u"])
    #expect(PCApps.withoutAppImage(["HOME": "/home/u", "PATH": "/usr/bin"]) == ["HOME": "/home/u", "PATH": "/usr/bin"])
}
