# Open items after the first build (2026-11-17)

Written by the session that built the app, from its review ledger. Nothing here was checked
by a person yet; the Mac was locked for most of the build.

## Release not published yet
- **CI passes since 2026-11-30** (run 46490863180: Rust core, 209 tests, app bundle with Xcode 16
  on a GitHub macOS runner). While the repo was private GitHub refused every job (billing); public
  repos run free. macOS arm64 runners can queue for a long time - the first attempt was cancelled
  after 15 min without a runner, the re-run passed.
- **The release workflow for v0.1.0 has not run.** `gh run rerun 44090778989` (or push the tag
  again) publishes the zip; the tag points at 3fd4784, before the docs-only commits.

## To check by hand
1. Menu: Pause/Resume, Settings…, Launch at Login, Quit.
2. Settings window: all five tabs, every control changes the wallpaper live.
3. Plug/unplug the external display, change a display's scale while the app runs.
4. Real display sleep, long system sleep, lock/unlock: no rate spike, full picture after wake
   (`log stream --predicate 'subsystem == "io.celox.termstats-desktop"'`).
5. Does the log ever say `occlusion: visible` on a normally used desktop? Stage Manager,
   Mission Control, click-wallpaper-to-show-desktop, widgets, full-screen spaces.
6. **Before relying on the audio views:** switch one on in the installed app. Permission
   prompt, orange indicator, level/tempo follow real sound, device popup, unplug a USB
   microphone (no crash), deny then grant in System Settings, real CPU cost.

## Known, not fixed
- Dashboard costs 0.46 % of a core installed (target was 0.3 %); ~0.24 % is the core's
  process scan on every sample. Next step: a core option to scan less often (needs a termstats
  release).
- Audio views cost 2.3-3.7 % of a core (measured with the debug signal, whose own cost is
  included); default 20 frames/s.
- ~50 MB wired while the display is on (setting `keepMemoryResident`).
- A settings change that alters the interval and another core option redraws twice.
- `Microphone.answered()` starts without stopping first (needs an unusual permission sequence).

## Deferred minor findings from the reviews
- Task 1: minor (deferred): two tests sample the real machine instead of the `machine(...)` fixture (host-dependent)
- Task 1: minor (deferred): with CLOCK and VERSION off the interval string stays in the header
- Task 2: minor (deferred): no test exercises the panic->-1 path
- Task 2: minor (deferred): header test checks function names, not parameter lists; cc check is manual
- Task 2: minor (deferred): unknown bits in views/chrome accepted silently; tests.rs calls draw(core,1,1) twice in one expression
- Task 3: minor (deferred): CoreBridge.sample discards ts_sample's return code; draw returns nil without a reason
- Task 4: minor (deferred -> carried into Task 5 dispatch): Blitter has no bytesPerRow >= pixelWidth*4 guard; primed/lastLook set before the guard; alpha/theme changes do not reach existing displays' margins/surfaces until rebuild; surface.lock result ignored; frame smaller than cols×rows leaves cells unwritten
- Task 4: minor (deferred): one GlyphAtlas per Blitter (two per display); two-surface pending-row logic lives in the app target without a unit test
- Task 5: minor (deferred): slider ranges narrower than clamp ranges; TSD_SNAPSHOT_DIR is ~70 lines of extra debug code; opacity sliders save on every move
- Task 5: minor (deferred): two rebuildDisplays() calls per display toggle; snapshot also writes a PDF (debug creep); real window's observer branch has no automated test
- Task 6: minor (deferred): ts_draw holds the feed lock while copying the ring (O(n)); generator writes chars with Python repr; Python quirk eq_columns double chrome subtraction ported
- Task 7: minor (deferred): redraw() discards the cell count / exit figures undercount; 30 fps pace costs ~0.9 % with unchanged frames (measure again in Task 8)
- Task 6: minor (deferred): EQ-bar check in combined views only modulo 9; status line nowhere if the EQ panel is too short for it; stats line width changes at first block
- Task 8: minor (deferred): fake feed's own cost is inside the measured 2.3-3.7 % (re-measure with a real tap); CoreBridge builds a new [Int] of dirty rows per frame; stale analysis shown while mic closed during user pause
- Task 9: minor (deferred): Xcode 16 compile of AudioDeviceWatcher's @MainActor closure unverified (CI never ran); README load note imprecise
