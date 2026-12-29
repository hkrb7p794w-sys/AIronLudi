# Spec: Journey – mit eigenen Kilometern zum Traumziel

Stand: 2026-12-28
Geprüft: 2026-12-28 (2a6f06e8fb)

## Ziel

Gelaufene, geradelte und geschwommene Kilometer sollen mehr sein als eine Zahl. Wer eine Journey startet, wählt eine
Startstadt und ein Traumziel und reist mit jeder Aktivität ein Stück weiter: auf einer Karte, über Zwischenstationen, mit
geschätzter Ankunft und einem Stempel im Reisepass am Ziel. Das ergänzt die Trophäen um ein Ziel, das man sich selbst aussucht.

## Entscheidungen

- **Name:** Die Funktion heißt auch auf Deutsch „Journey“, die Überschrift „Your Journey“. Der übrige Text ist deutsch.
- **Start und Ziel:** Städte aus einer Liste in der App, keine Adresse, kein GPS. Beides bleibt auf dem Gerät und in der eigenen Sicherung (Annahme).
- **Strecke:** Luftlinie über Zwischenstationen, ohne Kartendienst. Die App sagt das auch so (Annahme).
- **Was zählt?** Je Journey eine Auswahl: Laufen, Rad (auch AIronQuads), Schwimmen oder alles zusammen. Bei „alles“ zählen auch Gehen, Wandern und
  andere Sportarten mit Strecke. Alles zählt 1:1 in Kilometern (Annahme).
- **Ab wann?** Ab heute oder ab einem früheren Tag mit den Kilometern, die in der App schon stehen (Annahme).
- **Anzahl:** Höchstens eine laufende Journey je Auswahl, also bis zu vier. Ein Kilometer kann also in „Laufen“ und in „alles zusammen“ zählen (Annahme).
- **Schwimmen:** Zusätzlich Vergleiche wie Ärmelkanal (33 km) und Bodensee der Länge nach (63 km).
- **Trophäen:** Für „Ziele“ zählen Ankünfte mit mindestens 100 km an verschiedenen Zielen, für „gereiste Kilometer“ jede Aktivität nur einmal.
  Freunde sehen sie wie alle Trophäen (nur Kennung und Tag, keine Städte); der Worker bleibt unverändert.
- **Geteiltes Bild:** Ohne Schalter nur ein Ausschnitt um das Ziel, ohne Linie, Start und Stationen, damit niemand den Wohnort ablesen kann.
- **Druck:** Keine Fristen, keine Erinnerung, kein Verlust bei Pausen (Schutzgrenzen wie bei den Trophäen).
- **Ausgaben:** Private App und Store, Deutsch und Englisch.

## Nicht im Umfang

- Gemeinsame Journeys mit Freunden, Anzeige von Städten oder Fortschritt bei Freunden, Änderungen am Server, Kartenkacheln, Straßenrouten, Homescreen-Widget
- Ländergrenzen auf der Karte (umstrittene Grenzen) und Fotos der Städte (Rechte)

## Technischer Kontext

- Kilometer je Tag und Sportart wie in `TrophyProgress.compute` (`packages/coach_core/lib/src/game/trophies.dart`) über `ActivityFeed.entries`, damit Doppeltes aus Uhr und Health nur einmal zählt.
- `TrophyService` (`lib/services/social/trophy_service.dart`) ist das Vorbild für Dienst, Hinweiskarte und Neurechnen.
- Trophäen: `packages/coach_core/lib/src/game/trophy_catalog.dart`, Kennungen nie ändern. `TrophyScreen` in `lib/features/game`.
- Sicherung: Schlüssel `coach.*` kommen von selbst in `AppBackup`. Der Stand liegt unter `coach.journeys`, Neuigkeiten unter `social.journeyNews` (nur Gerät).
- Entfernungen mit `Geo` (`packages/coach_core/lib/src/routes/geo.dart`), keine zweite Rechnung.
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

**Kontext:** `JourneyCity(id, name, country, latitude, longitude)` mit `JourneyCities.all`, `byID`, `dreams` (feste Liste beliebter Ziele) und
`search(text)` (deutsch und englisch, ohne Rücksicht auf Umlaute und Groß- und Kleinschreibung). `JourneyRoute.between(from, to)` liefert `stops` (Stadt und Kilometer
ab Start, einschließlich Start bei 0 und Ziel) und `kilometers` als Summe der Teilstücke. Kandidaten für Stationen haben höchstens 4 % der Strecke Querabstand
zur Direktlinie; gewählt wird möglichst gleichmäßig. `route.position(km)` gibt den Punkt auf dem Großkreis. Manche Ortsnamen stehen schon in `l10n/en`; ein zweiter Eintrag lässt `l10n_test.dart` scheitern.

**Akzeptanzkriterien:**

- [ ] Mindestens 90 Städte in Deutschland, 10 in Österreich, 8 in der Schweiz und 150 weitere auf allen bewohnten Kontinenten; Kennungen eindeutig und nur Kleinbuchstaben, Ziffern, Bindestriche.
- [ ] Länder werden nicht als Aussage über umstrittene Gebiete gezeigt: Städte mit umstrittener Zugehörigkeit stehen nicht in der Liste.
- [ ] Berlin–Rom hat 1.180 bis 1.190 km Luftlinie und mindestens 4 Zwischenstationen; keine Strecke ist mit Stationen mehr als 8 % länger als die Luftlinie.
- [ ] Höchstens 12 Zwischenstationen, keine näher als 4 % der Strecke an Start, Ziel oder einer anderen Station, Kilometer streng steigend.
- [ ] Strecken über den 180. Längengrad (Tokio–Honolulu) sind richtig; Start gleich Ziel ist nicht möglich.
- [ ] Gespeichert werden die Kennungen der Stationen: Eine spätere Änderung der Liste verschiebt keine laufende Journey. `JourneyRoute.fromStops(ids)` baut sie wieder auf und gibt `null` bei unbekannter Kennung. Ausgelieferte Kennungen werden nie entfernt.
- [ ] `dreams` enthält je mindestens fünf Ziele von 200 bis 999 km, von 1.000 bis 4.999 km und ab 5.000 km, gerechnet ab Berlin, München und Wien.

**Tests:** Liste (Anzahl, Eindeutigkeit, Koordinaten im gültigen Bereich, Stichproben gegen bekannte Entfernungen), Strecke, Datumsgrenze, Suche, englische Namen.

### T2: Fortschritt, Ankunft, Vergleiche und Trophäen

- **Status:** offen
- **Abhängig von:** T1
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/journey`, `packages/coach_core/lib/src/game`, `lib/features/game/trophy_views.dart`, `packages/coach_core/lib/src/l10n/en`, `packages/coach_core/lib/coach_core.dart`, `packages/coach_core/test`

**Ziel:** Die App weiß, wo jemand auf der Journey steht, was als Nächstes kommt und was schon erreicht ist.

**Kontext:** `Journey(id, sport, stops, since, spentKm, reportedStops, arrivedOn)` mit `JourneySport.run/bike/swim/all`; `JourneyLog(active, passport)` als
unveränderlicher Stand mit JSON. `JourneyProgress.compute(journey, activities, today)` liefert Kilometer, Anteil, alle Stationen mit dem Tag des Erreichens,
nächste Station mit Restkilometern, Ankunft und geschätzte Ankunft. Tag, Sportart und Kilometer je Aktivität kommen aus einer gemeinsamen Hilfe mit `TrophyProgress.compute`.
`TrophyInputs` bekommt Ankünfte (Tag, Kilometer, Ziel) und gereiste Kilometer. Ein neuer `TrophyArea` braucht einen Eintrag in `trophy_views.dart`.

**Akzeptanzkriterien:**

- [ ] Gezählt wird ab `since` bis heute, Doppeltes aus zwei Quellen nur einmal, Aktivitäten ohne Strecke gar nicht. Bei „alles“ zählt Gehen mit, bei „Laufen“ nicht.
- [ ] Schätzung: Kilometer der Auswahl aus den letzten 56 Tagen geteilt durch 56, unabhängig von `since`. Angezeigt werden Monat und Jahr; bei 0 km oder mehr als fünf Jahren keine.
- [ ] Ankunft ist der Tag, an dem die Strecke voll war. Sie bleibt im Reisepass, auch wenn Aktivitäten später fehlen. Die Folge-Journey beginnt am Ankunftstag (`since`) und zieht nur ab, was an diesem Tag noch zur alten Strecke gehörte (`spentKm`); so geht kein Kilometer verloren, auch keiner, der am selben Tag später dazukommt.
- [ ] Höchstens eine laufende Journey je Auswahl; eine laufende kann ohne Stempel abgebrochen werden.
- [ ] Eine Journey mit unbekannter Station bleibt gespeichert und wird nicht angezeigt.
- [ ] Restkilometer werden aufgerundet: Vor der Ankunft steht nie „Noch 0 km“.
- [ ] Schwimmvergleiche mit den Kilometern der Schwimm-Journey, Werte mit „rund“ und vor dem Bau nachgeprüft: Bosporus 6,5, Straße von Gibraltar 14, Cookstraße 22, Ärmelkanal 33, rund um Manhattan 46, Gardasee der Länge nach 52, Bodensee der Länge nach 63, Genfersee der Länge nach 73. Geliefert werden der erreichte und der nächste mit Restkilometern.
- [ ] Neue Trophäen im eigenen Bereich „Journey“: erste Ankunft (Bronze), 1.000 km gereist (Silber), fünf Ziele (Gold), dazu Platin. Platin anderer Bereiche ändert sich nicht.
- [ ] Erste Ankunft und fünf Ziele zählen nur Strecken ab 100 km, fünf Ziele nur verschiedene Zielorte. Gereist sind Aktivitäten, die in mindestens einer laufenden oder abgeschlossenen Journey zählen, jede einmal, mit ihrem Tag.

**Tests:** alle Punkte, dazu unlesbares JSON, Zeitumstellung und Aktivitäten in der Zukunft.

### T3: Weltkarte ohne Kartendienst

- **Status:** offen
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `assets/journey`, `pubspec.yaml`, `tool/journey_map.dart`, `lib/ui/journey_map.dart`, `lib/ui/tokens.dart`, `packages/coach_core/lib/src/l10n/en`, `THIRD_PARTY_NOTICES.md`, `lib/features/settings/legal_screen.dart`, `test/ui`, `test/screenshots/screenshots_test.dart`

**Ziel:** Ein Baustein zeichnet Land, Wasser, Strecke, Stationen und die eigene Position, offline und in jedem Design.

**Kontext:** Umrisse aus Natural Earth (`ne_50m_land`, gemeinfrei) aus `https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/`,
vereinfacht und kompakt gespeichert, höchstens 400 kB. `JourneyMap(route, kilometers, arrived, destinationOnly)` als `CustomPainter` in Mercator-Projektion, Ausschnitt um die Strecke. Neues Bild im
Prüfstand: „journey-karte“ mit einer kurzen, einer langen und einer Strecke über den 180. Längengrad.

**Akzeptanzkriterien:**

- [ ] Zurückgelegter Teil deutlich, Rest gestrichelt; Start, Ziel, erreichte und offene Stationen unterscheiden sich nicht nur durch Farbe.
- [ ] `destinationOnly` zeigt nur die Umgebung des Ziels, ohne Linie, Start und Stationen.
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
- **Dateien:** `lib/services/journey`, `lib/services/providers.dart`, `lib/services/social/trophy_service.dart`, `lib/services/demo`, `lib/app/root_shell.dart`, `lib/data/settings`, `test/services`, `test/app`, `test/data`

**Ziel:** Journeys sind je Benutzer gespeichert, rechnen mit jeder neuen Aktivität nach und melden Ankünfte.

**Kontext:** `JourneyService extends ChangeNotifier` nach dem Vorbild `TrophyService`: `log`, `progressOf(journey)`, `start(…)`, `abandon(…)`, `restore(journey)`, `news`, `clearNews()`. Er hört auf `trainingDataChangesProvider` (`lib/data/storage.dart`) und rechnet beim Start und Zurückkehren, jeweils vor den Trophäen.

**Akzeptanzkriterien:**

- [ ] Nach einem Benutzerwechsel ist nichts von der anderen Person sichtbar; Benutzer entfernen löscht auch dessen Journeys.
- [ ] Aufzeichnung, AIronQuads-Fahrt, Nachgetragenes und Abruf wirken sofort, ohne die App neu zu öffnen.
- [ ] Jede Ankunft und jede neue Station wird genau einmal gemeldet, mehrere auf einmal als eine Meldung.
- [ ] Sicherung und Wiederherstellung erhalten aktive Journeys und Reisepass.
- [ ] Startstadt und Ziel verlassen das Gerät nur in der eigenen Sicherung: nicht an KI, Freunde, Server oder in die anonyme Statistik.
- [ ] `TrophyService` füllt Ankünfte und gereiste Kilometer aus `coach.journeys`; nach einer neuen Ankunft stößt `JourneyService` dessen `refresh()` an.
- [ ] Die Demo zeigt München–Rom mit „alles zusammen“, begonnen vor 35 Tagen.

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

- [ ] Starten: Auswahl der Sportart, Startstadt und Ziel mit Suche, Vorschläge für Ziele aus `dreams` nach Luftlinie (200 bis 999 km, 1.000 bis 4.999 km, ab 5.000 km, je bis zu fünf, leere Bereiche entfallen), Beginn, Vorschau mit Länge und geschätzter Ankunft.
- [ ] Übersicht: Karte, „Noch 312 km bis Rom“, Prozent, nächste Station, geschätzte Ankunft, erreichte Stationen mit Tag. Darunter der Satz, dass es Luftlinie über die Stationen ist.
- [ ] Leer: ein Satz und der Knopf „Journey starten“. Ohne Aktivitäten mit Strecke steht, was zählt.
- [ ] Laden und Fehler mit „Erneut versuchen“.
- [ ] Mehrere laufende Journeys stehen als Liste; die Karte im Verlauf zeigt die zuletzt vorangekommene.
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
- **Dateien:** `lib/features/journey`, `lib/features/today`, `lib/services/share`, `lib/ui/journey_map.dart`, `packages/coach_core/lib/src/l10n/en`, `test/features`, `test/services`, `test/screenshots/screenshots_test.dart`

**Ziel:** Wer ankommt, erfährt es auf „Heute“ und kann ein Bild davon teilen.

**Kontext:** Karte nach dem Vorbild der neuen Trophäen auf „Heute“; Die App teilt bisher nur Texte und Dateien: Das Bild entsteht aus einem `RepaintBoundary` als PNG in einem eigenen Ordner aus `lib/services/share/export_folders.dart`, damit der Benutzerwechsel ihn leert. Neue Bilder: „heute-journey“, „journey-bild“.

**Akzeptanzkriterien:**

- [ ] Karte bei Ankunft („Angekommen in Rom“) und bei neuer Station, höchstens eine: Ankunft vor Station, bei mehreren Stationen „3 neue Stationen“. Sie verschwindet nach dem Ansehen.
- [ ] Bild mit Karte (ohne Schalter `JourneyMap(destinationOnly: true)`), Ziel, Kilometern, Sportart und Name der App, ohne Namen der Person. Der Schalter „Ganze Strecke zeigen“ (aus) nimmt Start, Linie und Stationen auf und sagt, dass die Startstadt dann sichtbar ist.
- [ ] Im Reisepass und in der Ankunftskarte steht „Nächste Journey“: startet am erreichten Ziel und bietet zwei Anfänge an: ab der Ankunft oder ab heute.

**Tests:** Karte, Bild mit und ohne Startstadt, nächste Journey ab Ankunft und ab heute, Ordner leer nach Benutzerwechsel.
