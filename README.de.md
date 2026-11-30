<div align="center">
<img src="docs/images/mockup.png" alt="termstats Desktop als Mockup: ein MacBook-Schreibtisch mit normalem Hintergrundbild, darüber das termstats-Dashboard mit 55 % Hintergrund-Deckkraft, sodass das Bild durchscheint, davor ein Finder-Fenster und die Schreibtischsymbole, das Menüleisten-Menü offen" width="100%"/>
</div>

# termstats Desktop

<div align="center">

**Die Vitalwerte deines Macs, direkt auf dem Schreibtisch.**

[![Version](https://img.shields.io/github/v/tag/pepperonas/termstats-desktop?label=version&sort=semver&style=for-the-badge&color=4B6BDF)](CHANGELOG.md)
[![macOS](https://img.shields.io/badge/macOS-14%2B-000000?style=for-the-badge&logo=apple&logoColor=white)](#voraussetzungen)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?style=for-the-badge&logo=swift&logoColor=white)](Package.swift)

[![Mit PayPal spenden](https://img.shields.io/badge/PayPal-Projekt%20unterst%C3%BCtzen-00457C?style=for-the-badge&logo=paypal&logoColor=white)](https://www.paypal.com/donate/?business=martin.pfeffer%40celox.io&item_name=termstats%20Desktop&currency_code=EUR)

<!-- status -->
[![CI](https://github.com/pepperonas/termstats-desktop/actions/workflows/ci.yml/badge.svg)](https://github.com/pepperonas/termstats-desktop/actions/workflows/ci.yml)
[![Release](https://github.com/pepperonas/termstats-desktop/actions/workflows/release.yml/badge.svg)](https://github.com/pepperonas/termstats-desktop/actions/workflows/release.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![SemVer](https://img.shields.io/badge/SemVer-2.0.0-blue)](https://semver.org/spec/v2.0.0.html)
[![Changelog](https://img.shields.io/badge/changelog-keep%20a%20changelog-E05735?logo=keepachangelog&logoColor=white)](CHANGELOG.md)
[![Last commit](https://img.shields.io/github/last-commit/pepperonas/termstats-desktop?logo=git&logoColor=white)](https://github.com/pepperonas/termstats-desktop/commits/main)

<!-- stack -->
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-555555?logo=apple&logoColor=white)](#voraussetzungen)
[![SwiftPM](https://img.shields.io/badge/SwiftPM-ohne%20Xcode--Projekt-F05138?logo=swift&logoColor=white)](Package.swift)
[![Rust-Kern](https://img.shields.io/badge/Kern-Rust%20(termstats--native)-B7410E?logo=rust&logoColor=white)](core/Cargo.toml)
[![AppKit](https://img.shields.io/badge/UI-AppKit-1575F9?logo=apple&logoColor=white)](Sources/TermstatsDesktop)
[![IOSurface](https://img.shields.io/badge/Renderer-eigener%20Blitter%20%2B%20IOSurface-informational)](#so-funktioniert-es)

<!-- promises -->
[![CPU](https://img.shields.io/badge/CPU-~0%2C5%25%20eines%20Kerns-success)](#ressourcen)
[![Pausen](https://img.shields.io/badge/Pause-Ruhezustand%20%C2%B7%20Sperre%20%C2%B7%20Akku-success)](#pausen)
[![Keine Telemetrie](https://img.shields.io/badge/Telemetrie-keine-success?logo=ghostery&logoColor=white)](#mikrofon-und-datenschutz)
[![Netz](https://img.shields.io/badge/Netzzugriffe-null-success)](#mikrofon-und-datenschutz)
[![Mikrofon](https://img.shields.io/badge/Mikrofon-nur%20auf%20Wunsch%2C%20nie%20aufgenommen-success)](#mikrofon-und-datenschutz)
[![Sprachen](https://img.shields.io/badge/Sprachen-EN%20%C2%B7%20DE-4B6BDF)](#einstellungen)
[![Made by celox.io](https://img.shields.io/badge/made%20by-celox.io-4B6BDF)](https://celox.io)

[English](README.md) · **Deutsch**

</div>

Das [termstats](https://github.com/pepperonas/termstats)-Systemdashboard als Schreibtischhintergrund
unter macOS: CPU je Kern, Speicher, Netz, Platten, Live-Diagramme und die fleißigsten Prozesse,
gezeichnet unter den Schreibtischsymbolen auf jedem Bildschirm und alle zwei Sekunden
aktualisiert. Auf Wunsch kommen Mikrofon-Ansichten dazu: Equalizer, Pegel und Tempo.

Es ist eine Menüleisten-App (kein Dock-Symbol). Das Menüleisten-Symbol bietet
Pausieren/Fortsetzen, Einstellungen …, Bei Anmeldung starten, die Version und Beenden. Alles
andere steht im Einstellungsfenster, und jede Änderung gilt sofort.

> **Stand: 0.1.0, früh.** Gebaut und im täglichen Einsatz auf einem Mac; vieles hat noch kein
> Mensch durchgeklickt, und Releases sind ad hoc signiert, nicht notarisiert. Siehe
> [Grenzen](#grenzen) und [`docs/OPEN.md`](docs/OPEN.md).

Eine echte Aufnahme des Schreibtischs (Prozessliste abgeschnitten):

<div align="center">
<img src="docs/images/desktop.png" alt="termstats Desktop: das termstats-Dashboard als Schreibtischhintergrund unter macOS (Prozessliste abgeschnitten)" width="100%"/>
</div>

## Inhalt

- [Funktionen](#funktionen)
- [Voraussetzungen](#voraussetzungen)
- [Installation](#installation)
- [Bedienung](#bedienung)
- [Einstellungen](#einstellungen)
- [Pausen](#pausen)
- [Ressourcen](#ressourcen)
- [Mikrofon und Datenschutz](#mikrofon-und-datenschutz)
- [So funktioniert es](#so-funktioniert-es)
- [Grenzen](#grenzen)
- [Entwicklung](#entwicklung)
- [Releases](#releases)
- [Fehlersuche](#fehlersuche)
- [Projekt unterstützen](#projekt-unterstützen)
- [Changelog](#changelog)
- [Lizenz](#lizenz)
- [Autor](#autor)

## Funktionen

| | |
|---|---|
| **Das echte termstats-Dashboard** | CPU je Kern, Speicher und Swap, Netz, Platten, CPU- und Netz-Diagramme, Prozessliste – gezeichnet vom selben Rust-Kern wie `termstats` im Terminal, kein Nachbau |
| **Hinter den Symbolen** | Ein Fenster je Bildschirm direkt über dem Hintergrundbild und unter den Finder-Symbolen; Klicks gehen zum Schreibtisch durch |
| **Jeder Bildschirm** | Alle oder eine Auswahl; jeder in seiner Pixeldichte, alle mit demselben Raster |
| **Mikrofon-Ansichten** | Equalizer, Pegel und Tempo aus dem termstats-Audiokern – ab Werk aus |
| **Farbschemata** | Alle termstats-Themes (`default`, `nord`, `gruvbox`, `catppuccin-mocha`, `viridis`, `mono`), Deckkraft von Hintergrund und Inhalt, kompakt, Rahmen an oder aus |
| **Platzierung** | Neun Anker, Abstand zum Rand, höchstens Spalten und Zeilen, Schriftgröße automatisch oder 9–32 pt |
| **Pausiert von selbst** | Bildschirm schläft, gesperrt, anderer Benutzer aktiv, auf Wunsch im Akkubetrieb oder solange der Schreibtisch verdeckt ist |
| **Sparsam** | Rund 0,5 % eines Kerns für das Dashboard, nichts in der Pause |
| **Skriptbar** | Die Einstellungen sind ein JSON-Block; `Scripts/setting.sh` ändert sie, die laufende App folgt sofort |
| **Deutsch und Englisch** | Menü und Einstellungsfenster folgen der Systemsprache |

## Voraussetzungen

- macOS 14 (Sonoma) oder neuer, Apple Silicon (arm64).
- Zum Bauen: Swift 6 (Xcode 16 oder die Command Line Tools) und Rust mit cargo.

## Installation

### Aus einem Release

1. `termstats-Desktop-vX.Y.Z-macOS-arm64.zip` unter
   [Releases](https://github.com/pepperonas/termstats-desktop/releases) laden und auf Wunsch mit
   der `.sha256` daneben prüfen:
   ```sh
   shasum -a 256 -c termstats-Desktop-*.zip.sha256
   ```
2. Entpacken und `termstats Desktop.app` nach `/Programme` (`/Applications`) ziehen.
3. Die App ist ad hoc signiert und nicht notarisiert, deshalb weist Gatekeeper eine geladene
   Kopie ab. Entweder einmal die Quarantäne-Markierung entfernen
   ```sh
   xattr -dr com.apple.quarantine "/Applications/termstats Desktop.app"
   ```
   oder die App im Finder mit Ctrl-Klick > Öffnen starten und bestätigen.

### Aus dem Quelltext

```sh
git clone https://github.com/pepperonas/termstats-desktop.git
cd termstats-desktop
Scripts/build_app.sh release      # Rust-Kern, swift build, Bundle, Signatur -> build/termstats Desktop.app
Scripts/install_app.sh            # beendet eine laufende Kopie, kopiert nach /Applications, startet sie
```

`install_app.sh` nimmt `/Applications`, oder `~/Applications`, wenn `/Applications` nicht
beschreibbar ist. „Bei Anmeldung starten“ schaltet es nie ein.

### Signatur und Mikrofon-Freigabe

Gebaut wird ad hoc signiert (`codesign --sign -`). macOS erkennt eine ad-hoc-signierte App an
ihrem Hash, deshalb **fragt es nach jedem Neubau erneut nach dem Mikrofon** (nur wichtig, wenn
die Mikrofon-Ansichten genutzt werden). Abhilfe ist einmalig eine eigene, selbst signierte
Identität:

1. Schlüsselbundverwaltung > Zertifikatsassistent > Zertifikat erstellen …
2. Name `termstats-desktop-local`, Identitätstyp „Selbst signierte Root“, Zertifikattyp „Codesignatur“.

`Scripts/install_app.sh` signiert damit, sobald der Schlüsselbund diese Identität hat
(`SIGN_IDENTITY=<name>` überschreibt das in beiden Skripten). Beim ersten Signieren fragt der
Schlüsselbund eventuell nach Zugriff.

## Bedienung

App starten; das Dashboard erscheint auf dem Schreibtisch. Das Menüleisten-Symbol:

| Eintrag | was er tut |
|---|---|
| **Pausieren / Fortsetzen** | Hält Messen und Zeichnen an; das letzte Bild bleibt stehen |
| **Einstellungen …** | Das Einstellungsfenster (fünf Reiter, unten) |
| **Bei Anmeldung starten** | Startet die App bei jeder Anmeldung (macOS fragt eventuell unter Systemeinstellungen > Allgemein > Anmeldeobjekte) |
| Versionszeile | Version der App und des termstats-Kerns |
| **Beenden** | Beendet die App; der Schreibtisch ist wieder leer |

## Einstellungen

Fünf Reiter, auf Deutsch oder Englisch:

- **Ansichten**: CPU, Speicher, Netz, Platten, Diagramme, Prozesse; Kopfzeile, Uhr, Version,
  Marke; die Mikrofon-Ansichten (Equalizer, Pegel, Tempo).
- **Darstellung**: Farbschema, Schriftgröße (automatisch oder 9–32 pt), Deckkraft von
  Hintergrund und Inhalt, kompakt, Rahmen.
- **Platzierung**: Position (neun Anker), Abstand zum Rand, höchstens Spalten und Zeilen, welche
  Bildschirme.
- **Leistung**: Aktualisierung (0,5–60 s), Bildrate der Mikrofon-Ansichten (10–60, Vorgabe 20),
  Pause, Pause im Akkubetrieb, Pause, solange der Schreibtisch verdeckt ist, Zeichenspeicher im
  RAM festhalten (siehe [Ressourcen](#ressourcen)).
- **Audio**: Eingabegerät (Systemvorgabe oder ein bestimmtes Mikrofon).

### Aus der Shell

Die Einstellungen liegen als ein JSON-Block in der Defaults-Domain `io.celox.termstats-desktop`.
Mit dem Skript geändert, liest die laufende App sie sofort neu:

```sh
Scripts/setting.sh '{"theme":"nord","processes":false,"anchor":"topLeft"}'
Scripts/setting.sh --show
Scripts/setting.sh --reset
```

Unbekannte oder fehlerhafte Felder fallen einzeln auf ihre Vorgabe zurück; Zahlen werden auf
ihren Bereich begrenzt (`Scripts/setting.sh` nimmt Schriftgrößen 8–32 pt).

## Pausen

Das Dashboard hält von selbst an, solange

- der Bildschirm schläft,
- der Bildschirm gesperrt ist,
- ein anderer Benutzer angemeldet ist,
- der Mac im Akkubetrieb läuft (wenn gewählt),
- alle seine Fenster seit 10 s verdeckt sind (wenn gewählt; ab Werk an).

Beim Fortsetzen nimmt es zuerst eine frische Basismessung, bevor es zeichnet, damit die Raten
nicht mit dem Mittel der Pause ausschlagen. Im Stromsparmodus misst es halb so oft.

## Ressourcen

Gemessen auf einem MacBook Pro (Apple Silicon) mit zwei Bildschirmen (Retina @2x und ein externer
@1x), Release-Build, Raster 149x44 bei 16 pt, alle Dashboard-Ansichten, 2 s Intervall,
`ps -o cputime` über 300 s (17.11.2026):

| was | CPU (Anteil eines Kerns) | Speicher (phys_footprint) |
|---|---|---|
| installierte App, Vorgaben (Dashboard) | 0,46 % | 66 MB |
| Dashboard + Equalizer + Pegel + Tempo, 20 fps | 2,7 % | 66 MB |
| Equalizer allein, 30 fps | 3,3 % | 65 MB |
| Equalizer allein, 20 fps (frühere Messung) | 2,4 % | 63–67 MB |
| pausiert (Bildschirm schläft, gesperrt) | 0,00 s in 60 s | – |

Etwa die Hälfte der Dashboard-Kosten braucht der termstats-Kern zum Auslesen des Rechners (vor
allem die Prozessliste, einmal je Messung), ein Viertel das Schreiben der geänderten Pixel. Die
Mikrofon-Werte stammen aus einem erzeugten Testsignal, das denselben Weg nimmt wie das Mikrofon;
ein echtes Mikrofon ist noch nicht gemessen. Die Bildrate der Mikrofon-Ansichten steht auf 20,
weil der Equalizer bei 30 mehr als 3 % eines Kerns kostet.

### Fest belegter Speicher

Auf einem Mac unter Speicherdruck wurde der Bildspeicher zwischen zwei Aktualisierungen
ausgelagert, und jeder Schreibzugriff holte ihn zurück (ein früherer Build: 0,8 % eines Kerns).
Die App hält diesen Speicher deshalb fest („wired“), solange das Dashboard läuft, und gibt ihn in
einer Pause frei. Wenig ist das nicht:

**2 Flächen x Rasterbreite x Rasterhöhe x 4 Byte je Bildschirm.** Auf dem Rechner oben: Retina
2980x1672 px -> 2 x 19,9 MB, externer Bildschirm 1490x836 px -> 2 x 5,0 MB, zusammen **rund
50 MB**, der größte Teil der 66 MB. Fest belegter Speicher kann weder komprimiert noch ausgelagert
werden. Einstellungen > Leistung > „Zeichenspeicher im RAM festhalten“ (ab Werk an) schaltet es
ab; der Speicher ist dann wieder auslagerbar, und unter Speicherdruck steigt die CPU-Last Richtung
0,8 %.

## Mikrofon und Datenschutz

- Das Mikrofon wird nur geöffnet, solange eine der drei Audio-Ansichten an ist **und** das
  Dashboard läuft. Sind alle Audio-Ansichten aus (die Vorgabe), rührt die App das Mikrofon nicht
  an und fragt auch nicht nach der Freigabe.
- Solange sie zuhört, zeigt macOS den orangen Punkt in der Menüleiste.
- Der Ton wird auf diesem Mac zu Pegel, Tempo und Spektrum ausgewertet. Er wird **nie
  aufgenommen, gespeichert oder irgendwohin gesendet**. Die App baut überhaupt keine
  Netzverbindungen auf.
- Beim ersten Einschalten einer Audio-Ansicht fragt macOS nach dem Mikrofon. Abgelehnt, zeigen
  die Felder „microphone access is off“, und das Dashboard läuft weiter; freigeben lässt es sich
  später unter Systemeinstellungen > Datenschutz & Sicherheit > Mikrofon – die App merkt es,
  sobald ihr Menü oder das Einstellungsfenster geöffnet wird oder nach dem Entsperren.

## So funktioniert es

```
termstats-native (Rust, festes Tag)          Swift (dieses Repo)
┌───────────────────────────────┐    C-ABI   ┌───────────────────────────────────────────┐
│ Rechner messen                │◄───────────│ Ticker: ein Timer, TickPolicy entscheidet │
│ Audio analysieren             │◄── feed ───│ Microphone: AVAudioEngine -> AudioFeed     │
│ Dashboard in Zellen zeichnen  │──Bild─────►│ Blitter: geänderte Zellen -> BGRA-Pixel    │
└───────────────────────────────┘            │ zwei IOSurfaces je Bildschirm, getauscht  │
                                             │ ein Fenster je Bildschirm, unter Symbolen │
                                             └───────────────────────────────────────────┘
```

- **Der Kern.** `core/` ist eine kleine Rust-Crate, die den nativen termstats-Kern
  (`termstats-native`, festgelegt auf das Tag `v0.12.0`) als statische Bibliothek baut. Ihre
  C-Schnittstelle, `Sources/CTermstatsCore/include/termstats_core.h`, ist eine wörtliche Kopie
  des Headers aus termstats. Der Kern misst den Rechner, zeichnet das Dashboard in ein
  Zellenraster und meldet, welche Zeilen sich geändert haben.
- **Der Renderer.** Ein eigener Blitter macht aus geänderten Zellen vormultiplizierte BGRA-Pixel:
  Braille und Blockelemente als Rechtecke, alle anderen Zeichen aus einem gecachten
  Alpha-Masken-Atlas (Rahmenlinien auf die Zelle gestreckt, damit sie anschließen). Ein
  CoreGraphics-Renderer kostete im Vorversuch 17–31 % eines Kerns, dieser rund 0,1 %.
- **Die Fenster.** Ein randloses Fenster je Bildschirm auf `desktopIconWindow - 1`; es zeigt eine
  von zwei IOSurfaces und tauscht sie je Bild, jede mit eigenem Blitter-Schatten, damit nur
  geänderte Zeilen geschrieben werden.
- **Der Takt.** `TickPolicy` ist eine reine Funktion vom Systemzustand (Ruhezustand, Sperre,
  Sitzung, Akku, Sichtbarkeit, Stromsparmodus, Audio) zu einem Plan: läuft es, wie lang ist ein
  Bild, wie oft wird gemessen, wird das Mikrofon gebraucht. Sie ist für sich getestet.

Entwurf und Umsetzungsplan stehen in [`docs/superpowers/`](docs/superpowers/), die Messungen des
Wegwerf-Vorversuchs in [`spike/FINDINGS.md`](spike/FINDINGS.md).

## Grenzen

Die vollständige Liste steht in [`docs/OPEN.md`](docs/OPEN.md).

- Ad hoc signiert und nicht notarisiert (siehe [Installation](#installation)).
- Nur Apple Silicon, macOS 14 oder neuer.
- **Noch von keinem Menschen geprüft:** Menü und Einstellungsfenster per Klick, einen Bildschirm
  abstecken oder seine Skalierung ändern, „Klicken auf Hintergrundbild zeigt Schreibtisch“, Stage
  Manager, Mission Control, Schreibtisch-Widgets, Vollbild-Spaces, ein echter Ruhezustand mit
  Aufwachen und Sperren/Entsperren (die Pausenlogik lief mit simulierten Bedingungen), die
  Mikrofon-Ansichten mit echtem Mikrofon und das Einschalten von „Bei Anmeldung starten“.
- CI und Release-Workflow laufen seit dem 30.11.2026 auf den macOS-Runnern von GitHub (Xcode 16).

## Entwicklung

Immer aus dem Wurzelverzeichnis, zuerst der Kern:

```sh
Scripts/build_core.sh     # baut core/target/release/libtermstats_desktop_core.a
swift run DesktopTests    # die Testsuite (Rückgabewert ungleich 0 bei Fehlern)
swift run Probe           # ein Dashboard-Bild als Text; optional: 160x48 nord
swift run -c release DesktopTests --bench   # Blit-Messung, µs je geänderter Zelle
```

`swift build` scheitert beim Linken, wenn `Scripts/build_core.sh` nicht gelaufen ist. Die App
läuft auch als nacktes Binary (`swift run TermstatsDesktop`, `TSD_LOG=1` protokolliert nach
stderr); dann fehlt ihr die Mikrofon-Begründung, und sie öffnet das Mikrofon nicht.

Gegen einen lokalen termstats-Checkout statt des festen Tags bauen:

```sh
TERMSTATS_LOCAL=1 TERMSTATS_LOCAL_PATH=../termstats/native Scripts/build_core.sh
```

### Aufbau

```
core/                     Rust-Hülle (staticlib) um termstats-native
Sources/CTermstatsCore/   der C-Header (wörtliche Kopie) als Swift-Modul
Sources/DesktopCore/      testbare Logik: Brücke, Einstellungen, Takt, Blitter, Audio
Sources/TermstatsDesktop/ die App: Fenster, Flächen, Menü, Einstellungsfenster, Mikrofon
Sources/Probe/            gibt ein Bild als Text aus
Tests/DesktopTests/       die Testsuite (eigener Läufer, kein XCTest nötig)
Scripts/                  bauen, installieren, verpacken, Einstellungen
```

### Tests

209 Tests in `Tests/DesktopTests`, darunter Golden-Tests, die den optimierten Blitter Pixel für
Pixel mit einem schlichten Referenz-Renderer vergleichen, die Tabelle der Takt-Logik, der
Einstellungs-Decoder gegen Unsinn und das Einspeisen aus einem anderen Thread während des
Zeichnens. Neue Zusicherungen werden mutationsgeprüft: Code ändern, Test rot sehen, zurücksetzen.

Beiträge: siehe [CONTRIBUTING.md](CONTRIBUTING.md).

## Releases

Die Version steht in `VERSION` (schlichtes SemVer, die einzige Stelle). Hochzählen, einen
Abschnitt in `CHANGELOG.md` ergänzen, committen, `v<VERSION>` taggen und das Tag pushen. Der
Release-Workflow baut, testet und veröffentlicht `termstats-Desktop-v<VERSION>-macOS-arm64.zip`
samt `.sha256`; ein Tag, das nicht zu `VERSION` passt, lehnt er ab.
`Scripts/package_release.sh v<VERSION>` baut dasselbe Zip lokal nach `build/release/`.

## Fehlersuche

**Nichts auf dem Schreibtisch.** Das Menüleisten-Symbol ansehen: pausiert? Dann das Protokoll
lesen:

```sh
/usr/bin/log show --last 5m --predicate 'subsystem == "io.celox.termstats-desktop"' --info
```

Jede Planänderung ist eine Zeile (`plan: running=… reason=…`); eine Pause nennt ihren Grund.

**„Die App kann nicht geöffnet werden“ / „beschädigt“.** Gatekeeper und die Quarantäne-Markierung;
siehe [Installation](#installation).

**Die Mikrofon-Frage kommt nach jedem Update.** Ad-hoc-Signatur; die lokale Signatur-Identität
anlegen, siehe [Signatur](#signatur-und-mikrofon-freigabe).

**`swift build` scheitert mit undefinierten `_ts_*`-Symbolen.** Zuerst `Scripts/build_core.sh`.

## Projekt unterstützen

termstats Desktop ist kostenlos, MIT-lizenziert, werbe- und telemetriefrei. Wer den Puls seines
Macs gern hinter den Symbolen sieht, freut mich mit einem Kaffee:

<div align="center">

[![Mit PayPal spenden](https://img.shields.io/badge/PayPal-Projekt%20unterst%C3%BCtzen-00457C?style=for-the-badge&logo=paypal&logoColor=white)](https://www.paypal.com/donate/?business=martin.pfeffer%40celox.io&item_name=termstats%20Desktop&currency_code=EUR)

</div>

Gerade nicht drin? Ein Stern, ein Fehlerbericht oder eine Notiz, wie es sich auf einem Aufbau
verhält, den ich nicht habe (Stage Manager, drei Bildschirme, eine ungewöhnliche Anordnung), ist
genauso viel wert.

## Changelog

Siehe [CHANGELOG.md](CHANGELOG.md).

## Lizenz

[MIT](LICENSE) © 2026 Martin Pfeffer

## Autor

**Martin Pfeffer**

- Website: [celox.io](https://celox.io)
- GitHub: [@pepperonas](https://github.com/pepperonas)
