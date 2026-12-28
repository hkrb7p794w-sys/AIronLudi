# Spec: Journey – mit eigenen Kilometern zum Traumziel

Stand: 2026-12-28

## Ziel

Gelaufene, geradelte und geschwommene Kilometer sollen mehr sein als eine Zahl. Wer eine Journey startet, wählt eine
Startstadt und ein Traumziel und reist mit jeder Aktivität ein Stück weiter: auf einer Karte, über Zwischenstationen, mit
geschätzter Ankunft und einem Stempel im Reisepass am Ziel. Das ergänzt die Trophäen um ein Ziel, das man sich selbst aussucht.

## Entscheidungen

- **Name:** Die Funktion heißt auch auf Deutsch „Journey“, die Überschrift „Your Journey“. Der übrige Text ist deutsch.
- **Start und Ziel:** Städte aus einer Liste in der App, keine Adresse, kein GPS. Beides bleibt auf dem Gerät und in der eigenen Sicherung (Annahme).
- **Strecke:** Luftlinie über Zwischenstationen, ohne Kartendienst. Die App sagt das auch so (Annahme).
- **Was zählt?** Je Journey eine Auswahl: Laufen, Rad, Schwimmen oder alles zusammen. Alles zählt 1:1 in Kilometern (Annahme).
- **Ab wann?** Ab heute oder ab einem früheren Tag mit den Kilometern, die in der App schon stehen (Annahme).
- **Anzahl:** Bis zu drei Journeys gleichzeitig, eine je Auswahl. Ein Kilometer kann also in „Laufen“ und in „alles zusammen“ zählen (Annahme).
- **Schwimmen:** Zusätzlich Vergleiche wie Ärmelkanal (33 km) und Bodensee der Länge nach (63 km).
- **Druck:** Keine Fristen, keine Erinnerung, kein Verlust bei Pausen (Schutzgrenzen wie bei den Trophäen).
- **Ausgaben:** Private App und Store, Deutsch und Englisch.

## Nicht im Umfang

- Gemeinsame Journeys mit Freunden, Anzeige bei Freunden, Server, Kartenkacheln, Straßenrouten, Homescreen-Widget
- Ländergrenzen auf der Karte (umstrittene Grenzen) und Fotos der Städte (Rechte)

## Technischer Kontext

- Kilometer je Tag und Sportart wie in `TrophyProgress.compute` (`packages/coach_core/lib/src/game/trophies.dart`) über `ActivityFeed.entries`, damit Doppeltes aus Uhr und Health nur einmal zählt.
- `TrophyService` (`lib/services/social/trophy_service.dart`) ist das Vorbild für Dienst, Hinweiskarte und Neurechnen.
- Trophäen: `packages/coach_core/lib/src/game/trophy_catalog.dart`, Kennungen nie ändern. `TrophyScreen` in `lib/features/game`.
- Sicherung: `AppBackup` (`packages/coach_core/lib/src/report/app_backup.dart`), neue Felder nur optional.
- Kilometer erscheinen in Meilen, wenn die Person das eingestellt hat (`Units`).

## Tickets

### T1: Städte und Strecke mit Zwischenstationen

- **Status:** offen
- **Abhängig von:** –
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/journey/journey_cities.dart`, `packages/coach_core/lib/src/journey/journey_route.dart`, `packages/coach_core/lib/src/l10n/en`, `packages/coach_core/lib/coach_core.dart`, `packages/coach_core/test/journey`

**Ziel:** Aus zwei Städten entsteht eine feste Strecke mit Länge und Zwischenstationen.

**Kontext:** `JourneyCity(id, name, country, latitude, longitude)` mit `JourneyCities.all`, `byID` und `search(text)` (deutsch und englisch, ohne
Rücksicht auf Umlaute und Groß- und Kleinschreibung). `JourneyRoute.between(from, to)` liefert `stops` (Stadt und Kilometer ab Start) und `kilometers`. Entfernung
auf dem Großkreis, Erdradius 6371 km. Eine Stadt wird Station, wenn der Umweg klein bleibt. `route.position(km)` gibt den Punkt auf dem Großkreis.

**Akzeptanzkriterien:**

- [ ] Mindestens 90 Städte in Deutschland, 10 in Österreich, 8 in der Schweiz und 150 weitere auf allen bewohnten Kontinenten; Kennungen eindeutig und nur Kleinbuchstaben, Ziffern, Bindestriche.
- [ ] Länder werden nicht als Aussage über umstrittene Gebiete gezeigt: Städte mit umstrittener Zugehörigkeit stehen nicht in der Liste.
- [ ] Berlin–Rom hat ohne Zwischenstationen 1.180 bis 1.190 km Luftlinie, mit Stationen höchstens 8 % mehr.
- [ ] Höchstens 12 Zwischenstationen, keine zwei näher beieinander als 4 % der Strecke, Kilometer streng steigend.
- [ ] Strecken über den 180. Längengrad (Tokio–Honolulu) sind richtig; Start gleich Ziel ist nicht möglich.
- [ ] Gespeichert werden die Kennungen der Stationen: Eine spätere Änderung der Liste verschiebt keine laufende Journey. `JourneyRoute.fromStops(ids)` baut sie wieder auf und gibt `null` bei unbekannter Kennung.

**Tests:** Liste (Anzahl, Eindeutigkeit, Koordinaten im gültigen Bereich, Stichproben gegen bekannte Entfernungen), Strecke, Datumsgrenze, Suche, englische Namen.

### T2: Fortschritt, Ankunft, Vergleiche und Trophäen

- **Status:** offen
- **Abhängig von:** T1
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/journey`, `packages/coach_core/lib/src/game`, `packages/coach_core/lib/src/report/app_backup.dart`, `packages/coach_core/lib/src/l10n/en`, `packages/coach_core/lib/coach_core.dart`, `packages/coach_core/test`

**Ziel:** Die App weiß, wo jemand auf der Journey steht, was als Nächstes kommt und was schon erreicht ist.

**Kontext:** `Journey(id, sport, stops, since, arrivedOn)` mit `JourneySport.run/bike/swim/all`; `JourneyLog(active, passport)` als
unveränderlicher Stand mit JSON. `JourneyProgress.compute(journey, activities, today)` liefert Kilometer, Anteil, letzte und nächste
Station mit Restkilometern, Tag der Ankunft und geschätzte Ankunft. `SwimComparison` für die Vergleiche.

**Akzeptanzkriterien:**

- [ ] Gezählt wird ab `since` bis heute, Doppeltes aus zwei Quellen nur einmal, Aktivitäten ohne Strecke gar nicht.
- [ ] Die Schätzung nutzt den Schnitt der letzten acht Wochen (bei kürzerer Journey den Zeitraum davor mit) und nennt nur Monat und Jahr; bei 0 km oder mehr als fünf Jahren gibt es keine.
- [ ] Ankunft ist der Tag, an dem die Strecke voll war. Danach bleibt sie im Reisepass, auch wenn Aktivitäten später fehlen; überzählige Kilometer verfallen nicht, sondern werden als Start der nächsten Journey angeboten.
- [ ] Höchstens eine aktive Journey je Auswahl; eine beendete kann ohne Stempel abgebrochen werden.
- [ ] Vergleiche beim Schwimmen: erreichter Vergleich und nächster mit Restkilometern; mindestens acht, sachlich geprüft, Werte mit „rund“.
- [ ] Neue Trophäen in einem eigenen Bereich „Journey“: erste Ankunft (Bronze), 1.000 km gereist (Silber), fünf Ziele (Gold), dazu Platin. Vorhandene Platin-Trophäen anderer Bereiche ändern sich nicht.
- [ ] `AppBackup` enthält den Stand als optionales Feld; ältere Sicherungen laden unverändert.

**Tests:** alle Punkte, dazu unlesbares JSON, Zeitumstellung und Aktivitäten in der Zukunft.

### T3: Weltkarte ohne Kartendienst

- **Status:** offen
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `assets/journey`, `pubspec.yaml`, `tool/journey_map.dart`, `lib/ui/journey_map.dart`, `lib/ui/tokens.dart`, `THIRD_PARTY_NOTICES.md`, `lib/features/settings/legal_screen.dart`, `test/ui`, `test/screenshots/screenshots_test.dart`

**Ziel:** Ein Baustein zeichnet Land, Wasser, Strecke, Stationen und die eigene Position, offline und in jedem Design.

**Kontext:** Umrisse aus Natural Earth (`ne_50m_land`, gemeinfrei) aus `https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/`,
vereinfacht und kompakt gespeichert, höchstens 400 kB. `JourneyMap(route, kilometers, done)` als `CustomPainter` in Mercator-Projektion, Ausschnitt um die Strecke. Neues Bild im
Prüfstand: „journey-karte“ mit einer kurzen, einer langen und einer Strecke über den 180. Längengrad.

**Akzeptanzkriterien:**

- [ ] Zurückgelegter Teil deutlich, Rest gestrichelt; Start, Ziel, erreichte und offene Stationen unterscheiden sich nicht nur durch Farbe.
- [ ] Beschriftungen überdecken sich nicht: Ziel und eigene Position haben Vorrang, der Rest entfällt bei Platzmangel.
- [ ] Hell, dunkel und alle drei Designs, Farben nur aus Tokens; große Schrift lesbar.
- [ ] Zeichnen dauert nach dem Laden nicht länger als ein Bild: Umrisse außerhalb des Ausschnitts werden übersprungen, Pfade zwischengespeichert.
- [ ] Semantics nennt Start, Ziel, Prozent und nächste Station. Während des Ladens und bei Fehlern bleibt die Strecke ohne Land sichtbar.

**Tests:** Projektion und Ausschnitt samt Datumsgrenze, Semantics, Verhalten ohne Umrisse, Größe der Datei.

### T4: Dienst und Speicherung je Benutzer

- **Status:** offen
- **Abhängig von:** T2
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/services/journey`, `lib/services/providers.dart`, `lib/services/social/trophy_service.dart`, `lib/data/settings`, `lib/data/backup`, `test/services`, `test/data`

**Ziel:** Journeys sind je Benutzer gespeichert, rechnen mit jeder neuen Aktivität nach und melden Ankünfte.

**Kontext:** `JourneyService extends ChangeNotifier` nach dem Vorbild `TrophyService`: `log`, `progressOf(journey)`, `start(…)`, `abandon(…)`, `news`, `clearNews()`. Ankünfte fließen in die `TrophyInputs`.

**Akzeptanzkriterien:**

- [ ] Nach einem Benutzerwechsel ist nichts von der anderen Person sichtbar; „Alle Daten löschen“ löscht auch die Journeys.
- [ ] Jede Ankunft und jede neue Station wird genau einmal gemeldet, mehrere auf einmal als eine Meldung.
- [ ] Sicherung und Wiederherstellung erhalten aktive Journeys und Reisepass.
- [ ] Startstadt und Ziel verlassen das Gerät nur in der eigenen Sicherung: nicht an KI, Freunde, Server oder in die anonyme Statistik.
- [ ] Die Demo zeigt eine laufende Journey.

**Tests:** alle Punkte.

### T5: Your Journey: starten, verfolgen, Reisepass

- **Status:** offen
- **Abhängig von:** T3, T4
- **UI:** ja
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `lib/features/journey`, `lib/features/game`, `lib/features/activities`, `lib/app/router.dart`, `packages/coach_core/lib/src/l10n/en`, `test/features`, `test/screenshots/screenshots_test.dart`

**Ziel:** Eine Journey ist in unter einer Minute gestartet und danach mit einem Blick zu verstehen.

**Kontext:** Einstieg im Reiter „Verlauf“ als Karte und über „Trophäen“. Neue Bilder: „journey“, „journey-start“, „journey-leer“, „journey-reisepass“, „journey-schwimmen“.

**Akzeptanzkriterien:**

- [ ] Starten: Auswahl der Sportart, Startstadt und Ziel mit Suche, Vorschläge für Ziele nach Entfernung („ab 200 km“, „ab 1.000 km“, „ab 5.000 km“), Beginn, Vorschau mit Länge und geschätzter Ankunft.
- [ ] Übersicht: Karte, „Noch 312 km bis Rom“, Prozent, nächste Station, geschätzte Ankunft, erreichte Stationen mit Tag. Darunter der Satz, dass es Luftlinie über die Stationen ist.
- [ ] Leer: ein Satz und der Knopf „Journey starten“. Ohne Aktivitäten mit Strecke steht, was zählt.
- [ ] Schwimmen zeigt zusätzlich die Vergleiche.
- [ ] Abbrechen mit Rückfrage; danach „Rückgängig“.
- [ ] Reisepass: ein Stempel je Ankunft mit Ziel, Kilometern und Tag.
- [ ] Beide Ausgaben, Meilen, doppelt große Schrift, Tap-Flächen ab 44 pt, Tablet quer, Englisch vollständig.

**Tests:** Starten, Fortschritt, leer, abbrechen und zurück, Ankunft im Reisepass, Barrierefreiheit.

### T6: Ankunft feiern und teilen

- **Status:** offen
- **Abhängig von:** T5
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/journey`, `lib/features/today`, `packages/coach_core/lib/src/l10n/en`, `test/features`, `test/screenshots/screenshots_test.dart`

**Ziel:** Wer ankommt, erfährt es auf „Heute“ und kann ein Bild davon teilen.

**Kontext:** Karte nach dem Vorbild der neuen Trophäen auf „Heute“; Teilen mit dem vorhandenen Weg der App. Neue Bilder: „heute-journey“, „journey-bild“.

**Akzeptanzkriterien:**

- [ ] Karte bei Ankunft („Angekommen in Rom“) und bei neuer Station, höchstens eine; sie verschwindet nach dem Ansehen.
- [ ] Bild mit Karte, Strecke, Kilometern, Sportart und Name der App; ohne Namen der Person und ohne Startstadt, solange sie das nicht einschaltet.
- [ ] Nach der Ankunft der Knopf „Nächste Journey“, die am erreichten Ziel startet.
- [ ] Bewegung nur, wenn „Bewegung reduzieren“ aus ist.

**Tests:** Karte, Bild mit und ohne Startstadt, nächste Journey.
