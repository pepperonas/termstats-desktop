# CLAUDE.md

Guidance for Claude Code in this repository.

## What this is

termstats-desktop draws the termstats dashboard (github.com/pepperonas/termstats) as the macOS
desktop background. The dashboard is sampled and rendered into a cell grid by the Rust core
`termstats-native` through a C ABI; this repo is the Swift side (SwiftPM only, no Xcode project,
Swift 6 language mode, macOS 14+, arm64). Private repo `pepperonas/termstats-desktop`.
Design and plan: `docs/superpowers/{specs,plans}/`. `.superpowers/` holds per-task working notes and is not committed.

Status (Task 4 of 9): the dashboard runs on the desktop of every display (bare binary,
fixed 2 s timer, theme default). Settings, tick policy with pauses, bundling and audio follow.

## Layout

```
core/                      Rust wrapper crate termstats-desktop-core (staticlib):
  Cargo.toml               termstats-native pinned by rev; profile panic=unwind, lto, strip=debuginfo
  Cargo.lock               COMMITTED - the pin is only real with it
  src/lib.rs               pub use termstats_native::ffi::*;
Scripts/build_core.sh      builds core/target/release/libtermstats_desktop_core.a
Sources/CTermstatsCore/    C module: include/termstats_core.h (VERBATIM copy), module.modulemap, dummy.c
Sources/DesktopCore/       CoreBridge.swift: CoreOptions, GridCell, GridFrame, CoreBridge
                           GridMetrics (font size -> whole-pixel cell, fit), GlyphAtlas (alpha masks),
                           Blitter (GridFrame -> BGRA premultiplied pixels, changed cells only)
Sources/TermstatsDesktop/  the app: main, AppDelegate (2 s timer), WallpaperController (windows),
                           SurfaceLayer (two IOSurfaces + one Blitter each); Resources/Info.plist
                           is excluded from the target (used by the bundling task)
Sources/Probe/             prints one frame as plain text: swift run Probe [WxH] [theme]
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
  rows it is given; first call, `force`, or a change of theme colours/alphas redraws all.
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
  Checked with `TSD_VERIFY=1` (after each present the shown surface is compared with a full
  render): 0 differing pixels over 38 presents on two displays. Price: two surfaces per display.

## Verify on screen (no synthetic input, never move the user's windows)

Run the binary in the background, read the window numbers it logs to stderr, photograph each
window with `screencapture -x -o -l <windowNumber> out.png` (works while covered), take two
captures a few seconds apart; the clock region must differ, a static region (TERMSTATS badge)
must be byte-identical (`sips -c H W --cropOffset Y X` + `md5`). SIGTERM/SIGINT log CPU time,
ticks, ms per tick and cells written, then exit. Always `pkill -x TermstatsDesktop` afterwards.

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
