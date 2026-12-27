# RetroTV: retromac for Google TV boxes (design)

## Intent

Mike wants to use retromac from a Google TV box such as the Nvidia Shield TV Pro (2026-12-25: "I'd also like to use this from a google tv box… get that planned"). The standing direction from RetroPC applies: be pragmatic, decide without him, get as close to the retromac experience as possible.

Every decision below is Claude's unless marked. Nothing here is built beyond the spike (see Spike result). Facts marked *unverified* come from memory or forum posts and are what the spike (phase 0) is for.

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
1. **Skeleton (done):** `tv/` Gradle project, TV launcher entry and banner, CI job that builds a debug APK and runs unit tests.
2. **Core and manifest (done; the JNI core, reusing the installer):** `manifest-android.json`, core download and verification into private storage, the JNI core or the Kotlin port.
3. **Play (done on the emulator for NES; see Build notes):** game browser over a local folder, launch into the embedded player, pause menu (resume, save, load, quit), controller mapping with the Mac's face-button policy.
4. **Library sources (USB drives done; network shares through the box's own mounting, see Build notes; names and art not started):** USB drives and SMB shares; names and art.
5. **Setup and settings (done on the emulator; see Build notes):** first-run steps (choose consoles, find games), a look setting limited to what the player's filters can do.
6. **Updates and release (built; a first signed release waits for Mike's signing key):** core updates, self-update, release workflow publishing the APK and manifest.
7. **Dolphin (built; see Build notes):** APK install, launch, GameCube and Wii shown.

CI can build and unit-test everything and can boot a game on the x86-64 Android TV emulator (libretro publishes x86-64 Android cores, *unverified*). Speed, controllers and the install prompts can only be checked on the Shield.

## Spike result (2026-12-25)

Run on GitHub Actions emulators (Android 11 phone image, x86-64; Android TV 11 image, x86), branch `tv-spike`, workflow "RetroTV spike", run 51848027964. Nothing here ran on a real Shield or on ARM.

| Question | Answer |
|---|---|
| Does `RetromacCore` build for Android and answer a call from Kotlin? | **Yes.** Builds for x86-64 and ARM64 with the Swift 6.4.4 Android SDK and NDK r30. Called through JNI it decoded the manifest, ran the manifest policy, read the bundled display rules, and downloaded a file over HTTPS and hashed it. Only the x86-64 build was run. |
| Does a game boot with a core downloaded at runtime? | **Yes.** `fceumm` (2.9 MB) fetched from the libretro buildbot into the app's private folder, loaded by LibretroDroid 0.14.0, test ROM drew its screen. |
| Can RetroArch be given a core by another app? | **No.** It accepts the launch intent and the `LIBRETRO` path, but the linker refuses a core on shared storage and it did not start a game from RetroTV's private folder. Decision 1 (embed the player) stands. |
| What must the user press to install an APK on Android TV 11? | First time: Android opens "Install unknown apps" and the user switches RetroTV on. Every install: an Install/Cancel dialog with **focus on Cancel**: right, then select. The app must say so before the dialog appears. |
| Is there a public ES-DE download for Android? | **No.** Paid (Patreon, Samsung and Huawei stores); the developer asks that the APK not be shared. |

What the spike changed:

- **Three source changes were needed for Android:** `import Android` where libc calls are used (`ConsoleAgent.swift`, `retropc-core/main.swift`), and a `RETROMAC_RESOURCES` folder that `Resources.url` checks first. Without it the core stops on its first bundled-file read, because an Android app has no program folder for `Bundle.module` to find. The app copies the files out of its assets and passes the path.
- **Size is the cost of the shared core.** The Swift runtime libraries are about 120 MB per CPU type untrimmed; `lib_FoundationICU.so` alone is 45 MB. An ARM64-only APK with unused libraries dropped is the first thing to measure in phase 1. If it stays above roughly 80 MB, the fallback is a Kotlin port of the small part of the core the TV needs (manifest, policy, library scan).
  - *Measured in phase 1 (run 51849854728):* with only the libraries the core asks for, the ARM64-only debug APK is 59 MB to download and its native libraries take 118 MB installed. Under the line, so the Swift core stays. Nothing could be dropped: the core needs every Foundation library, ICU included.
- **The core is a library only.** `retropc-core` as a static Android program fails to link (OpenSSL symbols). Not needed.
- **Build output moved.** Swift 6.4 puts products in `.build/out/Products/Release-android-<arch>/`, not `.build/<triple>/release/`.

Still open, needs the Shield: ARM64 at run time, real GPU and controller, the install prompts on Shield Experience 9.2, and whether Dolphin's APK installs and launches from an intent.

## Build notes (phases 1 to 3)

Verified on the Android 11 x86-64 emulator in CI (workflow "RetroTV", run 51861052034) unless marked.

- **NES core is FCEUmm, not Mesen.** Mesen crashes inside itself as LibretroDroid starts it. The Mac and PC keep Mesen.
- **Each core is started in the player by CI**, with noise for a game. bsnes, Mupen64Plus-Next and PCSX-ReARMed start. Only NES has a real test game (a hand-made ROM that turns the screen green): it plays, saves a state, loads it and quits.
- **Genesis cannot be tried in CI.** libretro's x86-64 Android build of BlastEm has two undefined symbols and will not load. The ARM64 build has none, so it should load on a TV box; *unverified*. Its speed there is also unknown (BlastEm's fast path is x86 only). Fallback: ClownMDEmu (AGPL-3.0-or-later). Snes9x and Genesis Plus GX, the usual Android choices, have non-commercial licences and cannot be loaded into a GPL app.
- **Cores are unzipped by Android's own `/system/bin/unzip`**, which an app may run. The installer is otherwise the Mac's and PC's.
- **Games come from storage, not the app's folder.** On Android 11 nothing but the app can write to its folder on shared storage, so RetroTV looks on every storage volume (shared storage, USB drives) for a library: the volume, or a folder at its top, holding a folder named after a console. It targets Android 10's storage rules (`targetSdk 29`, legacy storage) so one permission prompt gives the plain file paths cores need.
- **Network shares use the box's own mounting, not a client inside RetroTV.** The Shield can mount an SMB share itself (Settings, Storage, "Mount network storage"); RetroTV looks under `/storage` for such mounts as it does for drives, so a share then behaves like a USB drive: plain files, nothing to copy before play, no passwords kept by RetroTV. *Unverified* that the Shield puts them there; needs the device. A built-in SMB client (for boxes without this setting) would mean typing a server and password with a remote and copying each game to the box before it starts; left out until a box needs it.
- **Names, no box art.** A game is shown by its file's name, under its console's name and colour, in the Arcade Night look the Mac app uses. No artwork is fetched: the arcade design rules out box art and logos, and the Mac leaves scraping to ES-DE, which RetroTV doesn't have.
- **Pause menu** (Back, or a controller's home button): Resume, Save, Load, Look, Quit, drawn over the game in the Arcade Night look. It reads the remote's keys itself while open, so the game's view never loses the controller. One save state per game; battery saves are written whenever the player is left. Both live in the app's private folder.
- **Controllers** are read by LibretroDroid, by position (the bottom face button is the bottom button). Not yet tried with a real controller.
- **No first-run steps.** The five emulators total about 30 MB, so all are downloaded at first start without asking; the only question is Android's own "allow access to files" prompt. Choosing consoles would be a question with one sensible answer.
- **Settings** (above the game list): the look, each console's state, and the games folders found, named by place ("Drive › Games"). If drive access was refused it offers the prompt again and says where the TV's own switch is. "Try again" appears on the home screen when an emulator did not arrive.
- **Look:** Old TV (LibretroDroid's CRT filter; the default, nearest the Mac's), Sharp pixels, Smooth. Chosen in settings or from the pause menu, where it takes effect on resume. How Old TV looks on a real 4K TV is *unverified*.
- **Emulator updates are silent and weekly.** RetroTV reads libretro's build list for the box's processor and downloads again any core whose checksum differs from the installed one, swapping the file in one step. The list's checksums were checked against a real download (2026-12-25).
- **Dolphin** (GameCube, Wii) is an app entry in `android-manifest.json`: version 2609 from dl.dolphin-emu.org, pinned by checksum, its `appName` the Android package. GameCube and Wii games are listed as soon as they are in the library. Choosing one without Dolphin opens a screen that says what Android will ask (the spike's findings), downloads the installer file through the shared installer's checksum check, and hands it to Android. Nothing is downloaded until then.
- **A game is lent to Dolphin, not pointed at.** Dolphin targets current Android and may not open a path on a drive, so RetroTV passes a content address with read permission, in the intent's clip data (the first place Dolphin looks). RetroTV's file provider is not open to other apps and covers `/storage` only.
- **Tried on the CI emulator (run 51900727448):** the game is listed, the Get Dolphin screen appears, the 22 MB installer file downloads and passes its checksum, Android's question appears and Right then Select installs, and the chosen file reaches Dolphin's game screen, which read it and (rightly) said noise is not a disc. No real GameCube or Wii game has been run, and nothing on a Shield.
- **Dolphin is on its own once started:** its settings, controller mapping, saves and its first-run questions are Dolphin's. Quitting it returns to RetroTV. A multi-disc game is one menu entry: its discs are found by "(Disc 2)" in their names or by a `Game.m3u` playlist beside them, and all are lent to Dolphin in order (RetroTV reads the playlist itself, since Dolphin cannot follow one it is lent). Dolphin swaps discs by itself only if its setting Config › General › "Change Discs Automatically" is on, which RetroTV cannot set; otherwise the user changes disc from Dolphin's menu. Dolphin is not updated by RetroTV yet: that comes with RetroTV's own updates, since the version is pinned in the manifest.
- **RetroTV updates itself the way it installs Dolphin.** The weekly check also reads the latest GitHub release; if it carries `manifest-android.json` with a newer version, an UPDATE button appears on the home screen and stays until that version is running. Choosing it shows the same "what Android will ask" screen, downloads `RetroTV.apk`, checks it against the manifest's checksum and hands it to Android. Android itself refuses a file not signed with the installed copy's key. Covered by Mac tests; never run against a real release, since none has an Android build yet.
- **The release workflow publishes RetroTV once four secrets exist** (`RETROTV_KEYSTORE_BASE64`, `RETROTV_KEYSTORE_PASSWORD`, `RETROTV_KEY_ALIAS`, `RETROTV_KEY_PASSWORD`): it runs the RetroTV workflow (build, emulator run), then builds an unsigned ARM64 release APK in its own job with no shared cache, and signs it with `tv/scripts/sign.sh` in a further job on a fresh machine that runs only Android's signing tools (the key is never on a machine where Gradle or the emulator action ran; third-party actions are pinned by commit), and adds `RetroTV.apk` and `manifest-android.json` to the release the Mac job made. Without the secrets it says so and publishes nothing. The signing step is proved in CI with a throwaway key; the publish steps have never run.
- **The Mac CI job** did not run on several pushes (no macOS runner free at GitHub); the Mac suite was run locally each time.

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
