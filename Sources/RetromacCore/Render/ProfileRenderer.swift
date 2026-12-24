// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public struct RenderedFile: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Keys merged into an existing RetroArch .cfg.
        case retroarchKeys([String: String])
        /// ROMDirectory merged into es_settings.xml.
        case esdeSettings(romDirectory: String)
        /// ES-DE custom systems: these <system> entries replace same-named ones; others are kept.
        case esdeSystems(String)
        /// Keys (section → key → value) merged into an INI file; every other line is kept.
        case iniKeys([String: [String: String]])
        /// Keys (table → key → value) merged into a TOML file; every other line is kept.
        case tomlKeys([String: [String: TomlValue]])
        /// Ryubing's Config.json: retromac's keys and games folder merged in, or left alone (see RyubingConfig).
        case ryubingConfig(gameDir: String, replacing: String?)
        /// An ES-DE custom collection: entries saved relative to the old ROMDirectory point at the library.
        case esdeCollection(library: String)
        /// A file retromac owns entirely.
        case whole(String)
        /// Like `whole`, and executable.
        case script(String)
        case directory
    }

    public var url: URL
    public var kind: Kind

    public init(url: URL, kind: Kind) {
        self.url = url
        self.kind = kind
    }
}

public enum ProfileRenderer {
    static let header = "# Managed by retromac — edits will be overwritten\n"

    public static func render(_ p: Profile, manifest: Manifest, rules: DisplayRules, paths: Paths,
                              chip: String = Chip.brand(), bios: [BiosFile] = BiosFile.known) -> [RenderedFile] {
        let preset = rules.shaderPreset(for: p.display, look: p.look)
        var files: [RenderedFile] = []

        var keys = [
            "video_fullscreen": "true",
            "video_refresh_rate": String(format: "%.6f", p.display.refreshHz),
            "vrr_runloop_enable": String(p.display.vrr),
            "video_frame_delay_auto": "true",
            "video_scale_integer": String(p.look != .smooth),
            "video_aspect_ratio_auto": "true",
            "video_shader_enable": String(preset != nil),
            "auto_shaders_enable": "true",
            "input_autodetect_enable": "true",
            "system_directory": paths.retroarchSystem.path,
            // RetroArch binds its command port on every interface, so it stays off (and older installs that
            // turned it on for console mode get it turned off).
            "network_cmd_enable": "false",
        ]
        // Console mode pauses a game by hiding RetroArch; pause_nonactive makes that a pause.
        if p.console?.enabled == true { keys["pause_nonactive"] = "true" }
        // RetroArch's defaults are under ~/Documents/RetroArch; keep the user's data with everything else.
        let support = paths.retroarchSupport, builtin = support.appending(path: "playlists/builtin")
        keys["savefile_directory"] = support.appending(path: "saves").path
        keys["savestate_directory"] = support.appending(path: "states").path
        keys["playlist_directory"] = support.appending(path: "playlists").path
        for list in ["favorites", "history", "image_history", "music_history", "video_history"] {
            keys["content_\(list)_path"] = builtin.appending(path: "content_\(list).lpl").path
        }
        keys["log_dir"] = support.appending(path: "logs").path
        keys["recording_output_directory"] = support.appending(path: "records").path
        keys["recording_config_directory"] = support.appending(path: "records_config").path
        if paths.platform == .macos {
            keys["input_joypad_driver"] = "mfi"
            keys.merge(ControllerBinds.keys(for: p.controllers, policy: p.facePolicy, swap: p.swapsFaceButtons)) { $1 }
        } else {
            keys.merge(pcKeys(p, paths: paths)) { $1 }
        }
        files.append(RenderedFile(url: paths.retroarchConfig, kind: .retroarchKeys(keys)))

        if let preset {
            let target = paths.retroarchShadersSlang.appending(path: preset.path).path
            files.append(RenderedFile(url: paths.globalShaderPreset, kind: .whole(header + "#reference \"\(target)\"\n")))
        }

        for system in p.systems.intersection(rules.runAheadSystems) {
            guard let core = manifest.core(for: system) else { continue }
            files.append(RenderedFile(url: paths.coreOverride(libraryName: core.libraryName), kind: .retroarchKeys([
                "run_ahead_enabled": "true",
                "run_ahead_frames": "1",
                "run_ahead_secondary_instance": "true",
            ])))
        }

        // DualShock (RETRO_DEVICE_SUBCLASS(RETRO_DEVICE_ANALOG, 1), beetle-psx input.h): analog games need it.
        if p.systems.contains(.psx), let core = manifest.core(for: .psx) {
            files.append(RenderedFile(url: paths.coreRemap(libraryName: core.libraryName), kind: .retroarchKeys([
                "input_libretro_device_p1": "517",
                "input_libretro_device_p2": "517",
            ])))
        }

        // GLideN64, the N64 core's default renderer, draws only black on Apple Silicon; ParaLLEl-RDP (Vulkan) renders.
        if paths.platform == .macos, p.systems.contains(.n64), let core = manifest.core(for: .n64) {
            files.append(RenderedFile(url: paths.coreOptions(libraryName: core.libraryName), kind: .retroarchKeys([
                "mupen64plus-rdp-plugin": "parallel",
                "mupen64plus-rsp-plugin": "parallel",
            ])))
        }

        files += DolphinRenderer.files(p, rules: rules, paths: paths, chip: chip)
        files += XemuRenderer.files(p, rules: rules, paths: paths, chip: chip, bios: bios)
        files += Pcsx2Renderer.files(p, rules: rules, paths: paths, chip: chip)
        files += RyubingRenderer.files(p, paths: paths)

        // ES-DE lists any built-in system with a folder under ROMDirectory, so it points at an empty folder
        // and each of our systems names its library folder (see ESDESystems.xml).
        files.append(RenderedFile(url: paths.esdeSettings, kind: .esdeSettings(romDirectory: paths.esdeRomDirectory.path)))
        files.append(RenderedFile(url: paths.esdeRomDirectory, kind: .directory))
        files.append(RenderedFile(url: paths.esdeFindRules,
                                  kind: .whole(ESDESystems.findRules(paths: paths))))
        // The copy-first Xbox launcher answers a macOS SMB limit (see XemuLauncher); RetroPC opens the game in place.
        let copiesXboxDiscs = p.isLibraryReadOnly && paths.platform == .macos
        files.append(RenderedFile(url: paths.esdeCustomSystems, kind: .esdeSystems(ESDESystems.xml(for: esdeSystems(p, paths: paths, bios: bios), manifest: manifest,
                                                                                                  library: p.libraryRoot, copiesXboxDiscs: copiesXboxDiscs, paths: paths))))
        if copiesXboxDiscs, p.systems.contains(.xbox) {
            files.append(RenderedFile(url: paths.xemuLauncher,
                                      kind: .script(XemuLauncher.script(xemu: paths.xemuExecutable, cache: paths.xboxDiscCache))))
        }
        for collection in ESDECollections.files(paths: paths) {
            files.append(RenderedFile(url: collection, kind: .esdeCollection(library: p.libraryRoot.path)))
        }

        // Console folders, never on a read-only network library.
        for system in p.systems where !p.isLibraryReadOnly {
            files.append(RenderedFile(url: p.libraryRoot.appending(path: system.rawValue), kind: .directory))
        }

        return files.sorted { $0.url.path < $1.url.path }
    }

    /// RetroPC's RetroArch is started with `--config` and keeps everything in RetroPC's own folder, so every
    /// folder RetroArch would otherwise put beside its program (Windows) or in ~/.config (Linux) is named.
    /// Controllers use RetroArch's own autoconfig profiles; Select+Start leaves a game, as on the Mac.
    static func pcKeys(_ p: Profile, paths: Paths) -> [String: String] {
        let support = paths.retroarchSupport
        var keys = [
            "libretro_directory": paths.retroarchCores.path,
            "libretro_info_path": support.appending(path: "info").path,
            "assets_directory": support.appending(path: "assets").path,
            "joypad_autoconfig_dir": support.appending(path: "autoconfig").path,
            "video_shader_dir": support.appending(path: "shaders").path,
            "rgui_config_directory": support.appending(path: "config").path,
            "input_remapping_directory": support.appending(path: "config/remaps").path,
            "content_database_path": support.appending(path: "database/rdb").path,
            "cheat_database_path": support.appending(path: "cheats").path,
            "overlay_directory": support.appending(path: "overlays").path,
            "video_filter_dir": support.appending(path: "filters/video").path,
            "audio_filter_dir": support.appending(path: "filters/audio").path,
            "thumbnails_directory": support.appending(path: "thumbnails").path,
            "screenshot_directory": support.appending(path: "screenshots").path,
            "core_assets_directory": support.appending(path: "downloads").path,
            "cache_directory": support.appending(path: "cache").path,
            "rgui_browser_directory": p.libraryRoot.path,
            // Start+Select, on the first press.
            "input_quit_gamepad_combo": "4",
            "quit_press_twice": "false",
        ]
        // The CRT presets are slang shaders, which RetroArch's default Linux driver (gl) can't load.
        if paths.platform == .linux { keys["video_driver"] = "vulkan" }
        return keys
    }

    /// xemu without its BIOS opens full screen at an error with no controller way out, so ES-DE lists Xbox
    /// only once both files are in place (adding them in Games re-applies). PS2 waits for PCSX2 and a BIOS.
    static func esdeSystems(_ p: Profile, paths: Paths, bios: [BiosFile]) -> Set<SystemID> {
        var systems = p.systems
        if systems.contains(.xbox), !BiosStatus.missing(.xbox, in: paths.retroarchSystem, known: bios).isEmpty {
            systems.remove(.xbox)
        }
        // PS2 likewise: without PCSX2 (Rosetta declined) ES-DE can't find the emulator, and without a BIOS
        // PCSX2 starts and quits at once.
        if systems.contains(.ps2), Ps2Bios.first(in: paths.ps2Bios) == nil
            || !FileManager.default.fileExists(atPath: paths.installed(appID: "pcsx2").path) {
            systems.remove(.ps2)
        }
        // Switch only once its guided setup is done and Ryubing's settings are in a known format.
        if systems.contains(.switch), !Ryubing.isLive(p, paths: paths) {
            systems.remove(.switch)
        }
        return systems
    }
}
