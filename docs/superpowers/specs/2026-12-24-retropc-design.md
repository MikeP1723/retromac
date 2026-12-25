# RetroPC: retromac for Windows and Linux (design)

## Intent

Mike wants retromac's experience on Windows and Linux, shipped as **RetroPC**, built with minimal input from him (2026-12-24: "be pragmatic and make decisions without me… get as close to the RetroMac experience as possible"). iPhone, iPad and Apple TV are out: apps there can't download and run emulators.

Every decision below is Claude's unless marked. Anything Mike wants changed, change here first.

## Spike result (2026-12-24)

`RetromacCore` and `retromac-tool` build on Linux (Swift 6.4, aarch64 container) after guarding five Mac-only imports. Most of the 479 core tests run; the failures are in archive tools (`ditto`, `hdiutil`), one BSD-only shell command, and tests that assume a non-root user. So: **one Swift core for all three platforms**, not a rewrite.

Windows can't be built on Mike's Mac. It's compiled and tested only in GitHub Actions.

## Goals

- Same product on Windows and Linux: one visible app, the same home screen (Play / Add Games / Settings / Updates), the same setup steps, the same Arcade Night look.
- Same core logic: importer, DAT matching, renderers, updater, manifest policy. A fix lands once.
- Same licensing rule: emulators are downloaded from upstream at runtime, never bundled or re-hosted.
- The Mac app keeps working unchanged throughout. Nothing here may break a shipped retromac reading a release manifest.

## Non-goals

- Linux on ARM, Windows on ARM (x86_64 only at first).
- Wii U (de-scoped on the Mac too).
- Flatpak or Snap packaging of RetroPC itself. Linux ships as an AppImage.
- Replacing the Mac's SwiftUI app with the PC UI.

## Decisions

1. **Platform is a runtime value.** `Platform` (`macos`, `linux`, `windows`) is passed to `Paths`, the manifest loader and the renderers, so the Mac's test run covers Linux and Windows paths and config. `#if os(...)` is only for code that can't compile elsewhere.
2. **One manifest file per platform.** `manifest.json` stays the Mac's, byte-compatible with shipped apps. `manifest-linux.json` and `manifest-windows.json` use the same schema plus one optional field, `executable` (the program inside an installed folder). Releases publish all three.
3. **What gets installed**
   | | Linux | Windows |
   |---|---|---|
   | RetroArch | `RetroArch.7z` from libretro stable (an AppImage inside) | `RetroArch.7z` from libretro stable |
   | Cores | libretro nightly `linux/x86_64` `.so.zip` | libretro nightly `windows/x86_64` `.dll.zip` |
   | ES-DE | `ES-DE_x64.AppImage` | `ES-DE_<v>-x64_Portable.zip` |
   | Dolphin | not yet: releases have no AppImage (only Flatpak); see Open items | `dolphin-<v>-x64.7z` |
   | xemu | AppImage from GitHub | zip from GitHub |
   | PCSX2 | AppImage from GitHub | 7z from GitHub |
   | Ryubing | detected only, as on the Mac | detected only |
4. **Archives.** One `Archive` helper picks a tool per platform: `ditto`/`hdiutil`/`tar` on the Mac as today; `tar.exe` (bsdtar) on Windows; `bsdtar`, `unzip` or `7z` on Linux, whichever exists. For `.7z` where no installed tool can read it, the standalone 7-Zip extractor is downloaded from 7-zip.org (pinned by hash in the manifest, LGPL, never bundled).
5. **Where things live**
   - RetroPC's own root: `~/.local/share/retropc` on Linux, `%LOCALAPPDATA%\RetroPC` on Windows. Apps, library, DATs, backups and state sit under it, as on the Mac.
   - Emulator settings stay in each emulator's own default place, as on the Mac. Exception: on Windows the emulators that are portable by nature (RetroArch, ES-DE) keep data in their own folder, so the updater must carry that data across an app swap.
6. **UI: Tauri 2 + React + TypeScript**, in `pc/`. One UI for both platforms; the Arcade Night theme (Press Start 2P, CRT overlay) is CSS. Controllers and displays are read with web APIs (Gamepad, Screen).
7. **The UI talks to a Swift sidecar**, `retropc-core`, over line-delimited JSON on stdin/stdout: requests, responses, progress events. It's a new executable target in this package; `retromac-tool` stays the maintainer CLI.
8. **Console Mode**: XDG autostart entry on Linux, a per-user Run key on Windows. Controller combos need a gamepad reader that isn't Apple's GameController; that is the last thing built.
9. **Network library**: Windows opens `\\server\share` directly, no mounting. Linux mounts through `gio mount` (no root).
10. **Names.** Product "RetroPC", binary `retropc`, identifier `petersoft.retropc`. Same repo, same version number and same release as retromac.

## Phases

1. Core on Linux: platform seam, archives, all core tests green in the Linux container and on the Mac.
2. Linux and Windows manifests with real URLs and hashes; `retromac-tool install` and `apply` working headless on Linux.
3. CI: Linux and Windows build-and-test jobs. Windows compile fixes happen here.
4. `retropc-core` sidecar and its protocol.
5. Tauri UI: home, setup steps, library, updates.
6. Packaging and release: AppImage, Windows installer, per-platform manifests in the release workflow, self-update.
7. Console Mode and network library on PC.

## Status (update as phases land)

- **2026-12-24, branch `pc-core`:** phases 1–3 done for the core.
  - Mac 506 tests, Linux 492 tests green; Windows builds in CI (its tests don't run yet).
  - `scripts/linux-test.sh` runs the Linux suite in Docker.
  - A real headless install works in the Linux container: `retromac-tool install --systems nes,snes,xbox,ps2 --home DIR` then `apply --profile FILE`.
  - Hashes for CryptoKit-less platforms are plain Swift (`Support/Hash.swift`): swift-crypto's BoringSSL didn't build with the Windows toolchain in CI.
  - Bundled PC manifests are `linux-manifest.json` and `windows-manifest.json`. Never name a resource `<name>-linux.json`: Foundation's bundle lookup serves it in place of `<name>.json` on Linux.
- **2026-12-24, later:** phases 4 and 5 in place.
  - `retropc-core` (Sources/retropc-core, logic in `RetromacCore/PC/PCService.swift`): line-delimited JSON on stdin/stdout. Methods: `state`, `setProfile`, `install`, `play`, `library`, `analyze`, `commit`, `clearImport`, `updateDats`. Events: `log`, `scan`, `fatal`.
  - `pc/`: Tauri 2 + React. The Rust side is only the window and three plugins (shell, dialog, opener); the page starts the core as a sidecar. `npm run dev` in a browser relays to `.build/debug/retropc-core` through `dev-bridge.ts`, so the UI can be worked on without Rust.
  - Verified on the Mac with a headless browser against the real core faking Linux (`RETROPC_CORE_ARGS="--home DIR --platform linux"`): setup → real downloads → home → add a game.
  - `.github/workflows/pc.yml` builds the AppImage and the Windows installer as workflow artifacts. Nothing is published.
  - The manifest's executables are a table in `Paths.executable(appID:)`, not a manifest field as first written above.
- **Checked in CI on real x86-64 (workflow `RetroPC`):** the AppImage and the Windows installer build; the packaged Linux app opens on a virtual screen and its page reaches the core (screenshot artifact `RetroPC-linux-window`); on both systems the core downloads and installs RetroArch, ES-DE and a core, and the installed RetroArch runs. Windows ships the Swift runtime DLLs beside the core (the toolchain can't link Foundation statically there).
- **Updates on PC (2026-12-25).** `checkUpdates`, `applyUpdates` and `updateApp` in `PCService`, and a banner on the home screen. Emulator updates reuse the Mac's `Updater` (stage all, swap, keep one previous generation); the check reads `manifest-<platform>.json` from the latest release at most once a day and says nothing when a release has none. RetroPC updates itself by swapping its AppImage in place (Linux) or running the new installer with `/P /R` (Windows). Rehearsed against a local fake release (`RETROPC_RELEASE_FIXTURES`, debug builds); no real release carries a PC manifest yet, and the Windows installer hand-off has never run. No Revert button on PC yet.
- **Not done yet (in order):** a launch on real Linux and Windows hardware; console mode; network library; Switch (detect-only) on PC; release workflow and `manifest-<platform>.json` publishing; Windows code signing.

## Open items and risks

- **Cores are not hash-pinned**, on PC as on the Mac (design spec, resolved decision 3: libretro publishes cores only at a mutable `latest/` URL, and re-hosting pinned copies would break the never-re-host rule). An automated security review flagged this on 2026-12-24; it stays Mike's call.
- **Windows paths: settled for RetroArch and ES-DE.** Foundation gives `C:/Users/…` (drive letter, forward slashes), which is what the settings files get; CI installs for real on Windows and RetroArch starts. Dolphin, PCSX2 and xemu on Windows haven't been run with those paths.
- **Windows 10 and `.7z`.** Its `tar.exe` can't read LZMA 7z (Windows 11's can). RetroArch, Dolphin and PCSX2 ship as 7z, so the Windows manifest pins 7-Zip's `7zr.exe` (a `tools` entry, from github.com/ip7z/7zip releases) and the installer opens every `.7z` download with it, on Windows 11 too, so there is one path. CI's Windows install exercises it. Game archives a user adds as `.7z` still go through `tar.exe`, so those fail on Windows 10.
- **AppImages need FUSE.** Distros without libfuse2 (Ubuntu 22.04 and later by default) can't start a type-2 AppImage; launching with `APPIMAGE_EXTRACT_AND_RUN=1` works around it. To do when Play is wired up.
- **RetroArch's data on update.** Shaders and controller profiles move into RetroPC's folder at first install and aren't refreshed when RetroArch updates.
- **Controllers on PC.** RetroArch uses its own autoconfig, so the Mac's face-button policy and A/B swap aren't applied there. Dolphin's pad names are the Mac's SDL names, unverified elsewhere.

- **Unverified on real hardware.** Nothing here has launched an emulator on Windows or x86 Linux. Config paths and launch commands per emulator are from documentation and memory until Mike runs them.
- **Dolphin on Linux.** Official releases ship a Flatpak, not an AppImage (development builds do have AppImages). Options: install the Flatpak when `flatpak` exists, or pin a development AppImage. Undecided; GameCube and Wii are hidden on Linux until then.
- **Windows code signing.** Unsigned installers trip SmartScreen. Needs a certificate Mike buys; not blocking development.
- **Name.** "RetroPC" also reads as "retro PCs". Not checked for existing projects or trademarks.
- **Duplicated orchestration.** The Mac's `AppModel`/`WizardModel`/`GamesModel` are AppKit-bound, so the sidecar re-implements their flow. Worth unifying once RetroPC works.
- **Competition.** EmuDeck and RetroBat already cover this on PC.
