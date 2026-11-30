# Changelog

All notable changes to termstats Desktop are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this
project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

While the version is below 1.0.0, a **minor** bump (`0.x.0`) may contain breaking changes
and a **patch** bump (`0.1.x`) never does.

## [Unreleased]

### Added
- MIT license, contributing notes and this changelog; the repository is public and the
  v0.1.0 release (zip + SHA-256) is published.

### Changed
- README (English and German) reorganised: features, usage, pausing, how it works,
  troubleshooting, support.

## [0.1.0] - 2026-11-17

First version.

### Added
- **The termstats dashboard as the desktop background** on every display (or a chosen few),
  one window per display just above the wallpaper and below Finder's icons. Drawn by the Rust
  core of termstats (`termstats-native`, tag `v0.12.0`) through its C interface.
- **Own renderer**: changed cells only, glyph alpha masks, two IOSurfaces per display swapped
  per frame.
- **Menu-bar item**: Pause/Resume, Settings…, Launch at Login, version, Quit.
- **Settings window** with five tabs (Views, Appearance, Placement, Performance, Audio), in
  English and German; every change applies at once. Settings are one JSON blob, changeable
  from a shell with `Scripts/setting.sh`.
- **Automatic pauses** on display sleep, screen lock, session switch, optionally on battery or
  while the desktop is covered; a fresh baseline sample after every pause; half the rate in
  Low Power Mode.
- **Microphone views** (equalizer, level, tempo), off by default; the microphone is opened only
  while one of them is on, nothing is recorded or sent.
- **Wired drawing memory** while running (setting "Keep the drawing memory resident").
- App bundle, install and release scripts; CI and release workflows.

[Unreleased]: https://github.com/pepperonas/termstats-desktop/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/pepperonas/termstats-desktop/releases/tag/v0.1.0
