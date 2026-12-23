# AIronQuads – Zwift-Funktionen ohne Abo

Stand 14.12.2026. Bis zum 13.12.2026 hieß der Bereich „Rolle“, danach kurz „AIronSquads“ (Umbenennungen:
`docs/decisions.md`, „2026-12-13 – AIronSquads statt Rolle“ und „2026-12-14 – AIronQuads statt AIronSquads“). Die
Gruppenfahrten mit Freunden heißen weiter Squads. Begründung der Entscheidungen in `docs/decisions.md`, Abschnitt
„2026-12-13 – Rolle ohne Zwift-Abo“.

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
| Zwift Click v2 | Zwift-Dienst unter `FC82` (Kennlinien wie `00000001-19ca-…`), Herstellerdaten `0x094A` | Tasten → schalten; rechte Hälfte: „+“ schwerer, „B“ leichter; linke: „−“ leichter; jede Taste frei belegbar (Phase S11) |
| Pulssender | Heart Rate (`0x180D`) | wie in der Live-Einheit (`HeartRateMonitor`) |

Click v2: Die rechte Hälfte meldet immer. Die linke arbeitet seit dem 15.12.2026 genauso (Phase S20), solange
„Ohne Zwift-App betreiben“ an ist (`bluetooth.leftKeepAlive`, Standard an): Ist sie nicht in der Zwift-App
freigeschaltet (kostenloses Konto, etwa einmal am Tag), meldet sie sich nach etwa einer Minute als gesperrt, und die
App startet sie neu (ein Byte `0x18`). Danach verbindet sie still wieder, ohne „Verbindung unterbrochen“, und die
Hälfte meldet eine weitere Minute; ein, zwei Sekunden lang kommen ihre Tasten dabei nicht an. Ist die Option aus,
braucht die linke Hälfte die Freischaltung. Tasten der rechten Hälfte, die die linke weiterreicht, zählen nur einmal.
Firmware des Click nicht aktualisieren (Hinweis der BikeControl-Entwickler). Bis zu zwei Controller sind gleichzeitig
gekoppelt und verbunden (beide Hälften; Einstellungen `bluetooth.controller` und `bluetooth.controller2`), jeder mit
eigenem Tastenstand; ein dritter ersetzt den der gleichen Art bzw. Seite.

Verbindung (14.12.2026): Bricht eine Verbindung ab, versucht es die App nach 2, 5 und 10 s und danach alle 10 s, solange
AIronQuads offen ist – der Click v2 schläft nach einer Weile ein und ist nach dem nächsten Tastendruck wieder da. Fehlt
der Trainer länger, steht „Gerät nicht erreichbar“ da, die Versuche laufen weiter. Kommt der Trainer zurück, bekommt er
gleich den letzten Befehl (Widerstand der Fahrt), und meldet sich die Zwift-Schaltung erst später, geht der Gang dann an
sie. Übernimmt eine andere App die Steuerung oder startet der Trainer neu (FTMS-Status bzw. Antwort „Control not
permitted“), fordert die App sie neu an und wiederholt den letzten Befehl, höchstens alle 5 s.

Kalibrieren (Phase S10): Unter „Geräte“ steht „Kalibrieren (Spin-Down)“, wenn der Trainer die FTMS-Fähigkeit meldet
(Bit 15 der Zielwerte, Befehl `0x13`, Ablauf über den Status `0x14`): auf Tempo in den Bereich des Trainers treten,
erst auf seine Meldung hin aufhören, auslaufen lassen, Ergebnis mit Auslaufzeit. Nicht während einer Fahrt; Abbrechen
sendet „Start or Resume“. Ohne die Fähigkeit steht dort der Weg über die App des Herstellers – beim D100 OneLap FIT,
vor der ersten Fahrt, etwa alle zwei Wochen und nach einem Transport (Entscheidung vom 14.12.2026).

Ansagen und Töne (Phase S12): Während der Fahrt sagt die Sprachausgabe des Systems jeden Abschnitt einer Einheit an
(„Schwelle: 4 Minuten, 260 Watt, Trittfrequenz 90.“), in langen Abschnitten „Noch eine Minute“, piept die letzten drei
Sekunden vor einem Wechsel und meldet das Ende, dazu fällige Verpflegung und einen Anstieg 500 m vor dem Fuß. Wählbar
auf der Startseite (Ansagen, nur Töne, aus; `trainer.cues`) und während der Fahrt über den Knopf oben; eine Taste kann
den Stand ansagen („Ansage wiederholen“). Regeln in `coach_core/src/trainer/ride_cues.dart`, Ausgabe in
`lib/services/trainer/ride_voice.dart` (`flutter_tts`, Töne wie die Pausentöne im Gym). Unter iOS als Wiedergabe
(Phase S15): Ansagen und Töne kommen auch bei gesperrtem Bildschirm und eingeschaltetem Stummschalter; Musik läuft
weiter und wird nur während einer Ansage leiser.

Sperrbildschirm (Phase S14): Während der Fahrt steht sie wie die Gym-Einheit auf dem Sperrbildschirm und in der Dynamic
Island (Android: laufende Mitteilung) – für Fahrten, bei denen das Telefon gesperrt ist oder eine andere App läuft:
Abschnitt mit Ziel („Belastung · 260 W“), was danach kommt, Restzeit des Abschnitts bzw. Fahrzeit als Uhr, Fortschritt,
Watt, Trittfrequenz und Puls; auf Strecken ohne Workout Steigung und Kilometer. Knöpfe: Pause bzw. weiter und fällige
Verpflegung abhaken (wie die Tasten am Controller). Abschnitt, Pause, Ziel und Verpflegung gehen sofort, Watt und Puls
höchstens alle 5 s. Schalter unter Ich › Sperrbildschirm („Fahrt in AIronQuads“, `trainer.liveActivity`, an). Regeln in
`coach_core/src/trainer/ride_live.dart`, Anbindung in `lib/features/indoor/ride_live_activity.dart`, nativ in
`ios/CoachWidgets/WorkoutLiveActivity.swift` (`RideLiveActivity`) und `android/…/RideNotification.kt`. Ist der
Schalter aus, läuft unter Android trotzdem der Vordergrunddienst mit einer schlichten Mitteilung „Fahrt läuft“, sonst
friert Android die App bei gesperrtem Bildschirm ein (Phase S15). Den Bildschirm hält die Seite der Fahrt ohnehin an,
solange die Fahrt läuft oder pausiert.

## Schaltung

Drei Arten (`ShiftingMode`), ohne Wahl automatisch:

1. **Im Trainer:** Antwortet die eingebaute Zwift-Schaltung, gehen Übersetzung (24 Gänge, 0,75–5,49) und Steigung an
   den Trainer; er rechnet den Widerstand selbst wie in Zwift.
2. **Berechnet:** Jeder FTMS-Trainer. Die App rechnet aus Trittfrequenz, Gang und Steigung das Tempo und daraus die
   nötige Leistung und gibt sie im ERG vor (geglättet).
3. **Über die Steigung:** Jeder Gang verändert die Steigung um 0,5 %.

Im ERG (Einheit, FTP-Test) verschieben die Tasten das Ziel um je 5 W. Ist „Im Trainer“ gewählt, die Zwift-Schaltung
antwortet aber nicht, rechnet die App („Berechnet“) und sagt es – sonst bliebe der Gang ohne Wirkung. „Automatisch“
steht in der Auswahl an erster Stelle.

## Automatische Pause

An, solange nicht ausgeschaltet (Schalter auf der Startseite, `trainer.autoPause`; `AutoPause` in `coach_core`). Die
Zeit läuft ab dem ersten Tritt (Leistung ab 10 W oder Trittfrequenz ab 10 U/min); bis dahin tritt es sich leicht an.
Hört der Fahrer auf zu treten, rollt das virtuelle Rad aus (bergab weiter) und hält im Stand nach 3 s an; in einer
Einheit ohne Strecke ist die Uhr die der Einheit, dort genügen 3 s ohne Treten. Während der Pause laufen weder Zeit
noch Strecke noch Verpflegung, der Trainer lässt los; mit dem nächsten Tritt geht es mit dem richtigen Widerstand
weiter. Nicht im FTP-Test (er endet, wenn die Trittfrequenz einbricht). In der Aufzeichnung ist die Pause eine Lücke
wie bei „Pause“.

## Teilphasen

| Phase | Inhalt | Stand |
|---|---|---|
| 1 | Geräte koppeln, freie Fahrt mit Gängen und Steigung, Einheiten aus dem Plan im ERG, FTP-Rampentest mit „FTP übernehmen“, Auswertung | erledigt (PR #222) |
| 2 | Strecken: GPX importieren, Steigung aus dem Höhenprofil, Karte und Profil, Fahrt auf der Strecke (SIM), Katalog der Rennstrecken | erledigt (PR #222) |
| 2b | Steigung spürbar: Höhen aus dem Geländemodell, Wind, Steigungsgefühl, Routenplaner → AIronQuads, Lieblingsrennen oben | erledigt |
| 2c | Navigationsansicht: Karte in Fahrtrichtung wie in Karten-Apps, Fahrer als Pfeil, folgt flüssig | erledigt |
| 3 | Aufzeichnung: FIT-Datei, Verlauf, Garmin Connect, Health, intervals.icu | erledigt |
| 2d | Rennkatalog: alle Ironman, Ironman 70.3 und Challenge (Lang-, Mittel- und 100er-Distanz) mit Suche, Filter und Regionen; geladene Datei bekommt den Namen des Rennens | erledigt |
| 2e | Widerstand an Steigungen: Steigungsgrenze des Trainers, darüber berechnete Watt; Anzeige des Widerstands; nächster Anstieg; Teilstück und einzelne Anstiege fahren | erledigt |
| S1 | Umbenennung: aus „Rolle“ wird AIronQuads (Texte, Titel, Schlüssel, Konzept) | erledigt |
| S2 | Teilstrecken: ganze Strecke, nach Kilometern ab einem Startpunkt oder nach Zeit | erledigt |
| S3 | Eigene Workouts (Watt, % FTP, Pulszone) erstellen und auf einer Strecke fahren, ERG oder Simulation | erledigt |
| S4 | Fuel Planner: Verpflegungsplan zur Fahrt, Hinweise während der Fahrt, Abhaken ins Ernährungstagebuch | erledigt |
| S5 | Historie und Bestzeiten: Strecken und Teilstücke, Vergleich mit früheren Fahrten (Ghost) | erledigt |
| S6 | Squads: gemeinsam mit Freunden fahren (Code, Link, Freundesliste), Freunde live auf Karte und Profil | erledigt |
| S7 | Durchsicht: automatische Pause, Wiederverbinden ohne Aufgeben, Steuerung zurückholen, „Im Trainer“ ohne Schaltung, „Automatisch“ wählbar, Squad ersetzt keine laufende Fahrt | erledigt |
| S8 | Rennplan: Zielintensität, Watt je Abschnitt und Anstieg, Radzeit, Verpflegung danach; Plan-Watt als Ziel oder im ERG | erledigt |
| S9 | Zwift-Workouts (`.zwo`) importieren: Knopf unter „Eigene Workouts“ und Datei von außen | erledigt |
| S10 | Kalibrieren: Spin-Down über FTMS, wenn der Trainer es anbietet, sonst Hinweis auf die App des Herstellers (D100: OneLap FIT) | erledigt |
| S11 | Tasten frei belegen: kurz und lang, Schwerer, Leichter, Pause / Weiter, Verpflegung abhaken; Taste durch Drücken erkennen | erledigt |
| S12 | Ansagen und Töne: Abschnitte mit Watt, Countdown, letzte Minute, Ende, fällige Verpflegung, Anstieg in 500 m; Ansagen, nur Töne oder aus; Stand per Taste | erledigt |
| S13 | Squads mit Workout: gemeinsam ein Workout im ERG ohne Strecke, jede Person nach ihrer FTP und ihrem Maximalpuls; Ziel-Watt der anderen und wie nah sie dran sind; Workout auch auf einer Squad-Strecke | erledigt |
| S14 | Fahrt auf dem Sperrbildschirm: Live-Aktivität (iOS) bzw. laufende Mitteilung mit Vordergrunddienst (Android) mit Abschnitt, Ziel, Uhren, Watt, Trittfrequenz und Puls; Pause bzw. weiter und Verpflegung abhaken per Knopf | erledigt |
| S15 | Fahrt bei gesperrtem Bildschirm: Ansagen und Töne unter iOS als Wiedergabe (auch gesperrt und mit Stummschalter, Musik nur während der Ansage leiser, Hintergrundmodus `audio`); Android hält den Vordergrunddienst auch ohne Anzeige auf dem Sperrbildschirm | erledigt |
| S17 | Am Ziel weiterfahren: Schalter unter „Wie weit?“; nach Kilometern bzw. Zeit sagt AIronQuads das Ziel an, wertet Strecke und Ziel und fährt ohne Grenze weiter, bis man beendet (spätestens am Ende der Strecke); eine Fahrt, eine Aufzeichnung | erledigt |
| S18 | Geteilte Strecken: jede geladene Strecke (GPX, Rennstrecke, Routenplaner), auch alle schon gespeicherten, sehen und fahren alle mit AIronLudi-Konto; je Strecke „Nur für mich“; Rennen laden eine geteilte Strecke direkt; ohne Konto bleibt alles auf dem Telefon | erledigt |
| S19 | Offene Events: Squad mit fester Startzeit (bis 14 Tage voraus), für alle mit Konto unter „Events“ (je Event abschaltbar), beitreten ohne Code, Erinnerung 10 Minuten vorher, Start zur festen Zeit, alle live auf Karte und Profil; dazu Wiederverbinden nach einem Zeitlimit unter iOS und Zwift-Dienst `FC82` für den Click v2 | erledigt |
| S20 | Linke Hälfte des Click v2 wie die rechte: „Ohne Zwift-App betreiben“ (Standard an) startet sie bei „gesperrt“ (bzw. nach 75 s Stille) neu, stilles Wiederverbinden, weitergereichte Tasten der rechten Hälfte nur einmal | erledigt |
| S21 | Zone-2-Modus: locker Grundlage fahren nach Zeit, Kilometern oder Strecke; ERG hält 65 % FTP, mit Pulssender folgen die Watt dem Puls in Zone 2 (60–70 % HFmax) | erledigt |
| S22 | FTP-Test-Erinnerung: regelmäßig (Standard alle 6 Wochen, einstellbar) an einen neuen FTP-Test erinnern, anhand des letzten Tests; lokale Mitteilung, Tippen öffnet AIronQuads | erledigt |
| S23 | Schwerste Gänge einstellbar (100–160 %, obere Gänge gestreckt) und Karte der Fahrt im Vollbild mit Leistung, Zeit, Steigung und Rest | erledigt |
| S24 | FTP-Test über 20 Minuten neben der Rampe: 95 % der besten 20 Minuten, Testblock im ERG mit 5-W-Schritten am Controller | erledigt |
| S25 | Strecken in 3D: Sicht hinter dem Fahrer mit Gelände, Häusern, Wald und tretendem Radfahrer (gezeichnet), auf der Fahrtkarte und im Vollbild, umschaltbar auf 2D | erledigt |
| S26 | Radrennen im Rennkatalog: Mallorca 312 und alle 21 Etappen der Tour de France 2027, GPX direkt per Tipp | erledigt |
| S27 | Mehr Wahl beim Fahren: Strecke weiterfahren, ERG und Simulation umschalten, Leistungsband in Zonenfarben, nach dem Workout auf der Strecke weiter, geschätzte Zeit, FTP nur für diese Fahrt | erledigt |
| S28 | Workout-Bibliothek mit Suche und Filtern, Vorschlag für heute, Import von `.erg` und `.mrc`, Workouts mit Freunden teilen | erledigt |
| S29 | Eigener Wattmesser und Trittfrequenzsensor per Bluetooth, mit Vorrang vor den Werten des Trainers | erledigt |
| S30 | Workouts als Text schreiben und aus `.fit` lesen, Fahrzeit im Rennkatalog | erledigt |
| S31 | Querformat auf Tablets (Fahrt zweispaltig, Vollbild mit allen Werten) und im Squad zu Freunden springen | erledigt |
| S16 | Strecken bei Ride with GPS: 155 Rennen öffnen ihre Radstrecke dort (GPX-Export mit kostenlosem Konto, „Teilen › AIronLudi“ ordnet die Datei dem Rennen zu); Roth und Almere beim Veranstalter, ohne Link die Suche. Ist die Datei gespeichert, steht das Rennen mit seiner Strecke statt des Links da und öffnet sie; eine neue Datei zum Rennen ersetzt die alte | erledigt |
| 4 | Street View entlang der Strecke (eigener Google-Schlüssel, nie im Repo) | zurückgestellt (Wunsch vom 13.12.2026: es bleibt bei 2D) |
| 5 | 3D-Ansicht im Stil von Tuna (OpenStreetMap mit Gelände; Cesium als Möglichkeit) | erledigt am 22.12.2026 mit MapLibre GL JS und three.js (Phase S25) |

## Rennstrecken (Phase 2)

GPX-Dateien von Veranstaltern kommen **nicht ins Repo** (öffentlich, fremde Rechte). Die App lädt sie beim Nutzer:
direkt, wo der Veranstalter eine Datei anbietet (Challenge Roth, Mallorca 312) oder ein Anbieter sie frei zum Download stellt (Etappen der Tour de France 2027), sonst öffnet sie die Radstrecke bei Ride with GPS
(155 Rennen; GPX-Export mit kostenlosem Konto), die Seite des Veranstalters bzw. die Suche danach. Die geladene Datei (GPX oder ZIP) reicht ein Tipp im Browser bzw. in *Dateien* oder „Teilen › AIronLudi“:
Die App speichert sie, holt fehlende Höhen aus dem Geländemodell und öffnet die Vorschau der Strecke; während einer
Fahrt bleibt es beim Hinweis. Alternativ *AIronQuads › Strecken › Datei laden*. Katalog:
`coach_core/src/trainer/race_courses.dart`.

**Dateien von außen:** iOS meldet die App für GPX (`com.topografix.gpx`, eigene Typdeklaration) und ZIP als
„Öffnen in“-Ziel an (`CFBundleDocumentTypes`, Rang *Alternate*); die Datei kommt über den Scene-Delegate
(`FileBridge` in `AppDelegate.swift`) bzw. als Rückfall aus `Documents/Inbox`. Android nimmt `VIEW` mit GPX-Typen und
`SEND`/`SEND_MULTIPLE` mit GPX, XML, ZIP und `application/octet-stream` an (`ReceiveFileActivity`, durchsichtig,
kopiert die Datei und startet die App). Beide legen eine Kopie unter `incoming/<id>/` im Temp- bzw. Cache-Ordner ab;
Dart holt sie über den Kanal `aironludi/files` (`take`, Hinweis `arrived`) und löscht sie nach dem Import.

**Rennkatalog (Phase 2d):** *Strecken › Alle Rennen* listet alle Ironman (Langdistanz), Ironman 70.3 und Challenge
(Lang-, Mittel- und 100er-Distanz) – Stand der öffentlichen Rennkalender 2026/2027 vom 13.12.2026, etwa 200 Rennen –
mit Suche nach Name, Ort oder Land (ohne Akzente: „jonkoping“ findet Jönköping, „nizza“ Ironman France und 70.3
Nice), Filter Ironman / 70.3 / Challenge und Gruppen nach Region. Wo der Veranstalter keine Datei anbietet, öffnet die
App die Radstrecke bei Ride with GPS (`RaceCourseLinks`, Phase S16), ohne Link die Suche danach („IRONMAN Japan South
Hokkaido Bike Course GPX“), und merkt sich das Rennen: Die nächste geladene Datei bekommt seinen Namen („Ironman 70.3
Kraichgau (Mitteldistanz)“), die Zuordnung lässt sich aufheben. Fehlt ein Rennen, sucht „Rennen nicht dabei?“ im Web.

**Strecken bei Ride with GPS (Phase S16):** Ride with GPS gibt GPX nur mit Konto heraus (kostenlos); die App
speichert deshalb nur die Kennung der öffentlichen Strecke und öffnet deren Seite. Dort *Export › GPX Track* und die
Datei mit „Teilen › AIronLudi“ öffnen – sie landet beim Rennen. Gewählt am 14.12.2026 über die öffentliche Suche:
zuerst die offizielle Strecke der Saison 2025/26 („… – ZOOT Bike Course“), sonst TriCourseInfo (2024/25), sonst die
jüngste passende Strecke; Name und Land müssen passen, die Länge höchstens 10 % von der Distanz abweichen. Ohne
passende Strecke (44 Rennen, vor allem 100er-Distanzen der Challenge) bleibt es bei der Suche. Sobald die Datei
gespeichert ist, zeigt das Rennen (in *Deine Rennen* und im Katalog) statt des Links seine Strecke mit Länge und
Höhenmetern und öffnet sie zum Fahren; Trainingsrunde und Hinweis des Veranstalters entfallen dann. Eine neue Datei
zum selben Rennen ersetzt die alte, wird die Strecke gelöscht, öffnet das Rennen wieder die Seite.

**Geteilte Strecken (Phase S18, Wunsch vom 15.12.2026):** Wer eine Strecke lädt, teilt sie mit allen, die ein
AIronLudi-Konto auf demselben Worker haben (`worker/src/shared-routes.ts`, Tabelle `shared_routes`). Geteilt wird
jede eigene Strecke – GPX- oder ZIP-Datei, Rennstrecke, Route aus dem Routenplaner, ausdrücklich auch alle schon vorher
gespeicherten (Wunsch vom 15.12.2026) –, beim Start der App, bei jeder Rückkehr in die App, beim Öffnen der Strecken
und nach jedem Import; gepackt wie im Squad (`SharedRoute.request`, höchstens 4000 Punkte, Höhen ungeglättet). Auch
Strecken ohne Höhen gehen gleich mit: Wer sie lädt, bekommt die Höhen aus dem Geländemodell, und kommen sie beim
eigenen Telefon dazu, wird die Strecke neu geteilt. In der Vorschau steht unter *Teilen* der Schalter „Nur für mich“: an nimmt die Strecke vom Server, aus
teilt sie wieder. Unter *Strecken › Geteilte Strecken* stehen die Strecken der anderen (und eigene von einem anderen
Gerät) mit Namen; Tippen lädt und öffnet sie. Ein Rennen ohne eigene Datei zeigt „Strecke von Anna“ und lädt die
geteilte Strecke direkt statt der Seite bei Ride with GPS – so muss die Datei je Rennen nur eine Person exportieren.
Dieselbe Strecke gibt es auf dem Server nur einmal (Kennung `IndoorRoute.hash`), je Person und Rennen eine; wer eine
eigene geteilte Strecke löscht, löscht sie auch für alle anderen, eine geladene fremde nur auf dem Telefon. Sperren
unter Freunde gelten in beide Richtungen. Ohne Konto bleibt alles auf dem Telefon; nach dem Anmelden wird beim nächsten
Start bzw. bei der nächsten Rückkehr in die App nachgeholt.

**Offene Events (Phase S19, Wunsch vom 15.12.2026):** Ein Event ist ein Squad mit fester Startzeit. Planen geht in der
Vorschau einer Strecke mit „Als Event planen“ oder unter *Events › Event planen* mit einem Workout im ERG: Startzeit
(5 Minuten bis 14 Tage voraus, Vorschlag zur nächsten vollen Stunde) und „Für alle mit Konto“ (an: steht unter
*Events* für alle mit Konto auf demselben Worker, beitreten ohne Code; aus: nur mit Code, Link oder Einladung, dann
unter *Squads*). Wer dabei ist, bekommt 10 Minuten vorher eine Mitteilung, die den Wartebereich öffnet; zur Startzeit
fahren alle im Wartebereich mit verbundenem Trainer gemeinsam los und sehen sich wie im Squad live auf Karte,
Höhenprofil und in der Liste. Offene Events stehen bis 2 Stunden nach dem Start in der Liste (wer später kommt, fährt
hinterher), höchstens 5 geplante je Person, höchstens 10 Mitfahrende (`worker/src/squads.ts`, Tabelle `squad_events`).

| Strecke | Quelle |
|---|---|
| IRONMAN-Rennen | Offizielle Streckenseiten auf ironman.com bieten „Bike GPX file“, ironman.com sperrt aber automatische Abrufe. Die App öffnet die Strecke bei Ride with GPS (meist Kopien der offiziellen Strecke 2025/26, „ZOOT Bike Course“); ohne passende Strecke die Suche nach der Radstrecke |
| Weitere Challenge-Rennen | challengefamily.com beschreibt die Radstrecken nur als Text oder Bild (geprüft am 13.12.2026); die App öffnet die Strecke bei Ride with GPS, sonst die Suche nach der Radstrecke; viele Mitteldistanzen sind seit 2027 „100er-Distanz“ (2 km, 80 km, 18 km) |
| Challenge Roth | Offizielles ZIP: <https://www.challenge-roth.com/files/downloads/Streckeninfo/DATEV%20Challenge%20Roth%20Bike%20Course.zip> |
| Challenge Almere-Amsterdam | Strecken auf afstandmeten.nl (Langdistanz `id=4184461`, Mitteldistanz `id=3438914`; nur zum Rennen freigegeben); Trainingsrunde: <https://afstandmeten.nl/index.php?id=4186166>; sonst selbst im Routenplaner nachzeichnen |

## Strecken fahren (Phase 2)

- **GPX lesen** nach Incyclist (`gpxFast.ts`, `gpx.ts`): Tracks (`trk`), sonst Routen (`rte`); Punkte unter 1 m
  Abstand fallen weg; fehlende Höhen übernehmen die vorige.
- **Rundkurs:** Start und Ziel höchstens 50 m auseinander (wie Incyclist) und mindestens 500 m lang (eigene Ergänzung,
  sonst wäre jede sehr kurze Strecke eine Runde). Die Höhe wird linear geneigt, damit sich die Runde schließt; nach dem
  Ziel geht es in die nächste Runde.
- **Steigung:** je Abschnitt bis zum nächsten Punkt, für den Trainer auf ±25 % begrenzt (GPS-Ausreißer); der Trainer
  begrenzt im SIM-Modus selbst weiter (D100 etwa 6 %, darüber siehe Phase 2e). Das Tempo rechnet die App mit der echten
  Steigung.
- **Glättung:** Stufen 0–5 wie Incyclist (Ausreißer, gleitender Mittelwert über Meter, Verzugsausgleich), voreingestellt
  Stufe 3 (Incyclist: aus), gemerkt unter `trainer.smoothing`.
- **Speicher:** `indoor_routes/` im Ordner des Benutzers (GPX und `index.json`), nicht in der Sicherung.

## Steigung spürbar machen (Phase 2b)

- **Deine Rennen:** Kona, Frankfurt, 70.3 Duisburg, Challenge Roth und Almere (Mitteldistanz) stehen oben im Katalog.
- **Höhen aus dem Geländemodell:** Dateien ohne Höhen bekommen sie beim Laden vom Höhendienst des Routenplaners
  (Valhalla, Stützpunkte alle 50 m); springende GPS-Höhen lassen sich in der Vorschau ersetzen. Ohne Netz bleibt die
  Strecke flach, bis die Höhen nachgeladen sind.
- **Wind:** aus, Wetter am Start (heute um diese Uhrzeit) oder selbst eingestellt. Der Gegenwind folgt der
  Fahrtrichtung; in Fahrerhöhe zählt die Hälfte des Winds aus dem Wetterbericht. Die App rechnet ihn ins Tempo und in die
  Watt (Schaltung „Berechnet“) und schickt ihn im SIM-Befehl an den Trainer.
- **Steigungsgefühl 50–150 %:** Anstiege fühlen sich steiler oder flacher an, bergab bleibt. Am deutlichsten mit der
  Schaltung „Berechnet“: Dann gibt die App die Watt vor und ist nicht an die etwa 6 % gebunden, die der D100 im
  SIM-Modus schafft (bis etwa 600 W).
- **Routenplaner → AIronQuads:** „In AIronQuads fahren“ bei Rad-Routen, z. B. Almere vor dem Renntag nachzeichnen.

## Widerstand an Steigungen (Phase 2e)

- **Steigung des Trainers** (Vorschau einer Strecke, Abschnitt „Trainer“; `trainer.maxGrade`, 0 = keine Grenze):
  Vorschlag 6 % für Van Rysel D100 bzw. Magene T110, sonst keine Grenze. Über der Grenze gibt die App im Modus „Über die
  Steigung“ (und bei „Im Trainer“ ohne eingebaute Zwift-Schaltung) die Leistung als Watt vor – aus Tempo des Trainers,
  Steigung, Wind und Gewicht (`VirtualShifting.command`, `maxGrade`). An der Grenze schließt die Leistung an.
- **Automatische Schaltung:** Ist die Strecke steiler als die Grenze, rechnet die App von selbst („Berechnet“), auch wenn
  der Trainer die Zwift-Schaltung hat – sonst würde es über der Grenze nicht schwerer. Beide Protokolle mischt die App
  nicht. Wer „Im Trainer“ ausdrücklich wählt, sieht in der Vorschau und während der Fahrt „am Limit des Trainers“.
- **Anzeige während der Fahrt:** was der Trainer gerade bekommt („Trainer: 312 W (berechnet)“, „Trainer: 6 %“) und der
  nächste Anstieg („Nächster Anstieg in 1,2 km: 2,4 km · Ø 5,1 % · 122 hm“) bzw. im Anstieg „noch 0,8 km … bis oben“
  (`RouteClimbs`: mindestens 20 hm, 300 m und Ø 2,5 %; Senken bis 10 m und Flaches bis 200 m gehören dazu).
- **Teilstück:** siehe „Wie weit?“ (Phase S2); ein Anstieg aus der Liste wird zu „Kilometer“ mit 500 m Anlauf und
  200 m Auslauf. Gefahren und aufgezeichnet wird nur das Stück (`IndoorRoute.part`, Titel mit „km a–b“).

## Wie weit? (Phase S2)

In der Vorschau der Strecke vor dem Losfahren (`RideGoal`):

- **Ganz:** von Anfang bis Ende (Rundkurs: Runde um Runde, bis man beendet).
- **Kilometer:** Startpunkt (Schieberegler in 100-m-Schritten) und Distanz in ganzen Kilometern (−/+ oder
  Schieberegler, Vorschlag 25 km). Auf Strecken ohne Runde endet die Fahrt nach der Distanz, spätestens am Ende; auf
  Rundkursen beginnt die Runde am Startpunkt (`IndoorRoute.startingAt`) und geht über das Ziel weiter, bis die
  Kilometer gefahren sind (bis 300 km).
- **Zeit:** Startpunkt und Dauer in 5-Minuten-Schritten (5–300 min, Vorschlag 60 min). Nach Ablauf endet die Fahrt
  von selbst und wird gewertet wie jede andere (Auswertung, Aufzeichnung, Verlauf); ist eine Strecke ohne Runde früher
  zu Ende, dann dort.
- Während der Fahrt steht vorn in der Zeile unter der Steigung „Ziel in 12:30 min“ bzw. „Ziel in 4,2 km“; nach dem
  Ende „Ziel erreicht“ (nicht, wenn man selbst beendet). Der Titel der Fahrt nennt die Wahl, z. B. „Roth (45 min ab
  km 12,0)“ oder „Roth (km 12,0–37,0)“.
- **Am Ziel weiterfahren (Phase S17, Wunsch vom 15.12.2026):** Schalter unter „Kilometer“ bzw. „Zeit“ (zuletzt
  gewählt, `trainer.onward`; fehlt, wenn danach nichts mehr kommt, etwa bei der ganzen Strecke oder Kilometern bis zum
  Ende). Am Ziel kommt die Ansage „Ziel erreicht. Du fährst weiter, bis du beendest.“; Strecke und Ziel werden in
  diesem Moment gewertet (Bestzeit, Ghost fürs nächste Mal). Danach geht es ohne Grenze auf `RideGoal.onward` weiter:
  ab dem Startpunkt bis zum Ende der Strecke, auf Rundkursen ohne Ende. Die Strecke beginnt wie das Teilstück, die
  gefahrenen Meter gelten weiter. Ghost und Rennplan enden am Ziel, eine Einheit läuft bis zu ihrem Ende. In der
  Zeile steht „Ziel erreicht · weiter“; Anstiege nach dem Ziel zählen beim Beenden (`climbResults(after:)`), es
  bleibt eine Fahrt mit einer Aufzeichnung (Titel ohne die Wahl, z. B. „Roth (ab km 12,0)“). Im Squad gilt die Wahl
  der Person, die ihn erstellt hat; wer beitritt, folgt dem eigenen Schalter, wenn der Squad nach Zeit bzw. über
  Runden fährt.

## Eigene Workouts (Phase S3)

Unter AIronQuads › Eigene Workouts (`CustomWorkout` in `coach_core/src/trainer/custom_workout.dart`):

- **Aufbau:** Blöcke mit Abschnitten Aufwärmen, Intervall, Erholung, Ausklang; ein Block kann 1–30 Durchgänge haben
  (z. B. 3 × 10 min Intervall + 5 min Erholung). Dauer 10 s bis 4 h je Abschnitt.
- **Ziele je Abschnitt:** Watt (50–1000 W), % FTP (30–200 %, auch als Rampe von–bis) oder Pulszone 1–5; optional eine
  Trittfrequenz. Wechselt man die Art, rechnet die App den Wert mit der FTP um.
- **Vorlagen:** Sweet Spot 3 × 10 min, VO2max 5 × 3 min, Grundlage 60 min in Zone 2 – öffnen sich als Kopie.
- **Zwift-Workouts (`.zwo`, Phase S9):** „Zwift-Workout importieren“ oder die Datei antippen („Öffnen in“, auf
  Android „Teilen › AIronLudi“). `ZwoReader` (`coach_core/src/trainer/zwo_reader.dart`) macht daraus ein eigenes
  Workout in % FTP: `Warmup`/`Cooldown` (Rampe), `SteadyState`, `Ramp`, `IntervalsT` (Block mit Wiederholungen, auch
  mit Rampen), Trittfrequenz (`Cadence`, `CadenceResting`). Unter 60 % FTP gilt ein Abschnitt als Erholung. Was es
  so nicht gibt, sagt der Hinweis nach dem Import: `FreeRide` wird 50 % FTP, `MaxEffort` 150 % FTP, Abschnitte unter
  10 s dauern 10 s, höchstens 30 Wiederholungen, Texte während der Einheit fallen weg, unbekannte Abschnitte werden
  gezählt und übersprungen. Lauf-Workouts lehnt die App ab. Danach öffnet sich das Workout zum Ansehen.
- **Fahren ohne Strecke:** wie ein Plan-Workout im ERG (der Trainer hält die Watt).
- **Fahren auf einer Strecke:** in der Vorschau der Strecke „Workout“ wählen und den Modus:
  - **ERG:** Der Trainer hält die Watt des Workouts, die Steigung ändert nur das Tempo.
  - **Simulation:** Die Steigung bestimmt den Widerstand; das Workout gibt die Ziele vor, man trifft sie mit Gang und
    Trittfrequenz.
  - Ohne ERG-fähigen Trainer gilt Simulation. Die Fahrt endet mit dem Workout (oder vorher am Ende der Strecke bzw.
    nach „Wie weit?“), Titel „Workout · Strecke“, Runden je Abschnitt.
- **Pulszone im ERG:** Start mit dem typischen Anteil der FTP der Zone (50/65/82/97/110 %). Nach 60 s im Abschnitt
  prüft die App alle 15 s den Puls: über der Zone 5 W weniger, darunter 5 W mehr (höchstens ±150 W); neuer Abschnitt,
  neue Rechnung. Zonen aus der höchsten Herzfrequenz (50–60–70–80–90 %).
- **Anzeige während der Fahrt:** aktueller Abschnitt mit Restzeit, Ziel und aktuelle Watt (grün innerhalb von 5 %),
  Pulsbereich bei Zonen, „Gesamt noch“ und der nächste Abschnitt; Profil des Workouts mit Position.
- **Speicher:** Einstellung `coach.trainerWorkouts` (je Benutzer, in der Sicherung).

## Verpflegung (Phase S4)

In der Vorschau der Strecke schaltet „Verpflegung planen“ den Fuel Planner zur Fahrt ein (der Schalter merkt sich
die Wahl):

- **Plan:** Rad drinnen (kein Fahrtwind), Profil und Produkte aus dem Fuel Planner, Start jetzt. Dauer aus „Wie
  weit?“, dem Workout oder der Strecke (mit FTP-Watt über die Steigungen geschätzt), Intensität aus dem Workout oder
  gewählt (Locker, Tempo, Schwelle). Regeln in `docs/FUEL_PLANNER_SCIENCE.md`, Abschnitt 1. Unter 30 min kein Plan.
- **Vorschau:** Dauer und Einnahmen („≈ 1:30 h · 4 Einnahmen alle 20 min“), Kohlenhydrate, Trinken und Natrium je
  Stunde, „Plan ansehen“ öffnet den ganzen Plan (vorher, danach, Packliste, ins Tagebuch).
- **Während der Fahrt:** Ist eine Einnahme dran, steht sie oben über der Karte („Zeit für 1 × Gel klassisch (25 g KH)
  + 100 ml Wasser“), das Telefon vibriert kurz. „Erledigt“ trägt sie ins Ernährungstagebuch ein (mit „Rückgängig“),
  „Auslassen“ nicht. Eine nicht abgehakte Einnahme bleibt dran, bis man sich entscheidet. Sonst steht unter der Karte
  die nächste („In 12 min: …“) und der Stand („1 von 4 eingenommen“).
- **Auswertung:** „Verpflegung: 3 von 4 Einnahmen · 75 g KH · 400 ml“.

## Rennplan (Phase S8)

In der Vorschau einer Strecke ohne Workout plant „Rennplan“, wie hart wo gefahren wird (`RacePacing` in
`coach_core/src/trainer/race_pacing.dart`):

- **Ziel:** Intensität als Anteil der FTP (50–100 %) für die normalisierte Leistung (NP). Vorschlag nach der Länge
  (Distanzgrenze bzw. Strecke): ab 150 km 72 %, ab 70 km 80 %, sonst 85 %. Ohne FTP rechnet die App mit 200 W.
- **Verteilung:** In 100-m-Schritten bekommt jede Steigung einen Faktor zur Grundleistung: bergauf je Prozent 3 % mehr,
  höchstens 15 % (ab 5 %); bis −2 % fast gleich (−2,5 % je Prozent); darunter stärker weniger, ab −6 % nur noch 30 %
  (rollen lassen). Die Grundleistung wird halbiert gesucht, bis die NP der ganzen Fahrt dem Ziel entspricht. Das
  Tempo je Schritt kommt aus derselben Fahrphysik wie die Fahrt (Gewicht, Luft, Rollen, Wind).
- **Vorschau:** Radzeit und Tempo, NP, Ø Watt, TSS und kJ, Watt nach Gelände (Ebene, 3 %, 6 %, −4 %), die ersten fünf
  Anstiege mit Watt und Dauer. Wind von Hand bzw. aus der Vorhersage, sobald sie da ist.
- **Während der Fahrt:** Karte „Rennplan“ mit den Plan-Watt hier, der Leistung der letzten 30 s (grün im Ziel ± 5 %,
  sonst gelb), wie weit vor oder hinter der geplanten Zeit an dieser Stelle und den Watt am nächsten Anstieg.
  Mit „Trainer hält die Plan-Watt“ stellt der Trainer sie im ERG ein (Schalten verschiebt um 5 W), sonst bestimmt die
  Steigung den Widerstand und die Plan-Watt sind das Ziel.
- **Grenzen:** Distanz- und Zeitgrenzen gelten wie bei „Wie weit?“; ein Rundkurs ohne Grenze wiederholt den Plan
  Runde für Runde. Mit Workout gibt es keinen Rennplan (das Workout gibt die Watt vor).
- **Verpflegung:** Mit Rennplan kommen Dauer und Intensität aus dem Plan (NP ab 90 % FTP wie Schwelle, ab 76 % wie
  Tempo, sonst locker).

## Bestzeiten und Ghost (Phase S5)

Jede Fahrt auf einer Strecke bleibt wie bisher im Verlauf (FIT, Garmin, Health, intervals.icu). Dazu merkt sich die
App je Benutzer die Bestwerte (`RideRecords`, Einstellung `coach.trainerRecords`):

- **Strecke und Ziel:** Bestwerte gelten je Strecke und Wahl unter „Wie weit?“ (ganze Strecke, Teilstück ab
  Startpunkt, Zeit). Bei Kilometern und ganzer Strecke zählt die kürzeste Zeit, bei Zeit die weiteste Strecke; dazu
  die meisten Watt im Mittel. Es zählen nur Fahrten bis zum Ziel.
- **Anstiege:** Jeder ganz gefahrene Anstieg (wie in der Anstiegsliste) bekommt seine Bestzeit, gleich auf welcher
  Strecke oder in welchem Teilstück; bei Runden zählt die schnellste. Erkannt wird der Anstieg an der Lage von Anfang
  und Ende.
- **Vorschau:** Bereich „Bestzeiten“ mit Bestzeit (oder weitester Strecke), „Meiste Leistung“, den Anstiegen mit
  Bestzeit und dem Schalter „Gegen deine Bestzeit fahren“.
- **Ghost:** Die beste Fahrt fährt mit: grauer Punkt auf der Karte, gestrichelte Linie im Höhenprofil und unter dem
  Profil der Abstand („Ghost: 0:42 hinter dir“, bei Zeitzielen in Metern), grün voraus, orange zurück. Der Ghost
  folgt der Spur der Bestzeit (Sekunden je 100 m).
- **Auswertung:** neue Bestwerte als Liste („Neue Bestzeit: 52:10 (1:05 schneller)“, „Meiste Leistung: 231 W im
  Mittel (+12 W)“, „Anstieg 1,2 km mit 6 %: 4:05 (0:20 schneller)“); bei der ersten Fahrt der Hinweis, dass ab jetzt
  der Ghost mitfährt.

## Squads (Phase S6)

Ein Squad ist eine gemeinsame Fahrt auf derselben Strecke oder mit demselben Workout. Jede und jeder fährt auf dem eigenen Trainer zu Hause;
die App tauscht nur den Stand. Voraussetzung ist ein Konto am Worker (wie bei Freunde & Liga), Health und Gewicht
sind nicht nötig.

- **Erstellen:** In der Vorschau einer Strecke „Mit Freunden fahren“. Strecke und Wahl unter „Wie weit?“ (ganze
  Strecke, ab Kilometer, nach Zeit) gehen an den Worker, dazu ein Code aus sechs Zeichen (ohne 0/O und 1/I, angezeigt
  als „ABC 234“). Strecken mit Höhen aus dem Geländemodell müssen erst fertig geladen sein.
- **Beitreten auf drei Wegen:** Code eingeben (Bereich „Squads“ auf der Startseite, „Squad beitreten“), Link öffnen
  (`https://<worker>/q/<code>` aus „Link teilen“; die Seite öffnet die App über `coach://squad?…` bzw.
  `ironludi://squad?…`) oder eine Einladung an Freunde aus der Freundesliste („Freunde einladen“). Eingeladene sehen
  den Squad in der Liste der Startseite. Zwischen Personen, von denen eine die andere blockiert hat, gibt es keinen Zugang zu den Squads der anderen.
- **Wartebereich:** Karte der Strecke, Code, Mitglieder mit Status (hat den Squad erstellt, eingeladen, dabei),
  Schalter „W/kg zeigen“ (aus; je Benutzer gespeichert in `coach.squadShareWkg`). Wer erstellt hat, startet
  „Gemeinsam starten (in 10 s)“: Alle Bereiten fahren nach dem Countdown gleichzeitig los. „Schon losfahren“ geht
  jederzeit; wer später dazukommt, fährt einfach los. Eine Fahrt, die noch läuft (etwa wenn der Link während der Fahrt
  kommt), ersetzt der Squad nie: „Losfahren“ ist dann gesperrt mit Hinweis, und von selbst startet er nur, wenn keine
  Fahrt und keine offene Auswertung da ist.
- **Während der Fahrt:** Alle zwei Sekunden geht der eigene Stand an den Worker (Meter auf der Strecke, Watt, km/h,
  Zeit, im Ziel; W/kg nur mit Schalter), zurück kommen die Stände der anderen. Freunde erscheinen als farbige Punkte
  mit Anfangsbuchstaben auf der Karte und als Linie im Höhenprofil (für Bildschirmleser „Mia bei 1,2 km“). Die Liste
  „Squad“ unter der Fahrt zeigt alle nach Platz: Abstand in Metern und Sekunden („120 m · 0:14 · vor dir“), Watt,
  W/kg und km/h; im Ziel mit Zeit, ohne Meldung seit 15 s „Verbindung weg“.
- **Workout mit Freunden (Phase S13):** Unter „Squads“ startet „Workout mit Freunden“ einen Squad ohne Strecke: ein
  Workout aus dem Plan der Woche, aus „Eigene Workouts“ oder aus den Vorlagen. Es geht nicht in Watt an den Worker,
  sondern in Promille der FTP und als Pulszone; jede Person fährt es im ERG mit ihrer eigenen FTP (ohne FTP 200 W)
  und ihrem Maximalpuls. Die Liste zeigt dann keinen Platz und keine km/h, sondern je Person Ziel und Treffer
  („Ziel 200 W · 105 %“) und die Watt. Wer auf einer Strecke einen Squad mit eigenem Workout erstellt, gibt das Workout
  und die Wahl „ERG“ ebenso an alle weiter.
- **Ende:** Die eigene Fahrt endet wie sonst (Auswertung, Verlauf, Export). Wer erstellt hat, kann den Squad beenden,
  alle anderen können ihn verlassen. Ein Squad verfällt nach zehn Stunden; höchstens zehn Mitglieder und drei offene
  Squads je Konto.
- **Daten:** Puls, Gewicht und Position außerhalb der Strecke gehen nie an den Worker. Mit dem Konto werden auch
  seine Squads und Mitgliedschaften gelöscht.

## Aufzeichnung (Phase 3)

- Jede Sekunde ein Messwert mit Uhrzeit (gleichmäßig ab Start bzw. nach jeder Pause), auf Strecken mit Position und
  Höhe. Am Ende eine FIT-Aktivität (`RideRecording`): Rad, Unterart „Indoor-Radfahren“ bzw. auf Strecken „virtuelle
  Aktivität“ mit GPS, Start/Stopp je Pause, Runden je Abschnitt einer Einheit, Sitzung mit NP, IF, TSS und FTP.
- Ab einer Minute steht die Fahrt von selbst im Verlauf (wieder löschbar); die Detailseite zeigt Verlauf und Runden
  aus der FIT-Datei. Von der Auswertung aus: Garmin Connect, Apple Health / Health Connect, intervals.icu (mit dem
  API-Key aus dem Saisonplan) und „FIT-Datei teilen“ (Strava, TrainingPeaks und andere).

## Karten und 3D

- **Google Photorealistic 3D Tiles:** für Konten im EWR (Deutschland) seit 08.07.2025 gesperrt – scheidet aus.
- **Street View:** 5 000 Panoramen im Monat frei, danach kostenpflichtig; Namensnennung Pflicht, kein Zwischenspeichern.
  Nur mit eigenem Schlüssel des Nutzers.
- **3D:** OpenStreetMap mit Geländemodell (frei); Cesium ion hat einen kostenlosen Plan für private, nicht kommerzielle
  Nutzung. Ein Entwurf mit MapLibre GL JS in einer WebView (Gelände aus den Terrarium-Kacheln, Kamera hinter dem
  Fahrer) lief am 13.12.2026 als Vorschau; auf Wunsch des Nutzers zurückgestellt zugunsten der Navigationsansicht.
- **Navigationsansicht (Phase 2c):** Die 2D-Karte der Fahrt ist wie in Karten-Apps ausgerichtet: Fahrtrichtung oben
  (Richtung zu einem Punkt 80 m voraus, `RideCamera`), der Fahrer als Pfeil im unteren Drittel, Zoom 16; jede neue
  Stelle gleitet sie in knapp einer Sekunde an (Position linear, Drehung auf dem kürzeren Weg). Gefahrenes hell, der
  Rest kräftig mit weißem Rand. Auf einer Strecke steht die Karte oben über den Messwerten.

## Feste Watt und Radtyp (21.12.2026)

- **Feste Watt:** Startzeile „Feste Watt“. Der Trainer hält eine Zielleistung im ERG (Vorschläge nach FTP von Locker
  bis Schwelle). Hoch- und Runterschalten (Zwift Click, Tasten, Knöpfe in der App) ändert sie um 5, 10 oder 25 W.
  Offen oder nach Zeit, km oder Strecke (`PowerHold`, `RideKind.power`).
- **Radtyp:** In der Startansicht wählbar (Rennrad, Aero, Zeitfahren/Triathlon, Gravel Schotter/Gelände, MTB,
  Trekking). Setzt CdA, Rollwiderstand und Radgewicht der Simulation (`BikeType`, Einstellung `trainer.bike`).

## Warum nicht Incyclist oder ein anderes Programm

Geprüft am 12./13.12.2026: Incyclist (frei, Click v2 seit 26.12.1, Street View nur am PC, kein FTP-Test, für den
Nutzer umständlich), MyWhoosh (frei, Click nur über Zusatz-Apps), TrainingPeaks Virtual (Premium), Biketerra (frei
nur eine Strecke), Rouvy (Abo, gehört seit April 2026 zu Zwift). Das ganze Incyclist-Repository zu kopieren scheidet
aus: Der iOS-Build hängt am Server von Incyclist, und es ist ein anderer Stack (TypeScript, Electron, React Native).
Übernommen und nach Dart übertragen sind die MIT-lizenzierten Teile aus `incyclist/devices` (Protokolle) und
`incyclist/services` (Strecken, Glättung), siehe `THIRD_PARTY_NOTICES.md`. Die Desktop-App hat keine LICENSE-Datei
(ihre `package.json` nennt MIT); laut Nutzer hat der Entwickler die Übernahme am 13.12.2026 erlaubt. Wird Code daraus
übernommen, kommt er mit diesem Vermerk in `THIRD_PARTY_NOTICES.md`; besser wäre eine schriftliche Bestätigung oder eine
LICENSE-Datei im Repository von Incyclist.
