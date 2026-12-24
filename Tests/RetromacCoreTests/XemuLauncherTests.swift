// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Testing
@testable import RetromacCore

@Test func aNetworkLibraryLaunchesXboxThroughTheLauncher() throws {
    // xemu locks its disc image and macOS's SMB client refuses the lock, so share games are copied first.
    let shared = ESDESystems.xml(for: [.xbox], manifest: try Manifest.bundled(), library: URL(filePath: "/r"), copiesXboxDiscs: true)
    #expect(shared.contains("<command label=\"xemu\">\(ESDESystems.xemuLauncherCommand)</command>"))
    let local = ESDESystems.xml(for: [.xbox], manifest: try Manifest.bundled(), library: URL(filePath: "/r"))
    #expect(local.contains("%EMULATOR_XEMU% -dvd_path %ROM%") && !local.contains("RETROMAC_XEMU"))
}
@Test func findRulesPointAtTheXemuLauncher() throws {
    let paths = Paths(home: URL(filePath: "/tmp/my home"))
    let xml = ESDESystems.findRules(paths: paths)
    #expect(xml.contains("<emulator name=\"RETROMAC_XEMU\">") && xml.contains("<entry>\(paths.xemuLauncher.path)</entry>"))
    _ = try XMLDocument(xmlString: xml)
}
@Test func aLauncherEntryCountsAsOursWhenXboxIsDropped() throws {
    let launcher = ESDESystems.xml(for: [.xbox], manifest: try Manifest.bundled(), library: URL(filePath: "/r"), copiesXboxDiscs: true)
    let merged = try ESDESystems.merge(existing: launcher, ours: ESDESystems.xml(for: [.nes], manifest: .fixture(), library: URL(filePath: "/r")))
    #expect(!merged.contains("<name>xbox</name>"))
}
@Test func theRendererWritesTheLauncherOnlyForANetworkLibrary() throws {
    let home = try makeTempDir(), paths = Paths(home: home)
    let mcpx = Data(repeating: 1, count: 512), flash = Data(repeating: 2, count: 262_144)
    let table = [BiosFile(system: .xbox, fileName: "mcpx_1.0.bin", region: "All", md5: BiosFile.md5(mcpx), size: 512),
                 BiosFile(system: .xbox, fileName: "Complex_4627.bin", region: "All", md5: BiosFile.md5(flash), size: 262_144)]
    try FileManager.default.createDirectory(at: paths.retroarchSystem, withIntermediateDirectories: true)
    try mcpx.write(to: paths.retroarchSystem.appending(path: "mcpx_1.0.bin"))
    try flash.write(to: paths.retroarchSystem.appending(path: "Complex_4627.bin"))
    var p = profile(systems: [.xbox], library: home.appending(path: "Library"))
    func rendered() -> [RenderedFile] {
        ProfileRenderer.render(p, manifest: try! .bundled(), rules: try! .bundled(), paths: paths, chip: "Apple M4 Pro", bios: table)
    }
    func xml() -> String { rendered().compactMap { if case .esdeSystems(let x) = $0.kind { x } else { nil } }.first ?? "" }
    #expect(!rendered().contains { $0.url == paths.xemuLauncher })
    #expect(xml().contains("%EMULATOR_XEMU% -dvd_path %ROM%"))
    p.useNetworkLibrary(URL(string: "smb://nas/roms")!, at: URL(filePath: "/Volumes/roms"))
    let script = try #require(rendered().first { $0.url == paths.xemuLauncher })
    #expect(script.kind == .script(XemuLauncher.script(xemu: paths.xemuExecutable, cache: paths.xboxDiscCache)))
    #expect(xml().contains(ESDESystems.xemuLauncherCommand))
}
@Test func scriptsAreWrittenExecutable() throws {
    let home = try makeTempDir(), paths = Paths(home: home)
    let url = home.appending(path: "bin/tool")
    _ = try Applier(paths: paths, apps: [], isRunning: { _ in false }).apply([RenderedFile(url: url, kind: .script("#!/bin/sh\n"))])
    let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    #expect(mode == 0o755)
    #expect(try String(contentsOf: url, encoding: .utf8) == "#!/bin/sh\n")
}

/// Runs the launcher with a stand-in xemu that records its arguments.
private struct LauncherRig {
    let dir: URL, cache: URL, launcher: URL, log: URL

    init() throws {
        dir = try makeTempDir()
        cache = dir.appending(path: "cache dir")
        log = dir.appending(path: "args.txt")
        let xemu = dir.appending(path: "fake xemu")
        try "#!/bin/sh\nprintf '%s\\n' \"$@\" > '\(log.path)'\n".write(to: xemu, atomically: true, encoding: .utf8)
        launcher = dir.appending(path: "xemu-launch")
        try XemuLauncher.script(xemu: xemu, cache: cache).write(to: launcher, atomically: true, encoding: .utf8)
        for url in [xemu, launcher] {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
    }

    func game(_ name: String, _ byte: UInt8) throws -> URL {
        let url = dir.appending(path: "share/\(name)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: byte, count: 4096).write(to: url)
        return url
    }

    func launch(_ game: URL) throws -> [String] {
        _ = try ProcessRunner().run(launcher.path, [game.path], input: nil)
        return try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    var cached: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: cache.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }
}

@Test func theLauncherCopiesTheGameAndHandsXemuTheCopy() throws {
    let rig = try LauncherRig()
    let halo = try rig.game("Halo (USA) (Rev 2).xiso.iso", 1)
    let copy = rig.cache.appending(path: "Halo (USA) (Rev 2).xiso.iso")
    #expect(try rig.launch(halo) == ["-dvd_path", copy.path])
    #expect(try Data(contentsOf: copy) == Data(contentsOf: halo))
}
@Test func theLauncherReusesACurrentCopy() throws {
    let rig = try LauncherRig()
    let halo = try rig.game("Halo.iso", 1)
    _ = try rig.launch(halo)
    let copy = rig.cache.appending(path: "Halo.iso")
    // Marked so a second copy would show: the launcher must not copy again while the source is unchanged.
    try Data(repeating: 9, count: 4096).write(to: copy)
    _ = try rig.launch(halo)
    #expect(try Data(contentsOf: copy) == Data(repeating: 9, count: 4096))
}
@Test func theLauncherCopiesAgainWhenTheSourceChanges() throws {
    let rig = try LauncherRig()
    let halo = try rig.game("Halo.iso", 1)
    _ = try rig.launch(halo)
    try Data(repeating: 2, count: 8192).write(to: halo)
    _ = try rig.launch(halo)
    #expect(try Data(contentsOf: rig.cache.appending(path: "Halo.iso")) == Data(repeating: 2, count: 8192))
}
@Test func theLauncherKeepsOnlyOneGame() throws {
    let rig = try LauncherRig()
    _ = try rig.launch(try rig.game("Halo.iso", 1))
    let args = try rig.launch(try rig.game("Fable.iso", 2))
    #expect(rig.cached == ["Fable.iso"])
    #expect(args == ["-dvd_path", rig.cache.appending(path: "Fable.iso").path])
}
@Test func theLauncherQuotesPathsSafely() {
    let script = XemuLauncher.script(xemu: URL(filePath: "/a b/it's/xemu"), cache: URL(filePath: "/c'd"))
    #expect(script.contains("'/a b/it'\\''s/xemu'") && script.contains("'/c'\\''d'"))
}
