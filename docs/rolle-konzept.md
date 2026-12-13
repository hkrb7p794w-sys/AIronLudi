# Rolle – Zwift-Funktionen ohne Abo

Stand 13.12.2026. Begründung der Entscheidungen in `docs/decisions.md`, Abschnitt „2026-12-13 – Rolle ohne Zwift-Abo“.

## Ziel

Auf dem Van Rysel D100 (Bluetooth-FTMS, Zwift Cog, Zwift Click v2) fahren wie in Zwift, aber ohne Abo: schalten,
Einheiten aus dem Plan, FTP-Test, Puls, Watt, Trittfrequenz, Gang – und später echte Strecken (Ironman, Challenge
Almere) mit Karte, Street View und 3D-Ansicht. Optik als Vorbild: tunacycling.cc. Grafik darf schlichter sein,
Funktion geht vor.

## Geräte

| Gerät | Protokoll | Was die App damit tut |
|---|---|---|
| D100 (Magene T110) | FTMS (`0x1826`): Indoor Bike Data, Control Point | Watt, Trittfrequenz, Tempo lesen; ERG (Zielleistung), Steigung (SIM) |
| D100 mit Zwift Cog | Zwift-Dienst `00000001-19ca-…` („Zwift Ready“) | Übersetzung und Steigung an den Trainer (Schaltung im Trainer) |
| Zwift Click v2 | Zwift-Dienst, Herstellerdaten `0x094A` | Tasten → schalten; rechte Hälfte: „+“ schwerer, „B“ leichter |
| Pulssender | Heart Rate (`0x180D`) | wie in der Live-Einheit (`HeartRateMonitor`) |

Click v2: Die rechte Hälfte meldet immer. Die linke nur, wenn sie in der Zwift-App freigeschaltet ist (kostenloses
Konto, etwa einmal am Tag). Firmware des Click nicht aktualisieren (Hinweis der BikeControl-Entwickler).

## Schaltung

Drei Arten (`ShiftingMode`), ohne Wahl automatisch:

1. **Im Trainer:** Antwortet die eingebaute Zwift-Schaltung, gehen Übersetzung (24 Gänge, 0,75–5,49) und Steigung an
   den Trainer; er rechnet den Widerstand selbst wie in Zwift.
2. **Berechnet:** Jeder FTMS-Trainer. Die App rechnet aus Trittfrequenz, Gang und Steigung das Tempo und daraus die
   nötige Leistung und gibt sie im ERG vor (geglättet).
3. **Über die Steigung:** Jeder Gang verändert die Steigung um 0,5 %.

Im ERG (Einheit, FTP-Test) verschieben die Tasten das Ziel um je 5 W.

## Teilphasen

| Phase | Inhalt | Stand |
|---|---|---|
| 1 | Geräte koppeln, freie Fahrt mit Gängen und Steigung, Einheiten aus dem Plan im ERG, FTP-Rampentest mit „FTP übernehmen“, Auswertung | diese PR |
| 2 | Strecken: GPX importieren, Steigung aus dem Höhenprofil, Karte und Profil, Fahrt auf der Strecke (SIM), Katalog der Rennstrecken | offen |
| 3 | Aufzeichnung: FIT-Datei, Verlauf, Garmin Connect, Health, intervals.icu | offen |
| 4 | Street View entlang der Strecke (eigener Google-Schlüssel, nie im Repo) | offen |
| 5 | 3D-Ansicht im Stil von Tuna (OpenStreetMap mit Gelände; Cesium als Möglichkeit) | offen |

## Rennstrecken (Phase 2)

GPX-Dateien von Veranstaltern kommen **nicht ins Repo** (öffentlich, fremde Rechte). Die App verweist auf die
offiziellen Seiten; die Datei importiert man selbst.

| Strecke | Quelle |
|---|---|
| IRONMAN-Rennen | Offizielle Streckenseiten auf ironman.com bieten „Bike GPX file“ zum Herunterladen |
| Challenge Roth | Offizielles ZIP: <https://www.challenge-roth.com/files/downloads/Streckeninfo/DATEV%20Challenge%20Roth%20Bike%20Course.zip> |
| Challenge Almere-Amsterdam | Strecken auf afstandmeten.nl (Langdistanz `id=4184461`, Mitteldistanz `id=3438914`; nur zum Rennen freigegeben); Trainingsrunde: <https://afstandmeten.nl/index.php?id=4186166>; sonst selbst im Routenplaner nachzeichnen |

## Karten und 3D

- **Google Photorealistic 3D Tiles:** für Konten im EWR (Deutschland) seit 08.07.2025 gesperrt – scheidet aus.
- **Street View:** 5 000 Panoramen im Monat frei, danach kostenpflichtig; Namensnennung Pflicht, kein Zwischenspeichern.
  Nur mit eigenem Schlüssel des Nutzers.
- **3D:** OpenStreetMap mit Geländemodell (frei); Cesium ion hat einen kostenlosen Plan für private, nicht kommerzielle
  Nutzung.

## Warum nicht Incyclist oder ein anderes Programm

Geprüft am 12./13.12.2026: Incyclist (frei, Click v2 seit 26.12.1, Street View nur am PC, kein FTP-Test, für den
Nutzer umständlich), MyWhoosh (frei, Click nur über Zusatz-Apps), TrainingPeaks Virtual (Premium), Biketerra (frei
nur eine Strecke), Rouvy (Abo, gehört seit April 2026 zu Zwift). Das ganze Incyclist-Repository zu kopieren scheidet
aus: Die Desktop-App hat keine Lizenz, der iOS-Build hängt am Server von Incyclist, und es ist ein anderer Stack
(TypeScript, Electron, React Native). Übernommen sind nur die MIT-lizenzierten Protokolle (`THIRD_PARTY_NOTICES.md`).
