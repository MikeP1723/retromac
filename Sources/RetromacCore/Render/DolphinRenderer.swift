// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Dolphin (GameCube and Wii) settings. Key names from Dolphin's MainSettings.cpp and GraphicsSettings.cpp.
public enum DolphinRenderer {
    public static func files(_ p: Profile, rules: DisplayRules, paths: Paths, chip: String) -> [RenderedFile] {
        guard !p.systems.isDisjoint(with: [.gc, .wii]) else { return [] }
        var files = [RenderedFile(url: paths.dolphinConfig.appending(path: "Dolphin.ini"), kind: .iniKeys([
            "General": [
                "ISOPaths": "2",
                "ISOPath0": p.libraryRoot.appending(path: SystemID.gc.rawValue).path,
                "ISOPath1": p.libraryRoot.appending(path: SystemID.wii.rawValue).path,
            ],
            // Not Vulkan on macOS: there it's MoltenVK, whose output froze Beetle PSX HW in Phase 3b.
            "Core": ["GFXBackend": paths.platform == .macos ? "Metal" : "Vulkan"],
            "Display": ["Fullscreen": "True"],
            "Interface": ["ConfirmStop": "False"],
            // No first-run analytics prompt in front of a controller-only user.
            "Analytics": ["PermissionAsked": "True", "Enabled": "False"],
            // retromac owns updates.
            "AutoUpdate": ["UpdateTrack": ""],
        ]))]
        let config = paths.dolphinConfig
        let names = DolphinPads.names(for: p.controllers)
        let any = { (input: String) in DolphinPads.anyPad(input, names: names) }
        let faces = { (map: [String: String]) in p.swapsFaceButtons ? DolphinPads.swappingFaces(map) : map }
        files.append(RenderedFile(url: config.appending(path: "GCPadNew.ini"), kind: .iniKeys([
            "GCPad1": faces(DolphinPads.gameCube).mapValues(any).merging(["Device": DolphinPads.device]) { $1 },
        ])))
        files.append(RenderedFile(url: config.appending(path: "WiimoteNew.ini"), kind: .iniKeys([
            "Wiimote1": faces(DolphinPads.wiimote).mapValues(any)
                .merging(["Device": DolphinPads.device, "Source": "1", "Extension": "Nunchuk"]) { $1 },
        ])))
        // Select+Start leaves the game, the same exit RetroArch uses; with -b, stopping quits to ES-DE.
        files.append(RenderedFile(url: config.appending(path: "Hotkeys.ini"), kind: .iniKeys([
            "Hotkeys": ["Device": DolphinPads.device, "General/Stop": DolphinPads.anyPadCombo("Back", "Start", names: names) + " | " + DolphinPads.escape],
        ])))
        if let scale = rules.internalScale(for: .gc, display: p.display, chip: chip) {
            files.append(RenderedFile(url: paths.dolphinConfig.appending(path: "GFX.ini"),
                                      kind: .iniKeys(["Settings": ["InternalResolution": String(scale)]])))
        }
        return files
    }
}
