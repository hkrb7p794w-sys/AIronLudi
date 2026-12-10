# Inkonsistenzen – Prüfung vom 10.12.2026

Gesucht wurde, wo die App dieselbe Sache unterschiedlich nennt, rechnet oder zeigt. Grundlage: alle rund 5.700
Zeichenketten in `lib/`, die nativen Texte (iOS-Widgets und Live-Aktivität, Android-Widgets und Mitteilungen), die
Navigation unter „Ich“ (`settings_index.dart`) und die Regeln in `coach_core`. Sortiert nach Wirkung für die Nutzerin
bzw. den Nutzer; behoben wird eine PR je Gruppe nach den Regeln aus `AGENTS.md`.

| # | Inkonsistenz | Art | Wirkung | Stand |
|---|---|---|---|---|
| I-1 | Drei Regeln für die maximale Herzfrequenz (Belastung, Herzfrequenz-Seite, Live-Puls) | Rechnung | hoch | erledigt |
| I-2 | Wegangaben in Hinweisen führen ins Leere oder nennen den Weg verschieden | Text | mittel | erledigt |
| I-3 | Dieselbe Seite heißt an Einstieg und Titel verschieden | Text | mittel | erledigt |
| I-4 | Begriffe abweichend vom Glossar (Regenerationszeit, Recovery, Nächstes Training) | Text | niedrig | erledigt |
| I-5 | Tausendertrennzeichen: Training und Widgets „2.400“, Ernährung „2400 kcal“ | Format | niedrig | erledigt |
| I-6 | Kleinkram: Testnamen „vier Reiter“, rohe Fehlermeldung beim Löschen eines Benutzers, „Wdh“ in der Vorschau | Pflege | niedrig | erledigt |

## I-1. Drei Regeln für die maximale Herzfrequenz

Jede Stelle bestimmt die HFmax anders, wenn kein eigener Wert eingetragen ist:

| Wo | Regel nach dem eigenen Wert | Code |
|---|---|---|
| Herzfrequenz-Seite (Zonen, aus der Swift-App) | größerer von bestätigtem Messwert (12 Monate) und Uhr-Einstellung, sonst unbestätigter Höchstwert, sonst keiner | `HeartRateZoneCalculator.report` |
| Belastung (Karte „Belastung“, Heute und Training) | bestätigter, sonst unbestätigter Messwert, sonst Alter (Tanaka) – die Uhr-Einstellung fehlt | `HeartRateStrain.maxHeartRate` |
| Live-Puls (Pulsleiste, Zeit je Zone der Gym-Einheit, Pause nach Puls) | Uhr-Einstellung, sonst Alter – die Messwerte fehlen | `LiveHeartRateZone.maxHeartRate` |

**Folge:** Wer z. B. auf der Uhr 185 eingestellt hat, in Läufen aber mehrfach 192 erreicht hat, sieht auf der
Herzfrequenz-Seite 192, in der Belastung 192 und auf der Seite *Pulssender* 185 – und die Zonen der Live-Einheit
passen nicht zu denen in der Auswertung.

**Lösung:** Eine Regel in `coach_core` für alle drei: die der Herzfrequenz-Seite (Swift), mit dem Alter als letztem
Rückfall. Live-Puls und Belastung bekommen dafür die fehlenden Eingaben (Messwerte bzw. Uhr-Einstellung).

Bewusst bleibt: Die *Zonen* selbst unterscheiden sich weiter, weil sie Verschiedenes messen – Live-Puls in Prozent der
HFmax, Belastung in Prozent der Herzfrequenzreserve, Laufen/Rad nach Friel in Prozent der Schwelle. Jede Seite sagt
das bereits im Fußtext.

**Umgesetzt:** `MaxHeartRate` (`coach_core/src/coach/max_heart_rate.dart`): eigener Wert, sonst der größere von
bestätigtem Messwert und Uhr-Einstellung (Gleichstand: Messwert), sonst unbestätigter Höchstwert, sonst Alter. Die
Herzfrequenz-Seite zeigt die Altersschätzung jetzt mit an, rechnet Zonen und Hinweise aber weiter ohne sie (wie in
Swift). Gleich sind auch die Eingaben: das Alter aus „Körperdaten“ vor dem Garmin-Profil (vorher nur beim Live-Puls),
ein Jahr Aktivitäten auch im Widget (vorher 120 Tage). Begründung in `docs/decisions.md`.

## I-2. Wegangaben in Hinweisen

Unter „Ich“ gibt es: Allgemein, Training und Fitness, Ernährung, Sperrbildschirm, Health und Erholung, KI und
Automatisierung, Technik; dazu oben Konto, Profil, Ziele & Prioritäten. Hinweise nennen den Weg mal mit
„Einstellungen ›“, mal mit „Ich ›“, oft mit Namen, die es nicht gibt:

| Hinweis heute | Richtig |
|---|---|
| Einstellungen › KI-Worker; Ich › KI › Worker; Einstellungen › Technik › KI-Worker (9 Stellen) | Ich › Technik › KI-Worker |
| Einstellungen › KI › Eigener Claude-Key | Ich › KI und Automatisierung › Eigener Claude-Key |
| Ich › KI › Export | Ich › KI und Automatisierung › Daten für KI exportieren |
| Einstellungen › KI | Ich › KI und Automatisierung |
| Einstellungen › Garmin; Einstellungen › Garmin anmelden | Ich › Training und Fitness › Garmin-Konto |
| Einstellungen › Disziplinen; Einstellungen › Training | Ich › Training und Fitness |
| Einstellungen › Saisonplan; Einstellungen › Saison & Rennen | Ich › Training und Fitness › Saisonplan bzw. › Saison & Rennen |
| Einstellungen › Profil | Ich › Sportarten, Ziel, Körperdaten ändern |
| Einstellungen › Konto | Ich › Konto |
| Einstellungen › Ernährung | Ich › Ernährung |
| Einstellungen › Training und Fitness › WHOOP verbinden | Ich › Training und Fitness › WHOOP |
| Training › Plan (KI-Antwort importieren) | Training › Woche |

Die übrigen Angaben (z. B. Training und Fitness › Laufen › Herzfrequenz, Health und Erholung › Datenquellen,
Verpflegung › Mein Profil, Gym › Trainingspläne) stimmen; sie bekommen einheitlich „Ich ›“ vorn, wo sie unter „Ich“
liegen. Angaben für fremde Apps (Garmin Connect, intervals.icu, Systemeinstellungen) bleiben, wie sie dort heißen.

**Absicherung:** Ein Test liest alle „Ich › …“-Angaben aus `lib/` und prüft sie gegen die Seiten und Zeilen der Suche
unter „Ich“ – so veraltet keine Angabe mehr unbemerkt.

**Umgesetzt:** alle Angaben wie in der Tabelle, dazu zwei, die erst der Test fand („Einstellungen › Ernährung“ über
einen Zeilenumbruch auf der Seite *Sperrbildschirm*, „Saison & Ziele“ beim KI-Import), der Hinweis zum Alter überall
„Ich › Ernährung › Körperwerte“ und Wege in den Geräteeinstellungen einheitlich „Einstellungen des Geräts › …“.
Wächter: `test/features/settings_path_hints_test.dart`.

## I-3. Dieselbe Seite, zwei Namen

| Einstieg | Seitentitel bzw. anderer Einstieg | Lösung |
|---|---|---|
| „Schlaf“ (Ich › Health und Erholung) | „Schlaf-Coach“ (Titel, Kachel unter Training, Suche) | Zeile „Schlaf-Coach“ |
| „Anbieter und Nutzung“ (Ich › KI und Automatisierung) | „KI-Anbieter und Nutzung“ (Titel, Suche) | Zeile wie der Titel |
| Kachel „Woche“ (Training) | Titel „Plan“ (Wochenplan und Saisonwoche) | Titel „Woche“ |
| „Daten für eine externe KI exportieren“, „Antwort einer externen KI übernehmen“ (KI) | „Daten für KI exportieren“, „KI-Antwort importieren“ (Titel, Ich) | Zeilen wie die Titel |
| „Rezeptideen für die Woche“ (KI) | „Rezeptideen für die kommende Woche“ (Ernährung) | eine Schreibweise |

Beschreibende Einstiege („Ernährungsziel anpassen“ → „Ernährungsziel“) sind gewollt und bleiben.

**Umgesetzt** wie in der Spalte „Lösung“; „Rezeptideen für die Woche“ an beiden Stellen. Der Sucheintrag
„KI-Anbieter und Nutzung“ zeigt jetzt auf die Seite selbst.

## I-4. Begriffe

- „Regenerationszeit“ (Training › Erholung, Garmin-Wert) – im Glossar heißt es Erholung, bei Garmin „Erholungszeit“.
- iOS-Widget „Werte der Nacht“: Beschreibung nennt „Recovery“, die Auswahl im selben Widget heißt „Erholung“.
- Widgets (iOS und Android): „Nächstes Training“ neben „Gym (nächste Einheit)“ und „Letzte Einheit“ – geplant heißt
  Einheit.

**Umgesetzt:** „Erholungszeit“, „Erholung“ in der Widget-Beschreibung, „Nächste Einheit“ in beiden Widgets (der
gespeicherte Wert `next` bleibt, eingerichtete Widgets behalten ihre Auswahl).

## I-5. Tausendertrennzeichen

Training (`NumberFormat` mit `de_DE`) und die Widgets (`GermanFormat.grouped`) schreiben „2.400“, die Ernährung und
die übrigen Seiten „2400 kcal“ (rund 25 Stellen). `GermanFormat` in `coach_core` hat keine Gruppierung.
**Lösung:** `GermanFormat.grouped` wie in den Widgets und für Kalorien überall verwenden.

**Umgesetzt:** `GermanFormat.grouped` in `coach_core` (vorher nur intern in der Zielplanung), rund 50 Stellen in
Ernährung, Rezepten, Verpflegung, Gewicht, Heute, Mitteilungen und den Texten aus `coach_core` (Tagesziel-Hinweise,
Rezept- und Kochplan, Aktivitätsdetails, Widget-Überschrift). Schritte hatten den Punkt schon überall
(`formatNumber`). Ausgenommen sind Texte für die KI und das Teilen-Format von Mahlzeiten (`meal_share`), damit
ältere Versionen sie weiter lesen. Wächter: `test/ui/kcal_format_test.dart`.

## I-6. Kleinkram

- `test/app_test.dart` („vier Reiter wie in der iPhone-App“) und `test/a11y/accessibility_test.dart` sprechen von vier
  Reitern; es sind fünf.
- *Benutzer* › Löschen zeigt bei einem Fehler die rohe Ausnahme (`Bad state: …`) statt eines Satzes.
- Vorschau der Live-Aktivität (Ich › Sperrbildschirm) schreibt „Wdh“, die Live-Aktivität selbst „Wdh.“.

**Umgesetzt:** „fünf Reiter“, beim Löschen ein Satz („Der Benutzer ließ sich nicht ganz löschen. Bitte erneut
versuchen.“; Fehler des Verzeichnisses wie bisher mit ihrem eigenen Satz), „Wdh.“ in der Vorschau.

## Geprüft und einheitlich

Typografie (… „“ – ’), Anrede (du), Umlaute, Einheiten (min, h, s, kcal, bpm, Wdh.), Knöpfe (Erneut versuchen,
Abbrechen, Sichern, Fertig), Produktnamen (Apple Health, Health Connect, WHOOP, Garmin Connect, Open Food Facts),
Dezimalkomma (`GermanFormat`; Koordinaten bewusst mit Punkt), Datumsformate mit `de_DE`, Laden/Leer/Fehler über die
gemeinsamen Bausteine.
