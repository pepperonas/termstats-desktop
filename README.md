# termstats-desktop

The [termstats](https://github.com/pepperonas/termstats) system dashboard as the macOS desktop
background. Work in progress: the dashboard runs on the desktop of every display and is set up
from a menu-bar item (Pause/Resume, Settings…, Launch at Login, Quit). The settings window has
five tabs - Views (which dashboard sections, header and footer), Appearance (theme, font size,
opacities, compact, borders), Placement (position, distance from the edge, maximum size,
displays), Performance (update interval, audio frame rate, pause) and Audio (input device) - and
every change applies at once. Texts in English and German.

The microphone views - equalizer, level (dB) and tempo (BPM) - sit to the right of the dashboard
from 190 grid columns, below it on narrower grids. They use the microphone while one of them is
on (the orange indicator in the menu bar shows it); the sound is analysed on the Mac and never
stored or sent. Without permission or without an input device the panels say so and the
dashboard keeps running. With all views on both displays at the default 20 frames per second the
app used about 2.5 % of one core (measured with a generated signal; equalizer alone about 2.4 %).
As a bare binary (`swift run`) the app has no microphone usage
description and does not open the microphone; it needs the app bundle for that.

Requires macOS 14+, Apple silicon, Swift 6 and Rust (cargo).

## Build and test

Always from the repository root, the core first:

```sh
Scripts/build_core.sh     # builds core/target/release/libtermstats_desktop_core.a
swift run DesktopTests    # the test suite (homemade runner, exits non-zero on failure)
swift run Probe           # one dashboard frame as plain text; optional: 160x48 nord
```

Run the app as a bare binary for now: `swift run TermstatsDesktop` (`TSD_LOG=1` logs to stderr).
`TSD_LOG=1 TSD_FAKE_AUDIO=126` feeds a generated 126 BPM signal into the audio views instead of
the microphone (no sound is played, no permission asked).

Change settings from a shell (the running app reloads at once):

```sh
Scripts/setting.sh '{"theme":"nord","processes":false,"anchor":"topLeft"}'
Scripts/setting.sh --show
Scripts/setting.sh --reset
```

`swift build` fails at link time if `Scripts/build_core.sh` has not run.

## The core

`core/` is a tiny Rust crate that builds the termstats dashboard core (`termstats-native`,
pinned to the tag v0.12.0 in `core/Cargo.toml`) as a static library. Its C interface is
`Sources/CTermstatsCore/include/termstats_core.h`, a verbatim copy of the header in termstats.

To build against a local termstats checkout instead of the pinned commit:

```sh
TERMSTATS_LOCAL=1 TERMSTATS_LOCAL_PATH=../termstats/native Scripts/build_core.sh
```

## License

MIT
