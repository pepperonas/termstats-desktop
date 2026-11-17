# CLAUDE.md

Guidance for Claude Code in this repository.

## What this is

termstats-desktop draws the termstats dashboard (github.com/pepperonas/termstats) as the macOS
desktop background. The dashboard is sampled and rendered into a cell grid by the Rust core
`termstats-native` through a C ABI; this repo is the Swift side (SwiftPM only, no Xcode project,
Swift 6 language mode, macOS 14+, arm64). Private repo `pepperonas/termstats-desktop`.
Design and plan: `docs/superpowers/{specs,plans}/`. `.superpowers/` holds per-task working notes and is not committed.

Status (Task 5 of 9): the dashboard runs on the desktop of every (chosen) display, configurable
through a menu-bar item and a settings window; changes apply live. Bare binary still; tick
policy with automatic pauses, bundling and audio follow.

## Layout

```
core/                      Rust wrapper crate termstats-desktop-core (staticlib):
  Cargo.toml               termstats-native pinned by rev; profile panic=unwind, lto, strip=debuginfo
  Cargo.lock               COMMITTED - the pin is only real with it
  src/lib.rs               pub use termstats_native::ffi::*;
Scripts/build_core.sh      builds core/target/release/libtermstats_desktop_core.a
Sources/CTermstatsCore/    C module: include/termstats_core.h (VERBATIM copy), module.modulemap, dummy.c
Sources/DesktopCore/       CoreBridge.swift: CoreOptions, GridCell, GridFrame, CoreBridge
                           Settings (one Codable blob, Anchor + placement maths), SettingsStore
                           (the single source of truth), L10n (EN/DE table)
                           GridMetrics (font size -> whole-pixel cell, fit), GlyphAtlas (alpha masks),
                           Blitter (GridFrame -> BGRA premultiplied pixels, changed cells only)
Sources/TermstatsDesktop/  the app: main, AppDelegate (timer at settings.interval, applies settings),
                           WallpaperController (windows, apply), SurfaceLayer (two IOSurfaces + one
                           Blitter each), StatusItemController (menu), SettingsWindowController
                           (five tabs, plain AppKit); Resources/Info.plist
                           is excluded from the target (used by the bundling task)
Sources/Probe/             prints one frame as plain text: swift run Probe [WxH] [theme]
Scripts/setting.sh         merges a JSON fragment into the stored settings + posts the reload notification
Tests/DesktopTests/        homemade runner (main.swift + TestFramework.swift), one *Tests.run() per suite
spike/FINDINGS.md          measurements from the throwaway spike (its code is deleted)
```

## Build and test

From the package root, always in this order (`-Lcore/target/release` is relative to it):

```sh
Scripts/build_core.sh && swift run DesktopTests
swift run Probe
```

New test suite: add `FooTests.swift` with `@MainActor enum FooTests { static func run() }` and
call it from `Tests/DesktopTests/main.swift`. Mutation-test new pins (change the code, watch
the test go red, restore) - a test never seen failing is no guarantee.

## The core pin

- `core/Cargo.toml`: `termstats-native = { git = "https://github.com/pepperonas/termstats", rev = "e0eb2d3…" }`
  (branch `desktop-core` in termstats). `build_core.sh` builds with `--locked`.
- `TERMSTATS_LOCAL=1` builds against a local checkout via `--config patch…path=…` and without
  `--locked`; `TERMSTATS_LOCAL_PATH` names its `native/` dir (default `../termstats/native`,
  relative to the repo root). ⚠️ A patched build rewrites `core/Cargo.lock` without the git
  source - the script restores the committed lockfile on exit; never commit a lockfile from a
  local build.
- Moving the pin: change `rev`, `cargo update -p termstats-native --manifest-path core/Cargo.toml`,
  copy the header again verbatim, run the tests (one compares `ts_abi_version()` with `TS_ABI`).
- The static archive carries no link dependencies: DesktopCore links IOKit and CoreFoundation
  explicitly. Check the exported symbols with `nm -g core/target/release/libtermstats_desktop_core.a | grep ' T _ts_'` (nine).

## Bridge rules

- `GridFrame.cells` points into the core and is valid only until the next call on the same
  `CoreBridge` (or its release): copy, never keep.
- A `CoreBridge` is not thread-safe: one thread at a time.
- Theme names must fit 31 UTF-8 bytes; longer or unknown names give `nil` / `false`, never a truncation.
- The first `sample` only primes counters; charts need two more samples after it.

## Renderer

- `GridMetrics(pointSize:scale:)`: cell = monospaced advance rounded x line height rounded up,
  in pixels (12 pt: 15x29 @2x, 7x15 @1x). `fit` with `pointSize nil` takes the largest of
  10...16 pt that gives >= 140x42 before the cap, else 10; never below 40x8.
- `Blitter` keeps a shadow of what its buffer shows (resolved colours) and scans only the
  rows it is given; first call, `force`, a change of theme colours/alphas or of the frame size
  redraws all. A frame or buffer it cannot use whole (cells short, `bytesPerRow < pixelWidth*4`)
  draws nothing and does not count as the first frame. Cells a smaller frame does not cover
  are cleared to the background (never uninitialised surface memory).
  Background = theme bg x `bgAlpha` (premultiplied); cell bg, glyphs and shapes are blended
  over it with `contentAlpha`. Braille (U+2800-28FF) and block elements (U+2580-259F) are
  rectangles; everything else comes from `GlyphAtlas`.
- ⚠️ Box drawing (U+2500-257F) is rasterised STRETCHED onto the cell: the cell is the line box
  rounded up, so a plain glyph left the top pixel row empty at 12 pt @1x and vertical lines
  broke between rows (pinned by a test over five size/scale pairs).
- Windows: one per screen at `desktopIconWindow - 1`, grid centred in `visibleFrame` on whole
  pixels; the rest of the screen is four margin layers in the theme bg at bgAlpha - NOT one
  layer under the grid, the surface is translucent and the alphas would add up to a visible edge.
  All displays draw the same cols x rows (smallest fit, capped 200x60); each its own metrics.
- Surface changed: the PUBLIC way, two IOSurfaces swapped (`layer.contents = other`), no
  `setContentsChanged` selector. Each surface has its own Blitter and a pending-row set (rows
  dirtied since it was last written), because a frame's dirtyRows describe the change since
  the frame the OTHER surface shows. A frame with no dirty rows is not presented at all.
  A failed `IOSurface.lock` skips the present (logged once); the rows stay pending and the next
  frame is not skipped as "unchanged". Alphas count as shown only after a successful present;
  margins are recoloured on a new theme bg OR bgAlpha.
  Checked with `TSD_VERIFY=1` (after each present the shown surface is compared with a full
  render): 0 differing pixels over 38 presents on two displays. Price: two surfaces per display.

## Settings

- `Settings` (DesktopCore) is ONE JSON blob stored as Data under `io.celox.termstats-desktop.settings`
  in the defaults domain `io.celox.termstats-desktop`, read through `UserDefaults(suiteName:)`
  explicitly (`Settings.store`) so the domain does not depend on a bundle id. Every field decodes
  on its own: absent OR of the wrong type = that field's default; garbage = all defaults; numbers
  are clamped (`clamped()`: interval 0.5...60, audioFPS 10...60, opacities 0...1, columns 40...1000,
  rows 8...500, inset 0...400, font 8...32 pt); an unknown anchor is `.center`.
  ⚠️ Because of the `try?` per field, `decode` and `decodeIfPresent` behave alike there (an
  equivalent mutant) - the pin that matters is "strict decoding goes red".
- `coreOptions`: views bits 1...256 incl. the three audio bits (the ABI-1 core ignores them);
  chrome HEADER/CLOCK/VERSION/BRAND from the four switches, FOOTER iff `showBrand` (the footer only
  carries the brand here), HINT never. The core drops header fields by width: at 100 columns the
  version is not drawn even when on.
- ONE source of truth: `SettingsStore` (DesktopCore). The menu (`update(from: .menu)`), the
  settings window (`update(from: .window)`, one field per control, applied to the store's CURRENT
  value) and the reload (`replace(from: .reload)`, not saved back) all go through it; nobody keeps
  a copy. ⚠️ The first version kept a copy in the window: with the window open, the menu's Pause
  was reverted by the next edit in the window (review finding). Observers get (old, new, source):
  the window refreshes its controls on changes from elsewhere, the AppDelegate applies every change.
  Pinned in `SettingsStoreTests` (change from A visible to B before B writes; B's write keeps A's field).
- Apply: the store saves, the AppDelegate posts `Settings.didChange` and calls `apply(old:new:)`,
  which calls `WallpaperController.apply` (core options; unknown theme ->
  default; opacities into every surface; windows rebuilt ONLY when `geometryDiffers` - font size,
  anchor, inset, max columns/rows, displays), restarts the timer on a new interval, stops it on
  `paused` (windows keep the last frame; resuming takes a fresh baseline sample first), then
  redraws without sampling. ⚠️ The core reads `loadavg()` at draw time, so a redraw while paused
  can show a new load average - the timer is stopped all the same (check the exit line's ticks).
- Opacities become alphas through `Settings.alpha` (clamped, NaN = 0, never traps). The bridge
  is created once at launch, a second time with theme "default" only if the first is refused.
- Placement: `Anchor.origin(in: visibleFrame, ...)` - inset points from the anchored edges, a
  centred axis ignores the inset, whole pixels; `fitArea` shrinks the fit area by the inset on
  every side except for `.center`.
- Displays: `displayIDs` holds `CGDisplayCreateUUIDFromDisplayID` strings, `[]` = all.
  `Settings.displays(...)` turns a checkbox click into the stored list (all checked -> `[]`, the
  last checked one cannot be unchecked, unknown ids stay). If none of the chosen displays is
  connected, all are used (logged).
- Outside changes: the DISTRIBUTED notification `io.celox.termstats-desktop.reload` makes the app
  re-read the blob (and refresh an open settings window). `Scripts/setting.sh '{"theme":"nord"}'`
  merges a fragment and posts it (JXA `NSDistributedNotificationCenter`); `--show`, `--reset`.
- Not wired yet, shown disabled with a note: the audio views, audio fps and input device ("available
  with the audio core"), pause on battery ("not active yet", Task 7).
- Launch at Login uses `SMAppService.mainApp`; as a bare binary the item is disabled with
  "(needs the installed app)" and `register()` is never called.
- `L10n`: EN/DE table, German when the first preferred language starts with "de"
  (`-AppleLanguages '(de)'` to try); a test requires every key in both languages.

## Debug environment

- `TSD_LOG=1` - log lines also to stderr (always to the unified log, subsystem `io.celox.termstats-desktop`).
- `TSD_OPEN_SETTINGS=1` opens the settings window at launch; `TSD_SETTINGS_TAB=<0..4>` selects a tab.
- `TSD_SNAPSHOT_DIR=<dir>` writes PNGs after the first frame and after every reload:
  `snapN-w<window>.png` (what each wallpaper window holds: margins + the shown surface at its
  grid frame, over grey) and `snapN-settings.png` (the settings window via `CALayer.render(in:)`;
  the tab strip comes out as a blank pill there - an artefact; `snapN-settings.pdf` is the same
  window through AppKit's draw path, where the strip shows its five labels but dark-mode white
  labels vanish on the transparent page). Works while the screen is locked
  or asleep, when `screencapture -l` fails with "could not create image from window".
  ⚠️ `cacheDisplay(in:to:)` was tried first and drops all label text and check marks.
- `TSD_VERIFY=1` - see Renderer.

## Verify on screen (no synthetic input, never move the user's windows)

Run the binary in the background with `TSD_LOG=1`, read the window numbers it logs to stderr, photograph each
window with `screencapture -x -o -l <windowNumber> out.png` (works while covered), take two
captures a few seconds apart; the clock region must differ, a static region (TERMSTATS badge)
must be byte-identical (`sips -c H W --cropOffset Y X` + `md5`). SIGTERM/SIGINT log CPU time,
ticks, ms per tick and cells written, then exit. Always `pkill -x TermstatsDesktop` afterwards.
Settings tests: back up the domain (`defaults export io.celox.termstats-desktop -`), change it with
`Scripts/setting.sh`, restore or delete it afterwards (`defaults delete` leaves an empty plist in
`~/Library/Preferences` - remove it if the domain did not exist before). Screen locked: use
`TSD_SNAPSHOT_DIR` instead of `screencapture`.

## Measured cost (Task 4, 2026-11-17, release build, both displays, all dashboard views)

`ps -o cputime` delta over 300 s: 0.38 s -> 1.02 s = **0.21 % of a core** (target 0.5 %);
`footprint`: phys_footprint 60 MB. App's own log over 370 s: 185 ticks, 4.2 ms CPU per tick
(sample + draw + two presents), ~970 cells written per display per tick (charts scroll).
Grid 149x44 at 16 pt on both (Retina 20x38 px cells, external 10x19). Load average ~35-45 meanwhile.
Debug build with TSD_VERIFY=1 costs ~1 s per tick - never measure that one.

## Spike findings (spike/FINDINGS.md)

- A window at `desktopIconWindow - 1` sits above the wallpaper and below Finder's icons; `occlusionState` cannot be the only pause signal.
- Renderer: an own blitter into one IOSurface per display (glyph masks cached, changed cells only) costs ~4 % of a core vs. 17-31 % for CoreGraphics layers.

## Constraints

No synthetic keystrokes or mouse events anywhere. No secrets in the repo. Commit messages in English.
