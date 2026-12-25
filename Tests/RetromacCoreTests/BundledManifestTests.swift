// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RetromacCore

@Test func bundledManifestIsCompliant() throws {
    let m = try Manifest.bundled()
    #expect(ManifestPolicy.violations(m).isEmpty)
    #expect(Set(m.cores.map(\.system)).union(m.apps.flatMap { $0.systems ?? [] }) == Set(m.installableSystems))
    #expect(Set(m.apps.map(\.id)) == ["retroarch", "esde", "dolphin", "xemu", "pcsx2"])
    #expect(m.manifestVersion >= 1); #expect(m.minAppVersion == "0.1.0")  // check-upstream --write increments manifestVersion on every bump
}

@Test func discCoresAreInstallable() throws {
    let manifest = try Manifest.bundled()
    #expect(manifest.core(for: .psx)?.libraryName == "PCSX-ReARMed")
    #expect(manifest.core(for: .psx)?.license == "GPL-2.0-or-later")
    #expect(manifest.core(for: .saturn)?.libraryName == "Beetle Saturn")
    #expect(manifest.core(for: .saturn)?.license == "GPL-2.0-or-later")
}

@Test func standalonesAreInstallable() throws {
    let m = try Manifest.bundled()
    #expect(m.installableSystems(osMajor: 27) == [.nes, .snes, .genesis, .n64, .psx, .ps2, .saturn, .gc, .wii, .xbox])
    #expect(m.app(for: .gc)?.id == "dolphin" && m.app(for: .wii)?.id == "dolphin")
    #expect(m.app(for: .xbox)?.id == "xemu")
    #expect(m.apps.first { $0.id == "retroarch" }?.systems == nil)
    #expect(m.assets.map(\.id) == ["xemu-hdd"])
    #expect(ManifestPolicy.violations(m).isEmpty)
}
@Test func manifestWithoutAssetsStillDecodes() throws {
    let json = #"{"schemaVersion":1,"manifestVersion":1,"minAppVersion":"0.1.0","apps":[],"cores":[]}"#
    #expect(try JSONDecoder().decode(Manifest.self, from: Data(json.utf8)).assets.isEmpty)
}

@Test func rosettaSystemsHiddenAfterMacOS27() throws {
    let m = try Manifest.bundled()
    #expect(m.installableSystems(osMajor: 27).contains(.ps2))
    #expect(!m.installableSystems(osMajor: 28).contains(.ps2))
    #expect(m.installableSystems(osMajor: 28).contains(.gc))
    #expect(m.app(for: .ps2)?.appName == "PCSX2.app" && m.app(for: .ps2)?.archiveAppName == "PCSX2-v2.8.2.app")
}
@Test func rosettaSystemsAreNotPreselected() throws {
    // A new user isn't asked for an admin password on first setup; PS2 is opt-in.
    let m = try Manifest.bundled()
    #expect(!m.defaultSystems(osMajor: 27).contains(.ps2))
    #expect(m.defaultSystems(osMajor: 27) == m.installableSystems(osMajor: 27).filter { $0 != .ps2 })
}

@Test(arguments: [Platform.linux, .windows]) func pcManifestsAreCompliant(platform: Platform) throws {
    let m = try Manifest.bundled(platform: platform)
    #expect(ManifestPolicy.violations(m, platform: platform) == [])
    #expect(m.apps.allSatisfy { !$0.rosetta && $0.arch == .x86_64 })
    #expect(m.cores.map(\.system) == [.nes, .snes, .genesis, .n64, .psx, .saturn])
    #expect(m.cores.allSatisfy { $0.file.hasSuffix("." + platform.coreExtension) && $0.url.path.contains("/\(platform.rawValue)/x86_64/") })
    // Dolphin has no official Linux AppImage yet, so GameCube and Wii are Windows-only for now.
    let standalone: [SystemID] = platform == .windows ? [.gc, .wii, .xbox, .ps2] : [.xbox, .ps2]
    #expect(Set(m.apps.flatMap { $0.systems ?? [] }) == Set(standalone))
    // Every app's install name is the one Paths expects.
    let paths = Paths(home: URL(filePath: "/home/u"), platform: platform)
    for app in m.apps { #expect(paths.installed(appID: app.id).lastPathComponent == app.appName, "\(app.id)") }
}

@Test func retroPCKeepsItsFilesInItsOwnFolder() {
    let linux = Paths(home: URL(filePath: "/home/u"), platform: .linux)
    #expect(linux.root.path == "/home/u/.local/share/retropc")
    #expect(linux.retroarchExecutable.path == "/home/u/.local/share/retropc/Apps/RetroArch.AppImage")
    #expect(linux.retroarchConfig.path == "/home/u/.local/share/retropc/RetroArch/retroarch.cfg")
    #expect(linux.retroarchCores.path == "/home/u/.local/share/retropc/RetroArch/cores")
    #expect(linux.xemuConfig.path == "/home/u/.local/share/xemu/xemu/xemu.toml")
    let windows = Paths(home: URL(filePath: "/Users/u"), platform: .windows)
    #expect(windows.root.path == "/Users/u/AppData/Local/RetroPC")
    #expect(windows.retroarchExecutable.path == "/Users/u/AppData/Local/RetroPC/Apps/RetroArch/retroarch.exe")
    #expect(windows.dolphinConfig.path == "/Users/u/AppData/Local/RetroPC/Dolphin/Config")
    // The Mac's layout is what it always was.
    let mac = Paths(home: URL(filePath: "/Users/u"))
    #expect(mac.root.path == "/Users/u/Library/Application Support/retromac")
    #expect(mac.retroarchConfig.path == "/Users/u/Library/Application Support/RetroArch/config/retroarch.cfg")
    #expect(mac.installed(appID: "pcsx2").lastPathComponent == "PCSX2.app")
}

@Test func retroPCStartsRetroArchWithItsOwnConfig() throws {
    let paths = Paths(home: URL(filePath: "/home/u"), platform: .linux)
    let m = try Manifest.bundled(platform: .linux)
    let xml = ESDESystems.xml(for: [.nes], manifest: m, library: URL(filePath: "/games"), paths: paths)
    #expect(xml.contains("%EMULATOR_RETROARCH% --config &quot;/home/u/.local/share/retropc/RetroArch/retroarch.cfg&quot; -L %CORE_RETROARCH%/mesen_libretro.so %ROM%"))
    #expect(ESDESystems.findRules(paths: paths).contains("<entry>/home/u/.local/share/retropc/Apps/RetroArch.AppImage</entry>"))
    // The Mac's command is untouched.
    let mac = ESDESystems.xml(for: [.nes], manifest: try .bundled(), library: URL(filePath: "/games"))
    #expect(mac.contains("<command label=\"Mesen\">%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mesen_libretro.dylib %ROM%</command>"))
}
