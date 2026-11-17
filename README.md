# termstats-desktop

The [termstats](https://github.com/pepperonas/termstats) system dashboard as the macOS desktop
background. Work in progress: the dashboard runs on the desktop of every display and is set up
from a menu-bar item (Pause/Resume, Settings…, Launch at Login, Quit). The settings window has
five tabs - Views (which dashboard sections, header and footer), Appearance (theme, font size,
opacities, compact, borders), Placement (position, distance from the edge, maximum size,
displays), Performance (update interval, pause) and Audio - and every change applies at once.
The microphone views follow with the audio core. Texts in English and German.

Requires macOS 14+, Apple silicon, Swift 6 and Rust (cargo).

## Build and test

Always from the repository root, the core first:

```sh
Scripts/build_core.sh     # builds core/target/release/libtermstats_desktop_core.a
swift run DesktopTests    # the test suite (homemade runner, exits non-zero on failure)
swift run Probe           # one dashboard frame as plain text; optional: 160x48 nord
```

Run the app as a bare binary for now: `swift run TermstatsDesktop` (`TSD_LOG=1` logs to stderr).

Change settings from a shell (the running app reloads at once):

```sh
Scripts/setting.sh '{"theme":"nord","processes":false,"anchor":"topLeft"}'
Scripts/setting.sh --show
Scripts/setting.sh --reset
```

`swift build` fails at link time if `Scripts/build_core.sh` has not run.

## The core

`core/` is a tiny Rust crate that builds the termstats dashboard core (`termstats-native`,
pinned to one commit in `core/Cargo.toml`) as a static library. Its C interface is
`Sources/CTermstatsCore/include/termstats_core.h`, a verbatim copy of the header in termstats.

To build against a local termstats checkout instead of the pinned commit:

```sh
TERMSTATS_LOCAL=1 TERMSTATS_LOCAL_PATH=../termstats/native Scripts/build_core.sh
```

## License

MIT
