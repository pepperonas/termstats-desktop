# termstats-desktop — termstats als Schreibtisch-Hintergrund

## Kontext

termstats läuft heute nur in einem Terminalfenster. Gewünscht ist eine eigenständige
Mac-App, die dasselbe Dashboard dauerhaft **hinter den Schreibtisch-Symbolen** zeichnet,
mit minimalem Verbrauch, und in deren Einstellungen sich festlegen lässt, welche Ansichten
aktiv sind. Neues Projekt `~/claude/termstats-desktop`, privates Repo
`pepperonas/termstats-desktop`, Bundle-ID `io.celox.termstats-desktop`.

**Mit dem Nutzer entschieden:**
- Ansichten = die sechs Dashboard-Bereiche (CPU, Speicher/Swap, Netz, Platten, Charts,
  Prozesse) einzeln schaltbar **plus** Equalizer, BPM und Pegel, alles in der ersten Fassung.
- Bauweg A: **ein Rust-Kern** misst und zeichnet Dashboard und Audio in ein Zellenraster;
  Swift nimmt nur das Mikrofon auf und malt das Raster.
- Bedienung über ein Menüleisten-Symbol (kein Dock-Symbol).
- Bildschirme in den Einstellungen wählbar (Standard: alle).

**Befund:** loupe (`~/claude/loupe`) ist eine Quick-Look-Erweiterung ohne
Schreibtisch-Fenster; von dort kommen nur Aufbau und Handwerk (Swift 6, AppKit, SwiftPM,
`Scripts/build_app.sh`, Einstellungen als ein Codable-Blob, eigener Testläufer, CI/Release).
Im Rust-Kern (`termstats/native`) steckt alles Terminal-Spezifische in `main.rs`;
`ui`, `screen`, `sys`, `themes`, `color` sind wiederverwendbar. Es fehlen: Bibliotheks-Ziel,
Schalter je Bereich, jede Audio-Verarbeitung.

Verworfen: Audio neu in Swift (zwei Optiken, Themes doppelt) und Python-termstats in einem
unsichtbaren Terminal (rund 15-fache Last, braucht Python).

## Meine Setzungen (nicht vom Nutzer entschieden, bitte beim Lesen prüfen)

- macOS 14+, nur arm64 in v1, ad-hoc signiert wie loupe; lokal eine feste selbstsignierte
  Identität, damit die Mikrofon-Freigabe Neubauten überlebt.
- Mikrofon nur offen, solange eine Audio-Ansicht aktiv und die App nicht pausiert ist. Der
  orangefarbene Punkt in der Menüleiste leuchtet dann dauerhaft – das lässt sich nicht umgehen.
- Dashboard-Takt 2 s (einstellbar), Audio 30 Bilder/s; im Stromsparmodus halbiert.
- Pause, wenn kein Fenster sichtbar ist (verdeckt, Vollbild-Space), bei Bildschirmschlaf,
  Sperre, auf Wunsch im Akkubetrieb.
- Der Inhalt wird nicht auf 320×90 Zellen gestreckt: höchstens rund 200×60 Zellen,
  Position per Neun-Punkte-Anker. Audio liegt als eigene Spalte neben dem Dashboard
  (ab ~190 Spalten), sonst als volle Zeilen darunter.
- Alle gewählten Bildschirme zeigen dasselbe Bild (einmal gerechnet, mehrfach gemalt).
- Fußzeile ohne Tastenhinweis; Kopfzeile, Uhr, Version, Markenzeile einzeln abschaltbar.
- App-Fenster zweisprachig DE/EN wie loupe; das Dashboard selbst bleibt wie termstats.
- termstats bekommt dafür Version **0.12.0** (öffentliches Repo); die App hängt per
  Cargo-Git-Abhängigkeit an diesem Tag.

## Teil 1 — Rust-Kern (`~/claude/termstats/native`)

**Bibliothek:** `[lib] path = "src/lib.rs"` (rlib); die `mod`-Zeilen aus `main.rs:14-21`
wandern als `pub mod` dorthin, `main.rs` importiert aus `termstats_native::…` und behält
tty, Signale, exec. Weiterhin eine Abhängigkeit (`libc`).

**Schalter** in `ui::Options` (`ui.rs:46`): `views` (Bits CPU, MEMORY, NETWORK, DISK, CHARTS,
PROCESSES, EQ, BPM, LEVEL) und `chrome` (HEADER, CLOCK, VERSION, FOOTER, HINT, BRAND).
CLI-Standard = alles an ⇒ Ausgabe byte-gleich. `sample()` lässt Prozess- und Plattenscan
aus, wenn deren Bereich aus ist.

**Layout** (`draw()`, `ui.rs:931`): Aufteilen in `plan()` (platzierte Rechtecke) und Malen.
CPU aus ⇒ Speicher/Netz/Platten als Reihe gleich breiter Spalten; weder CPU noch Stapel ⇒
kein `'t'`. Leere Sektionsliste absichern (`sections.len() - 1`, ~`ui.rs:1000`). Nur
Prozesse, Charts und Audio dehnen sich in die Resthöhe.

**Audio-Portierung** (ohne neue Abhängigkeit):

| Python | Rust |
|---|---|
| `audio.py`: Konstanten, `dbfs`, `Analyzer` | `src/audio/mod.rs` |
| `Spectrum` (28 Bänder, 4096er-Hann, Hop 1024) | `src/audio/spectrum.rs`, Abtastrate als Parameter |
| `np.fft.rfft` | `src/audio/fft.rs` – iteratives Radix-2, f32, Twiddles vorberechnet |
| `BpmAnalyzer` | `src/audio/bpm.rs` |
| `motion.py` | `src/motion.rs` |
| `eq_body`, `db_body`, `bpm_body`, `mix_body`, `audio_hud`, `big_digits`, `_audio_chart` (`cli.py`) | `src/audio_ui.rs` |
| `theme.BIG_FONT` | von `tools/gen_native_themes.py` nach `themes.rs` erzeugt |

FFT nur, wenn der Equalizer an ist. Zeitkonstanten je Block auf die Blockrate skalieren
(Mikrofon liefert meist 48 kHz). `DemoAudio` wird nicht portiert; Tests nutzen einen kleinen
deterministischen Synth. Die Python-Übergabe für `b`/`d`/`x` im Terminal bleibt unverändert.

**Zusammensetzen:** `src/compose.rs` – Größenkappe, Dashboard- und Audio-Region je in ein
eigenes `Screen`, dann zusammenkopiert. `State::draw` bleibt der Dashboard-Einstieg.

**C-Schnittstelle** (`src/ffi.rs`):
```c
typedef struct { uint32_t ch, fg, bg; uint8_t bold, _pad[3]; } TsCell;
typedef struct { uint32_t views, chrome; double interval;
                 uint8_t compact, no_border; char theme[32]; } TsOptions;
typedef struct { const TsCell *cells; uint32_t w, h;
                 const uint32_t *dirty_rows; uint32_t dirty_len; uint32_t theme_bg; } TsFrame;
ts_abi_version, ts_version, ts_theme_count, ts_theme_name,
ts_create, ts_free, ts_set_options, ts_sample(mono),
ts_feed_audio(mono_f32, n, sample_rate)   /* jeder Thread, nur Ringpuffer */
ts_draw(w, h, mono, regions, &frame)      /* Analyse + Zeichnen, Hauptthread */
```
Der Kern hält das vorige Bild und meldet geänderte Zeilen. Jede Funktion in `catch_unwind`.

**Tests:** alle 64 Dashboard-Teilmengen × Größen (kein Panic, keine Überlappung, nichts
außerhalb); Standard-Optionen = Bild vor der Änderung; Chrome-Schalter; FFT gegen naive DFT;
1-kHz-Sinus im erwarteten Band; Klickfolge 126 BPM; `size_of::<TsCell>() == 16`;
Rundlauf create/sample/draw/free. In `tests/test_native.py` ein zweiter Paritäts-Pin für
Audio-/Motion-/`EQ_*`/`MIX_*`-Konstanten (Muster:
`test_the_layout_constants_agree_in_both_programs`). Jede neue Zusicherung mutieren.
Danach Versions-Dreiklang, CHANGELOG, README, `tools/badges.py`, CLAUDE.md, Tag `v0.12.0`.

## Teil 2 — App (`~/claude/termstats-desktop`)

```
Package.swift                 Ziele: CTermstatsCore (Header+Modulkarte), DesktopCore (Logik),
                              TermstatsDesktop (App), DesktopTests (eigener Läufer wie loupe)
core/                         Rust-Shim, crate-type staticlib, panic=unwind,
                              termstats-native = { git, tag = "v0.12.0" }, Cargo.lock committet
Sources/DesktopCore/          Settings (Codable-Blob), GridFit (Pixel↔Zellen), GlyphShapes
                              (Braille/Block/Rahmen als Rechtecke), TickPolicy, CoreBridge
Sources/TermstatsDesktop/     AppDelegate, WallpaperWindow, SurfaceView (IOSurface + Blitter),
                              StatusItem, SettingsWindow, Microphone, Info.plist
Scripts/build_app.sh          cargo build → swift build → Bundle → codesign (Muster loupe)
Scripts/install_app.sh        nach /Applications, feste lokale Identität
.github/workflows/ci.yml, release.yml     macos-15, Zip mit ditto
CLAUDE.md, README.md
```

**Fenster:** je gewähltem `NSScreen` ein randloses Fenster, `level =
CGWindowLevelForKey(.desktopIconWindow) - 1`, `collectionBehavior = [.canJoinAllSpaces,
.stationary, .ignoresCycle, .fullScreenNone]`, `ignoresMouseEvents = true`; Neuaufbau bei
`didChangeScreenParametersNotification`.

**Malen (nach der Probe geändert, siehe `spike/FINDINGS.md`):** je Bildschirm EINE Layer
mit einer IOSurface als Inhalt; ein eigener Blitter schreibt nur geänderte Zellen hinein.
Glyphen einmal je Zeichen/Stärke mit CoreText als Alphamaske gerastert und gecacht;
Blockelemente und Braille als Rechtecke. Der Weg „eine CALayer je Zeile + CoreGraphics“
kostete in der Probe das Sieben- bis Neunfache.

**Takt:** ein `DispatchSourceTimer` mit Toleranz; ohne Audio im Dashboard-Takt, mit Audio
30 Hz und `ts_sample` jeden n-ten Tick. Pausen wie oben; beim Aufwachen eine Basis-Messung,
dann Vollbild.

**Mikrofon:** `AVAudioEngine`-Tap (1024) → mono f32 → `ts_feed_audio`; Gerät wählbar;
`NSMicrophoneUsageDescription`. **Autostart:** `SMAppService.mainApp`, Zustand wird gelesen,
nicht gespeichert.

**Einstellungen** (ein Blob, `decodeIfPresent ?? default` wie
`loupe/Sources/LoupeCore/Configuration/LoupeSettings.swift`): Ansichten (9 Schalter) ·
Kopf/Uhr/Version/Marke · Theme, kompakt, ohne Rahmen, Schriftgröße (auto), Deckkraft
Hintergrund/Inhalt · Anker, Ränder, max. Spalten/Zeilen · Takt, Audio-Bildrate, Pause im
Akkubetrieb · Bildschirme · Eingabegerät · pausiert.

## Reihenfolge (jede Stufe endet prüfbar)

1. **Schreibtisch-Probe zuerst** (Wegwerf-Code): Fenster + Zeilen-Layer mit festem Bild und
   künstlich wechselnden Zeilen bei 30 Hz. Klärt auf diesem macOS: liegt es hinter den
   Symbolen, was machen „Schreibtisch anzeigen“-Klick, Stage Manager, Mission Control,
   Widgets, meldet `occlusionState` etwas, was kostet 30 Hz. Ergebnis kann Teil 2 ändern.
2. Kern: Bibliothek, `views`/`chrome`, `plan()` – `cargo test`, pytest, `--size 140x42`
   byte-gleich zu vorher.
3. FFI + Shim – Rundlauftest; kleines Kommandozeilenprogramm druckt ein Bild als Text.
4. App mit Live-Dashboard: Takt, Pausen, Menüleiste, Einstellungsfenster.
5. Audio im Kern: FFT, Analyse, Bewegung, Ansichten, Zusammensetzen.
6. Mikrofon und Audio-Ansichten in der App.
7. Abschluss: Autostart, Bildschirm-/Gerätewahl, CI, Release, termstats `v0.12.0` taggen
   und pinnen, privates Repo anlegen und pushen, Eintrag in `~/claude/CLAUDE.md`.

Der Entwurf wird zu Beginn als `docs/superpowers/specs/2026-11-17-termstats-desktop-design.md`
ins neue Repo geschrieben; danach folgt der Schritt-für-Schritt-Plan (writing-plans).

## Prüfung

- Kern: `cd native && cargo test`; `~/.local/pipx/venvs/termstats/bin/pytest -q`;
  `termstats-native --once --size 140x42` vor/nach vergleichen; `--bench`.
- App: `swift run DesktopTests`; `Scripts/build_app.sh release`; Bild je Bildschirm mit
  `screencapture -x` ansehen (jede Ansichts-Kombination, jedes Theme); Protokollzeilen für
  Verdeckung, Schlaf, Bildschirmwechsel.
- Verbrauch: 10-Minuten-Differenz aus `ps -o cputime` (CPU-Zeit, nicht Wanduhr – der Mac
  läuft oft unter hoher Last), `top -l 5 -pid`, Wakeups mit `powermetrics`. Ziel: nur
  Dashboard ≤ 0,5 % eines Kerns, verdeckt ~0 %; Audio-Wert wird gemessen und genannt.
- Audio: `afplay` einer Klickspur, BPM/dBFS im Protokoll, Bildschirmfoto.
- **Keine künstlichen Tastendrücke** (parallele Sitzungen auf diesem Mac).

## Risiken

1. Verhalten der Schreibtisch-Ebene auf macOS 27 – deshalb Stufe 1 vor aller Rust-Arbeit.
2. Dauerhaft leuchtender Mikrofon-Punkt bei aktiver Audio-Ansicht.
3. Kosten bei 30 Hz (Compositor, Wakeups) – Ausweg 15–20 Hz oder kleinere Audio-Fläche.
4. Mikrofon-Freigabe geht bei wechselnder ad-hoc-Signatur verloren.
5. App-CI baut erst, wenn der termstats-Stand öffentlich ist – während der Arbeit `rev`
   eines gepushten Zweigs pinnen.
