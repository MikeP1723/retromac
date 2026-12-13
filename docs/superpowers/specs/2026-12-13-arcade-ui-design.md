# Arcade Night UI — design

Status: for Mike's approval · 2026-12-13

## Intent

retromac works, but it looks like a settings utility: stock SwiftUI forms, grey buttons, a plain title. Mike wants it fun and engaging, and immersive, so opening retromac feels like switching on an arcade cabinet rather than configuring software. The audience is non-technical people who want to play their old games; the look should make them smile without making anything harder to do.

Mike picked direction **A · Arcade Night** from three mockups (canvas: https://claude.ai/artifact/16Gyk1158E876CEhUyxFcM, artboards "A · Arcade Night — Home" and "— Library"). Those two artboards are the visual reference for every screen.

## Goals

- Every screen in the `retromac` app target uses the Arcade Night look: Home, Library (including import results), every setup step, Switch setup, network library, the first-run migration screen, the Updates sheet, and in-app dialogs.
- Arcade voice in headings, buttons and short labels (PRESS START, INSERT GAMES, ◀ BACK, NEXT ▶).
- Everything that works today keeps working the same way: same actions, same states, same keyboard shortcuts.
- A flat CRT screen effect over every screen, as a final, separate phase.

## Non-goals

- No behaviour changes in `RetromacCore`. This is a presentation change.
- No sound effects in this project (possible follow-up).
- No console logos, box art or other trademarked artwork. Consoles appear by name and colour.
- The Console Mode agent (`retromac-console`) has no window and is out of scope, apart from its icon, which already exists.

## Anti-goals (a failure even if it ships)

- Explanations that are hard to read. Setup carries real instructions (BIOS files, Rosetta, Switch keys, network shares); if a non-technical user can't read them comfortably, the theme has failed.
- Losing VoiceOver, keyboard navigation or Tab focus on any control that has it today.
- Error messages written in arcade voice. "GAME OVER" for a failed install is not acceptable; errors stay plain and say what to do.

## Constraints

- macOS 14+, Swift 6, SwiftUI; the app is built by `scripts/bundle.sh` from SwiftPM, not Xcode.
- GPL-3.0-or-later app. Press Start 2P is SIL Open Font License 1.1: it may be bundled; its licence text ships with the app and it is listed in `THIRD_PARTY_NOTICES.md`.
- Windows macOS draws (the Import Folder / Browse… open panel, the menu bar, menus opened by a `Menu` or menu-style `Picker`) cannot be restyled. They follow the app's dark appearance and nothing more.
- Respect Reduce Motion: no blinking or animated effects when it is on.
- Text contrast at least 4.5:1 against its background for body text and labels.

## Approaches considered

1. **Arcade styles on the standard SwiftUI controls (chosen, phases 1–2).** Keep `Button`, `Toggle`, `TextField`, `ProgressView` etc.; give them custom styles and wrap screens in shared arcade pieces. Accessibility and keyboard behaviour come for free from the real controls, and new screens inherit the look.
2. **Hand-drawn custom controls everywhere.** Full visual freedom, but every control's accessibility and keyboard handling must be rebuilt across 14 views. Rejected: most of the cost for little visible gain over 1.
3. **1 plus a CRT effect over the window (chosen as phase 3).** Scanlines, glow and vignette over every screen. Done last, once the screens exist to tune against, and adjustable so it can't cost readability. A curved screen was considered and rejected (see Phase 3).

Mike chose **1, then 3**, **every screen** in scope, and a **flat** CRT effect.

## Design

### Visual language (from the mockups)

| Token | Value | Use |
|---|---|---|
| Background | radial gradient #2B1D6B → #120C2A → #08061A | window background |
| Panel | #1C1440, border #3E2F86 | grouped content, secondary buttons |
| Teal | #6BF5DC | primary accent, headings, focus |
| Pink | #F2607A | the one main action per screen (Play, Install & Apply, Import Folder) |
| Lavender | #B9A9FF | secondary text, labels |
| Gold | #FFD166 | attention: updates available, warnings |
| Text | #E9E6FF | body text |
| Error | a red distinct from Pink, passing 4.5:1 on Panel | error text and dialogs |

- Neon glow: accent-coloured shadow on headings and the main action, used sparingly (one or two glowing things per screen).
- Scanlines: a static 1-in-3-px lighter line overlay across the window, never intercepting clicks.
- Per-console colours rotate through Teal, Lavender, Pink, Gold so each console keeps the same colour everywhere.
- Cartridge-shaped tiles for cartridge consoles and disc-shaped tiles for disc consoles (Library).

### Type

- **Press Start 2P** for: the RETROMAC wordmark, screen titles, button labels, step names, console names, numbers. Uppercase.
- **System font (SF)** for: anything that is a sentence — explanations, captions, errors, log output, field contents. Minimum 13 pt, colour Text or Lavender.
- Rule of thumb for the builder: if it's longer than about four words, it's a sentence and uses the system font.

### Window and appearance

- retromac is dark-only: the app's appearance is forced to dark at launch (`NSApp.appearance = darkAqua`), so system panels, menus and the Updates sheet chrome match.
- The arcade background and scanlines fill every screen. The minimum window size stays 640×520 and everything must still be usable at that size.
- *(Builder's call, settled in review)* Screen contents may scroll vertically: each screen has a fixed header and, where it has one, a fixed footer (e.g. setup's BACK/NEXT), with a `ScrollView` between. Replacing `Form` removes its built-in scrolling, and Library's secondary sections (summary, Shrink disc games, network library, Game Databases) don't fit at 640×520 otherwise. No section is moved or removed to avoid scrolling.

### Shared pieces

The builder creates a small set of reusable pieces in the app target (names are the builder's call):

- **Theme**: colours, fonts, glow, spacing.
- **Button styles**: primary (Pink fill, darker bottom edge, glow), secondary (Panel fill, border), and a link style. Pressed state visibly pushes down; disabled is dimmed; keyboard focus shows a Teal ring.
- **Toggle style**: a pixel switch, labelled, still a `Toggle`.
- **Segmented choice** (replaces segmented `Picker`s, e.g. Display "Look"): SwiftUI has no public custom `PickerStyle`, so this is a row of buttons; it must expose the group and the selected option to VoiceOver (`.isSelected` trait) and be reachable by keyboard.
- **Menu-style pickers and `Menu`s** keep the system menu; only the closed control is styled.
- **Text field frame**: plain-style `TextField` inside a Panel frame with a Teal focus border.
- **Progress style**: a segmented pixel bar for determinate progress, a pixel spinner for indeterminate.
- **Panel**: replaces `Form(.grouped)` sections and `GroupBox`es, with a pixel section title.
- **Dialog**: an in-window modal (dimmed backdrop, Panel, title, plain message, buttons) replacing every `.alert`. It must trap focus, respond to Return/Escape like an alert, and be announced by VoiceOver.
- **Background**: gradient plus scanlines, applied once at the root.

### Screens

Every view in `Sources/retromac` is restyled with the shared pieces. Specifics:

- **Home** — matches the mockup: glowing RETROMAC wordmark; a status line from real data (game count, console count — *builder's call, settled in review:* the mockup's "1 PLAYER READY" is dropped, since Home has no controller data and adding it is new behaviour); PRESS START as the main action, blinking unless Reduce Motion is on, still default (Return) and disabled with the same help text when setup isn't finished; console chips with real per-console counts; LIBRARY / SETTINGS / UPDATES buttons, UPDATES in Gold with the count when updates exist. The updates-available and network-not-connected banners become arcade banners (Gold and Error respectively) with the same actions. Show Games in Finder stays available.
- **Library** — matches the mockup: ◀ HOME, GAME LIBRARY title, the total as a "HI-SCORE"-style counter, console tiles (cartridge or disc, via `SystemID.isCartridge`) with counts, shown only for consoles that have games, as today; console names use a short form for the pixel font (NES, SNES, GENESIS…), a mapping kept in the app target; a "+ ADD A CONSOLE" tile opens the Systems setup step (*builder's call, settled in review:* the one new piece of navigation, equivalent to Settings › Systems); the INSERT GAMES drop zone with the same accepted drops and its highlight on drag-over, IMPORT FOLDER (primary) and CHOOSE FILES. Scan progress, the summary card, candidate rows, details and DAT management keep their content and actions in arcade styling. The read-only network-library state still disables importing, with its plain explanation.
- **Setup (wizard)** — the step bar becomes a stage select (numbered stages, the current one highlighted, steps still clickable as today); ◀ BACK and NEXT ▶ (CONTINUE on the last step) in the footer with the same enabling rules and default-button behaviour. Each step replaces `Form` with Panels. Explanations, BIOS captions, Rosetta and Switch warnings stay in the system font.
- **Apply step** — INSTALL & APPLY as the primary action; the log is a dark terminal panel (system monospaced font, Teal text) instead of the grey box; Restore previous config stays a `Menu`.
- **Updates sheet** — same content and actions, arcade styled; Update & Relaunch is the primary action.
- **Migration** — a "PLEASE WAIT" loading screen with the pixel progress spinner and the existing plain explanation; on error, the plain error and TRY AGAIN.
- **Dialogs** — Home's play-failure alert becomes the arcade Dialog with the same Try again / Cancel actions and message.

### Copy

- Arcade wording only where it's a label for an action or a place: PRESS START, INSERT GAMES, GAME LIBRARY, STAGE names, ◀ BACK, NEXT ▶.
- Instructions, warnings and errors keep today's wording (sentence case, system font).
- VoiceOver labels stay plain English ("Play", "Import folder"), not the arcade wording, where the two differ.

### Phase 3: CRT effect

Mike chose a **flat** effect (2026-12-13). SwiftUI shader effects can't render AppKit-backed controls (text fields, `List`, `ScrollView`, menus), curvature would move what's drawn but not where clicks land, and the Updates sheet is a separate window, so there is no screen curvature.

- A non-warping overlay drawn on top of every screen and the Updates sheet, never intercepting clicks, drops or focus: scanlines, a soft phosphor glow, darkened corners (vignette) and a faint flicker. It replaces the phase 1 static scanline overlay.
- How it's drawn (SwiftUI drawing, a `colorEffect`/`layerEffect` shader on the overlay layer only, or both) is the builder's call. If a Metal shader is used: SwiftPM doesn't compile `.metal` files into a `default.metallib` the way Xcode does, so the build must produce and bundle one (e.g. `xcrun metal`/`metallib` in `bundle.sh`, like the icon step) and `check-bundle.sh` must then require it.
- A setting in Display: **Screen effect: Full / Light / Off**, default Light, stored as an app preference (not in the RetromacCore profile) and applied live. Reduce Motion turns off the flicker; Off removes the overlay entirely.
- It must not make body text measurably harder to read: the builder checks a setup step's explanations at Full at the minimum window size and lowers the glow and scanline strength if they do.

## Phasing

Each phase is its own PR and leaves the app fully usable.

1. Shared pieces, dark appearance, bundled font, Home, Library, Dialog.
2. Setup steps, Switch setup, network library, Updates sheet, Migration.
3. CRT shader and the Screen effect setting.

## Verification

There are no UI tests today (only `RetromacCoreTests`). For each phase:

- `swift test` stays green and a release-style build passes `check-bundle.sh`.
- Run the bundled app and capture every screen and state touched (including empty library, scanning, import summary, network not connected, updates available, each setup step, a dialog) at the minimum window size and at a large size.
- Keyboard-only pass: every control reachable with Tab, default and cancel actions work.
- VoiceOver pass on Home, Library, one setup step and a dialog.
- Reduce Motion on: nothing blinks or animates.

## Left to the builder

File layout and type names; exact sizes, spacing and glow strength within the mockup's look; how the font is registered at launch; the pixel spinner's design; console-to-colour assignment.
