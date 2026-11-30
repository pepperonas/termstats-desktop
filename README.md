<div align="center">
<img src="docs/images/mockup.png" alt="termstats Desktop mockup: a MacBook desktop with a normal wallpaper, the termstats dashboard drawn over it at 55 % background opacity so the wallpaper shows through, a Finder window and the desktop icons in front, the menu-bar item open" width="100%"/>
</div>

# termstats Desktop

<div align="center">

**Your Mac's vital signs, right on the desktop.**

[![Version](https://img.shields.io/github/v/tag/pepperonas/termstats-desktop?label=version&sort=semver&style=for-the-badge&color=4B6BDF)](CHANGELOG.md)
[![macOS](https://img.shields.io/badge/macOS-14%2B-000000?style=for-the-badge&logo=apple&logoColor=white)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?style=for-the-badge&logo=swift&logoColor=white)](Package.swift)

[![Donate with PayPal](https://img.shields.io/badge/PayPal-support%20this%20project-00457C?style=for-the-badge&logo=paypal&logoColor=white)](https://www.paypal.com/donate/?business=martin.pfeffer%40celox.io&item_name=termstats%20Desktop&currency_code=EUR)

<!-- status -->
[![CI](https://github.com/pepperonas/termstats-desktop/actions/workflows/ci.yml/badge.svg)](https://github.com/pepperonas/termstats-desktop/actions/workflows/ci.yml)
[![Release](https://github.com/pepperonas/termstats-desktop/actions/workflows/release.yml/badge.svg)](https://github.com/pepperonas/termstats-desktop/actions/workflows/release.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![SemVer](https://img.shields.io/badge/SemVer-2.0.0-blue)](https://semver.org/spec/v2.0.0.html)
[![Changelog](https://img.shields.io/badge/changelog-keep%20a%20changelog-E05735?logo=keepachangelog&logoColor=white)](CHANGELOG.md)
[![Last commit](https://img.shields.io/github/last-commit/pepperonas/termstats-desktop?logo=git&logoColor=white)](https://github.com/pepperonas/termstats-desktop/commits/main)

<!-- stack -->
[![Apple silicon](https://img.shields.io/badge/Apple%20silicon-arm64-555555?logo=apple&logoColor=white)](#requirements)
[![SwiftPM](https://img.shields.io/badge/SwiftPM-no%20Xcode%20project-F05138?logo=swift&logoColor=white)](Package.swift)
[![Rust core](https://img.shields.io/badge/core-Rust%20(termstats--native)-B7410E?logo=rust&logoColor=white)](core/Cargo.toml)
[![AppKit](https://img.shields.io/badge/UI-AppKit-1575F9?logo=apple&logoColor=white)](Sources/TermstatsDesktop)
[![IOSurface](https://img.shields.io/badge/renderer-own%20blitter%20%2B%20IOSurface-informational)](#how-it-works)

<!-- promises -->
[![CPU](https://img.shields.io/badge/CPU-~0.5%25%20of%20a%20core-success)](#resource-use)
[![Pauses](https://img.shields.io/badge/pauses-sleep%20%C2%B7%20lock%20%C2%B7%20battery-success)](#pausing)
[![No telemetry](https://img.shields.io/badge/telemetry-none-success?logo=ghostery&logoColor=white)](#microphone-and-privacy)
[![Network](https://img.shields.io/badge/network%20calls-zero-success)](#microphone-and-privacy)
[![Microphone](https://img.shields.io/badge/microphone-opt--in%2C%20never%20recorded-success)](#microphone-and-privacy)
[![Languages](https://img.shields.io/badge/languages-EN%20%C2%B7%20DE-4B6BDF)](#settings)
[![Made by celox.io](https://img.shields.io/badge/made%20by-celox.io-4B6BDF)](https://celox.io)

**English** · [Deutsch](README.de.md)

</div>

The [termstats](https://github.com/pepperonas/termstats) system dashboard as the macOS desktop
background: CPU per core, memory, network, disks, live charts and the busiest processes, drawn
below your desktop icons on every display and updated every two seconds. Optional microphone
views add an equalizer, the sound level and the tempo.

It is a menu-bar app (no Dock icon). The menu-bar item has Pause/Resume, Settings…, Launch at
Login, the version and Quit. Everything else is in the settings window, and every change applies
at once.

> **Status: 0.1.0, early.** Built and in daily use on one Mac; much of it has not been clicked
> through by a person yet, and releases are signed ad-hoc, not notarised. See
> [Known limits](#known-limits) and [`docs/OPEN.md`](docs/OPEN.md).

A real capture of the desktop (process list cropped):

<div align="center">
<img src="docs/images/desktop.png" alt="termstats Desktop: the termstats dashboard drawn as the macOS desktop background (process list cropped)" width="100%"/>
</div>

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Usage](#usage)
- [Settings](#settings)
- [Pausing](#pausing)
- [Resource use](#resource-use)
- [Microphone and privacy](#microphone-and-privacy)
- [How it works](#how-it-works)
- [Known limits](#known-limits)
- [Development](#development)
- [Releasing](#releasing)
- [Troubleshooting](#troubleshooting)
- [Support this project](#support-this-project)
- [Changelog](#changelog)
- [License](#license)
- [Author](#author)

## Features

| | |
|---|---|
| **The real termstats dashboard** | CPU per core, memory and swap, network, disks, CPU and network charts, process list - drawn by the same Rust core as `termstats` in the terminal, not a look-alike |
| **Behind your icons** | One window per display just above the wallpaper and below Finder's icons; clicks go through to the desktop |
| **Every display** | All of them or a chosen few; each in its own pixel density, all with the same grid |
| **Microphone views** | Equalizer, sound level and tempo, from the termstats audio core - off by default |
| **Themes** | All termstats themes (`default`, `nord`, `gruvbox`, `catppuccin-mocha`, `viridis`, `mono`), background and content opacity, compact layout, borders on or off |
| **Placement** | Nine anchors, distance from the edge, maximum columns and rows, font size automatic or 9-32 pt |
| **Pauses by itself** | Display asleep, screen locked, another user switched in, optionally on battery or while the desktop is covered |
| **Cheap** | About 0.5 % of one core for the dashboard, nothing while paused |
| **Scriptable** | Settings are one JSON blob; `Scripts/setting.sh` changes them and the running app follows at once |
| **English and German** | Menu and settings window follow the system language |

## Requirements

- macOS 14 (Sonoma) or later, Apple silicon (arm64).
- To build: Swift 6 (Xcode 16 or the Command Line Tools) and Rust with cargo.

## Installation

### From a release

1. Download `termstats-Desktop-vX.Y.Z-macOS-arm64.zip` from the
   [releases](https://github.com/pepperonas/termstats-desktop/releases) and, if you like, check it
   against the `.sha256` next to it:
   ```sh
   shasum -a 256 -c termstats-Desktop-*.zip.sha256
   ```
2. Unzip it and move `termstats Desktop.app` to `/Applications`.
3. The app is signed ad-hoc and not notarised, so Gatekeeper refuses a downloaded copy. Either
   remove the quarantine flag once
   ```sh
   xattr -dr com.apple.quarantine "/Applications/termstats Desktop.app"
   ```
   or Control-click the app in Finder, choose Open and confirm.

### From source

```sh
git clone https://github.com/pepperonas/termstats-desktop.git
cd termstats-desktop
Scripts/build_app.sh release      # Rust core, swift build, bundle, sign -> build/termstats Desktop.app
Scripts/install_app.sh            # stops a running copy, copies to /Applications, starts it
```

`install_app.sh` uses `/Applications`, or `~/Applications` when `/Applications` is not writable.
It never switches Launch at Login on.

### Signing and the microphone permission

Builds are signed ad-hoc (`codesign --sign -`). macOS identifies an ad-hoc app by its hash, so
**after every rebuild it asks for the microphone permission again** (only relevant if you use the
microphone views). To avoid that, create a stable self-signed identity once:

1. Keychain Access > Certificate Assistant > Create a Certificate…
2. Name `termstats-desktop-local`, Identity Type "Self Signed Root", Certificate Type "Code Signing".

`Scripts/install_app.sh` uses that identity when the keychain has one (`SIGN_IDENTITY=<name>`
overrides it for both scripts). The first signing with it may ask for keychain access.

## Usage

Start the app; the dashboard appears on the desktop. The menu-bar item:

| item | what it does |
|---|---|
| **Pause / Resume** | Stops sampling and drawing; the last picture stays |
| **Settings…** | The settings window (five tabs, below) |
| **Launch at Login** | Starts the app with every login (macOS may ask under System Settings > General > Login Items) |
| version line | App version and termstats core version |
| **Quit** | Quits; the desktop is plain again |

## Settings

Five tabs, in English or German:

- **Views**: CPU, memory, network, disk, charts, processes; header, clock, version, brand; the
  microphone views (equalizer, level, tempo).
- **Appearance**: theme, font size (automatic, or 9-32 pt), background and content opacity,
  compact, borders.
- **Placement**: position (nine anchors), distance from the edge, maximum columns and rows, which
  displays.
- **Performance**: update interval (0.5-60 s), audio frame rate (10-60, default 20), pause, pause
  on battery, pause while the desktop is covered, keep the drawing memory resident (see
  [Resource use](#resource-use)).
- **Audio**: input device (system default or a specific microphone).

### From a shell

The settings are one JSON blob in the defaults domain `io.celox.termstats-desktop`. The running
app re-reads them at once when changed with the script:

```sh
Scripts/setting.sh '{"theme":"nord","processes":false,"anchor":"topLeft"}'
Scripts/setting.sh --show
Scripts/setting.sh --reset
```

Unknown or malformed fields fall back to their defaults one by one; numbers are clamped to their
ranges (`Scripts/setting.sh` accepts font sizes 8-32 pt).

## Pausing

The dashboard stops by itself while

- the display sleeps,
- the screen is locked,
- another user is switched in,
- the Mac runs on battery (if chosen),
- every one of its windows has been covered for 10 s (if chosen; on by default).

When it resumes it takes one fresh baseline sample before it draws, so rates do not spike with
the average of the pause. In Low Power Mode it samples half as often.

## Resource use

Measured on a MacBook Pro (Apple silicon) with two displays (Retina @2x and an external @1x),
release build, grid 149x44 at 16 pt, all dashboard views, 2 s interval, `ps -o cputime` over
300 s (2026-11-17):

| what | CPU (share of one core) | memory (phys_footprint) |
|---|---|---|
| installed app, default settings (dashboard) | 0.46 % | 66 MB |
| dashboard + equalizer + level + tempo, 20 fps | 2.7 % | 66 MB |
| equalizer alone, 30 fps | 3.3 % | 65 MB |
| equalizer alone, 20 fps (earlier measurement) | 2.4 % | 63-67 MB |
| paused (display asleep, locked) | 0.00 s over 60 s | - |

About half of the dashboard's cost is the termstats core reading the machine (mostly the process
list, once per sample), a quarter writing the changed pixels. The microphone figures were measured
with a generated test signal fed through the same path as the microphone; a real microphone has
not been measured yet. The audio frame rate defaults to 20 because at 30 the equalizer costs more
than 3 % of a core.

### Wired memory

On a Mac under memory pressure the picture's memory was paged out between updates and every write
faulted it back in (an earlier build: 0.8 % of a core). The app therefore keeps that memory
resident ("wired") while the dashboard runs and releases it when it pauses. It is not small:

**2 surfaces x grid width x grid height x 4 bytes per display.** On the machine above: Retina
2980x1672 px -> 2 x 19.9 MB, external 1490x836 px -> 2 x 5.0 MB, together **about 50 MB**, most of
the 66 MB footprint. Wired pages cannot be compressed or swapped. Settings > Performance > "Keep
the drawing memory resident" (on by default) switches it off; the memory is then pageable again
and under memory pressure the CPU figure rises towards 0.8 %.

## Microphone and privacy

- The microphone is opened only while one of the three audio views is on **and** the dashboard
  runs. With all audio views off (the default) the app never touches the microphone and never
  asks for permission.
- While it listens, macOS shows the orange indicator in the menu bar.
- The sound is analysed on this Mac into level, tempo and spectrum. It is **never recorded,
  stored or sent anywhere**. The app makes no network connections at all.
- The first time an audio view is switched on, macOS asks for microphone access. Denied, the
  panels say "microphone access is off" and the dashboard runs on; allow it later under System
  Settings > Privacy & Security > Microphone - the app notices the next time its menu or settings
  window opens, or after an unlock.

## How it works

```
termstats-native (Rust, pinned tag)          Swift (this repo)
┌───────────────────────────────┐    C ABI   ┌───────────────────────────────────────────┐
│ sample the machine            │◄───────────│ Ticker: one timer, TickPolicy decides     │
│ analyse audio (fed by Swift)  │◄── feed ───│ Microphone: AVAudioEngine tap -> AudioFeed │
│ draw the dashboard into cells │──frame────►│ Blitter: changed cells -> BGRA pixels      │
└───────────────────────────────┘            │ two IOSurfaces per display, swapped        │
                                             │ one window per display, below the icons   │
                                             └───────────────────────────────────────────┘
```

- **The core.** `core/` is a tiny Rust crate that builds termstats' native core
  (`termstats-native`, pinned to tag `v0.12.0`) as a static library. Its C interface,
  `Sources/CTermstatsCore/include/termstats_core.h`, is a verbatim copy of the header in termstats.
  The core samples the machine and draws the dashboard into a grid of cells, reporting which rows
  changed.
- **The renderer.** An own blitter turns changed cells into premultiplied BGRA pixels: braille and
  block elements as rectangles, every other glyph from a cached alpha-mask atlas (box drawing
  stretched onto the cell so lines join). A CoreGraphics renderer measured in the spike cost
  17-31 % of a core; this one about 0.1 %.
- **The windows.** One borderless window per display at `desktopIconWindow - 1`; it shows one of
  two IOSurfaces and swaps them per frame, each with its own blitter shadow so only changed rows
  are written.
- **The ticks.** `TickPolicy` is a pure function from the system state (sleep, lock, session,
  battery, visibility, low power, audio) to a plan: running or not, frame period, how often to
  sample, whether the microphone is wanted. It is unit-tested on its own.

The design and the implementation plan are in [`docs/superpowers/`](docs/superpowers/), the
measurements of the throwaway spike in [`spike/FINDINGS.md`](spike/FINDINGS.md).

## Known limits

The full list is in [`docs/OPEN.md`](docs/OPEN.md).

- Ad-hoc signed and not notarised (see [Installation](#installation)).
- Apple silicon only; macOS 14 or later.
- **Not yet checked by a person:** the menu and the settings window by clicking, unplugging a
  display or changing its scale, "click wallpaper to show desktop", Stage Manager, Mission
  Control, desktop widgets, full-screen spaces, a real sleep/wake and lock/unlock cycle (the pause
  logic was driven with simulated conditions), the microphone views with a real microphone, and
  switching Launch at Login on.
- CI and the release workflow run on GitHub's macOS runners (Xcode 16) since 2026-11-30.

## Development

Always from the repository root, the core first:

```sh
Scripts/build_core.sh     # builds core/target/release/libtermstats_desktop_core.a
swift run DesktopTests    # the test suite (exits non-zero on failure)
swift run Probe           # one dashboard frame as plain text; optional: 160x48 nord
swift run -c release DesktopTests --bench   # blit benchmark, µs per changed cell
```

`swift build` fails at link time if `Scripts/build_core.sh` has not run. The app also runs as a
bare binary (`swift run TermstatsDesktop`, `TSD_LOG=1` logs to stderr); it has no microphone usage
description then and does not open the microphone.

Build against a local termstats checkout instead of the pinned tag:

```sh
TERMSTATS_LOCAL=1 TERMSTATS_LOCAL_PATH=../termstats/native Scripts/build_core.sh
```

### Project layout

```
core/                     Rust wrapper crate (staticlib) around termstats-native
Sources/CTermstatsCore/   the C header (verbatim copy) as a Swift module
Sources/DesktopCore/      testable logic: bridge, settings, tick policy, blitter, audio feed
Sources/TermstatsDesktop/ the app: windows, surfaces, menu, settings window, microphone
Sources/Probe/            prints one frame as text
Tests/DesktopTests/       the test suite (own runner, no XCTest needed)
Scripts/                  build, install, package, settings
```

### Tests

209 tests in `Tests/DesktopTests`, among them golden tests that compare the optimised blitter
pixel for pixel with a plain reference renderer, the tick policy's table, the settings decoder
against garbage, and cross-thread feeding while drawing. New pins are mutation-tested: change the
code, watch the test go red, restore.

Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Releasing

The version lives in `VERSION` (plain SemVer, the only place it is written). Bump it, add a
section to `CHANGELOG.md`, commit, tag `v<VERSION>` and push the tag. The release workflow builds,
tests and publishes `termstats-Desktop-v<VERSION>-macOS-arm64.zip` with its `.sha256`; it refuses a
tag that does not match `VERSION`. `Scripts/package_release.sh v<VERSION>` builds the same zip
locally into `build/release/`.

## Troubleshooting

**Nothing on the desktop.** Check the menu-bar item: is it paused? Then read the log:

```sh
/usr/bin/log show --last 5m --predicate 'subsystem == "io.celox.termstats-desktop"' --info
```

Every plan change is one line (`plan: running=… reason=…`); a pause names its reason.

**"The app can't be opened" / "damaged".** Gatekeeper and the quarantine flag; see
[Installation](#installation).

**The microphone prompt comes after every update.** Ad-hoc signing; create the local signing
identity described under [Signing](#signing-and-the-microphone-permission).

**`swift build` fails with undefined `_ts_*` symbols.** Run `Scripts/build_core.sh` first.

## Support this project

termstats Desktop is free, MIT-licensed, ad-free and telemetry-free. If you like seeing your
Mac's pulse behind your icons, a coffee is always welcome:

<div align="center">

[![Donate with PayPal](https://img.shields.io/badge/PayPal-support%20this%20project-00457C?style=for-the-badge&logo=paypal&logoColor=white)](https://www.paypal.com/donate/?business=martin.pfeffer%40celox.io&item_name=termstats%20Desktop&currency_code=EUR)

</div>

Not in a position to donate? A star, a bug report, or a note about how it behaves on a setup I do
not have (Stage Manager, three displays, an unusual display arrangement) is worth just as much.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE) © 2026 Martin Pfeffer

## Author

**Martin Pfeffer**

- Website: [celox.io](https://celox.io)
- GitHub: [@pepperonas](https://github.com/pepperonas)
