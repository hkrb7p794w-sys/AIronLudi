# 06 – Variante „Ausdauer-Bündel“: Bezahlfunktionen mehrerer Apps in einer

Stand 22.12.2026. Prüft Alex' Idee vom 22.12.2026: Bezahlfunktionen mehrerer Apps (Routenplanung wie Komoot,
Gym-Erfassung, Fuel Planner, KI-Coaching, GPS-Aufzeichnung mit Navigation ohne Uhr, Rollentrainer, hinterlegte
Lauf-, Rad- und Verpflegungspläne) in **einer** App günstiger anbieten. Ergänzt die Dokumente 01–05; wo diese
Variante etwas anders entscheidet, steht es hier ausdrücklich.

> **Kein Rechtsrat.** Die Einschätzungen in Abschnitt 3 zeigen, wo die Grenzen liegen; vor dem Launch anwaltlich
> prüfen lassen (Budget „Solider Start“, Dokument 04).

---

## 0. Kurzfazit

1. **Die Idee ist besser als der bisherige Massenmarkt-Ansatz, aber aus einem anderen Grund als gedacht.** Das
   Bündel ist ein guter Grund zu **zahlen**. Es löst aber nicht von selbst das Problem, **gefunden** zu werden.
   Entdeckt werden Apps über einzelne, konkrete Suchen („Routenplaner Fahrrad“, „Lauf-App ohne Uhr“,
   „Rollentrainer App kostenlos“). Der Vorteil des Bündels für die Reichweite: **jede Funktion ist eine eigene
   Eingangstür**, über die Leute die App finden, ohne dass du Kontakte oder Follower brauchst.
2. **Der größte Teil existiert schon im Repo:** Routenplaner (OSM, Valhalla/BRouter, Rundwege, Wegarten, Wetter,
   Senden an Garmin), „Route folgen“ mit Abweichungswarnung, Gym-Live-Einheit, Fuel Planner, adaptiver
   Ausdauerplan, 60+ hinterlegte Lauf-/Schwimm-Einheiten und Rad-Workouts, Indoor-Rad mit FTMS/ERG. **Es fehlt vor
   allem:** GPS-Aufzeichnung mit Pace, Splits und Auto-Pause, Sprachnavigation Abbiegung für Abbiegung, Offline-Karten
   und eine eigene Routing-Infrastruktur, die kommerziell genutzt werden darf.
3. **Komoot nachbauen ist erlaubt, Komoot auseinandernehmen nicht nötig.** Funktionen und Ideen sind nicht geschützt;
   Code, Daten, Texte, Design und Marke schon. Die Routing-Qualität von Komoot kommt aus OpenStreetMap und
   Routing-Profilen, die man mit offener Software (BRouter, GraphHopper, Valhalla) selbst bauen und **ohne**
   Dekompilieren durch Vergleichstests verbessern kann.
4. **Rollentrainer ist rechtlich sauber, solange er über offene Standards läuft** (Bluetooth FTMS, Heart Rate,
   Cycling Power/Speed & Cadence). Die Zwift-Click-Freischaltung zu umgehen bleibt tabu; „Zwift“ gehört nicht ins
   Marketing.
5. **Empfehlung:** Variante „Ausdauer-Bündel“ als Launch-Positionierung statt der Ernährungs-/Gym-Masse. Kern:
   **Planen → draußen ohne Uhr oder drinnen auf der Rolle trainieren → richtig verpflegen → auswerten, mit KI-Coach.**
   Gym und Ernährung bleiben drin, sind aber nicht die Schaufensterfunktion. Preis Pro-Niveau **89,99 €/Jahr**.
   Aufwand bis zum Launch: **≈ 6–10 Wochen mehr** als der MVP in Dokument 02, Launch realistisch **Juni 2027**,
   Rollentrainer-Schwerpunkt zur Indoor-Saison ab September.

---

## 1. Was die Kombination wert ist (Preisanker)

| Einzel-App (Funktion im Bündel) | Preis laut Quelle | Quelle |
|---|---|---|
| Komoot Premium (Routen, Navigation, Offline, Wetter, Live-Tracking) | 59 €/Jahr bzw. 4,99 €/Monat (Stand März 2025) | DC Rainmaker |
| Runna (Laufpläne mit Anpassung) | 119,99 €/Jahr bzw. 19,99 €/Monat | the5krunner, Okt. 2026 |
| Strava Premium (Aufzeichnung, Auswertung, Routen) | 74,99 €/Jahr bzw. 10,99 €/Monat | profee, Nov. 2026 |
| Zwift (Rollentrainer) | ≈ 20 €/Monat (Größenordnung, vor Nutzung prüfen) | – |
| Gym-Tracker, Verpflegungsrechner, KI-Coach | je nach App 0–80 €/Jahr | – |

Wer heute drei davon nutzt, zahlt **250–500 € im Jahr**. Ein Bündel für 89,99 €/Jahr ist ein starkes Argument. Zwei
ehrliche Einschränkungen:

- **Kaum jemand hat alle Abos.** Die meisten nutzen eins oder zwei und kaufen „die eine Sache“, die sie gerade suchen.
  Das Bündel überzeugt **nach** dem Finden, beim Bezahlen. Darum muss jede Funktion für sich gut genug sein, um
  gegen die Spezial-App zu bestehen.
- **Vergleichende Werbung** mit Preisen anderer Apps ist in Deutschland erlaubt, wenn sie objektiv, nachprüfbar und
  nicht herabsetzend ist (§ 6 UWG). Markennamen der Wettbewerber gehören aber **nicht** in App-Namen, Untertitel
  oder Store-Keywords (Apple lehnt das ab). Preisvergleiche nur auf der eigenen Website, mit Datum und Quelle.

---

## 2. Was im Repo schon da ist und was fehlt

| Baustein der Idee | Stand im Code | Lücke bis zur Verkaufsreife | Aufwand (mit Claude Code) |
|---|---|---|---|
| **Routenplanung** | weit: `features/routes`, `coach_core/src/routes` (Rundwege nach Distanz, Wegarten, „lauffreundlich“, Gravel, Favoriten, Vorlagen, Wetter/Wind, Höhen, Trinkbrunnen per Overpass, Archiv, GPX, an Garmin senden, Routenvorschläge zu geplanten Läufen) | läuft über **öffentliche Server** (FOSSGIS-Valhalla `valhalla1.openstreetmap.de`, `brouter.de`, `overpass-api.de`) – für ein kommerzielles Produkt nicht vorgesehen (max. 1 Anfrage/s, „keine schwere Nutzung“); eigene Infrastruktur nötig (Abschnitt 4) | 2–3 Wochen (eigener Router + Kacheln) |
| **Navigation unterwegs** | „Route folgen“ (`follow_route_screen.dart`): Standort live, Restdistanz, Abweichungswarnung mit Vibration, auch bei gesperrtem Bildschirm | **keine Sprachansagen Abbiegung für Abbiegung**, keine Neuberechnung nach Abweichung, keine Offline-Karten | Ansagen + Neuberechnung 2–3 Wochen; Offline-Karten 3–5 Wochen |
| **Aufzeichnung ohne Uhr (GPS, Pace)** | **fehlt.** Es gibt Ortung (`location_source.dart`), aber keine Aufzeichnung des Tracks als Aktivität | Track aufzeichnen, Pace/Tempo, Distanz, Splits, Auto-Pause, Höhenmeter, Live-Aktivität auf dem Sperrbildschirm, Ansagen („Kilometer 3, Pace 5:42“), Speichern als Aktivität, Export FIT/GPX, in Apple Health/Health Connect schreiben; Hintergrund-Ortung (iOS Hintergrundmodus „Standort“, Android Vordergrunddienst) mit Akku-Optimierung | 3–4 Wochen |
| **Rollentrainer** | weit: AIronQuads (FTMS, ERG, SIM, Workouts, Strecken aus GPX, FTP-Test, Sperrbildschirm, Aufzeichnung) | rechtliche Bereinigung (Abschnitt 3.3), vereinfachte Oberfläche, Gerätetests mit 3–5 verbreiteten Trainern | 2–3 Wochen |
| **Hinterlegte Pläne** | Ausdauerplan-Engine (`coach_core/src/endurance`), 60 Einheiten in `endurance_workouts.dart`, 12 Rad-Workouts in `bike_workouts.dart`, Laufplan (`run_plan.dart`), Gym-Routinen | Bibliothek kuratieren und erweitern: z. B. 5 km / 10 km / Halbmarathon / Marathon je in 3 Niveaus, Rad-Grundlage/FTP-Aufbau, Triathlon Sprint–Mitteldistanz; alles eigene Texte (Abschnitt 3.4) | 2 Wochen |
| **Verpflegungspläne** | Fuel Planner mit wissenschaftlicher Grundlage (`docs/FUEL_PLANNER_SCIENCE.md`) | Verknüpfung mit Route (Verpflegung nach Kilometer/Höhenprofil) und mit Aufzeichnung (Erinnerung unterwegs) | 1 Woche |
| **Gym-Erfassung** | sehr weit (Live-Einheit, Progression, Heatmap) | nur Vereinfachung wie in Dokument 02 | – |
| **KI-Coach** | Tagesnotiz, Chat, Wochenanalyse, Gym-Plan; Antworten mit Grundlagen-Prüfung (`ground`-Funktionen in `worker/src/tasks.ts`) | Qualitätssicherung (Abschnitt 5), bezahltes Modell, Kontingente | 2 Wochen |

**Summe zusätzlich zum MVP aus Dokument 02:** ≈ 6–10 Wochen (Aufzeichnung, Navigation, eigene Routing-Infrastruktur,
Pläne kuratieren). Offline-Karten können in ein Update nach dem Launch.

---

## 3. Rechtliche Prüfung

### 3.1 Komoot-Funktionen nachbauen

| Was | Erlaubt? | Begründung |
|---|---|---|
| Gleiche **Funktionen** anbieten (Routen nach Sportart, Wegbeschaffenheit, Höhenprofil, Navigation, Offline) | **ja** | Ideen, Funktionen und Geschäftsmodelle sind nicht urheberrechtlich geschützt; Software ist nur als konkreter Code geschützt (§ 69a UrhG) |
| Komoot als normaler Nutzer **beobachten und testen** (gleiche Route in beiden Apps planen, Ergebnisse vergleichen) | **ja** | „Black-Box“-Vergleich ist Produktbeobachtung, nach § 3 Abs. 1 Nr. 2 GeschGehG grundsätzlich zulässig |
| Komoot-App **dekompilieren**, um Algorithmen oder Schnittstellen zu übernehmen | **nein** | § 69e UrhG erlaubt Dekompilieren nur für Interoperabilität eines eigenen Programms, nicht um Funktionen nachzubauen; zudem Verstoß gegen Komoots Nutzungsbedingungen |
| Komoots **interne API** abfragen, Highlights, Touren, Fotos oder Bewertungen **übernehmen** (Scraping) | **nein** | Datenbankherstellerrecht (§ 87b UrhG), Urheberrecht an Texten/Fotos, AGB-Verstoß, ggf. UWG |
| Komoot-**Design**, Icons, Farben, Begriffe („Highlights“ als Markenbegriff prüfen), Name in Werbung | **nein** | Marken- und Wettbewerbsrecht (vermeidbare Herkunftstäuschung, § 4 Nr. 3 UWG) |
| OpenStreetMap-Daten und offene Router nutzen | **ja** | OSM unter ODbL: Namensnennung „© OpenStreetMap-Mitwirkende“ Pflicht; eigene, aus OSM abgeleitete Datenbanken, die man weitergibt, unterliegen Share-Alike |

**Fazit:** Reverse Engineering im Sinne von „Komoot auseinandernehmen“ ist weder nötig noch ratsam. Der richtige Weg
ist ein **Vergleichstest-Verfahren**: 50 Referenzstrecken (Stadt, Land, Gravel, Berg, Laufen auf Parkwegen) in beiden
Apps planen, Unterschiede bewerten (Anteil Asphalt/Schotter, Verkehr, Höhenmeter, Umwege) und die eigenen
Routing-Profile anpassen. BRouter-Profile sind offene Textdateien und genau für dieses Feintuning gedacht. Claude
Code kann die Testläufe und Auswertungen automatisieren; die Komoot-Seite plant Alex von Hand.

### 3.2 GPS-Aufzeichnung und Navigation

- **Rechtlich unkritisch**, aber Standortdaten sind personenbezogen (Art. 6 DSGVO; zusammen mit Puls/Pace
  Gesundheitsbezug möglich). Aufzeichnungen bleiben **auf dem Gerät** (local-first, Dokument 03).
- **Datenschutz-Standard:** Start und Ziel beim Teilen automatisch kappen (Privatzonen um Zuhause), Teilen nur bewusst.
- **App Review:** Hintergrund-Ortung ist für Fitness-Aufzeichnung ein akzeptierter Zweck; die Begründung in den
  Berechtigungstexten muss konkret sein. Google verlangt für Hintergrund-Standort eine Deklaration in der Play Console.
- **Haftung:** Hinweis „Navigation ohne Gewähr, Verkehrsregeln haben Vorrang“; keine Bedienung während der Fahrt
  verlangen (Sprachansagen statt Blick aufs Handy).

### 3.3 Rollentrainer (AIronQuads)

| Teil | Einschätzung | Maßnahme |
|---|---|---|
| **Bluetooth FTMS** (Fitness Machine Service), Heart Rate, Cycling Power, Speed & Cadence | offene Bluetooth-SIG-Standards, genau für Fremd-Apps gedacht | **behalten**, Kern des Moduls |
| ERG, Steigungssimulation, eigene Strecken aus GPX, Workouts, FTP-Test, Aufzeichnung als FIT | eigene Logik, offene Formate | behalten |
| `.zwo`-Import | Dateiformat; Interoperabilität mit Dateien, die der Nutzer selbst besitzt | behalten, nüchtern benennen („Workout-Datei importieren (.zwo)“) |
| **Zwift Click / Zwift Cog** (herstellereigenes Protokoll, nach Incyclist portiert) | Protokoll wurde durch Beobachtung ermittelt (kein Dekompilieren durch uns); Unterstützung eines Geräts, das der Nutzer besitzt, ist eher vertretbar. **Risiko:** Zwift kann per Firmware sperren; Abmahnung wegen Marke/UWG bei werblicher Nutzung möglich | im Produkt nur **optional**, ohne Werbung, nach anwaltlicher Prüfung; sonst weglassen |
| **Umgehen der Click-Freischaltung** (`bluetooth.leftKeepAlive`, Neustart `0x18`) | Aushebeln einer Zugangsbeschränkung des Herstellers | **entfernen** (wie Dokument 01, M7) |
| Ironman-/Challenge-Rennkatalog | Marken der Veranstalter | entfernen; Nutzer importieren GPX selbst. Erlaubt ist eine neutrale Funktion „Wettkampfstrecke als GPX laden“ |
| Bezeichnung „AIronQuads“, „wie Zwift“, „Zwift ohne Abo“ | Markennähe | neuer Name, kein Zwift-Bezug im Marketing; zulässig ist z. B. „Smart-Trainer-Training ohne Zusatz-Abo“ |

### 3.4 Hinterlegte Pläne, Workouts und Intervalle

- **Trainingsprinzipien sind frei** (Intervalle, Periodisierung, 80/20, Zonen, Taper). Niemand besitzt „5 × 1 km im
  Schwellentempo“.
- **Geschützt** sind konkrete Texte, Beschreibungen, Bilder und ggf. die Auswahl/Anordnung ganzer Sammlungen
  (Datenbank, § 87a UrhG). Also: **keine** Zwift-, TrainingPeaks-, Runna- oder Buch-Workouts mit Namen und
  Beschreibungen übernehmen. Eigene Namen, eigene Texte, eigene Zusammenstellung.
- Die vorhandenen Einheiten im Repo vor dem Launch auf übernommene Bezeichnungen prüfen (z. B. „Zwift ›FTP Ramp Test
  Lite‹“ in `discipline_screens.dart` → „Rampentest“).
- **Haftung bei Plänen:** Belastungssteigerung begrenzen (vorhanden: `LoadCheck`, `GoalRules`-Logik), Gesundheits-
  Disclaimer, „bei Schmerzen abbrechen“. Keine Versprechen wie „verletzungsfrei“.

---

## 4. Karten, Routing und Navigation: Kosten

Die heutige Lösung nutzt kostenlose öffentliche Server. Deren Regeln (FOSSGIS: max. 1 Anfrage pro Sekunde, gültiger
User-Agent, „keine schwere Nutzung“; OSM-Kacheln: keine Grundlast für Apps) passen nicht zu einem bezahlten Produkt
mit Tausenden Nutzern. Optionen:

| Baustein | Option A: gemietet | Option B: selbst betrieben | Empfehlung |
|---|---|---|---|
| **Kartenkacheln** | MapTiler Flex 30 $/Monat, 25 000 Kartensitzungen inklusive, danach 2,50 $/1 000 (Free-Plan nur nicht-kommerziell) | **Protomaps (PMTiles) auf Cloudflare R2**: ≈ 7 $/Monat fest + ≈ 0,48 $ je Mio. Kachelabrufe; Cloudflare-Konto existiert schon | **B** – billig, kaum Wartung (Karte 1–2× im Jahr neu erzeugen), passt zur vorhandenen Cloudflare-Infrastruktur; ermöglicht später auch Offline-Regionen |
| **Routing** | GraphHopper: Free nur nicht-kommerziell; Basic 69 €/Monat (5 000 Credits/Tag), Standard 199 €/Monat | **BRouter** oder GraphHopper (Open Source) auf eigenem Server (z. B. VPS mit 8–16 GB RAM, ≈ 15–40 €/Monat), OSM-Daten wöchentlich aktualisieren | Start mit **B (BRouter)**: Fahrrad- und Laufprofile als Textdateien sind ideal für den Komoot-Vergleich; GraphHopper Basic als Plan B, wenn der Betrieb nervt |
| **Höhen** | in GraphHopper/BRouter enthalten | SRTM/Copernicus-DEM im Router | mit Router |
| **Orte suchen (Geocoding)** | MapTiler/Stadia Suche (im Plan enthalten bzw. nutzungsbasiert) | Nominatim selbst (aufwändig) | gemietet; öffentliches Nominatim ist für Apps nicht erlaubt |
| **POIs (Trinkbrunnen usw.)** | – | Overpass selbst oder POIs beim Kartenbau vorberechnen | vorberechnen (in PMTiles), keine Live-Abfragen an `overpass-api.de` |

**Laufende Mehrkosten der Variante:** ≈ **30–60 €/Monat** (Router-Server + Kacheln + Suche) und ≈ 1–2 Stunden
Betrieb im Monat. Das ist im Finanzplan dieser Variante enthalten (Abschnitt 7).

---

## 5. KI-Qualität: „keine 0815-Vorschläge“

Generische Antworten entstehen, wenn die KI wenig über die Person weiß und frei formulieren darf. Die App hat dafür
schon die richtige Grundlage („Regeln entscheiden, KI formuliert“, `ground`-Funktionen im Worker). Plan:

1. **Konkreter Kontext statt allgemeiner Fragen.** Jeder Aufruf bekommt die echten, verdichteten Werte: letzte
   Einheiten mit Pace/Watt/Puls, Plan der Woche, Schlaf/Erholung, Ernährung des Tages, Ziel-Wettkampf, Verpflegung der
   letzten langen Einheit. Daraus muss die Antwort **mindestens zwei konkrete Zahlen** der Person nennen.
2. **Regeln vorgeben, KI nur innerhalb der Regeln.** Belastungssteigerung, Zonen, Kohlenhydrate pro Stunde usw.
   rechnet `coach_core`; die KI erklärt und priorisiert. Antworten, die gegen Regeln verstoßen, verwirft der Worker
   (vorhandene Grundlagen-Prüfung ausbauen).
3. **Modellwahl nach Wert.** Häufige, kurze Texte mit Flash-Lite; **seltene, wertvolle Aufgaben** (Trainingsplan,
   Wochenanalyse, Rennplan mit Verpflegung) mit einem stärkeren Modell. Kosten: ein Wochenplan mit ≈ 8 000 Tokens
   Eingabe und 3 000 Ausgabe kostet auch mit einem großen Modell nur wenige Cent; bei 4 Plänen im Monat ist das
   bezahlbar.
4. **Prüfset und Messung (vor jedem Prompt- oder Modellwechsel):** 40–60 erfundene Testpersonen (Anfängerin 5 km,
   Marathon unter 3:30, Triathlet mit wenig Zeit, Rennradler im Winter auf der Rolle …) mit festen Daten. Für jede
   Aufgabe Bewertung nach Rubrik: konkret (nutzt die Daten?), richtig (keine Regelverletzung), umsetzbar (heute/morgen
   klar?), neu (nicht nur Wiederholung des Bildschirms), Ton. Automatisch mit einem stärkeren Modell als Prüfer, dazu
   alle zwei Wochen 10 Stichproben von Hand. Das passt in die vorhandene Worker-Testumgebung (`worker/test`).
5. **Messung im Betrieb:** Daumen hoch/runter an jeder KI-Antwort, Anteil übernommener Vorschläge (z. B. Plan
   angenommen, Einheit verschoben), Abbrüche. Ziel: ≥ 75 % positiv; darunter wird das Prüfset erweitert.
6. **Ehrlich bleiben:** Wenn Daten fehlen, sagt die KI das („Für einen Rennplan fehlt mir deine FTP“), statt
   allgemeine Tipps zu geben.

---

## 6. Reichweite ohne Vereinskontakte und Social Media

Das ist der eigentliche Engpass, und das Bündel hilft hier nur indirekt. Kanäle, die **ohne Netzwerk und ohne
tägliche Präsenz** funktionieren:

| Kanal | Warum es ohne Kontakte geht | Aufwand |
|---|---|---|
| **Store-Suche mit Kaufabsicht** | Leute suchen nach dem Problem: „Routenplaner Fahrrad“, „Lauf-App GPS“, „Halbmarathon Trainingsplan“, „Rollentrainer App“, „Verpflegung Marathon“. Jede Funktion bekommt eine eigene **Custom Product Page** mit passenden Screenshots | einmalig + quartalsweise 1 h |
| **Saison nutzen** | Oktober–März suchen Radfahrer **Indoor-Apps ohne Abo** – genau hier ist die Konkurrenz teuer (≈ 20 €/Monat). März–September: Routen, Laufpläne für Herbst-Marathons | Kalender, Store-Texte 2× im Jahr anpassen |
| **Web-Werkzeuge mit Suchmaschinen-Traffic** | kostenlose Rechner auf der Website, gebaut aus `coach_core`: **Pace-Rechner**, **Verpflegungsrechner für Marathon/Radmarathon/Triathlon**, **Trainingsplan-Generator** („Halbmarathon unter 2 h in 12 Wochen“, automatisch viele Unterseiten), **GPX-Höhenprofil/Verpflegungsplan zu einer Strecke**. Jede Seite endet mit „In der App weitermachen“ | 2–4 Claude-Code-Sessions, danach fast null |
| **Garmin Connect IQ Store** | Das vorhandene Datenfeld (umbenannt) erreicht genau ambitionierte Ausdauersportler, kostenlos | einmalig |
| **Online-Communities** | keine Kontakte nötig: Reddit (r/cycling, r/running, r/triathlon, r/Zwift-Alternativen-Threads), deutsche Foren (Rennrad-News, Triathlon-Szene, Laufforum). Ehrlich als Entwickler auftreten, eine Freiversion anbieten, Feedback einsammeln | 2–3 h im Monat |
| **Kostenlose Kernfunktion als Köder** | Route planen und GPS-Aufzeichnung **kostenlos** – das wird geteilt und empfohlen. Bezahlt wird für Navigation mit Ansagen, Offline, Pläne, Verpflegung, KI-Coach, Rollentrainer-Workouts | – |
| **Weiterempfehlung in der App** | „Strecke teilen“ und „gemeinsam fahren“ (Squads existieren) bringen neue Nutzer über bestehende Nutzer | vorhanden, ausbauen |

Was **nicht** funktioniert: Erwarten, dass das Bündel sich herumspricht, ohne dass eine einzelne Funktion
herausragt. Darum zum Launch **eine** Schaufensterfunktion wählen. Vorschlag: **„Strecke planen und ohne Uhr
ablaufen oder abfahren – mit Navigation, Pace und passender Verpflegung“**, im Herbst ergänzt um **„Rollentrainer ohne
Zusatz-Abo“**.

---

## 7. Produktzuschnitt und Zahlen der Variante

### 7.1 Tiers

| | **Free** | **Pro** (eine Stufe, einfach zu erklären) |
|---|---|---|
| Preis | 0 € | **89,99 €/Jahr** oder **12,99 €/Monat**, 7 Tage Test (Jahr) |
| Routen planen (Rad, Laufen, Gravel, Wandern) | ✓ | ✓ |
| GPS-Aufzeichnung mit Pace, Splits, Auto-Pause | ✓ | ✓ |
| Route folgen mit Abweichungswarnung | ✓ | ✓ |
| Sprachnavigation, Neuberechnung, Offline-Karten | – | ✓ |
| Senden an Garmin/Uhr, GPX-Export | – | ✓ |
| Hinterlegte Pläne (Lauf, Rad, Triathlon), adaptiv | 1 Beispielplan | ✓ alle |
| Verpflegungsplan zur Strecke/zum Wettkampf, Erinnerungen unterwegs | Rechner | ✓ |
| Rollentrainer (FTMS): freies Fahren | ✓ | ✓ |
| Rollentrainer: Workouts, ERG, Strecken, FTP-Test | – | ✓ |
| Gym-Erfassung | ✓ Basis | ✓ mit Progression |
| KI-Coach (Tagesnotiz, Wochenanalyse, Plan-Anpassung) | – | ✓ mit Kontingent |
| Ernährungstagebuch, KI-Foto | 3 Fotos/Woche | ✓ Fair Use |

### 7.2 Grobe Wirtschaftlichkeit (gleiche Methode wie Dokument 04)

Annahmen: Nettoerlös je zahlendem Nutzer ≈ 6,53 €/Monat (70 % Jahresabo), KI 0,80 €, Fixkosten 240 €/Monat (Lean
190 € + 50 € Karten/Routing), Startkosten 1 100 €. Conversion höher angesetzt als im Massenmarkt (2–5 %), weil
Ausdauersportler mit klarer Absicht suchen und Wettbewerber deutlich teurer sind – **diese Annahme ist der größte
Unsicherheitsfaktor**.

| Szenario | Downloads Jahr 1 | Conversion | zahlend nach 12 Monaten | Ergebnis Jahr 1 (inkl. Start) | Break-even (kumuliert) |
|---|---:|---:|---:|---:|---|
| Pessimistisch | ≈ 1 400 | 2,0 % | ≈ 22 | ≈ −2 700 € | nicht erreicht |
| Realistisch | ≈ 4 200 (Herbst-Schub durch Rollentrainer) | 3,5 % | ≈ 120 | ≈ +2 900 € | Monat 6 |
| Optimistisch | ≈ 11 400 | 5,0 % | ≈ 480 | ≈ +19 500 € | Monat 3 |

**Fixkosten-Break-even:** ≈ (240 + 30) / (6,53 − 0,80) ≈ **48 zahlende Nutzer**; mit Unternehmerlohn 10 h/Woche à
25 €/h ≈ **235 zahlende Nutzer** (statt ≈ 400 in der Massenmarkt-Variante). Der höhere Preis bei kleinerer Zielgruppe
macht die Rechnung robuster – **wenn** die Funktionen gegen die Spezial-Apps bestehen.

### 7.3 Vergleich mit dem bisherigen Konzept

| Kriterium | Massenmarkt (Dok. 02) | Ausdauer-Bündel (dieses Dokument) |
|---|---|---|
| Wettbewerb | extrem (Kalorien-/Gym-Apps) | stark, aber teuer und zersplittert |
| Gefunden werden ohne Reichweite | schwer (generische Begriffe) | besser (konkrete Suchen, Saison, Web-Rechner, Connect IQ) |
| Passt zu dem, was gebaut ist | teilweise | sehr gut (Routen, Fuel, Pläne, Rolle sind die Stärken) |
| Zahlungsbereitschaft | 49,99 €/Jahr | 89,99 €/Jahr |
| Aufwand bis Launch | 10–14 Wochen | 16–24 Wochen |
| Laufender Aufwand | 8–12 h/Woche | 10–14 h/Woche (GPS, Bluetooth-Geräte, Routing-Server) |
| Abhängigkeit Garmin | gering | höher (Zielgruppe nutzt oft Garmin; Starter-Stufe reicht bis ≈ 1 000 Nutzer, enthält das Senden von Strecken und Workouts an die Uhr) |

---

## 8. Angepasste Roadmap (Unterschiede zu Dokument 05)

| Zeitraum | Änderung gegenüber Dokument 05 |
|---|---|
| Woche 0–2 | zusätzlich: Entscheidung Schaufensterfunktion; Router-Server und PMTiles-Karte aufsetzen [C][A] |
| Woche 3–6 | wie Dokument 05 (Konten, KI-Schutz, Abo) |
| Woche 7–10 | **GPS-Aufzeichnung** (Track, Pace, Splits, Auto-Pause, Ansagen, Health-Export) und **Sprachnavigation** mit Neuberechnung [C]; Feldtests draußen [A] |
| Woche 9–12 | Vergleichstests gegen Komoot mit 50 Referenzstrecken, Routing-Profile anpassen [C][A]; Pläne-Bibliothek kuratieren [C] |
| Woche 11–14 | Englisch, Rechtstexte, Landingpage mit Pace-/Verpflegungsrechner und Plan-Generator [C][R] |
| Woche 15–19 | Beta mit Läufern/Radfahrern aus Online-Communities (Abschnitt 6) [A]; Fehlerbehebung [C] |
| Woche 20–22 | Einreichen, Launch iOS (≈ **Juni 2027**, Outdoor-Saison) |
| Sommer 2027 | Android; Offline-Karten; Garmin-Starter-Anbindung (Strecken/Workouts an die Uhr) nach Klärung der KI-Klausel |
| September 2027 | **Rollentrainer-Schwerpunkt** zur Indoor-Saison (Store-Texte, Custom Product Page, Community-Posts) |

---

## 9. Offene Entscheidungen für Alex

1. **Positionierung:** Ausdauer-Bündel (Empfehlung) oder Massenmarkt Ernährung/Gym (Dokument 02)?
2. **Schaufensterfunktion zum Launch:** „Planen und ohne Uhr ablaufen/abfahren“ (Empfehlung) oder Rollentrainer?
3. **Ein Pro-Tier für 89,99 €/Jahr** oder zwei Stufen?
4. **Zwift-Click-Unterstützung** (ohne Umgehung) nach Anwaltsprüfung behalten oder ganz weglassen?

---

## Quellen (abgerufen 21./22.12.2026)

- Komoot-Pläne: [Komoot Support](https://support.komoot.com/hc/articles/10163258809626); Preise:
  [DC Rainmaker, März 2025](https://dcrainmaker.com/2025/03/komoots-expanded-paywalls-trying-to-make-sense-of-it.html)
- Runna: [the5krunner, 14.10.2026](https://the5krunner.com/2026/10/14/is-runna-free/); Strava DE:
  [profee, Nov. 2026](https://www.profee.com/articles/strava-prices-germany)
- Reverse Engineering: [channelpartner.de – GeschGehG](https://www.channelpartner.de/article/3896252/reverse-engineering-ist-zulaessig.html),
  [§ 69e UrhG](https://www.gesetze-im-internet.de/urhg/__69e.html)
- FOSSGIS-Routing-Regeln: [routing.openstreetmap.de/about](https://routing.openstreetmap.de/about.html)
- GraphHopper: [Preise](https://www.graphhopper.com/pricing/); MapTiler: [Preise](https://www.maptiler.com/cloud/pricing/);
  Protomaps auf Cloudflare: [Kosten](https://docs.protomaps.com/deploy/cost)
