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
