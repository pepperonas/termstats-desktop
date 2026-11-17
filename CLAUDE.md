# CLAUDE.md

Guidance for Claude Code in this repository.

## What this is

termstats-desktop draws the termstats dashboard (github.com/pepperonas/termstats) as the macOS
desktop background. The dashboard is sampled and rendered into a cell grid by the Rust core
`termstats-native` through a C ABI; this repo is the Swift side (SwiftPM only, no Xcode project,
Swift 6 language mode, macOS 14+, arm64). Private repo `pepperonas/termstats-desktop`.
Design and plan: `docs/superpowers/{specs,plans}/`. `.superpowers/` holds per-task working notes and is not committed.

Status (Task 3 of 9): the core links and draws a frame as text. No app target yet - Task 4
adds `TermstatsDesktop` (windows), later tasks the renderer, settings, audio.

## Layout

```
core/                      Rust wrapper crate termstats-desktop-core (staticlib):
  Cargo.toml               termstats-native pinned by rev; profile panic=unwind, lto, strip=debuginfo
  Cargo.lock               COMMITTED - the pin is only real with it
  src/lib.rs               pub use termstats_native::ffi::*;
Scripts/build_core.sh      builds core/target/release/libtermstats_desktop_core.a
Sources/CTermstatsCore/    C module: include/termstats_core.h (VERBATIM copy), module.modulemap, dummy.c
Sources/DesktopCore/       CoreBridge.swift: CoreOptions, GridCell, GridFrame, CoreBridge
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

## Spike findings (spike/FINDINGS.md)

- A window at `desktopIconWindow - 1` sits above the wallpaper and below Finder's icons; `occlusionState` cannot be the only pause signal.
- Renderer: an own blitter into one IOSurface per display (glyph masks cached, changed cells only) costs ~4 % of a core vs. 17-31 % for CoreGraphics layers.

## Constraints

No synthetic keystrokes or mouse events anywhere. No secrets in the repo. Commit messages in English.
