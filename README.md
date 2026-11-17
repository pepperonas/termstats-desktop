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

From a release:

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
- **Appearance**: theme (the termstats themes), font size (automatic or 9-32 pt), background and
  content opacity, compact, borders.
- **Placement**: position (nine anchors), distance from the edge, maximum columns and rows,
  which displays.
- **Performance**: update interval (0.5-60 s), audio frame rate (10-60, default 20), pause,
  pause on battery, pause while the desktop is covered.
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

Measured on a MacBook Pro with two displays, release build, all dashboard views, 2 s interval:

| what | CPU (share of one core) | memory (phys_footprint) |
|---|---|---|
| dashboard, 149x44 grid at 16 pt | 0.2-0.3 % | about 60 MB |
| dashboard + equalizer + level + tempo, 20 fps | 2.5 % | 63-67 MB |
| equalizer alone, 20 fps | 2.4 % | 63-67 MB |
| paused (display asleep, locked) | 0.00 s over 60 s | - |
| installed app 0.1.0, dashboard, 300 s, load average 12-75 | 0.80 % | 65 MB |

The two dashboard rows differ: the first was measured on the bare binary at load 35-45, the
second on the installed app under heavier load; the difference has not been investigated yet.
The microphone figures were measured with a generated test signal fed through the same path as
the microphone; the installed app with a real microphone has not been measured yet.

## Microphone and privacy

The microphone is opened only while one of the three audio views is switched on and the
dashboard runs; with all audio views off (the default) the app does not touch the microphone and
does not ask for permission. While it listens, macOS shows the orange indicator in the menu bar.
The sound is analysed on this Mac into level, tempo and spectrum - it is never recorded, stored
or sent anywhere. Without permission or without an input device the audio panels say so and the
dashboard keeps running.

The first time an audio view is switched on in the installed app, macOS asks for microphone
access (the text comes from the app: "termstats Desktop shows level, tempo and spectrum of the
sound around your Mac…"). If you deny it, the panels show "microphone access is off"; allow it
later under System Settings > Privacy & Security > Microphone.

## Known limits and what has not been checked yet

- Ad-hoc signed and not notarised (see above).
- Apple silicon only; macOS 14 or later.
- Checked by a person so far: nothing beyond the dashboard on two displays. **Not checked yet**:
  clicking the wallpaper to reveal the desktop (Sonoma's "click wallpaper to show desktop"),
  Stage Manager, Mission Control, desktop widgets, full-screen spaces, a real sleep/wake and
  lock/unlock cycle (the pause logic was driven with simulated conditions), and the microphone
  views with a real microphone (permission prompt, device choice, unplugging).
- Launch at Login uses `SMAppService.mainApp`; switching it on from the installed app has not
  been tried yet.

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

The version lives in `VERSION`. A tag `v<VERSION>` builds, tests and publishes
`termstats-Desktop-v<VERSION>-macOS-arm64.zip` with its `.sha256` (GitHub Actions);
`Scripts/package_release.sh v<VERSION>` does the same locally into `build/release/`.

## License

MIT
