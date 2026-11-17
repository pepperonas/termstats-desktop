# termstats Desktop

Das [termstats](https://github.com/pepperonas/termstats)-Systemdashboard als Schreibtischhintergrund
unter macOS: CPU je Kern, Speicher, Netz, Platten, Live-Diagramme und die fleißigsten Prozesse,
gezeichnet unter den Schreibtischsymbolen auf jedem Bildschirm und alle zwei Sekunden
aktualisiert. Auf Wunsch kommen Mikrofon-Ansichten dazu: Equalizer, Pegel und Tempo.

[English](README.md)

![termstats Desktop auf einem MacBook-Bildschirm (Prozessliste abgeschnitten)](docs/images/desktop.png)

Es ist eine Menüleisten-App (kein Dock-Symbol). Das Symbol in der Menüleiste bietet
Pausieren/Fortsetzen, Einstellungen …, Bei Anmeldung starten, die Version und Beenden. Alles
andere steht im Einstellungsfenster, und jede Änderung gilt sofort.

Voraussetzung: macOS 14 oder neuer auf Apple Silicon.

## Installieren

Aus einem Release:

1. `termstats-Desktop-vX.Y.Z-macOS-arm64.zip` unter
   [Releases](https://github.com/pepperonas/termstats-desktop/releases) laden (und auf Wunsch mit
   der `.sha256` daneben prüfen: `shasum -a 256 -c termstats-Desktop-*.zip.sha256`).
2. Entpacken und `termstats Desktop.app` nach `/Programme` (`/Applications`) ziehen.
3. Die App ist ad hoc signiert und nicht notarisiert, deshalb weist Gatekeeper eine geladene
   Kopie ab. Entweder einmal die Quarantäne-Markierung entfernen
   (`xattr -dr com.apple.quarantine "/Applications/termstats Desktop.app"`) oder die App im
   Finder mit Ctrl-Klick > Öffnen starten und bestätigen.

Das Dashboard erscheint auf dem Schreibtisch; beendet wird es über sein Menüleisten-Symbol.
„Bei Anmeldung starten“ im selben Menü startet es bei jeder Anmeldung (macOS fragt eventuell
unter Systemeinstellungen > Allgemein > Anmeldeobjekte nach).

Aus dem Quelltext (braucht Swift 6 / Xcode 16 oder neuer und Rust mit cargo):

```sh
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

## Einstellungen

Fünf Reiter, auf Deutsch oder Englisch (nach der Systemsprache):

- **Ansichten**: CPU, Speicher, Netz, Platten, Diagramme, Prozesse; Kopfzeile, Uhr, Version,
  Marke; die Mikrofon-Ansichten (Equalizer, Pegel, Tempo).
- **Darstellung**: Farbschema (die termstats-Themes), Schriftgröße (automatisch oder 9–32 pt),
  Deckkraft von Hintergrund und Inhalt, kompakt, Rahmen.
- **Platzierung**: Position (neun Anker), Abstand zum Rand, höchstens Spalten und Zeilen, welche
  Bildschirme.
- **Leistung**: Aktualisierung (0,5–60 s), Bildrate der Mikrofon-Ansichten (10–60, Vorgabe 20),
  Pause, Pause im Akkubetrieb, Pause, solange der Schreibtisch verdeckt ist.
- **Audio**: Eingabegerät (Systemvorgabe oder ein bestimmtes Mikrofon).

Die Einstellungen liegen als ein JSON-Block in der Defaults-Domain `io.celox.termstats-desktop`.
Sie lassen sich auch aus der Shell ändern; die laufende App liest sie sofort neu:

```sh
Scripts/setting.sh '{"theme":"nord","processes":false,"anchor":"topLeft"}'
Scripts/setting.sh --show
Scripts/setting.sh --reset
```

Das Dashboard pausiert von selbst, solange der Bildschirm schläft, gesperrt ist, ein anderer
Benutzer angemeldet ist oder (wenn gewählt) im Akkubetrieb oder solange alle Fenster verdeckt
sind; nach einer Pause beginnt es mit einer frischen Basis, damit die Raten nicht ausschlagen.

## Ressourcen

Gemessen auf einem MacBook Pro mit zwei Bildschirmen, Release-Build, alle Dashboard-Ansichten,
2 s Intervall:

| was | CPU (Anteil eines Kerns) | Speicher (phys_footprint) |
|---|---|---|
| Dashboard, Raster 149x44 bei 16 pt | 0,2–0,3 % | etwa 60 MB |
| Dashboard + Equalizer + Pegel + Tempo, 20 fps | 2,5 % | 63–67 MB |
| Equalizer allein, 20 fps | 2,4 % | 63–67 MB |
| pausiert (Bildschirm schläft, gesperrt) | 0,00 s in 60 s | – |
| installierte App 0.1.0, Dashboard, 300 s, Lastdurchschnitt 12–75 | 0,80 % | 65 MB |

Die beiden Dashboard-Zeilen weichen ab: die erste am nackten Binary bei Last 35–45, die zweite an
der installierten App unter höherer Last; der Unterschied ist noch nicht untersucht.
Die Mikrofon-Werte stammen aus einem erzeugten Testsignal, das denselben Weg nimmt wie das
Mikrofon; die installierte App mit echtem Mikrofon ist noch nicht gemessen.

## Mikrofon und Datenschutz

Das Mikrofon wird nur geöffnet, solange eine der drei Audio-Ansichten eingeschaltet ist und das
Dashboard läuft; sind alle Audio-Ansichten aus (die Vorgabe), rührt die App das Mikrofon nicht an
und fragt auch nicht nach der Freigabe. Solange sie zuhört, zeigt macOS den orangen Punkt in der
Menüleiste. Der Ton wird auf diesem Mac zu Pegel, Tempo und Spektrum ausgewertet – nie
aufgenommen, gespeichert oder irgendwohin gesendet. Ohne Freigabe oder ohne Eingabegerät sagen
die Audio-Felder das, und das Dashboard läuft weiter.

Beim ersten Einschalten einer Audio-Ansicht in der installierten App fragt macOS nach dem
Mikrofon (der Text kommt aus der App: „termstats Desktop zeigt Pegel, Tempo und Spektrum der
Geräusche um deinen Mac …“). Wer ablehnt, sieht „microphone access is off“; freigeben lässt es
sich später unter Systemeinstellungen > Datenschutz & Sicherheit > Mikrofon.

## Grenzen und was noch niemand geprüft hat

- Ad hoc signiert und nicht notarisiert (siehe oben).
- Nur Apple Silicon, macOS 14 oder neuer.
- Von Hand geprüft ist bisher nur das Dashboard auf zwei Bildschirmen. **Noch nicht geprüft**:
  Klick auf den Hintergrund, um den Schreibtisch freizulegen (Sonomas „Klicken auf
  Hintergrundbild zeigt Schreibtisch“), Stage Manager, Mission Control, Schreibtisch-Widgets,
  Vollbild-Spaces, ein echter Ruhezustand mit Aufwachen und Sperren/Entsperren (die
  Pausenlogik lief mit simulierten Bedingungen) und die Mikrofon-Ansichten mit echtem Mikrofon
  (Freigabe-Dialog, Geräteauswahl, Abstecken).
- „Bei Anmeldung starten“ nutzt `SMAppService.mainApp`; Einschalten aus der installierten App
  ist noch nicht ausprobiert.

## Bauen und testen

Immer aus dem Wurzelverzeichnis, zuerst der Kern:

```sh
Scripts/build_core.sh     # baut core/target/release/libtermstats_desktop_core.a
swift run DesktopTests    # die Testsuite (Rückgabewert ungleich 0 bei Fehlern)
swift run Probe           # ein Dashboard-Bild als Text; optional: 160x48 nord
```

`swift build` scheitert beim Linken, wenn `Scripts/build_core.sh` nicht gelaufen ist. Die App
läuft auch als nacktes Binary (`swift run TermstatsDesktop`, `TSD_LOG=1` protokolliert nach
stderr); dann fehlt ihr die Mikrofon-Begründung, und sie öffnet das Mikrofon nicht.

Der Kern: `core/` ist eine kleine Rust-Crate, die den termstats-Dashboard-Kern
(`termstats-native`, festgelegt auf das Tag v0.12.0 in `core/Cargo.toml`) als statische
Bibliothek baut; die C-Schnittstelle ist `Sources/CTermstatsCore/include/termstats_core.h`, eine
wörtliche Kopie des Headers aus termstats. Gegen einen lokalen termstats-Checkout bauen:

```sh
TERMSTATS_LOCAL=1 TERMSTATS_LOCAL_PATH=../termstats/native Scripts/build_core.sh
```

## Releases

Die Version steht in `VERSION`. Ein Tag `v<VERSION>` baut, testet und veröffentlicht
`termstats-Desktop-v<VERSION>-macOS-arm64.zip` samt `.sha256` (GitHub Actions);
`Scripts/package_release.sh v<VERSION>` macht dasselbe lokal nach `build/release/`.

## Lizenz

MIT
