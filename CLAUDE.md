# CLAUDE.md

Guidance for Claude Code in this repository.

## What this is

termstats-desktop draws the termstats dashboard (github.com/pepperonas/termstats) as the macOS
desktop background. The dashboard is sampled and rendered into a cell grid by the Rust core
`termstats-native` through a C ABI; this repo is the Swift side (SwiftPM only, no Xcode project,
Swift 6 language mode, macOS 14+, arm64). Public repo `pepperonas/termstats-desktop` (MIT, since 2026-11-30).
Design and plan: `docs/superpowers/{specs,plans}/`; open items: `docs/OPEN.md`.

Status (all nine tasks done, v0.1.0): the dashboard runs on the desktop of every (chosen) display,
configurable through a menu-bar item and a settings window; changes apply live; a tick policy
pauses it on display sleep, lock, session switch, battery (opt-in) and invisible windows. The
microphone screens (equalizer, level, tempo) run from the audio core (ABI 2). Shipped as
`termstats Desktop.app` (bundle id `io.celox.termstats-desktop`, ad-hoc signed), installed on
this Mac in `/Applications` and left running with default settings since 2026-11-17.

**Where things stand (2026-11-17, after the final review):** 209 tests (`swift run DesktopTests`),
core pinned to termstats `v0.12.0` (ABI 2), tag `v0.1.0` on main. **Read `docs/OPEN.md` before
changing anything**: CI and the release workflow have never run (GitHub billing refuses the jobs on
this private repo), nothing was checked by a person (menu, settings window, display changes, real
sleep/lock, Stage Manager and friends), and the real microphone path has never run - only a
generated signal through the same feed. Measured: dashboard 0.46 % of a core installed (0.00 s
per minute while paused), audio views 2.3-3.7 %, 66 MB of which ~50 MB wired. The build's working
notes (`.superpowers/`) were deleted after the final review; the review ledger's open and deferred
items live in `docs/OPEN.md`, the history is in git.

## Layout

```
core/                      Rust wrapper crate termstats-desktop-core (staticlib):
  Cargo.toml               termstats-native pinned by tag v0.12.0; profile panic=unwind, lto, strip=debuginfo
  Cargo.lock               COMMITTED - the pin is only real with it
  src/lib.rs               pub use termstats_native::ffi::*;
Scripts/build_core.sh      builds core/target/release/libtermstats_desktop_core.a
Scripts/build_app.sh       [release|debug] core -> swift build -> build/termstats Desktop.app -> codesign -> verify
Scripts/install_app.sh     pkill -x, copy to /Applications (~/Applications), re-sign, open -g
Scripts/package_release.sh v<VERSION> -> build/release/termstats-Desktop-<tag>-macOS-arm64.zip + .sha256
Scripts/make_icon.swift    draws Resources/AppIcon.icns' pngs (meter bars in the default ramp); the .icns is committed
VERSION                    the app version (plain semver, one line) - the ONLY place it is written
.github/workflows/         ci.yml (push/PR on main), release.yml (tag v*): macos-15, newest Xcode 16
docs/images/desktop.png    README picture (real capture, process list cropped off - private names)
Sources/CTermstatsCore/    C module: include/termstats_core.h (VERBATIM copy), module.modulemap, dummy.c
Sources/DesktopCore/       CoreBridge.swift: CoreOptions, GridCell, GridFrame, CoreBridge
                           Settings (one Codable blob, Anchor + placement maths), SettingsStore
                           (the single source of truth), L10n (EN/DE table)
                           TickPolicy (pure: conditions -> plan: running, frame period, sample stride, mic)
                           TickMachine (the ticker's state machine, injected TickScheduler), VisibilityClock,
                           SystemState (display/session/lock with re-reads), PresentBook (two-surface bookkeeping)
                           GridMetrics (font size -> whole-pixel cell, fit), GlyphAtlas (alpha masks),
                           Blitter (GridFrame -> BGRA premultiplied pixels, changed cells only)
                           Audio.swift: Downmix, AudioFeed (the audio thread's handle, HOLDS the bridge),
                           BeatSignal (debug/test signal), MicrophoneDecision (pure permission logic);
                           AudioDevices (CoreAudio input list, uid -> device, default input)
                           AppSupport.swift: RestartBudget, Settings.defaultsChoice, InputDeviceChoice, AppVersion
                           MemoryWiring (mlock/munlock of the surfaces' pages while running, injectable)
Sources/TermstatsDesktop/  the app: main, AppDelegate (gathers conditions, evaluates the policy, applies settings),
                           Ticker (thin shell: main-queue scheduler, clock, CPU time, log), PowerState
                           (system notifications -> conditions, debug overrides), Microphone (AVAudioEngine
                           tap or the debug signal -> AudioFeed; permission; device; stop() synchronous),
                           WallpaperController (windows, apply), SurfaceLayer (two IOSurfaces + one
                           Blitter each), StatusItemController (menu), SettingsWindowController
                           (five tabs, plain AppKit); Resources/Info.plist (+ de.lproj/InfoPlist.strings,
                           NSMicrophoneUsageDescription EN/DE) and AppIcon.icns are excluded from the
                           target - build_app.sh copies them into the bundle. Info.plist's versions are
                           0.0.0 placeholders; build_app.sh writes VERSION into both.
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

Blit benchmark (never fails, prints µs per cell on real dashboard frames, four size/scale pairs):
`swift run -c release DesktopTests --bench` (`BENCH_REPS=400` for a longer run to `sample`).
A debug build is ~30x slower - only release figures count.

New test suite: add `FooTests.swift` with `@MainActor enum FooTests { static func run() }` and
call it from `Tests/DesktopTests/main.swift`. Mutation-test new pins (change the code, watch
the test go red, restore) - a test never seen failing is no guarantee.

## App bundle, install, release

```sh
Scripts/build_app.sh release            # -> build/termstats Desktop.app (SIGN_IDENTITY overrides "-")
Scripts/install_app.sh                  # stop running copy, install, re-sign, open -g
Scripts/package_release.sh v$(cat VERSION)
```

- Version bump: edit `VERSION`, commit, tag `v<VERSION>`, push the tag. `package_release.sh` and
  release.yml refuse a tag that is not `v` + VERSION; `AppSupportTests` requires VERSION to be one
  line of plain semver. The menu shows `AppVersion.line` (app + `CoreBridge.version`).
- Signing: ad-hoc by default; `install_app.sh` uses `$SIGN_IDENTITY`, else a keychain identity
  `termstats-desktop-local` if `security find-identity -v -p codesigning` lists one, else ad-hoc.
  Never create keychain identities from a script (interactive prompts). Ad-hoc = new TCC identity
  on every rebuild -> the microphone prompt comes again. `spctl --assess` rejects the app (expected,
  not notarised); hardened runtime is off.
- Stopping a running copy: `pkill -x TermstatsDesktop` - never `osascript … quit` (synthetic event).
  ⚠️ `pkill -x` hits the INSTALLED copy too: for a second, debug instance kill by PID.
- Starting: `open -g` (background, no activation). Launch at Login is never switched on by a script.
- Settings domain inside the bundle: `UserDefaults(suiteName:)` with the own bundle id is refused
  ("does not make sense"), so `Settings.store` uses `.standard` when `Bundle.main.bundleIdentifier ==
  Settings.domain`, the suite otherwise (`Settings.defaultsChoice`, tested). Same plist file both
  ways - `Scripts/setting.sh` reaches the installed app (checked: reload + 13112-cell redraw).
- Launch log (category ticker): `launch: termstats Desktop 0.1.0 · core 0.12.0, bundle …`,
  `settings: read from standard defaults (bundle id …)`, `launch at login: <SMAppService status>`.
  ⚠️ Seen from /Applications, never registered: `not found` (not `not registered`). Whether
  `register()` works with the ad-hoc signature has not been tried.
- Read the log: `/usr/bin/log show --last 2m --predicate 'subsystem == "io.celox.termstats-desktop"' --info`
  (zsh has a builtin `log`; use the full path).
- ⚠️ CI/release on GitHub Actions: this repo is PRIVATE, macOS minutes are billed, and on
  2026-11-17 every job was refused before starting ("recent account payments have failed or your
  spending limit needs to be increased"). The workflows have therefore never run; once billing is
  fixed, `gh run rerun <id>` (or push again). Locally the same steps pass (build_core, DesktopTests,
  build_app, package_release). Local Swift is 6.4 (CLT only, no Xcode); the runner's Xcode 16 Swift
  (6.0/6.1) has not compiled this code yet - a scan found no newer syntax, but that is no proof.

## The core pin

- `core/Cargo.toml`: `termstats-native = { git = "https://github.com/pepperonas/termstats", tag = "v0.12.0" }`
  (tag commit 7bc1053, `TS_ABI` 2: audio views, `ts_draw` regions, `ts_feed_audio`, `ts_audio_state`).
  `build_core.sh` builds with `--locked`.
- `TERMSTATS_LOCAL=1` builds against a local checkout via `--config patch…path=…` and without
  `--locked`; `TERMSTATS_LOCAL_PATH` names its `native/` dir (default `../termstats/native`,
  relative to the repo root). ⚠️ A patched build rewrites `core/Cargo.lock` without the git
  source - the script restores the committed lockfile on exit; never commit a lockfile from a
  local build.
- Moving the pin: change `tag`/`rev`, `cargo update -p termstats-native --manifest-path core/Cargo.toml`,
  copy the header again verbatim, run the tests (one compares `ts_abi_version()` with `TS_ABI`).
- The static archive carries no link dependencies: DesktopCore links IOKit and CoreFoundation
  explicitly. Check the exported symbols with `nm -g core/target/release/libtermstats_desktop_core.a | grep ' T _ts_'` (eleven;
  Apple's nm prints "Unknown attribute kind" errors for Rust's compiler_builtins objects - harmless).

## Bridge rules

- `GridFrame.cells` points into the core and is valid only until the next call on the same
  `CoreBridge` (or its release): copy, never keep.
- A `CoreBridge` is not thread-safe: one thread at a time - except `feed`, which any thread may
  call while another draws (the core copies into a guarded 2 s ring). ⚠️ No feed may run or follow
  `ts_free`: the audio thread only ever gets an `AudioFeed`, which holds the bridge strongly; the
  bridge is freed only after the last feed is released (see "Microphone").
- `draw(..., regions:)`: `.dashboard`, `.audio`, `.all`; a region not asked for keeps its cells, a
  new size or options draw both. `setAudioState(.noPermission / .noDevice)`: the audio panels show
  the core's own explanation and `---`, the dashboard draws on.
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
  in the defaults domain `io.celox.termstats-desktop` (`Settings.store`: `.standard` inside the
  bundle, whose id is that domain; `UserDefaults(suiteName:)` for the bare binary). Every field decodes
  on its own: absent OR of the wrong type = that field's default; garbage = all defaults; numbers
  are clamped (`clamped()`: interval 0.5...60, audioFPS 10...60, opacities 0...1, columns 40...1000,
  rows 8...500, inset 0...400, font 8...32 pt); an unknown anchor is `.center`.
  ⚠️ Because of the `try?` per field, `decode` and `decodeIfPresent` behave alike there (an
  equivalent mutant) - the pin that matters is "strict decoding goes red".
- `coreOptions`: views bits 1...256 incl. the three audio bits (ABI 2 draws them);
  `coreOptions(interval:)` carries the plan's EFFECTIVE interval (doubled on low power) so chart
  titles/axes match; `WallpaperController` sends options only when they changed (`CoreOptionsSync`,
  started with the options the bridge was created with) - `ts_set_options` marks every row dirty;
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
  anchor, inset, max columns/rows, displays), redraws without sampling, then re-evaluates the
  tick policy (see "Ticks and pauses"). ⚠️ The core reads `loadavg()` at draw time, so a redraw
  while paused can show a new load average - the timer is stopped all the same.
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
- The audio views, audio fps and input device are live since Task 8 (note under the switches:
  "Uses the microphone. The orange indicator..."). Input device popup: "System default" + the inputs
  connected when the window was built (`AudioDevices.inputs()`); a stored uid that is not connected
  is listed by its uid and the microphone falls back to the default input (logged).
- Launch at Login uses `SMAppService.mainApp`; as a bare binary the item is disabled with
  "(needs the installed app)" and `register()` is never called.
- The defaults domain: see "App bundle" (`.standard` inside the bundle, the suite outside).
- `L10n`: EN/DE table, German when the first preferred language starts with "de"
  (`-AppleLanguages '(de)'` to try); a test requires every key in both languages.

## Ticks and pauses (Task 7)

`TickPolicy.plan(conditions, invisibleFor:)` (DesktopCore, pure; `invisibleFor` = seconds the
windows have been reported invisible, the app keeps that clock). First matching row wins and is
the `reason`:

| condition | plan |
|---|---|
| `userPaused` (settings.paused) | stopped, `paused` |
| `displayAsleep` | stopped, `display asleep` |
| `!sessionActive` (another user switched in) | stopped, `session inactive` |
| `screenLocked` | stopped, `locked` |
| `pauseOnBattery && onBattery` | stopped, `on battery` |
| `pauseWhenHidden && visibilityKnown && !anyWindowVisible` for >= 10 s (`invisibleGrace`) | stopped, `not visible` |
| otherwise | running, `ok` |

Cadence (settings clamped first): no audio view, OR an audio view while `audioLive` is false (the
microphone / debug signal delivers nothing: no permission, no device, bare binary) -> frame =
interval, sampleEvery 1, microphone still wanted; an audio view with sound arriving -> frame = 1/audioFPS, sampleEvery = round(interval * fps) (>= 5
through the clamps); low power -> interval x2, fps / 2 but never below 10. `microphone =
running && audio view` opens/closes `Microphone` after every evaluation. A frame that samples
draws `.all`; a frame between samples draws only `.audio` (`TickMachine.regions(sampling:)`) - the
dashboard's numbers did not change, its cells stay. Resume's forced frame and redraws draw `.all`.

The "not visible" rule (fix round 1, after review): a wrong "not visible" report used to stop the
wallpaper for good. Now (a) it applies only after `.visible` was observed at least once since the
windows were (re)built (`VisibilityClock.sawVisible` -> `Conditions.visibilityKnown`); (b) occlusion
is re-read on every evaluation, and evaluations run on space change, wake, session active, unlock
and after every rebuild; (c) the setting `pauseWhenHidden` (default on, Performance tab) switches
the rule off. The invisibility clock counts only while no other stop reason holds, so the 10 s
grace after a wake/unlock is real. `TickPolicy.blocked(c)` = the stop reason other than visibility.
`Plan.mayRedraw`: a one-off redraw (settings change, rebuild) happens while running, or stopped for
`paused` / `on battery` / `not visible` - never while `display asleep` / `locked` / `session
inactive` (resume blits in full), and never during a resume wait (its baseline spans the pause).
`AppDelegate.apply` evaluates first, then redraws (logged: `redraw: N cells` / `redraw skipped: <why>`).
Occlusion as macOS reports it is logged on change (`occlusion: visible|not visible`). Seen so far only
with the screen locked and asleep: `not visible`. ⚠️ Open: whether a normally used desktop reports
`.visible` for these windows at all - if it never does, the rule simply never applies (by design).

- `TickMachine` (DesktopCore, unit-tested with a fake scheduler; `Ticker` is its shell): one
  `DispatchSourceTimer` on the main queue, leeway 10 % of the frame period,
  re-armed only when running/frame/sampleEvery change (a new reason alone does nothing). Stop =
  cancel (windows keep their last frame). Resume after a stop: one `sample` WITHOUT drawing (new
  baseline - the core averages rates over the gap since the previous sample, pinned by its test
  `a_gap_of_an_hour_gives_no_rate_spike`: no spike, but a frame right after a pause would show
  the pause's average), one sample period later sample + draw with a FORCED full blit
  (`SurfaceLayer.present(force:)` via `PresentBook`: the surface written now is redrawn in full
  AND the other surface's next write too - its blitter shadow alone could skip cells; a FRESH book,
  i.e. new windows after a rebuild, starts the same way: every row pending, both surfaces forced -
  the shared core's dirty rows only describe its own last frame. Two independent safeguards: the
  book's contract and the blitters' unprimed-first-blit rule; the rebuild-path test fails only
  when both are removed), then the
  timer. The launch path primes, draws once after 0.5 s (even when paused) and arms the timer
  without a baseline.
- Rebuild (screens changed, geometry setting): the controller drops all old windows before it
  opens new ones, and `draw` only iterates current displays - a removed display's surface is
  never written again. The new windows get a frame at once (redraw, also while paused); resume
  forces a full blit anyway (seen: 23084 cells = 199x58x2 after a font change during a pause).
- Conditions (`PowerState`, notifications only, no polling): `NSWorkspace.screensDidSleep/Wake`,
  `sessionDidResignActive/BecomeActive`, `activeSpaceDidChange`; distributed
  `com.apple.screenIsLocked/Unlocked`. `SystemState`: a stop edge sets its field; wake, session
  active, unlock and space change re-read ALL three (`CGDisplayIsAsleep(main)`,
  `CGSessionCopyCurrentDictionary`), the event's own field keeping the edge's value - a missed
  `screenIsUnlocked`/`screensDidWake`/`sessionDidBecomeActive` heals at the next such event;
  `NSProcessInfoPowerStateDidChange` (low power); `IOPSNotificationCreateRunLoopSource` (the
  source is read with `IOPSCopyPowerSourcesInfo` only when it fires); `NSWindow.didChangeOcclusionState`
  for our windows (WallpaperController). At launch: lock from `CGSessionCopyCurrentDictionary()`
  `CGSSessionScreenIsLocked` (present only while locked), session from `kCGSSessionOnConsoleKey`,
  display from `CGDisplayIsAsleep(main)`. While invisible within the grace period a one-shot
  re-evaluation is scheduled for when it ends (measured 10.55 s).
- Log: every plan change one line, category `ticker`:
  `plan: running=<bool> frame=<s> sampleEvery=<n> mic=<bool> reason=<why>`, plus
  `paused: <why>`, `resumed: baseline sample ...`, `resume: sample + forced full blit, N cells`.
- Debug hook (only with `TSD_LOG=1`): `TSD_FAKE_CONDITIONS='<json>'` at launch, and the distributed
  notification `io.celox.termstats-desktop.debug-conditions` whose OBJECT is a JSON string
  (`{"displayAsleep":false,"screenLocked":false,"anyWindowVisible":true}`; keys displayAsleep,
  sessionActive, screenLocked, onBattery, lowPower, anyWindowVisible, visibilityKnown; each post replaces the
  overrides, `{}` clears). Post it with JXA
  `$.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately(name, $('<json>'), $(), true)`.
  This drives the real Ticker through pause/resume without `pmset`, locking or waking the Mac.
- Measured 2026-11-17 (release, both displays, `ps -o cputime=` deltas, load ~40): really
  paused (display asleep + locked) 0.00 s over 60 s; running at 2 s, 149x44 @16 pt 0.19 s / 60 s
  = 0.32 %, 199x58 @12 pt 0.11 s / 60 s = 0.18 %; equalizer cadence (30 fps, ABI 1 draws only,
  mostly unchanged frames) 0.28 s / 30 s = 0.93 % of a core.

## Final review wave (2026-11-17)

- `audioLive` (Conditions): `Microphone.isLive` = engine or debug signal running. The microphone
  reports a change through `onLiveChange` (async on main, never re-entrant) and the AppDelegate
  re-evaluates: an audio view with no sound arriving draws at the dashboard interval, the
  microphone stays wanted (so it can start and report back). Log `microphone: live|not live`.
  Not done, on purpose: slowing down while the analyser hears no music - no `ts_*` call reports
  it, and a Swift-side heuristic was ruled out (core unchanged).
- Permission granted later: `Microphone.recheckPermission()` - one `AVCaptureDevice.authorizationStatus`
  read, start when `MicrophoneDecision.recheck(active:lastShown:permission:)` (wanted, panels last
  told `.noPermission`, now authorized). Called when the status menu opens (`menuNeedsUpdate`),
  when the settings window opens, on `PowerState.onChange` (unlock, session active, wake, ...) and
  on `NSApplication.didBecomeActive`. No timer. Never touched without a usage description.
- Screen notifications: `ScreenSignature` (ids, frames, visible frames, scales of the SELECTED
  screens, in order) is kept from the last rebuild; an unchanged signature skips the rebuild
  (log `screens changed: the selected screens are the same, no rebuild`).
- `CoreBridge.sample`/`draw` log their first failure once per kind (`OnceLog`, Logger category
  `core`), so a frozen wallpaper leaves an explanation.
- release.yml: `gh release create "$GITHUB_REF_NAME" … --generate-notes --verify-tag` with
  `GH_TOKEN: ${{ github.token }}` (no third-party action).
- Settings label no longer carries a number; the README keeps the formula and the figures
  (computed 2 x 19.9 + 2 x 5.0 MB; allocated, page-rounded `allocationSize` 2 x 20.1 + 2 x 5.0 MB).

## Microphone (Task 8)

- `Microphone` (app): `set(wanted:deviceUID:)` after every plan; idempotent - already in the wanted
  state = nothing, so a failure is not retried in a loop (retried on: views toggled, device changed,
  the permission answer, `AVAudioEngineConfigurationChange`). Real path: `AVAudioEngine.inputNode`
  (device via `kAudioOutputUnitProperty_CurrentDevice` when one is chosen), format with 0 channels or
  0 Hz -> `.noDevice`, tap 1024 frames -> `AudioFeed.push` -> `Downmix.mono` (mean of channels, scratch
  only grows) -> `bridge.feed`.
- Permission: `MicrophoneDecision.decide(permission, hasDevice, hasUsageString, alreadyAsked)` (pure,
  tested). No usage string -> `.noPermission` and NOTHING audio is touched (not even the TCC status);
  logged `microphone: no usage description (not running from the app bundle)` - this is the bare
  binary's normal case, the real path only runs from the app bundle. denied/restricted -> `.noPermission`;
  notDetermined -> `requestAccess` ONCE per run, then decide again (a still undetermined answer is
  `.noPermission`, never a second prompt); authorized without device -> `.noDevice`.
- ⚠️ Threading rule (the core's: no `ts_feed_audio` during/after `ts_free`): the tap closure captures
  only the `AudioFeed`; the feed holds the bridge. `stop()` is synchronous: remove tap + `engine.stop()`
  (or cancel the debug timer + `queue.sync {}`), THEN `feed.close()` (no push after it returns - same
  lock), then drop the feed. Pinned: "the feed keeps the bridge alive" (weak ref stays non-nil until
  the feed is released), "a closed feed feeds nothing", cross-thread feeding while drawing.
- Since Task 9 (review findings): (1) `AVAudioEngineConfigurationChange` restarts go through
  `RestartBudget` (3 per 60 s, refused ones not counted); over budget the engine is torn down but
  `activeFor` is kept (so `set()` does not restart it in a loop), state `.noDevice`, one log line.
  (2) `installTap(format: nil)` - the node's own format; before it the hardware format
  (`inputFormat`) and the node format (`outputFormat`) must both have channels and a rate and the
  same rate, else `.noDevice` (installTap raises an ObjC exception Swift cannot catch on a mismatch).
  Device-list restarts go through the same budget (fix round). (3) A stored device that is not connected is never passed explicitly (`InputDeviceChoice.explicit`);
  `AudioDeviceWatcher` (HAL listener on `kAudioHardwarePropertyDevices`, opens nothing, asks nothing)
  calls `Microphone.devicesChanged` (restart when the effective device changed or there was none:
  `InputDeviceChoice.restart`) and re-lists ONLY the device popup of an open settings window
  (`refreshDevicesIfOpen`; the popup's values are read again on every load - `popup` takes an autoclosure). (4) `applicationWillTerminate` stops
  the microphone (menu Quit), SIGTERM/SIGINT already did.
- Not verified with a real microphone yet (no sound may be played at night, and an audio view in
  the installed app would raise the TCC prompt nobody can answer): engine start, device selection,
  the permission prompt, configuration change, the restart budget, plugging a device in. The
  installed app with audio views off logs no `microphone:` line at all (checked).
  The audio path from `AudioFeed` on is verified with the debug signal (tempo 127 at 126 BPM).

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
- `TSD_PROFILE=1` - SurfaceLayer logs every 20 presents: cells, page faults, lock/blit/unlock ms, µs per cell.
- `TSD_FAKE_AUDIO=<bpm>` (only with `TSD_LOG=1`): no microphone, no permission; a deterministic
  `BeatSignal` (decaying 55 Hz burst per beat + quiet noise, 48 kHz stereo, 1024-frame buffers on a
  background queue at real-time pace) goes through the SAME `AudioFeed` (downmix + `bridge.feed`)
  the tap uses. With `TSD_LOG=1` the app logs once a second `audio: fed=<frames> rate=<hz>`
  (48128 = 47 blocks per second at 48 kHz). Never play sound to test this.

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

## Performance fix (Task 9 fix round, 2026-11-17)

Controller's `sample` of the installed app: 81 of ~123 on-CPU samples in `Blitter.draw`, ~8-9 ms of
blitting per 2 s tick. Found, in this order:

1. **Page faults on the IOSurfaces, not arithmetic.** `TSD_PROFILE=1` (SurfaceLayer logs per 20
   presents: cells, page faults, lock/blit/unlock ms, µs per cell) showed 600-900 faults per @2x
   present and 2.3-4.5 µs per cell, while the same code in the benchmark did 0.3 µs. The hot line was
   the plain background fill. Cause: under memory pressure (this Mac: ~60 MB free, swap 80 % used,
   "Pages reactivated" in the hundreds of millions) the surface pages written only every 2 s - in
   different rows each tick - go to the inactive list, and every next write is a soft fault
   (~3 µs). A standalone experiment that rewrote the SAME rows every frame did not reproduce it.
   Fix: `MemoryWiring` - `mlock` the surfaces while the plan runs, `munlock` while stopped
   (display asleep, locked, paused: hours of sleep must not pin ~50 MB) and before a rebuild drops
   them; `WallpaperController.setWired(plan.running)` from `AppDelegate.evaluate`, new layers
   follow; the wiring keeps each IOSurface alive until it is unlocked. Measured: 618-918 -> ~25
   faults per present, @2x blit 3.2 ms -> 1.4 ms per present. Log line `surfaces wired|unwired`.
   Cost: 2 surfaces x grid px x 4 B per display = here 2 x 19.9 MB + 2 x 5.0 MB computed,
   2 x 20.1 MB + 2 x 5.0 MB as allocated (`allocationSize`, page-rounded)
   ≈ 50 MB wired, not compressible or swappable. Setting `keepMemoryResident` (default true,
   Performance tab) - `MemoryWiring.wanted(running:keepResident:)`; applying it wires/unwires at once
   (checked live: `surfaces unwired` / `surfaces wired` on two reloads). A surface whose creation-time
   lock fails is not wired (logged); a failed mlock logs the errno captured at that call
   (`MemoryWiring.lastError`; the default ops return `errno`).
2. **Blitter constant factors** (benchmark): a glyph cell was written twice (background fill, then
   the glyph) and every glyph pixel was blended with divisions. Now one pass per glyph cell through a
   256-entry colour table cached per (fg, background pixel, content alpha) (`maxTables` 512, then
   cleared), full-cover shapes (U+2588, shades) skip the background fill, the shadow is a raw
   buffer (no exclusivity checks). Benchmark per changed cell: @1x 0.13-0.16 -> 0.09 µs,
   @2x 0.30-0.34 -> 0.19 µs. Pinned by `BlitGoldenTests`: a plain reference renderer in the test
   target, random frames (text, bold, braille, all block elements, cell colours, both alphas, padded
   stride, frame shrinking), full and incremental, byte-identical.
3. **What is left** (60 s `sample` of the installed app after both fixes): `ts_sample` 146
   samples, of which the core's process scan (`__proc_info`) 113 - about 0.24 % of a core and inside
   the pinned Rust core, not this repo; the blitter ~75 samples (~0.12 %). Default settings
   therefore land at ~0.46 % of a core, not the 0.3 % target - the next lever is the core's
   process scan (e.g. scanning processes less often than every sample), a termstats change.

## Measured cost of the installed app (Task 9, 2026-11-17)

`/Applications/termstats Desktop.app` 0.1.0, defaults, both displays, 149x44 @16 pt: `ps -o cputime`
0.59 s -> 3.00 s from 30 s to 330 s after launch = **0.80 % of a core**, phys_footprint 65 MB, load
average 12 -> 75 meanwhile. The first installed instance's exit line: 0.76 % over 382 s, 12.4 ms CPU
per tick (Task 4: 4.2 ms). Explained and fixed in the fix round (above): **after the fix 0.60 s ->
1.99 s over 300 s = 0.46 % of a core**, phys_footprint 66 MB, ~29 faults per tick (was ~1230), load
average 20 -> 8.

## Measured cost with the microphone views, after the fix round (2026-11-17, NEW)

Bare release binary, `TSD_FAKE_AUDIO=126`, both displays, 149x44 @16 pt, `ps -o cputime` 30 -> 330 s
after launch; the installed copy was stopped meanwhile (shared settings domain) and restarted on
defaults afterwards:

| views | fps | CPU over 300 s | share of a core | load average |
|---|---|---|---|---|
| all dashboard + equalizer + level + tempo | 20 | 8.03 s | 2.68 % | 9 -> 3 |
| equalizer only | 30 | 9.99 s | 3.33 % | 3 -> 6 |
| equalizer only | 20 | INVALID - the display slept after ~107 s (2141 of ~6600 ticks; the log shows `surfaces unwired` live) | | |

The fix round barely moved the audio cost (0.72 ms per tick at 20 fps; about half the CPU is
outside the ticks: the debug signal's generation, feeding and the core's analysis). The default
`audioFPS` stays 20: the equalizer alone at 30 fps is still above 3 %.

## Measured cost with the microphone views (Task 8, 2026-11-17)

Release build, both displays, grid 149x44 @16 pt, debug signal `TSD_FAKE_AUDIO=126` (the real tap
is not measured: no usage description in the bare binary), `ps -o cputime=` delta from 30 s to
330 s after launch, load average 12-56 meanwhile (per-tick cost swung 0.43-0.82 ms with it):

| views | fps | CPU over 300 s | share of a core |
|---|---|---|---|
| all dashboard + equalizer + level + tempo | 30 | 6.88 s | 2.29 % |
| equalizer only (no dashboard views) | 30 | 9.12 s / 11.23 s (two runs) | 3.04 % / 3.74 % |
| all dashboard + equalizer + level + tempo | 20 | 7.58 s | 2.53 % |
| equalizer only | 20 | 7.07 s | 2.36 % |

The equalizer alone fills the whole grid with bars that move every frame, so it was the one above
3 %: **the default `audioFPS` is 20 since Task 8** (the slider still allows 10-60). `footprint`:
phys_footprint 63-67 MB in every run (peak up to 111 MB once). The `maxrss` the exit line prints
(120-230 MB) is not the footprint - do not compare it with the 60 MB of Task 4.

## Spike findings (spike/FINDINGS.md)

- A window at `desktopIconWindow - 1` sits above the wallpaper and below Finder's icons; `occlusionState` cannot be the only pause signal.
- Renderer: an own blitter into one IOSurface per display (glyph masks cached, changed cells only) costs ~4 % of a core vs. 17-31 % for CoreGraphics layers.

## Traps recorded so far (short list; details above)

- Box drawing must be stretched onto the cell; the cell is rounded up.
- Two IOSurfaces per display, each with its own blitter shadow and pending rows; a fresh book forces both.
- Occlusion `.visible` may never be reported; the "not visible" rule needs a `.visible` first.
- No `ts_feed_audio` during/after `ts_free`: the feed holds the bridge; `stop()` is synchronous.
- `cacheDisplay` drops label text; snapshots use `CALayer.render(in:)` (+ a PDF for the tab strip).
- A patched (`TERMSTATS_LOCAL=1`) core build rewrites Cargo.lock - never commit that lockfile.
- The settings suite named like the bundle id is refused inside the bundle (see "App bundle").
- `sips -c … --cropOffset` cropped from the centre here; use `magick … -crop WxH+X+Y`.
- Real screenshots carry the process list (private names): crop it off before publishing.
- GitHub Actions billing blocks this private repo's macOS jobs (see "App bundle").
- Slow blits with plain fills on top = page faults on surface pages (memory pressure), not maths:
  check with `TSD_PROFILE=1` (faults per present) before optimising pixel loops.
- `pkill -x TermstatsDesktop` also stops the installed copy; the settings domain is shared, so an
  audio-view test with the bare binary must stop the installed app first (it would reload the
  settings and ask for the microphone) and reset the settings afterwards.
- A mutation probe that "goes red" through a COMPILE error proves nothing - check that the red
  comes from a failing test (happened once with an actor-isolation error in a test helper).

## Constraints

No synthetic keystrokes or mouse events anywhere. No secrets in the repo. Commit messages in English.
