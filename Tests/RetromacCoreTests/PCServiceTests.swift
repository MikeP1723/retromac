// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RetromacCore

/// Collects what the service writes, as parsed JSON lines.
final class Wire: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [[String: Any]] = []
    private var started: [(URL, [String], [String: String])] = []

    func emit(_ data: Data) {
        lock.lock(); defer { lock.unlock() }
        lines.append((try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
    }
    func launch(_ executable: URL, _ arguments: [String], _ environment: [String: String]) {
        lock.lock(); defer { lock.unlock() }
        started.append((executable, arguments, environment))
    }
    var launched: [(URL, [String], [String: String])] { lock.lock(); defer { lock.unlock() }; return started }
    func reply(_ id: Int) -> [String: Any]? {
        lock.lock(); defer { lock.unlock() }
        return lines.first { ($0["id"] as? Int) == id }
    }
    func result(_ id: Int) -> [String: Any]? { reply(id)?["result"] as? [String: Any] }
    func error(_ id: Int) -> String? { reply(id)?["error"] as? String }
}

struct NoDownloads: Downloader {
    func download(_ url: URL, to dest: URL) async throws { throw URLError(.notConnectedToInternet) }
}

func pcService(home: URL, platform: Platform = .linux, wire: Wire, running: Set<String> = []) throws -> PCService {
    PCService(paths: Paths(home: home, platform: platform), manifest: try .bundled(platform: platform), rules: try .bundled(),
              downloader: NoDownloads(), runner: ProcessRunner(), isRunning: { running.contains($0.lastPathComponent) },
              launch: wire.launch, emit: wire.emit)
}

func request(_ id: Int, _ method: String, _ params: [String: Any] = [:]) -> Data {
    try! JSONSerialization.data(withJSONObject: ["id": id, "method": method, "params": params])
}

@Test func pcStateStartsWithEveryConsoleChosenAndNothingInstalled() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let service = try pcService(home: home, wire: wire)
    await service.handle(request(1, "state"))
    let state = try #require(wire.result(1))
    #expect(state["product"] as? String == "RetroPC")
    #expect(state["setUp"] as? Bool == false)
    #expect(state["look"] as? String == "crisp")
    let systems = try #require(state["systems"] as? [[String: Any]])
    // Linux has no Dolphin yet, so no GameCube or Wii.
    #expect(systems.map { $0["id"] as? String } == ["nes", "snes", "genesis", "n64", "psx", "ps2", "saturn", "xbox"])
    #expect(systems.allSatisfy { $0["selected"] as? Bool == true && $0["installed"] as? Bool == false })
    #expect(systems.first?["name"] as? String == "Nintendo Entertainment System")
    #expect((state["libraryPath"] as? String)?.hasSuffix("/.local/share/retropc/Library") == true)
}

@Test func pcSetProfileSavesAndRefusesWhatThisComputerCannotRun() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let service = try pcService(home: home, wire: wire)
    await service.handle(request(1, "setProfile", ["look": "crt", "systems": ["nes", "xbox"],
                                                   "display": ["widthPx": 2560, "heightPx": 1440, "refreshHz": 144, "diagonalInches": 27, "distanceInches": -4]]))
    let saved = try Profile.load(from: Paths(home: home, platform: .linux).profile)
    #expect(saved.look == .crt && saved.systems == [.nes, .xbox])
    #expect(saved.display.widthPx == 2560 && saved.display.refreshHz == 144 && saved.display.diagonalInches == 27)
    #expect(saved.display.distanceInches == 24)  // a nonsense distance keeps the default
    #expect(wire.result(1)?["shader"] as? String != nil)

    // GameCube isn't in the Linux manifest; nothing changes.
    await service.handle(request(2, "setProfile", ["systems": ["nes", "gc"]]))
    #expect(wire.error(2) == "RetroPC can't set up one of those consoles on this computer.")
    await service.handle(request(3, "setProfile", ["look": "sparkly"]))
    #expect(wire.error(3) == "RetroPC doesn't have a sparkly look.")
    #expect(try Profile.load(from: Paths(home: home, platform: .linux).profile).systems == [.nes, .xbox])
}

@Test func pcPlayStartsESDEWithRetroPCsOwnFolder() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let paths = Paths(home: home, platform: .windows)
    let service = try pcService(home: home, platform: .windows, wire: wire)
    await service.handle(request(1, "play"))
    #expect(wire.error(1) == "Finish setup first.")
    #expect(wire.launched.isEmpty)

    await service.handle(request(2, "setProfile", ["look": "crisp"]))
    try FileManager.default.createDirectory(at: paths.installed(appID: "esde"), withIntermediateDirectories: true)
    await service.handle(request(3, "play"))
    #expect(wire.error(3) == nil)
    let (executable, arguments, environment) = try #require(wire.launched.first)
    #expect(executable.path.hasSuffix("/AppData/Local/RetroPC/Apps/ES-DE/ES-DE.exe"))
    #expect(arguments == ["--home", paths.root.path])
    #expect(environment.isEmpty)
}

@Test func pcInstallReportsAFailedDownloadAndIsReadyToTryAgain() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let service = try pcService(home: home, wire: wire)
    await service.handle(request(1, "install"))
    #expect(wire.error(1) != nil)
    await service.handle(request(2, "state"))
    #expect(wire.result(2)?["busy"] is NSNull)
}

@Test func pcImportFilesAGameAndCountsIt() async throws {
    let home = try makeTempDir(); let wire = Wire()
    let service = try pcService(home: home, wire: wire)
    let drop = try makeTempDir()
    // A headered NES ROM: recognised by its header, with no game list to name it.
    try (Data([0x4E, 0x45, 0x53, 0x1A, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) + Data(repeating: 7, count: 24592)).write(to: drop.appending(path: "Homebrew.nes"))
    try write("notes", to: drop.appending(path: "readme.txt"))

    await service.handle(request(1, "commit"))
    #expect(wire.error(1) == "There's nothing to add.")
    await service.handle(request(2, "analyze", ["paths": [drop.path]]))
    let found = try #require(wire.result(2))
    let items = try #require(found["items"] as? [[String: Any]])
    #expect(items.contains { $0["kind"] as? String == "unverified" && $0["system"] as? String == "Nintendo Entertainment System" })
    #expect((found["summary"] as? [String: Any])?["toAdd"] as? Int == 1)

    await service.handle(request(3, "commit"))
    #expect(wire.result(3)?["added"] as? Int == 1)
    await service.handle(request(4, "library"))
    #expect(wire.result(4)?["games"] as? Int == 1)
    #expect((wire.result(4)?["bySystem"] as? [String: Int]) == ["nes": 1])
    await service.handle(request(5, "analyze", ["paths": []]))
    #expect(wire.error(5) == "Nothing was dropped.")
}

@Test func pcAppImagesUnpackThemselvesWhereFuseIsMissing() {
    let withFuse: Set = ["/dev/fuse", "/usr/lib/x86_64-linux-gnu/libfuse.so.2"]
    #expect(PCApps.launchEnvironment(platform: .linux, fileExists: withFuse.contains) == [:])
    #expect(PCApps.launchEnvironment(platform: .linux, fileExists: { $0 == "/dev/fuse" }) == ["APPIMAGE_EXTRACT_AND_RUN": "1"])
    #expect(PCApps.launchEnvironment(platform: .linux, fileExists: { _ in false }) == ["APPIMAGE_EXTRACT_AND_RUN": "1"])
    #expect(PCApps.launchEnvironment(platform: .windows, fileExists: { _ in false }) == [:])
}

@Test func pcFindsRunningAppImagesInProc() throws {
    let proc = try makeTempDir()
    let entry = { (pid: String, cmdline: [String], environ: [String]) in
        let dir = proc.appending(path: pid)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(cmdline.joined(separator: "\0").utf8).write(to: dir.appending(path: "cmdline"))
        try Data(environ.joined(separator: "\0").utf8).write(to: dir.appending(path: "environ"))
    }
    try entry("100", ["/home/u/.local/share/retropc/Apps/ES-DE.AppImage", "--home", "/x"], ["HOME=/home/u"])
    try entry("200", ["/tmp/.mount_Retro1/AppRun"], ["APPIMAGE=/home/u/.local/share/retropc/Apps/RetroArch.AppImage", "A=b"])
    try entry("self", ["ignored"], [])
    let found = PCApps.linuxProcesses(proc: proc)
    #expect(found.count == 2)
    #expect(found.contains { $0.command == "/home/u/.local/share/retropc/Apps/ES-DE.AppImage" })
    #expect(found.contains { $0.appImage == "/home/u/.local/share/retropc/Apps/RetroArch.AppImage" })
}

@Test func pcPathsAreShownTheWayTheFileManagerShowsThem() {
    #expect(PCService.native(URL(filePath: "/C:/Users/u/AppData/Local/RetroPC/Library"), .windows) == "C:\\Users\\u\\AppData\\Local\\RetroPC\\Library")
    #expect(PCService.native(URL(filePath: "/home/u/My Games"), .linux) == "/home/u/My Games")
    #expect(PCService.friendly("RetroArch.AppImage") == "RetroArch" && PCService.friendly("PCSX2") == "PCSX2")
}

@Test func pcSaysWhenTheProcessorCannotRunTheEmulators() {
    #expect(PCService.problem(.linux, isX86: false)?.contains("ARM") == true)
    #expect(PCService.problem(.linux, isX86: true) == nil)
    #expect(PCService.problem(.windows, isX86: false) == nil)
}

@Test func pcFindsItsResourcesWhereTheInstallerPutsThem() throws {
    let windows = try makeTempDir()
    try write("{}", to: windows.appending(path: "resources/windows-manifest.json"))
    #expect(Resources.installed("windows-manifest", ext: "json", programFolder: windows)?.path == windows.appending(path: "resources/windows-manifest.json").path)

    let linux = try makeTempDir()
    try FileManager.default.createDirectory(at: linux.appending(path: "bin"), withIntermediateDirectories: true)
    try write("{}", to: linux.appending(path: "lib/RetroPC/resources/linux-manifest.json"))
    #expect(Resources.installed("linux-manifest", ext: "json", programFolder: linux.appending(path: "bin"))?.path == linux.appending(path: "lib/RetroPC/resources/linux-manifest.json").path)
    #expect(Resources.installed("display_rules", ext: "json", programFolder: linux.appending(path: "bin")) == nil)
}
