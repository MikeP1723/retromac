// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Where everything lives. retromac keeps all of its own files, the game library, RetroArch, ES-DE
/// and ES-DE's data under one hidden folder, so the only thing a user sees is retromac.app.
public struct Paths: Sendable {
    public let home: URL
    /// Whose layout this is. The Mac's by default, so everything written before RetroPC is unchanged;
    /// RetroPC passes `Platform.current`.
    public let platform: Platform
    /// Where RetroArch.app and ES-DE.app are installed; retromac's own `Apps` folder by default.
    public let applications: URL
    /// The Mac's own Applications folder, where users install apps retromac doesn't (Ryubing).
    public let systemApplications: URL

    public init(home: URL, applications: URL? = nil, systemApplications: URL? = nil, platform: Platform = .macos) {
        self.home = home
        self.platform = platform
        self.applications = applications ?? Self.root(home: home, platform: platform).appending(path: "Apps")
        self.systemApplications = systemApplications ?? {
            switch platform {
            case .macos: URL(filePath: "/Applications")
            case .linux, .android: home.appending(path: "Applications")
            case .windows: home.appending(path: "AppData/Local/Programs")
            }
        }()
    }

    static func root(home: URL, platform: Platform) -> URL {
        switch platform {
        case .macos: home.appending(path: "Library/Application Support/retromac")
        case .linux: home.appending(path: ".local/share/retropc")
        // RetroTV has only its cores and the library; the desktop emulators' paths below follow Linux and go unused.
        case .android: home.appending(path: "retrotv")
        case .windows: home.appending(path: "AppData/Local/RetroPC")
        }
    }

    public var root: URL { Self.root(home: home, platform: platform) }

    /// Where an installed app's program is, by manifest id. On the Mac it's inside the .app; on Linux the
    /// app is a single AppImage; on Windows it's an .exe in the app's folder.
    public func executable(appID: String) -> URL {
        let relative: String
        switch (platform, appID) {
        case (.macos, "retroarch"): relative = "RetroArch.app/Contents/MacOS/RetroArch"
        case (.macos, "esde"): relative = "ES-DE.app/Contents/MacOS/ES-DE"
        case (.macos, "dolphin"): relative = "Dolphin.app/Contents/MacOS/Dolphin"
        case (.macos, "xemu"): relative = "xemu.app/Contents/MacOS/xemu"
        case (.macos, "pcsx2"): relative = "PCSX2.app/Contents/MacOS/PCSX2"
        case (.linux, "retroarch"): relative = "RetroArch.AppImage"
        case (.linux, "esde"): relative = "ES-DE.AppImage"
        case (.linux, "dolphin"): relative = "Dolphin.AppImage"
        case (.linux, "xemu"): relative = "xemu.AppImage"
        case (.linux, "pcsx2"): relative = "PCSX2.AppImage"
        case (.windows, "retroarch"): relative = "RetroArch/retroarch.exe"
        case (.windows, "esde"): relative = "ES-DE/ES-DE.exe"
        case (.windows, "dolphin"): relative = "Dolphin/Dolphin.exe"
        case (.windows, "xemu"): relative = "xemu/xemu.exe"
        case (.windows, "pcsx2"): relative = "PCSX2/pcsx2-qt.exe"
        default: relative = appID
        }
        return applications.appending(path: relative)
    }
    /// Older name for `root`.
    public var retromacRoot: URL { root }
    public var profile: URL { root.appending(path: "profile.json") }
    public var state: URL { root.appending(path: "state.json") }
    public var backups: URL { root.appending(path: "backups") }
    public var defaultLibraryRoot: URL { root.appending(path: "Library") }
    /// The rollback slot: one previous generation per updated component.
    public var previous: URL { root.appending(path: "previous") }
    /// Imported No-Intro/Redump DAT indexes, one JSON file per system.
    public var dats: URL { root.appending(path: "dats") }
    /// Whether a console session is running, so a restarted agent knows not to relaunch ES-DE.
    public var consoleSession: URL { root.appending(path: "console-session.json") }
    public var consoleAgentPlist: URL { home.appending(path: "Library/LaunchAgents/petersoft.retromac.console.plist") }
    /// The manifest the current install was last updated to.
    public var appliedManifest: URL { root.appending(path: "manifest.json") }

    /// What an app is installed as: the .app, the AppImage, or the app's folder.
    public func installed(appID: String) -> URL {
        let program = executable(appID: appID).path.dropFirst(applications.path.count).split(separator: "/")
        return applications.appending(path: String(program.first ?? Substring(appID)))
    }

    public var retroarchExecutable: URL { executable(appID: "retroarch") }
    /// RetroArch's data. On the Mac, RetroArch's own default. RetroPC keeps it in its own folder, apart
    /// from the app (which an update replaces) and from any RetroArch the user already has, and starts
    /// RetroArch with `--config` pointing here.
    public var retroarchSupport: URL {
        platform == .macos ? home.appending(path: "Library/Application Support/RetroArch") : root.appending(path: "RetroArch")
    }
    public var retroarchConfig: URL {
        retroarchSupport.appending(path: platform == .macos ? "config/retroarch.cfg" : "retroarch.cfg")
    }
    public var retroarchCores: URL { retroarchSupport.appending(path: "cores") }
    /// BIOS files; set explicitly in retroarch.cfg, whose default is each game's own folder.
    public var retroarchSystem: URL { retroarchSupport.appending(path: "system") }
    /// RetroArch's own default for saves, states and playlists; retromac moves them out (RetroArchDocuments).
    public var retroarchDocuments: URL { home.appending(path: "Documents/RetroArch") }
    public var globalShaderPreset: URL { retroarchSupport.appending(path: "config/global.slangp") }
    public var retroarchShadersSlang: URL { retroarchSupport.appending(path: "shaders/shaders_slang") }

    public func coreOverride(libraryName: String) -> URL {
        retroarchSupport.appending(path: "config/\(libraryName)/\(libraryName).cfg")
    }

    /// RetroArch reads a core's controller types (input_libretro_device_pN) only from remap files.
    /// A core's options (RetroArch's per-core .opt).
    public func coreOptions(libraryName: String) -> URL {
        retroarchSupport.appending(path: "config/\(libraryName)/\(libraryName).opt")
    }

    public func coreRemap(libraryName: String) -> URL {
        retroarchSupport.appending(path: "config/remaps/\(libraryName)/\(libraryName).rmp")
    }

    /// Dolphin's user folder on macOS (its default; retromac doesn't move it).
    public var dolphinConfig: URL { dolphinUser.appending(path: "Config") }
    /// Dolphin's user folder. The Mac's and Linux's are Dolphin's defaults; on Windows, where the default
    /// is in Documents (which OneDrive may relocate), RetroPC starts Dolphin with `-u` pointing at its own.
    public var dolphinUser: URL {
        switch platform {
        case .macos: home.appending(path: "Library/Application Support/Dolphin")
        case .linux, .android: home.appending(path: ".config/dolphin-emu")
        case .windows: root.appending(path: "Dolphin")
        }
    }
    /// PCSX2's data folder on macOS (QtHost.cpp MAC_DATA_DIR); settings in inis/PCSX2.ini.
    public var pcsx2Settings: URL {
        switch platform {
        case .macos: home.appending(path: "Library/Application Support/PCSX2/inis/PCSX2.ini")
        case .linux, .android: home.appending(path: ".config/PCSX2/inis/PCSX2.ini")
        case .windows: home.appending(path: "Documents/PCSX2/inis/PCSX2.ini")
        }
    }
    /// PS2 BIOS files, apart from RetroArch's own so PCSX2 only scans its own.
    public var ps2Bios: URL { retroarchSystem.appending(path: "pcsx2/bios") }
    /// xemu's own folder (`SDL_GetPrefPath("xemu", "xemu")` is `xemu/xemu` inside it).
    public var xemuSupport: URL {
        switch platform {
        case .macos: home.appending(path: "Library/Application Support/xemu")
        case .linux, .android: home.appending(path: ".local/share/xemu")
        case .windows: home.appending(path: "AppData/Roaming/xemu")
        }
    }
    /// The emulated Xbox's hard disk; it holds game saves, so it's installed once and never replaced.
    public var xemuHDD: URL { xemuSupport.appending(path: "xbox_hdd.qcow2") }

    public var xemuConfig: URL { xemuSupport.appending(path: "xemu/xemu.toml") }
    public var xemuExecutable: URL { executable(appID: "xemu") }
    /// ES-DE's Xbox command on a network library (see XemuLauncher).
    public var xemuLauncher: URL { root.appending(path: "bin/xemu-launch") }
    /// The one Xbox game copied from a network library; a cache, so macOS may clear it.
    public var xboxDiscCache: URL {
        switch platform {
        case .macos: home.appending(path: "Library/Caches/retromac/xbox-disc")
        case .linux, .android: home.appending(path: ".cache/retropc/xbox-disc")
        case .windows: root.appending(path: "Cache/xbox-disc")
        }
    }

    /// Ryubing (Switch), which the user installs themselves; it keeps its macOS name, Ryujinx.
    public var ryubingApp: URL { systemApplications.appending(path: platform == .macos ? "Ryujinx.app" : "Ryujinx") }
    public var ryubingExecutable: URL {
        switch platform {
        case .macos: ryubingApp.appending(path: "Contents/MacOS/Ryujinx")
        case .linux, .android: ryubingApp.appending(path: "Ryujinx")
        case .windows: ryubingApp.appending(path: "Ryujinx.exe")
        }
    }
    public var ryubingConfig: URL {
        switch platform {
        case .macos: home.appending(path: "Library/Application Support/Ryujinx/Config.json")
        case .linux, .android: home.appending(path: ".config/Ryujinx/Config.json")
        case .windows: home.appending(path: "AppData/Roaming/Ryujinx/Config.json")
        }
    }

    /// Where a manifest tool is kept.
    public func tool(fileName: String) -> URL { root.appending(path: "tools/\(fileName)") }
    /// 7-Zip's standalone extractor, which only RetroPC on Windows installs.
    public var sevenZip: URL { tool(fileName: "7zr.exe") }

    /// Where a manifest data asset is installed.
    public func assetTarget(_ asset: AssetEntry) -> URL {
        switch asset.system {
        case .xbox: xemuSupport.appending(path: asset.fileName)
        default: root.appending(path: "assets/\(asset.fileName)")
        }
    }

    /// Passed to ES-DE as `--home`; ES-DE keeps its data in `<esdeHome>/ES-DE`.
    public var esdeHome: URL { root }
    public var esdeRoot: URL { esdeHome.appending(path: "ES-DE") }
    public var esdeSettings: URL { esdeRoot.appending(path: "settings/es_settings.xml") }
    /// ES-DE's ROMDirectory: kept empty, so ES-DE finds none of its built-in systems; ours name their folders.
    public var esdeRomDirectory: URL { esdeRoot.appending(path: "roms") }
    public var esdeCustomSystems: URL { esdeRoot.appending(path: "custom_systems/es_systems.xml") }
    public var esdeFindRules: URL { esdeRoot.appending(path: "custom_systems/es_find_rules.xml") }
}

/// Where Phase 1–3 put things, before everything moved under Application Support.
public struct LegacyPaths: Sendable {
    public let home: URL
    public let applications: URL

    public init(home: URL, applications: URL = URL(filePath: "/Applications")) {
        self.home = home
        self.applications = applications
    }

    public var root: URL { home.appending(path: "retromac") }
    public var esde: URL { home.appending(path: "ES-DE") }
}
