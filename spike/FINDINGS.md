# Desktop spike, 2026-11-17 (throwaway code)

macOS 27.2.1, M1 Pro, built-in XDR (1496x967 pt @2x) + external 1920x1080 @1x, load ~45.
Frame: a real `termstats-native --once --size 180x54` picture, parsed from its ANSI output.

## Window
- `CGWindowLevelForKey(.desktopIconWindow) - 1` puts the window above `WindowManager Wallpaper`
  and below Finder's icon windows (checked in `CGWindowListCopyWindowInfo`, front to back:
  Finder -2147483603, Spike -2147483604, Wallpaper -2147483624).
- `screencapture -l <windowNumber>` photographs the window even when it is covered: this is how
  to look at the result without moving the user's windows.
- `occlusionState` said `visible` on both displays although both were covered by app windows
  (translucent terminal, menu bar strip). It cannot be the only pause signal.
- NOT checked (needs a person): click-wallpaper-to-reveal-desktop, Stage Manager, Mission Control,
  desktop widgets, full-screen spaces.

## Glyphs
- `NSFont.monospacedSystemFont` has every glyph the dashboard draws, box drawing included
  (cells 7.5x14.5 pt at 12 pt @2x, 7x15 @1x). Braille and block elements were drawn as
  rectangles and look right.

## Cost: 30 changes/s over 20 full rows of 180 cells, on BOTH displays (worst case)
| renderer | CPU of a core |
|---|---|
| one CALayer per row, CoreGraphics + CTFontDrawGlyphs | 26-31 % |
| same, `contentsFormat = .RGBA8Uint` (the XDR display otherwise gets a 64-bit backing store) | 17 % |
| own blitter into one IOSurface per display, glyph masks cached, only changed cells | 3.9 % (0.3-0.7 ms per frame) |

Full redraw of all 54 rows on both displays with CoreGraphics: ~30 ms. Decision: the blitter.
- IOSurface BGRA with `kIOSurfaceColorSpace` = sRGB, `layer.contents = surface`.
- Telling the layer the surface changed: `setContentsChanged` works but is not in the public
  headers (called through a selector here). Public way to try first in the app: two surfaces, swap.
- Memory: an idle AppKit accessory app with two full-screen windows has a footprint of ~48 MB.
  The 7 MB of the terminal program is out of reach for an app.

## zsh trap hit while measuring
`set -- $cfg` does not split words in zsh: the first cost run had `ticks 0` and measured nothing.
