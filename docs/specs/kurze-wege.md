# Spec: Kurze Wege – Einheit und Essen in höchstens drei Tipps

Stand: 2026-12-24
Geprüft: 2026-12-24 (ef483bc64f)

## Ziel

Im Alltag sind zu viele Tipps nötig, bis eine Einheit läuft oder eine wiederkehrende Mahlzeit eingetragen ist. Danach
startet die geplante Einheit direkt von „Heute“, häufige Mahlzeiten sind dort ein Tipp, und Training sowie AIronQuads
zeigen zuerst, womit man loslegt. Alle vorhandenen Funktionen bleiben erreichbar.

## Entscheidungen

- **Schwerpunkt:** einfacher im Alltag; keine neuen Bereiche.
- **Weglassen:** nichts streichen, Seltenes eine Ebene tiefer.
- **Startknopf auf „Heute“:** führt zur Vorschau bzw. Startseite der Einheit, nichts startet ohne zweiten Knopf.
- **Rad-Einheit:** großer Knopf für den zuletzt genutzten Ort, daneben klein der andere.
- **Pausentag laut Tagesampel:** Knopf bleibt, heißt „Trotzdem starten“ und ist nicht hervorgehoben.
- **Verschieben und Auslassen:** in ein Menü „…“ in der Karte „Jetzt dran“.
- **Reiter Training:** Gym, AIronQuads und Aufzeichnen groß zuerst; Woche, Ausdauerplan und Routen als Liste darunter;
  Gesundheit und Verpflegung zuletzt.
- **AIronQuads:** geplante Einheit zuerst, dann die Fahrtarten; Einstellungen auf eigener Seite, gekoppelte Geräte in
  einer Zeile.
- **Mahlzeiten auf „Heute“:** höchstens drei passend zur Uhrzeit; ein Tipp trägt mit der letzten Menge ein, dazu
  „Rückgängig“.
- **Zuletzt genutzter Ort:** der auf „Heute“ zuletzt gewählte, je Benutzer gespeichert; ohne Wahl AIronQuads (Annahme)
- **Häufig:** mindestens zweimal in den letzten 60 Tagen in dieser Kategorie, „Wie gestern“ zählt immer (Annahme)
- **Schon gelaufen:** ist heute ein Lauf erfasst, haben Läufe auf „Heute“ keinen Startknopf mehr.
- **Offene Wettkampf-Entscheidung:** kein Startknopf, bis im Plan angenommen oder abgelehnt ist.
- **Laufende Gym-Einheit:** „Gym fortsetzen“ geht vor Status und Tagesampel (Annahme)
- **Schwimmen:** kein Startknopf, weil die App Schwimmen nicht begleitet; bei „Schwimmen oder Lower“ startet der Knopf
  Lower (Annahme)
- **Mehrere offene Einheiten:** nur die erste mit Startknopf ist hervorgehoben, die übrigen sind tonal (Annahme)
- **Saisonplan, „Noch offen · ohne festen Tag“:** Startsymbol in der Zeile wie in der Wochenübersicht (Annahme)

- **Frühere Entscheidungen:** „Kacheln statt Listenzeilen“, „Plan-Kacheln gleich groß“ und „Aus der Woche direkt in die
  Einheit“ in `docs/decisions.md` gelten für die geänderten Stellen nicht mehr.

## Nicht im Umfang

- Sofortstart ohne Vorschau, Änderungen an Tagesampel, Belastung oder Plan
- Umbau von Verlauf, Ernährung, Ich und den Einstellungen
- Neue Widgets, Siri-Kurzbefehle oder Uhr-Funktionen
- Offene Punkte aus `docs/pruefung.md` und Prüfungen am echten Gerät

## Technischer Kontext

- „Jetzt dran“ ist `NowSection` in `lib/features/today/now_views.dart`; die Zeilen sind `TodayFocusItem`
  (`packages/coach_core/lib/src/plan/today_focus.dart`), gebaut von `personalItems`, `seasonItems` und
  `enduranceItems`.
- Startziele gibt es schon: `UnitStart` in `lib/features/plan/start_unit.dart` mit `of`, `ofSlot`, `record`,
  `workoutOf` und dem Knopf `UnitStartSection`. Diese Klasse erweitern, keine zweite bauen.
- Beide Modi (`ProfileMode.season`, persönlich) und der Ausdauerplan liefern die Einheiten verschieden; jedes Ticket
  prüft die Modi, die es berührt.
- Vorhandene Texte und `ValueKey`s bleiben erhalten, weil viele Tests und Durchläufe danach suchen.

## Tickets

### T1: Heutige Einheiten kennen Art und Krafteinheit

- **Status:** erledigt
- **Verbrauch:** 157778
- **Abhängig von:** –
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/plan/today_plan.dart`, `packages/coach_core/lib/src/plan/today_focus.dart`, `packages/coach_core/test/today_start_info_test.dart`

**Ziel:** Aus einer heutigen Einheit des Saisonplans lässt sich ohne Vergleich von Titeln ablesen, welche Einheit der
Woche und welche Krafteinheit gemeint ist und ob eine Wettkampf-Entscheidung offen ist.

**Kontext:** `TodayPlanItem` und `TodayFocusItem` bekommen drei optionale Felder: `PlannedUnitKind? unitKind`,
`String? workoutName` (Name nach `WorkoutNames`) und `bool decisionOpen` (Standard `false`). `TodayFocus.seasonItems`
reicht sie weiter; in `==` und `hashCode` von `TodayPlanItem` gehören sie hinein. `PlannedUnitKind` steht
in `season_schedule.dart`. Gesetzt wird in der Fabrik `TodayPlan` für `items` und `open`. Kein Feld ändert Titel,
`id`, Hinweise oder Reihenfolge. T2 nutzt alle drei Felder.

**Akzeptanzkriterien:**

- [ ] Qualitätslauf hat `quality`, Lockerer Lauf `easyRun`, Longrun `longRun`, Zwift und Zwift-Intervall `bike`, lange Radeinheit bzw. „Rad“ `bikeOptional`, Schwimmen `swim`, Krafteinheiten `gym`
- [ ] Krafteinheiten haben `workoutName` gleich „Push“, „Pull“, „Lower“ oder „Pull & Push“; „Schwimmen oder Lower“ hat `swim` und `workoutName` „Lower“
- [ ] `decisionOpen` ist genau dann `true`, wenn `qualityDecision` (Qualitätslauf) bzw. `longRunDecision` (Longrun) `open` ist; bei „Noch 1 Lauf“ gilt `qualityDecision`
- [ ] „Noch 1 Lauf“ und Ruhetag haben `unitKind` und `workoutName` gleich `null`
- [ ] Einheiten des eigenen Wochenplans und des Ausdauerplans haben `null`, `null` und `false`
- [ ] Alle vorhandenen Tests in `packages/coach_core` bleiben unverändert grün

**Tests:** `today_start_info_test.dart` mit je einem Fall pro Zeile oben, für `items` und `open`.

### T2: Startziel für jede heutige Einheit

- **Status:** erledigt
- **Verbrauch:** 314288
- **Abhängig von:** T1
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `lib/features/plan/start_unit.dart`, `lib/features/plan/today_start.dart`, `lib/features/gym/gym_screen.dart`, `lib/data/settings/settings_store.dart`, `lib/data/settings/coach_settings.dart`, `test/features/today_start_test.dart`

**Ziel:** Eine Stelle entscheidet für jede heutige Einheit in beiden Modi, wohin der Startknopf führt.

**Kontext:** Neue Klasse in `lib/features/plan/today_start.dart`:
`final class TodayStart { final UnitStart primary; final UnitStart? secondary; }` mit
`static TodayStart? ofFocus(TodayFocusItem item, WidgetRef ref, {required bool ranToday})` und
`static TodayStart? ofSeason(TodayPlanItem item, WidgetRef ref, {required bool ranToday})`. Beide teilen sich die Auflösung. `UnitStart` bekommt
das optionale Feld `BikePlace? place`; `enum BikePlace { indoor, outdoor }` steht in `start_unit.dart`. Beim Öffnen über
`UnitStart.start` wird nichts gespeichert; das macht T3 mit dem neuen Wert `CoachSettings.lastBikePlace` (`String?`,
`indoor` oder `outdoor`, Schlüssel `coach.lastBikePlace`, Muster wie die übrigen Einstellungen, also je Benutzer und in
der Sicherung).

Auflösung in dieser Reihenfolge; die Schritte 3 bis 5 gelten nur im Saisonplan und nur ohne `enduranceItemPrefix`:

1. Kraft (auch „Schwimmen oder Lower“) bei `gymControllerProvider.active != null`: „Gym fortsetzen“ mit
   `GymScreen(startWorkout: true)`, vor jeder Statusprüfung. Eine laufende Einheit mit erledigtem Satz zählt sonst schon
   als trainiert.
2. Erledigt, teilweise erledigt, ersetzt, `decisionOpen`, Ruhetag oder Schwimmen ohne `workoutName`: `null`. Läufe bei
   `ranToday`: `null`.
3. Saison-Kraft: `workoutName` in `gymControllerProvider.plan.workouts` → `GymScreen(openWorkout: …)`.
4. Saison-Lauf: Einheit mit gleichem `unitKind` aus `seasonScheduleProvider` (`schedule.units(week, config:, decisions:)`)
   → `UnitStart.record(TrackSport.run, workout: UnitStart.workoutOf(unit))`; „Noch 1 Lauf“ ohne Schritte.
5. Saison-Rad: drinnen `IndoorPlan.forUnit` → `IndoorScreen(openPlan: …)`, sonst `IndoorScreen()`; draußen
   `UnitStart.record(TrackSport.bike)` ohne `workoutOf`, denn das baut einen Laufplan.
6. Ausdauerplan: `id` beginnt mit `TodayFocus.enduranceItemPrefix`, der Rest ist die `PlanSlot.id` in
   `enduranceControllerProvider.plan`. Rad drinnen mit `TrainerWorkout.fromEndurance` als `IndoorPlanOption`; Lauf und Rad
   draußen mit `TrackWorkout.ofEndurance`.
7. Eigener Wochenplan: Kraft → `GymScreen(openNextRoutine: true)`; Lauf → `record(run)`; Rad drinnen `IndoorScreen()`,
   draußen `record(bike)`; andere Sportarten `null`.

`openNextRoutine` ist neu in `GymScreen`: nach dem Laden öffnet sich die Vorschau von `RoutineRotation.next`, Ablauf wie
`_openPlanned`. Kraft-Knöpfe heißen „Training vorbereiten“.

**Akzeptanzkriterien:**

- [ ] Kraft im Saisonplan öffnet die Vorschau der genannten Einheit, im eigenen Wochenplan die der nächsten Routine; ohne Routinen öffnet sich die Gym-Seite
- [ ] Abbrechen der Vorschau führt zurück auf die Seite davor
- [ ] Rad liefert immer beide Orte: `primary` nach `lastBikePlace`, ohne Wert oder mit unbekanntem Wert `indoor`
- [ ] Rad drinnen öffnet das Workout der Einheit; gibt es keins, die Startseite von AIronQuads
- [ ] Lauf öffnet `RecordScreen` mit den Schritten der Einheit, ohne lesbare Schritte als freien Lauf
- [ ] Schwimmen, Ruhetag, offene Wettkampf-Entscheidung sowie erledigte, teilweise erledigte und ersetzte Einheiten liefern `null`, Läufe auch bei `ranToday`; „Schwimmen oder Lower“ liefert die Vorschau von Lower
- [ ] Läuft schon eine Gym-Einheit, heißt der Knopf der heutigen Kraft-Einheit „Gym fortsetzen“ und öffnet sie wieder, in beiden Modi auch mit erledigtem Satz und Status „erledigt“

**Tests:** `today_start_test.dart` mit allen Zeilen oben für Saisonplan, eigenen Wochenplan und Ausdauerplan; dazu
Speichern und Lesen von `lastBikePlace`.

### T3: Startknopf auf „Heute“, Verschieben im Menü

- **Status:** erledigt
- **Verbrauch:** 1251306
- **Abhängig von:** T2
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/today/now_views.dart`, `lib/features/today/today_screen.dart`, `lib/features/today/plan_day_actions.dart`, `lib/features/today/week_overview.dart`, `lib/features/today/today_start_button.dart`, `test/features/today_screen_test.dart`, `test/features/today_start_button_test.dart`, `test/walkthrough/today_walkthrough_test.dart`

**Ziel:** Die geplante Einheit startet mit einem Tipp von „Heute“ aus in ihre Vorschau.

**Kontext:** `NowSection` zeigt unter jeder Zeile mit `TodayStart.ofFocus` den Knopf aus dem neuen Baustein
`TodayStartButton`. Zeilen in `SeasonOpenSections` („Noch offen · ohne festen Tag“) bekommen das Startsymbol wie
`_PlanUnitRow` in `lib/features/plan/plan_screen.dart`, dort nur `primary`. „Fällt diese Woche aus“ nutzt dieselbe
`TodayItemRow` und bekommt kein Startsymbol. `ranToday` ist wahr, wenn eine heutige Aktivität `ActivitySport.run` ist.
`PlanDayActions` wird zum Menüknopf mit Beschriftung „Einheit ändern“. Bilder im Prüfstand: `01-heute`, `07-heute-athletisch`, `08-heute-ausdauer`.

**Akzeptanzkriterien:**

- [ ] Eine offene Kraft- oder Laufeinheit zeigt einen Knopf über die ganze Breite, mindestens 50 pt hoch, mit dem Text aus `UnitStart.label`
- [ ] Eine Rad-Einheit zeigt den großen Knopf für `primary` und darunter einen Textknopf für `secondary`; der gewählte Ort steht danach in `lastBikePlace`
- [ ] Bei Tagesampel „Pause“ heißt der große Knopf „Trotzdem starten“ und ist tonal (`tonalButtonStyle`), das Ziel bleibt gleich; „Gym fortsetzen“ behält Text und Hervorhebung; der zweite Rad-Knopf behält seinen Text
- [ ] Bei mehreren offenen Einheiten ist nur der erste Knopf gefüllt, alle weiteren tonal
- [ ] Ohne `TodayStart` erscheint kein Knopf und keine Lücke
- [ ] Das Menü „…“ enthält „Verschieben“ (öffnet ein zweites Menü mit den bisherigen Zieltagen samt „(empfohlen)“), „Diese Woche auslassen“ und „Rückgängig“ unter denselben Bedingungen wie bisher; ohne Eintrag ist es nicht zu sehen
- [ ] Menü und Knöpfe sind mindestens 44 pt groß und beschriftet; bei doppelter Schriftgröße auf 320 pt Breite läuft nichts über
- [ ] Tippen auf die Zeile und „An Uhr senden“ verhalten sich wie bisher

**Tests:** `today_start_button_test.dart` für Kraft, Lauf, Rad (beide Orte, Speichern), Pause, laufende Gym-Einheit, zwei
Einheiten, schon gelaufen, große Schrift;
`today_screen_test.dart` und der Durchlauf bedienen das Menü statt der alten Knöpfe.

### T4: Reiter Training zeigt zuerst, womit man loslegt

- **Status:** erledigt
- **Verbrauch:** 923171
- **Abhängig von:** –
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/training/training_screen.dart`, `lib/features/training/training_start_views.dart`, `test/features/training_screen_test.dart`, `test/features/race_calculators_test.dart`

**Ziel:** Gym, AIronQuads und Aufzeichnen sind im Reiter Training ohne Suchen erreichbar.

**Kontext:** Nur `TrainingSection.plan` ändert sich, Verlauf und seine Kacheln nicht. Neue Bausteine in
`training_start_views.dart`; Ziele, Bedingungen und Texte der bisherigen `_HubRow`s bleiben. Der Test „Kacheln sind
gleich groß“ prüft danach die drei Startflächen. Bilder im Prüfstand: `03-plan`, `09-training-athletisch`.

**Akzeptanzkriterien:**

- [ ] Reihenfolge: Belastung heute, „Starten“ (Gym, AIronQuads, Aufzeichnen), „Planen“ (Woche, Ausdauerplan, Routen), „Mehr“ (Gesundheit, Verpflegung), danach Saison bzw. Wettkämpfe wie bisher
- [ ] Startflächen gehen über die ganze Breite, sind gleich hoch, mindestens 64 pt, und zeigen Symbol, Titel und eine Zeile Beschreibung
- [ ] „Planen“ und „Mehr“ sind Listen aus `FormSection` und `ListTile`
- [ ] Gym zeigt weiterhin „Gym“ und „Einheit starten“ bzw. „läuft“ mit dem Namen der Einheit; Aufzeichnen zeigt „läuft“ während einer Aufzeichnung
- [ ] Bereiche erscheinen unter denselben Bedingungen wie bisher: Gym nur mit Kraft, AIronQuads nur mit Rad oder im Saisonplan, Ausdauerplan im Saisonplan nur mit vorhandenem Plan
- [ ] „Heute“-Werte wie „Route heute“, Body Battery und die heutige Einheit des Ausdauerplans bleiben sichtbar
- [ ] Bei doppelter Schriftgröße auf 320 pt Breite läuft nichts über

**Tests:** `training_screen_test.dart`: Reihenfolge, Bedingungen in beiden Modi, jedes Ziel öffnet seinen Screen, große Schrift.

### T5: AIronQuads zeigt zuerst die geplante Einheit

- **Status:** erledigt
- **Verbrauch:** 707215
- **Abhängig von:** –
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/indoor/indoor_screen.dart`, `lib/features/indoor/indoor_settings_screen.dart`, `lib/features/indoor/trainer_devices_screen.dart`, `test/features/indoor_screen_test.dart`, `test/features/ride_cues_test.dart`, `test/features/indoor_ride_choices_test.dart`, `test/features/indoor_home_test.dart`, `test/features/indoor_bike_test.dart`, `test/features/indoor_power_hold_test.dart`, `test/features/indoor_zone2_test.dart`, `test/screenshots/screenshots_test.dart`

**Ziel:** Auf der Startseite von AIronQuads steht oben, was heute zu fahren ist, statt Geräten und Einstellungen.

**Kontext:** Betroffen ist die Ansicht vor der Fahrt in `indoor_screen.dart` (Abschnitte „Geräte“, „Fahren“, „Aus deinem
Plan“). Die neue Seite `IndoorSettingsScreen` nimmt „Automatische Pause“, „Ansagen und Töne“, `BikeTypeTile` und
`BikeFeelTile` auf. `RideFtpTile` gilt nur für eine Fahrt und bleibt auf der Startseite. Alle `ValueKey`s `quads:…`
bleiben. Durch die kürzere Seite baut sich der Ladehinweis aus `WorkoutSuggestionSection` früher auf; Tests warten dann mit
`runAsync` wie in `indoor_bike_test.dart` statt nur mit `pumpAndSettle`. Neues Bild im Prüfstand: `45-aironquads`.

**Akzeptanzkriterien:**

- [ ] Reihenfolge: Fehlerhinweis, Geräte, „Aus deinem Plan“, angefangene Strecken, „Fahren“, danach die übrigen Abschnitte wie bisher
- [ ] Mit gekoppeltem Trainer ist „Geräte“ eine einzige Zeile mit Name und Verbindungsstand des Trainers sowie Zwift Click und Puls, soweit gekoppelt; Tippen öffnet die Geräteseite, die neu ganz am Ende eine Zeile „Pulssender“ zum `HeartRateSensorScreen` hat
- [ ] Ohne gekoppelten Trainer steht oben „Koppel deinen Smart-Trainer, um zu fahren.“ mit „Trainer koppeln“
- [ ] Ohne geplante Rad-Einheit entfällt „Aus deinem Plan“; „Freie Fahrt“ steht dann als erste Zeile unter „Fahren“
- [ ] Der FTP-Hinweis steht als Fußzeile unter „Fahren“, auch ohne geplante Einheit: „FTP … W“ bzw. „Ohne FTP rechnet die App mit 200 W. Ein FTP-Test ermittelt deine.“
- [ ] Eine Zeile „Einstellungen zur Fahrt“ am Ende von „Fahren“ öffnet `IndoorSettingsScreen`; Änderungen dort gelten sofort und bleiben nach einem Neustart erhalten
- [ ] Fahrten, Pausen und das Öffnen einer Einheit über `openPlan` verhalten sich wie bisher

**Tests:** `indoor_home_test.dart` für Reihenfolge, mit und ohne Trainer, mit und ohne Plan, Einstellungen; vorhandene Tests
öffnen für Pause, Ansagen und Radtyp die neue Seite.

### T6: Häufige Mahlzeiten mit einem Tipp auf „Heute“

- **Status:** erledigt
- **Verbrauch:** 1287804
- **Abhängig von:** –
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/nutrition/quick_log.dart`, `packages/coach_core/test/quick_meals_test.dart`, `lib/features/today/today_nutrition.dart`, `test/features/today_nutrition_test.dart`

**Ziel:** Wiederkehrende Mahlzeiten lassen sich auf „Heute“ eintragen, ohne den Reiter Ernährung zu öffnen.

**Kontext:** Neu in `MealSuggestions`: `static List<MealSuggestion> quick(List<MealEntry> entries, {required MealCategory
category, required CalendarDay today, int limit = 3})`, aufgebaut aus `yesterday` und `frequent`. Eintragen und
Zurücknehmen laufen über `NutritionController.log` und `undoLastLog`, wie der Rezept-Screen einen eigenen Controller
hält (`lib/features/recipes/recipe_detail_screen.dart`). Kategorie über `NutritionController.category`. Der Reiter Ernährung
behält absichtlich seine eigene, großzügigere Auswahl. Zeilen nach dem
Vorbild `_QuickRow` in `nutrition_entry_parts.dart`. Die Karte lädt dafür die letzten 60 Tage mit
`MealRepository.range`. Bild im Prüfstand: `01-heute`.

**Akzeptanzkriterien:**

- [ ] `quick` liefert zuerst die Mahlzeiten von gestern in dieser Kategorie, dann häufige mit mindestens zwei Einträgen in 60 Tagen, ohne Doppelte nach `signature` und höchstens `limit`
- [ ] Eine Mahlzeit wird nicht vorgeschlagen, wenn alle ihre Lebensmittel mit etwa gleicher Menge (wie in `signature`) schon in den heutigen Einträgen der Kategorie stecken, auch wenn sie dort in einem gemeinsamen Eintrag „Wie gestern“ stehen; Wasser nie
- [ ] „Heute“ zeigt höchstens drei Zeilen über „Mahlzeit erfassen“, je mit Name und Kalorien
- [ ] Ein Tipp trägt die Mahlzeit für heute mit der letzten Menge ein, die übrigen Kalorien ändern sich sofort, und 5 Sekunden lang steht „Rückgängig“ bereit, das den Eintrag und ersetzte Platzhalter wiederherstellt
- [ ] Schnelles Doppeltippen trägt nur einmal ein
- [ ] Ohne Vorschläge sieht die Karte aus wie bisher; schlägt das Speichern fehl, erscheint eine Meldung und nichts wird gezählt
- [ ] Jede Zeile ist mindestens 44 pt hoch und mit „… eintragen“ beschriftet

**Tests:** `quick_meals_test.dart` für Reihenfolge, Grenzen, Doppelte und Wasser; `today_nutrition_test.dart` für Anzeige,
Eintragen, Rückgängig, Doppeltippen, keine Vorschläge und Fehler.
