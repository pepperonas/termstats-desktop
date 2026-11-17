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

**Noch ist kein Release veröffentlicht: die Workflows sind auf GitHub nie gelaufen (Actions-Abrechnung
für dieses private Repository) – aus dem Quelltext bauen (unten).** Sobald es ein Release gibt:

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
- **Darstellung**: Farbschema (die termstats-Themes), Schriftgröße (automatisch, oder 9–32 pt im Fenster; `Scripts/setting.sh` nimmt 8–32),
  Deckkraft von Hintergrund und Inhalt, kompakt, Rahmen.
- **Platzierung**: Position (neun Anker), Abstand zum Rand, höchstens Spalten und Zeilen, welche
  Bildschirme.
- **Leistung**: Aktualisierung (0,5–60 s), Bildrate der Mikrofon-Ansichten (10–60, Vorgabe 20),
  Pause, Pause im Akkubetrieb, Pause, solange der Schreibtisch verdeckt ist, Zeichenspeicher im
  RAM festhalten (siehe „Ressourcen“).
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

Wofür: etwa die Hälfte braucht der termstats-Kern zum Auslesen des Rechners (vor allem die
Prozessliste, einmal je Messung), ein Viertel das Schreiben der geänderten Pixel. Ein früherer
Build brauchte bei denselben Einstellungen 0,8 %: auf einem Mac unter Speicherdruck wurde der
Bildspeicher zwischen zwei Aktualisierungen ausgelagert, und jeder Schreibzugriff holte ihn
zurück. Die App hält diesen Speicher jetzt fest („wired“), solange das Dashboard läuft, und gibt
ihn in einer Pause frei.

Das ist nicht wenig. Jeder Bildschirm hat zwei Zeichenflächen in der Pixelgröße des Rasters, fest
belegt sind also **2 Flächen x Rasterbreite x Rasterhöhe x 4 Byte je Bildschirm**. Auf dem oben
gemessenen Rechner: Retina 2980x1672 px -> 2 x 19,9 MB, externer Bildschirm 1490x836 px -> 2 x
5,0 MB (nach der Formel gerechnet; macOS rundet jede Fläche auf ganze Seiten auf, belegt sind
20,1 und 5,0 MB), zusammen **rund 50 MB** – der größte Teil der 66 MB der App, fest belegt, solange der
Bildschirm an ist. Fest belegter Speicher kann weder komprimiert noch ausgelagert werden; der
Tausch lautet also: weniger Seitenfehler und weniger CPU für diese App, dafür rund 50 MB weniger
Speicher, den das System für alles andere zurückholen kann. Einstellungen > Leistung >
„Zeichenspeicher im RAM festhalten (weniger CPU, belegt diesen Speicher fest)“ (Vorgabe: an) schaltet
es ab; der Speicher ist dann wieder auslagerbar, und unter Speicherdruck steigt die CPU-Last
Richtung der 0,8 % des früheren Builds.

Die Mikrofon-Werte stammen aus einem erzeugten Testsignal, das denselben Weg nimmt wie das
Mikrofon (kein Ton); die installierte App mit echtem Mikrofon ist noch nicht gemessen. Die
Bildrate der Mikrofon-Ansichten bleibt bei 20: bei 30 kostet der Equalizer mehr als 3 % eines Kerns.

## Mikrofon und Datenschutz

Das Mikrofon wird nur geöffnet, solange eine der drei Audio-Ansichten eingeschaltet ist und das
Dashboard läuft (und die Audio-Ansichten zeichnen nur dann mit der Audio-Bildrate, wenn wirklich
Ton ankommt – ohne Freigabe oder Gerät im Takt des Dashboards); sind alle Audio-Ansichten aus (die Vorgabe), rührt die App das Mikrofon nicht an
und fragt auch nicht nach der Freigabe. Solange sie zuhört, zeigt macOS den orangen Punkt in der
Menüleiste. Der Ton wird auf diesem Mac zu Pegel, Tempo und Spektrum ausgewertet – nie
aufgenommen, gespeichert oder irgendwohin gesendet. Ohne Freigabe oder ohne Eingabegerät sagen
die Audio-Felder das, und das Dashboard läuft weiter.

Beim ersten Einschalten einer Audio-Ansicht in der installierten App fragt macOS nach dem
Mikrofon (der Text kommt aus der App: „termstats Desktop zeigt Pegel, Tempo und Spektrum der
Geräusche um deinen Mac …“). Wer ablehnt, sieht „microphone access is off“; freigeben lässt es
sich später unter Systemeinstellungen > Datenschutz & Sicherheit > Mikrofon – die App merkt es,
sobald ihr Menü oder das Einstellungsfenster geöffnet wird oder nach dem Entsperren.

## Grenzen und was noch niemand geprüft hat

Die vollständige Liste der offenen Punkte, auch der in den Prüfungen zurückgestellten, steht in [`docs/OPEN.md`](docs/OPEN.md).

- Ad hoc signiert und nicht notarisiert (siehe oben).
- Nur Apple Silicon, macOS 14 oder neuer.
- Von einem Menschen ist noch nichts geprüft. Der Agent, der die App gebaut hat, hat nur
  Fensteraufnahmen angesehen (das Dashboard auf zwei Bildschirmen, den Audio-Reiter der
  Einstellungen); geklickt hat er nie. **Noch nicht geprüft**: Menüleisten-Menü und
  Einstellungsfenster per Klick (jeder Eintrag, jedes Bedienelement), einen Bildschirm abstecken
  oder seine Auflösung bzw. Skalierung ändern, Klick auf den Hintergrund, um den Schreibtisch
  freizulegen (Sonomas „Klicken auf Hintergrundbild zeigt Schreibtisch“), Stage Manager, Mission
  Control, Schreibtisch-Widgets, Vollbild-Spaces, ein echter Ruhezustand mit Aufwachen und
  Sperren/Entsperren (die Pausenlogik lief mit simulierten Bedingungen) und die
  Mikrofon-Ansichten mit echtem Mikrofon (Freigabe-Dialog, nachträgliche Freigabe,
  Geräteauswahl, Abstecken).
- „Bei Anmeldung starten“ einschalten: es nutzt `SMAppService.mainApp`, aus der installierten App
  ist es noch nicht ausprobiert (vor dem Registrieren meldet der Status „not found“).
- Die CI- und Release-Workflows auf einem GitHub-Runner (Xcode 16): sie sind nie gelaufen, ob der
  Code mit dem Swift von Xcode 16 übersetzt, ist also ungeprüft (hier gebaut mit Swift 6.4).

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

Die Version steht in `VERSION`. Ein Tag `v<VERSION>` soll
`termstats-Desktop-v<VERSION>-macOS-arm64.zip` samt `.sha256` bauen, testen und veröffentlichen
(GitHub Actions, `.github/workflows/release.yml`). **Noch ist kein Release veröffentlicht; die
Workflows sind auf GitHub nie gelaufen (Abrechnung) – aus dem Quelltext bauen.**
`Scripts/package_release.sh v<VERSION>` baut dasselbe Zip lokal nach `build/release/`.

## Lizenz

MIT
