# termstats Desktop

The [termstats](https://github.com/pepperonas/termstats) system dashboard as the macOS desktop
background: CPU per core, memory, network, disks, live charts and the busiest processes, drawn
below your desktop icons on every display and updated every two seconds. Optional microphone
views add an equalizer, the sound level and the tempo.

[Deutsch](README.de.md)

![termstats Desktop on a MacBook display (process list cropped)](docs/images/desktop.png)

It is a menu-bar app (no Dock icon). The item in the menu bar has Pause/Resume, Settings…,
Launch at Login, the version and Quit. Everything else is in the settings window, and every
change applies at once.

Requires macOS 14 or later on Apple silicon.

## Install

**No release has been published yet: the workflows have never run on GitHub (Actions billing for
this private repository) - build from source (below).** Once a release exists:

1. Download `termstats-Desktop-vX.Y.Z-macOS-arm64.zip` from the
   [releases](https://github.com/pepperonas/termstats-desktop/releases) (and, if you like, check
   it against the `.sha256` next to it: `shasum -a 256 -c termstats-Desktop-*.zip.sha256`).
2. Unzip it and move `termstats Desktop.app` to `/Applications`.
3. The app is signed ad-hoc, not notarised, so Gatekeeper refuses a downloaded copy. Either
   remove the quarantine flag once (`xattr -dr com.apple.quarantine "/Applications/termstats Desktop.app"`)
   or Control-click the app in Finder, choose Open and confirm.

The dashboard appears on the desktop; quit it from its menu-bar item. "Launch at Login" in the
same menu starts it with every login (macOS may ask you to allow it under System Settings >
General > Login Items).

From source (needs Swift 6 / Xcode 16 or later and Rust with cargo):

```sh
Scripts/build_app.sh release      # Rust core, swift build, bundle, sign -> build/termstats Desktop.app
Scripts/install_app.sh            # stops a running copy, copies to /Applications, starts it
```

`install_app.sh` uses `/Applications`, or `~/Applications` when `/Applications` is not writable.
It never switches Launch at Login on.

### Signing and the microphone permission

Builds are signed ad-hoc (`codesign --sign -`). macOS identifies an ad-hoc app by its hash, so
**after every rebuild it asks for the microphone permission again** (only relevant if you use
the microphone views). To avoid that, create a stable self-signed identity once:

1. Open Keychain Access > Certificate Assistant > Create a Certificate…
2. Name `termstats-desktop-local`, Identity Type "Self Signed Root", Certificate Type "Code Signing".

`Scripts/install_app.sh` uses that identity when the keychain has one (`SIGN_IDENTITY=<name>`
overrides it for both scripts). The first signing with it may ask for keychain access.

## Settings

Five tabs, in English or German (following the system language):

- **Views**: CPU, memory, network, disk, charts, processes; header, clock, version, brand; the
  microphone views (equalizer, level, tempo).
- **Appearance**: theme (the termstats themes), font size (automatic, or 9-32 pt in the window; `Scripts/setting.sh` accepts 8-32), background and
  content opacity, compact, borders.
- **Placement**: position (nine anchors), distance from the edge, maximum columns and rows,
  which displays.
- **Performance**: update interval (0.5-60 s), audio frame rate (10-60, default 20), pause,
  pause on battery, pause while the desktop is covered, keep the drawing memory resident
  (see "Resource use").
- **Audio**: input device (system default or a specific microphone).

The settings are one JSON blob in the defaults domain `io.celox.termstats-desktop`. They can be
changed from a shell as well; the running app re-reads them at once:

```sh
Scripts/setting.sh '{"theme":"nord","processes":false,"anchor":"topLeft"}'
Scripts/setting.sh --show
Scripts/setting.sh --reset
```

The dashboard pauses by itself while the display sleeps, the screen is locked, another user is
switched in, or (if chosen) on battery or while every window is covered; after a pause it starts
with a fresh baseline so rates do not spike.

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

What it costs: about half is the termstats core reading the machine (mostly the process list,
once per sample), a quarter writing the changed pixels. An earlier build used 0.8 % at the same
settings: on a Mac under memory pressure, the picture's memory was paged out between updates and
every write faulted it back in. The app now keeps that memory resident ("wired") while the
dashboard runs and releases it when it pauses.

That memory is not small. Each display has two drawing surfaces of the grid's pixel size, so the
wired amount is **2 surfaces x grid width x grid height x 4 bytes per display**. On the machine
measured above: Retina 2980x1672 px -> 2 x 19.9 MB, external 1490x836 px -> 2 x 5.0 MB (computed
with the formula; macOS rounds each surface up to whole pages, 20.1 and 5.0 MB as allocated),
together **about 50 MB** - most of the app's 66 MB footprint, pinned whenever the display is on. Wired pages
cannot be compressed or swapped, so the trade-off is: fewer page faults and less CPU for this app,
about 50 MB taken out of the memory the system can reclaim for everything else. Settings >
Performance > "Keep the drawing memory resident (less CPU, pins that memory)" (on by default)
switches it off; the memory is then pageable again and, under memory pressure, the CPU figure
above rises towards the 0.8 % of the earlier build.

The microphone figures were measured with a generated test signal fed through the same path as
the microphone (no sound involved); the installed app with a real microphone has not been
measured yet. The audio frame rate stays at 20 by default: at 30 the equalizer costs more than 3 %
of a core.

## Microphone and privacy

The microphone is opened only while one of the three audio views is switched on and the
dashboard runs (and the audio views redraw at the audio frame rate only while sound actually
arrives - without permission or device they update with the dashboard interval); with all audio views off (the default) the app does not touch the microphone and
does not ask for permission. While it listens, macOS shows the orange indicator in the menu bar.
The sound is analysed on this Mac into level, tempo and spectrum - it is never recorded, stored
or sent anywhere. Without permission or without an input device the audio panels say so and the
dashboard keeps running.

The first time an audio view is switched on in the installed app, macOS asks for microphone
access (the text comes from the app: "termstats Desktop shows level, tempo and spectrum of the
sound around your Mac…"). If you deny it, the panels show "microphone access is off"; allow it
later under System Settings > Privacy & Security > Microphone - the app notices the next time
its menu or settings window is opened, or after an unlock.

## Known limits and what has not been checked yet

The full list of open items, including what the reviews set aside, is in [`docs/OPEN.md`](docs/OPEN.md).

- Ad-hoc signed and not notarised (see above).
- Apple silicon only; macOS 14 or later.
- Nothing has been checked by a person yet. The agent that built the app looked at window
  captures only (the dashboard on two displays, the Audio tab of the settings window); it never
  clicked anything. **Not checked yet**: the menu-bar menu and the settings window used by
  clicking (every item, every control), unplugging a display or changing its resolution or
  scale, clicking the wallpaper to reveal the desktop (Sonoma's "click wallpaper to show
  desktop"), Stage Manager, Mission Control, desktop widgets, full-screen spaces, a real
  sleep/wake and lock/unlock cycle (the pause logic was driven with simulated conditions), and
  the microphone views with a real microphone (permission prompt, granting access later, device
  choice, unplugging).
- Switching Launch at Login on: it uses `SMAppService.mainApp`, and from the installed app it has
  not been tried yet (before registering, the status reads "not found").
- The CI and release workflows on a GitHub runner (Xcode 16): they have never run, so whether the
  code compiles with Xcode 16's Swift is unchecked (built here with Swift 6.4).

## Build and test

Always from the repository root, the core first:

```sh
Scripts/build_core.sh     # builds core/target/release/libtermstats_desktop_core.a
swift run DesktopTests    # the test suite (exits non-zero on failure)
swift run Probe           # one dashboard frame as plain text; optional: 160x48 nord
```

`swift build` fails at link time if `Scripts/build_core.sh` has not run. The app also runs as a
bare binary (`swift run TermstatsDesktop`, `TSD_LOG=1` logs to stderr); it has no microphone usage
description then and does not open the microphone.

The core: `core/` is a tiny Rust crate that builds the termstats dashboard core
(`termstats-native`, pinned to the tag v0.12.0 in `core/Cargo.toml`) as a static library; its C
interface is `Sources/CTermstatsCore/include/termstats_core.h`, a verbatim copy of the header in
termstats. Build against a local termstats checkout instead:

```sh
TERMSTATS_LOCAL=1 TERMSTATS_LOCAL_PATH=../termstats/native Scripts/build_core.sh
```

## Releases

The version lives in `VERSION`. A tag `v<VERSION>` is meant to build, test and publish
`termstats-Desktop-v<VERSION>-macOS-arm64.zip` with its `.sha256` (GitHub Actions,
`.github/workflows/release.yml`). **No release has been published yet; the workflows have never
run on GitHub (billing) - build from source.** `Scripts/package_release.sh v<VERSION>` builds the
same zip locally into `build/release/`.

## License

MIT
