# RetroTV: retromac for Google TV boxes (design)

## Intent

Mike wants to use retromac from a Google TV box such as the Nvidia Shield TV Pro (2026-12-25: "I'd also like to use this from a google tv box… get that planned"). The standing direction from RetroPC applies: be pragmatic, decide without him, get as close to the retromac experience as possible.

Every decision below is Claude's unless marked. Nothing here is built. Facts marked *unverified* come from memory or forum posts and are what the spike (phase 0) is for.

## What is different about a TV box

- **It is Android, and the Shield is old Android.** The 2019 Shield TV Pro is still on Android 11 (Shield Experience 9.2.x, security patches to January 2026), with a Tegra X1+ and 3 GB of RAM: roughly a Nintendo Switch.
- **Apps are sandboxed.** One app can't write another app's settings or put files in its private folder. On the Mac and PC, retromac's whole method is writing each emulator's settings. That method does not carry over.
- **Programs are APKs.** An app may download an APK and ask Android to install it, but the user confirms each install on a system screen, after allowing "install unknown apps" for RetroTV once.
- **No game menu to download.** ES-DE for Android is a paid build with no public download (*unverified*), so RetroTV has to be the game menu itself.
- **Input is a remote or a controller.** Everything must work with up, down, left, right, select and back.
- **Storage is small** (16 GB on the Shield Pro). Games realistically live on a USB drive or a network share.

## Goals

- One app on the TV's home row. Open it, pick a game with the controller, play.
- The retromac promise holds: emulators are downloaded from upstream at runtime, checksum-verified where upstream allows, never bundled or re-hosted.
- The same library works everywhere: a games folder organised by retromac or RetroPC is playable from the TV unchanged.
- Shared logic stays shared where it is cheap to share (manifest and policy, game identification, update planning).

## Non-goals

- PlayStation 2, Xbox and Switch on the TV. No downloadable open emulator runs them acceptably on this hardware.
- The Google Play store. Play forbids apps that download executable code, which is the whole design. RetroTV is sideloaded.
- Fire TV, phones and tablets. Likely to mostly work later; not designed for or tested.
- Streaming games from the Mac or PC to the TV.
- Per-display look tuning as on the Mac (pixels per degree, slang shader presets) in the first version.

## Decisions

1. **RetroTV is the game menu and the player, in one app.** It embeds a libretro frontend (LibretroDroid, GPL-3.0, the library behind Lemuroid) and loads cores it downloads into its own private storage from libretro's Android `arm64-v8a` nightly folder. This is the only arrangement that is fully encapsulated: no second app for the user to open, no settings in someone else's sandbox.
   - *Why not drive the RetroArch app, as on the Mac?* RetroArch on Android keeps cores in its private folder, which RetroTV can't write, so the user would have to open RetroArch and download each core by hand. Its launch intent (`RetroActivityFuture` with `ROM`, `LIBRETRO`, `CONFIGFILE`) works only once the cores are there.
   - *What would change this:* the spike showing RetroArch will load a core from a path RetroTV owns, or install cores when asked by another app. Then RetroArch gives its shaders, menus and save handling for free.
   - *Cost:* RetroTV owns the in-game layer: pause menu, save states, controller mapping, video filters.
2. **GameCube and Wii through the Dolphin app.** RetroTV downloads Dolphin's official APK from dolphin-emu.org (checksum-pinned), asks Android to install it, and starts games with Dolphin's launch intent. Dolphin's settings are left at its defaults, because RetroTV can't write them. Built last; hidden until then.
3. **Consoles in the first version:** NES, SNES, Genesis, N64, PlayStation. Saturn only if a core runs full speed on the Shield (Beetle Saturn won't; *unverified* whether another does).
4. **Native Android UI: Kotlin and Compose for TV**, in `tv/`. The PC window (Tauri and React) is not reused: its sidecar model can't run on Android, it has no game browser, and controller focus in a web view is the wrong thing to fight on a TV.
5. **Shared Swift core through JNI, if the spike allows.** Swift 6.3 shipped an official Android SDK; the repo is on 6.4. If `RetromacCore` builds for `aarch64-linux-android`, it ships as a native library and RetroTV calls the same request/reply JSON protocol the PC window uses, as one function instead of a pipe. If it doesn't build cleanly in a day, the slice RetroTV needs (manifest and policy, DAT matching, update planning) is ported to Kotlin and the Swift tests' fixtures are reused to keep the two honest.
6. **A fourth manifest, `manifest-android.json`,** same schema: cores with `.so` files, Dolphin as an app with an APK, RetroTV's own APK as the self entry. `Platform` gains `android`.
7. **The library is read, not rebuilt.** RetroTV reads retromac's folder layout from a USB drive or an SMB share (the network library the Mac already has), and shows box art and names from the same game lists. Adding games on the TV itself is limited to "copy this USB folder in"; organising is the Mac or PC app's job.
8. **Updates.** Cores update silently, as files. RetroTV and Dolphin update by downloading the new APK and handing it to Android, which asks the user to confirm.
9. **Distribution.** A signed APK on the GitHub release. Installed on the TV with the Downloader app and a short link, or `adb install`. Signing key is Mike's to create and keep.
10. **Names.** Product "RetroTV", application id `com.petersoft.retrotv`. Same repo, version and release as retromac and RetroPC.

## Phases

0. **Spike (a day or two, no product code kept unless it works):**
   - Build `RetromacCore` with the Swift SDK for Android and call one function from Kotlin.
   - Boot one NES game with LibretroDroid using a core downloaded at runtime, on the Android TV emulator and, with Mike's help, on the Shield.
   - Try the RetroArch route once: can a second app get a core into it without the user? Settles decision 1.
   - Install an APK from an app on Android TV 11 and record exactly what the user has to press.
   - Confirm ES-DE has no public Android download.
1. **Skeleton:** `tv/` Gradle project, TV launcher entry and banner, CI job that builds a debug APK and runs unit tests.
2. **Core and manifest:** `manifest-android.json`, core download and verification into private storage, the JNI core or the Kotlin port.
3. **Play:** game browser over a local folder, launch into the embedded player, pause menu (resume, save, load, quit), controller mapping with the Mac's face-button policy.
4. **Library sources:** USB drives and SMB shares; names and art.
5. **Setup and settings:** first-run steps (choose consoles, find games), a look setting limited to what the player's filters can do.
6. **Updates and release:** core updates, self-update, release workflow publishing the APK and manifest.
7. **Dolphin:** APK install, launch, GameCube and Wii shown.

CI can build and unit-test everything and can boot a game on the x86-64 Android TV emulator (libretro publishes x86-64 Android cores, *unverified*). Speed, controllers and the install prompts can only be checked on the Shield.

## Open items and risks

- **The in-game layer is new work.** On the Mac and PC, RetroArch provides it. This is the largest part of the build and the most likely place for RetroTV to feel worse than retromac.
- **Look.** LibretroDroid has a few built-in filters (CRT, LCD, sharp), not RetroArch's slang presets. The Mac's display-aware look will not match.
- **Loading downloaded native code** is allowed on Android 11 for an app's own private files, but each Android release tightens this. The Shield is not moving off Android 11; a future box might not allow it.
- **N64 and PlayStation speed on a Tegra X1+** depends on the core chosen. To measure on the device, not assume.
- **Swift on Android is new.** Official since March 2026, still described as early. Decision 5 has a fallback for that reason.
- **Unpinned cores**, as on every other platform: libretro publishes them only at a rolling `latest/` address.
- **LibretroDroid is linked, not downloaded.** It is a frontend library, not an emulator, and GPL-3.0 fits this repo's license; it would be the first vendored emulation code in the project. Mike's call if that crosses a line he cares about.
- **Needs Mike:** a Shield with developer options on for testing, and a signing key before any release.

## Sources

- RetroArch launch intent: https://pegasus-frontend.org/docs/user-guide/platform-android/ and https://forums.libretro.com/t/retroarch-cli-for-android/32002
- Swift SDK for Android: https://swift.org/blog/nightly-swift-sdk-for-android/ and https://swift.org/blog/exploring-the-swift-sdk-for-android/
- Shield software level: https://www.nvidia.com/en-gb/shield/software-update and https://en.wikipedia.org/wiki/Nvidia_Shield_TV
- Installing APKs from an app on Android TV: https://developer.android.com/reference/android/content/pm/PackageInstaller and https://proandroiddev.com/dealing-with-androids-peculiar-bugs-as-an-app-developer-d1e2dd7654de
- TV input requirements: https://developer.android.com/training/tv/get-started/controllers
