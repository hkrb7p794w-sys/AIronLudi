# Prüfung der ganzen App

Auftrag vom 22.12.2026, geprüft ab Stand `74e0f7f`. Diese Datei wird laufend nachgeführt. Vor den Änderungen waren
Format, Analyse, alle Tests der App, von `coach_core` und vom Worker grün; die Fehler unten hatte kein Test bemerkt.

Schwere: **hoch** = Datenverlust, falsche Werte, Funktion fällt aus; **mittel** = falsches Verhalten mit Umweg;
**niedrig** = Rest.

## Behoben

| Bereich | Fehler | Schwere |
|---|---|---|
| WHOOP | Hintergrundabruf erneuerte den Zugang, die offene App trennte danach die Verbindung | hoch |
| Garmin | Gleichzeitige Abrufe erneuerten doppelt, Serverfehler galten als „bitte neu anmelden“ | hoch |
| Datenbank | Gleichzeitiges Schreiben von App und Hintergrundabruf brach ab, der Wert ging verloren | hoch |
| Wecker (Android) | „Mahlzeiten heute“ oder eine Fahrt löschte den klingelnden Wecker | hoch |
| Wecker (Android) | Ohne Erlaubnis für Mitteilungen blieb der Wecker stumm, galt aber als gestellt | mittel |
| Wecker | Neuer Wecker abgelehnt: Der alte war schon gelöscht | mittel |
| Mitteilungen (iPhone) | „Diese Woche auslassen“ in der Mitteilung tat nichts | mittel |
| Mitteilungen, Wecker | Zeitzone nur beim Start gelesen, auf Reisen falsche Uhrzeit | niedrig |
| Widget | Wasser zählte in seltenen Fällen doppelt | niedrig |
| Garmin-Uhr (Worker) | Nach dem Anlegen eines Kontos kamen Routen nicht mehr auf der Uhr an | hoch |
| Garmin-Uhr (Worker) | „Von der Uhr nehmen“ ließ Routen liegen | mittel |
| Liga (Worker) | Nach dem Anlegen eines Kontos doppelter Eintrag in der Rangliste | mittel |
| KI (Worker) | Antwortete ein Anbieter nicht, wartete die App zu lange auf den nächsten | mittel |
| AIronQuads, Verlauf | Fahrt mit Watt und Strecke wurde gelöscht, sobald WHOOP oder Uhr zur selben Zeit aufzeichneten | kritisch |
| Belastung | Im Saisonplan ohne FTP, Schwellen-Pace und CSS gerechnet (jede Radstunde gleich viel) | hoch |
| Health | Schlaf wurde bei täglichem Abruf nach vier Tagen dauerhaft gekürzt | hoch |
| Belastung | Offene Einheiten des Saisonplans fehlten („Kein Training geplant“) | mittel |
| Heute | Erholungsring „Gut“, obwohl keine Erholungswerte da waren (auch Widget, Notiz, Ernährung) | mittel |
| VO2max | Wert fürs Rad ging beim Zusammenführen verloren | mittel |
| Belastung, Spiel | Krafteinheit mit Uhr und App zählte doppelt | mittel |
| Belastung | Bewegungszeit 0 ergab Belastung 0 | mittel |
| Spiel, Aktivität | Bei vielen Mahlzeiten oder Einheiten zählten die ältesten statt der neuesten | mittel |
| Wochenbericht | Gym an einem Tag mit Lauf oder Rad fehlte | niedrig |
| Morgenbericht | Zeile „Erholung“ widersprach dem Kopf | niedrig |
| Health | Bei gesperrtem iPhone verschwanden Gewichte bis zum nächsten Öffnen | niedrig |
| AIronQuads | Absturz oder Beenden der App während der Fahrt: ganze Fahrt weg | kritisch |
| AIronQuads | Fahrt fehlte im Verlauf oder stand mehrfach da (große Schrift, Ende bei gesperrtem Bildschirm) | hoch |
| AIronQuads | „FTP übernehmen“ ohne Ausdauerplan tat nichts, meldete aber Erfolg | hoch |
| AIronQuads | Nächste Fahrt rechnete nach dem Übernehmen noch mit der alten FTP | mittel |
| AIronQuads | Abgebrochener FTP-Test bot eine viel zu niedrige FTP an | mittel |
| Erinnerungen | Erinnerung an den FTP-Test kam bei täglicher Nutzung nie | mittel |
| AIronQuads, Squads | Zone 2 oder feste Watt ohne Ende ließen sich nicht mit Freunden fahren | mittel |
| AIronQuads | Trainer blieb getrennt, wenn man die Seite verließ und gleich wieder öffnete | mittel |
| AIronQuads | Schaltknöpfe bei sehr großer Schrift praktisch nicht zu treffen | mittel |
| AIronQuads | Verpflegung vom Sperrbildschirm oder Controller abhaken konnte verpuffen | mittel |
| Health (Android) | Nach Health Connect exportierte Fahrten und Gym-Einheiten kamen als zweite Aktivität zurück | mittel |
| AIronQuads | Abbruch beim Schreiben konnte das Verzeichnis der Strecken zerstören | niedrig |
| AIronQuads | Ansage „24 Stunden“ bei offenen Fahrten; gekürzte Watt in Zwift-Workouts ohne Hinweis | niedrig |
| Rezepte, Kochplan, Angebote | Allergene übersehen: Erdnüsse, Hühnereier, Spätzle, Gouda, Matjes und viele mehr | hoch |
| Tagebuch | „Nur Kalorien“ (Pizza, 800 kcal) verfälschte spätere Einträge gleichen Namens auf ein Vielfaches | hoch |
| Verpflegung | Plan für die nächste Einheit übernommen: Gegessenes am alten Tag verschwand | hoch |
| Verpflegung | „Rückgängig“ nach dem Schließen des Plans tat nichts | mittel |
| Verpflegung | Erneutes Übernehmen rechnete mit zu wenig Vorrat | mittel |
| Gewicht | Kalorien-Anpassung ließ sich mehrmals hintereinander übernehmen | mittel |
| Gewicht | Vertippte Wägung blieb nach der Korrektur am selben Tag das Körpergewicht | mittel |
| Tagebuch | Von Hand berichtigte Nährwerte waren beim nächsten Scan wieder falsch | mittel |
| Tagebuch | Gewählte Mahlzeit ging bei Scannen, KI, Manuell und „Nur kcal“ verloren | niedrig |
| Tagebuch | Open Food Facts gestört: „Produkt nicht gefunden“ | niedrig |
| Eigene Rezepte | „Rückgängig“ gab die Portion nicht zurück | niedrig |
| Mahlzeit teilen | „Freigabe zurückgezogen“ auch bei Fehlschlag; Fehler beim Reste-Foto ohne Text | niedrig |
| Datensicherung | Nachgetragene Aktivitäten und AIronQuads-Fahrten fehlten in der Sicherung | hoch |
| Datensicherung (iPhone) | Nach dem Einspielen tat „App schließen“ nichts, alte Werte konnten die Sicherung überschreiben | hoch |
| Datensicherung (iPhone) | Automatische Sicherung hatte keinen Zugriff auf den gewählten Ordner (am Gerät noch zu prüfen) | hoch |
| Konto | „Abbrechen“ während der Registrierung: Wiederherstellungscode nie gezeigt | mittel |
| Chat, Kommentare | Fehler im Protokoll, wenn die Seite während einer Antwort geschlossen wurde | niedrig |
| Gym | „Beenden“ vergessen: Die Einheit dauerte bis zum nächsten Öffnen (z. B. 20 Stunden), auch in Belastung und Health | hoch |
| Garmin, Zwift | Workout im Kalender ließ sich nicht löschen: vergessen und doppelt neu angelegt | hoch |
| An Uhr senden | Einheiten aus mehreren Teilen kamen verkürzt auf die Uhr (30-min-Test als 15 min, 2 h Rad als 15 min) | hoch |
| Plan | Zweite Zwift-Einheit zeigte Platzhalter statt Watt („§W77§“) | mittel |
| Plan | Einheit nach „Ablehnen“ und Wochenplan nach einer Anpassung zeigten den alten Stand | mittel |
| Ausdauerplan | Eine ausgefallene Schlüsseleinheit wurde mehrmals in der Woche nachgeholt | mittel |
| Gym | Körpergewichtsübungen begannen nach erreichtem Ziel wieder mit den wenigsten Wiederholungen | mittel |
| Gym | „Rückgängig“ löschte inzwischen abgehakte Sätze; doppeltes „Beenden“ speicherte zweimal | mittel |
| Plan (persönlich) | „Nachholen“ verschob auch andere, schon erledigte Einheiten des Tages | mittel |
| Wettkämpfe | Import erkannte „A-Rennen“, „C-Rennen“ und „Saisonhöhepunkt“ nicht | niedrig |
| Route folgen | Fortschritt sprang nach vorn (kurze Runde, Hin- und Rückweg, Kreuzung): „Ziel erreicht“ am Start, falsche Abseits-Meldungen, keine Hinweise | hoch |
| Garmin-Uhr (Karte) | Rückweg auf derselben Straße zählte rückwärts (nachgerechnet, auf der Uhr noch zu prüfen) | hoch |
| Offline-Karten | Zweiter Download oder Entfernen löschte Kacheln des laufenden Downloads | hoch |
| Routen speichern | Hügel auf geraden Straßen verschwanden: Höhenmeter, Dauer, Garmin-Kurs und AIronQuads zu flach | hoch |
| Offline-Karten | „Aktualisieren“ lud nichts; abgebrochenes Schreiben ließ halbe Kacheln zurück | mittel |
| Garmin-Uhr (Karte) | Zweimal über dieselbe Kreuzung: nur ein Abbiegehinweis | mittel |
| Garmin-Kurs | Alter Kurs wurde gelöscht, bevor der neue stand | mittel |
| Routen | Gelöschte Route ließ ihre Offline-Karte liegen; Laufvorschlag rechnete ohne eigene Pace | niedrig |
| Verlauf | Beim Laden und bei einem Datenbankfehler stand „Noch keine Aktivitäten“ | niedrig |
| Vorschläge auf Heute | „Rückgängig“ nahm später Übernommenes still mit zurück; es wird jetzt wieder angeboten | niedrig |
| Ausdauerplan | Während des Abgleichs geänderte Schwellen oder ein gelöschter Plan wurden vom alten Stand überschrieben | mittel |
| Ernährung | „Sichern“ doppelt getippt legte die Mahlzeit zweimal an | niedrig |
| AIronQuads | Nur der Workout-Name geändert: „Zurück“ verwarf ihn ohne Nachfrage | niedrig |
| Trends | Wochen ohne Training fehlten auf der Achse | niedrig |
| Erholung | „Ziehe nach unten“ tat nichts | niedrig |
| Worker | Seit dem 15.12. scheiterte jede Bereitstellung: Offene Events, Reste-Foto und neuere Korrekturen fehlten auf dem Server | hoch |
| Gym | Schwarze Schrift auf den farbigen Knöpfen im hellen Design; Kacheln im Abschluss kaum lesbar | niedrig |
| Diagramme | Datumsangaben überlappten oder waren abgeschnitten; Veränderung zeigte „-0“ | niedrig |

## Funktionen

Eine Zeile je Punkt der Funktionsübersicht in `AGENTS.md`. **Wie geprüft:** „Probe“ = mit Rechenprobe oder neuem Test
ausgeführt, „Test“ = vorhandene oder neue automatische Tests, „gelesen“ = nur am Code geprüft. Nichts davon lief auf
einem echten iPhone, einer Uhr oder an einem Trainer.

### Heute

| Funktion | Wie geprüft | Ergebnis |
|---|---|---|
| Kopfbild, Designs | Test | in Ordnung |
| Ringe Schlaf, Erholung, Belastung | Probe, Test | Fehler bei Erholung und Belastung behoben |
| Tagesampel, „Jetzt dran“ | gelesen, Test | in Ordnung |
| Vorschläge zum Plan | gelesen | „Rückgängig“ behoben |
| Ernährung heute, Wochenüberblick | gelesen, Test | in Ordnung |
| Dashboard anpassen | gelesen | in Ordnung |
| Morgenbericht | Probe, Test | Widerspruch behoben |

### Training

| Funktion | Wie geprüft | Ergebnis |
|---|---|---|
| Belastung heute | Probe, Test | mehrere Fehler behoben |
| Wochenplan, Saison | Probe, Test | Fehler behoben |
| Adaptiver Ausdauerplan | Probe, Test | Fehler behoben, auch bei Änderungen während des Abgleichs |
| Übertragung an Garmin und intervals.icu | Probe mit Attrappe | Fehler behoben; echter Dienst nicht angesprochen |
| Gym: Live-Einheit, Progression, Verlauf | Probe, Test | Fehler behoben; Pulsgurt nicht prüfbar |
| AIronQuads: Trainer, ERG, Simulation, Schalten | gelesen, Test mit simuliertem Trainer | in Ordnung; Radtyp seit 22.12.2026 am Trainer |
| AIronQuads: Zwift Click, Tasten | gelesen, Test | in Ordnung laut Protokoll; kein Gerät |
| AIronQuads: Zone 2, feste Watt, Pause, Radtyp, Kalibrieren | Probe, Test | Squads ohne Ende behoben, sonst in Ordnung |
| AIronQuads: FTP-Test und Übernahme | Probe, Test | Fehler behoben |
| AIronQuads: Strecken, Rennkatalog, Höhen, Wind, Anstiege, Rennplan | gelesen, Probe | Speichern bei Abbruch behoben, sonst in Ordnung |
| AIronQuads: eigene Workouts, `.zwo` | Probe, Test | Fehler behoben |
| AIronQuads: Verpflegung, Ansagen, Sperrbildschirm | gelesen, Test | Fehler behoben; Ton und Sperrbildschirm nicht prüfbar |
| AIronQuads: Bestzeiten, Ghost, Squads, Events | gelesen, Test | in Ordnung bis auf „ohne Ende“ (behoben) |
| AIronQuads: Aufzeichnung nach Verlauf, FIT, Garmin, Health | Probe, Test | Verlust und Doppelte behoben |
| Routenplaner, Untergrund, Archiv, Erkundung | gelesen, Probe | Höhen und Laufvorschlag behoben |
| Route folgen, Sprachnavigation | Probe, Test | Runden sowie Hin- und Rückweg behoben |
| Offline-Karten | Probe, Test | Fehler behoben |
| Verpflegung (Fuel Planner), Produkte, Vorrat, Profil | Probe, Test; Zahlen mit dem Dokument verglichen | Fehler behoben |
| Gesundheit, HRV, Mobility | gelesen, Test | in Ordnung; HRV ohne Brustgurt |

### Verlauf

| Funktion | Wie geprüft | Ergebnis |
|---|---|---|
| Aktivitäten aus allen Quellen, Doppelte | Probe, Test | gelöschte Fahrten und Doppelte behoben |
| Laden, Leer, Fehler | Test | fehlte, behoben |
| Erholung, Herzfrequenz, Trends, Schlaf | gelesen, Test | Kleineres behoben |
| Fitness & Form, Wochenbericht, Disziplinen | Probe, Test | Gym im Wochenbericht behoben, sonst in Ordnung |

### Ernährung

| Funktion | Wie geprüft | Ergebnis |
|---|---|---|
| Tagebuch, Tagesziele, Gewicht | Probe, Test | Fehler behoben |
| Suche, BLS, Open Food Facts, Barcode | Probe mit echter Tabelle | Fehler behoben; Getränke siehe Offen |
| Foto, Reste-Foto, Text, Diktat | Probe mit Attrappe | Fehler behoben; Güte der KI nicht prüfbar |
| Rezepte, Kochplan, Vorrat, Angebote | gelesen, Probe | Prüfung auf Allergene und Ernährungsweise behoben, sonst in Ordnung |
| Mahlzeit teilen | gelesen, Test | in Ordnung |

### Ich

| Funktion | Wie geprüft | Ergebnis |
|---|---|---|
| Profil, Ziele, Wettkämpfe A/B/C | gelesen, Probe | Import behoben |
| Garmin, WHOOP, Health | Probe mit Attrappe | Trennungen und gekürzter Schlaf behoben; echte Konten nicht genutzt |
| Konto, Freunde, Feed, Rangliste, Challenges | gelesen, Test | Doppelte in der Rangliste behoben |
| Begleiter, Abzeichen, Liga | gelesen, Test | Zählung behoben |
| KI: Empfehlungen, Chat, Export, Import, eigene Quellen | gelesen, Test | in Ordnung; Datenschutzmodus „reduziert“ hält |
| Datensicherung, Benutzerwechsel | Probe, Test | Fehler behoben |
| Einstellungen, Erinnerungen, Fehlerprotokoll | gelesen, Test | in Ordnung |

### Querschnitt

| Funktion | Wie geprüft | Ergebnis |
|---|---|---|
| Siri-Kurzbefehle, Widgets, Live-Aktivitäten | Dart, Swift und Kotlin verglichen | in Ordnung laut Code; siehe Offen |
| Wecker, Mitteilungen, Hintergrundabruf | Probe, gelesen | Fehler behoben |
| Worker | alle Tests, gelesen | Fehler behoben; seit dem 15.12. nicht mehr bereitgestellt, Ursache behoben |
| AIronLudi-Karte (Garmin) | Format und Rechnung nachgestellt | Laufrichtung behoben; auf der Uhr nicht geprüft |
| AIronLudi-Watt (Garmin) | gelesen | in Ordnung laut Code |

**Kette Fahrt → Verlauf → Belastung → Plan → Kalorienziel:** Sie brach an drei Stellen (Fahrt gelöscht, Belastung ohne
FTP, Krafteinheit doppelt). Alle drei sind behoben und mit Tests abgesichert.

## Offen

| Punkt | Stand |
|---|---|
| Radtyp ändert den Widerstand am Trainer nicht, der Text sagt es aber | behoben am 22.12.2026 |
| Rund um das Zielgewicht springt das Kalorienziel mit jeder Wägung (Beispiel: 1921 → 2385 → 1977 kcal), und die Anpassung aus dem Gewichtsverlauf geht dabei verloren | behoben am 22.12.2026 |
| Kalorienziel: Schon eine kurze Aktivität streicht die geplante Haupteinheit (Beispiel: 3760 → 2485 kcal nach 20 min Spaziergang); der adaptive Ausdauerplan zählt gar nicht | behoben am 22.12.2026 |
| Schon gelöschte Fahrten, Höhen gespeicherter Routen, gekürzte Schlafnächte nachträglich berichtigen | Fahrten und Routen behoben am 22.12.2026; Schlafnächte bleiben, wie sie sind |
| Knopf auf dem Sperrbildschirm, wenn iOS die App beendet hat | Verdacht, nur am iPhone klärbar |
| Workouts nur aus Apple Health: Kalorienziel evtl. bis etwa 75 kcal je Trainingsstunde zu niedrig | Verdacht, echte Daten nötig |
| Offline-Karte beim Kaltstart ohne Netz: erste Kacheln evtl. leer | Verdacht, niedrig |
| Erinnerung an die Schlafenszeit wird nur beim Öffnen des Schlaf-Coachs neu berechnet | bestätigt, niedrig, wie in der Swift-App |
| Getränke aus Open Food Facts zählen nicht zum Wasser | bestätigt, niedrig |
| Kleine Telefone mit großer Schrift: einzelne Wörter brechen mitten um („Ausdauerpla-n“, „Fok-us“) | bestätigt, Kosmetik |
| Halteübungen stehen im Verlauf als „45 Wdh.“ statt Sekunden | bestätigt, Kosmetik |

## Vorschläge

Alle zehn sind beauftragt (22.12.2026). Sortiert nach Nutzen im Verhältnis zum Aufwand.

| Nr. | Vorschlag | Aufwand | Stand |
|---|---|---|---|
| 1 | Hinweis, wenn die letzte Sicherung zu alt ist | klein | gebaut |
| 2 | Workout-Abschnitt überspringen und Watt während der Fahrt um einige Prozent anpassen | klein | gebaut |
| 3 | Gespeicherte Gym-Einheit nachträglich berichtigen | mittel | gebaut |
| 4 | Kilometer für Schuhe und Radteile mit Hinweis zum Wechsel | mittel | gebaut |
| 5 | GPX-Datei in den Routenplaner übernehmen | klein | gebaut |
| 6 | Rad-Leistungskurve (beste Watt über 5 s bis 60 min) | mittel | gebaut |
| 7 | Eigene Notiz je Aktivität (Anstrengung gibt es schon) | klein | gebaut |
| 8 | Eigene Lebensmittel verwalten (ändern, löschen) | klein | gebaut |
| 9 | Gewohnheiten festhalten und ihre Wirkung auf die Erholung zeigen | groß | gebaut |
| 10 | Monats- und Jahresrückblick | mittel | gebaut |
