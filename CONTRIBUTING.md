# Contributing

Issues and pull requests are welcome.

- **Bugs:** say which Mac and macOS version, how many displays (and their scale), which settings
  you changed, and paste the log of the last minutes:
  `/usr/bin/log show --last 5m --predicate 'subsystem == "io.celox.termstats-desktop"' --info`.
  Setups the author does not have (Stage Manager, three or more displays, unusual arrangements)
  are especially useful.
- **Code:** `Scripts/build_core.sh && swift run DesktopTests` must pass. New behaviour comes with a
  test that fails without it - mutate the code once and watch the test go red. Every user-visible
  text goes into `Sources/DesktopCore/L10n.swift` in English **and** German (a test checks both).
- **The core:** the dashboard itself (what is measured, how it is drawn, themes) lives in
  [termstats](https://github.com/pepperonas/termstats); changes there go to that repository.
  `Sources/CTermstatsCore/include/termstats_core.h` is a verbatim copy and is never edited here.
- **Scope:** no telemetry, no network access, no synthetic keystrokes or mouse events, the
  microphone only on request. That is not negotiable.

By contributing you agree that your contribution is licensed under the [MIT License](LICENSE).
