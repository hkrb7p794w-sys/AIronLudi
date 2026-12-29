# Spec: Letzte Prüfung vor dem Release

Stand: 2026-12-27
Geprüft: 2026-12-28 (874902790c)

## Ziel

Vor der Veröffentlichung wurde die ganze App von fünf Prüfern gelesen und auf Bildern in Deutsch, US-Englisch, dunkel und mit
großer Schrift angesehen. Diese Spec behebt alle belegten Fehler und die sichtbaren Schwächen in Design und Bedienung. Danach
ist aus Sicht des Codes nichts Bekanntes mehr offen, das Nutzer trifft oder eine Freigabe durch Apple oder Google gefährdet.

## Entscheidungen

- **Umfang:** Fehler und Politur, keine neuen Bereiche. Ergänzt am 27.12.2026 auf Fragen des Nutzers: Werte ohne Uhr (T21, T22), eigenständige Übersicht und Widgets im Store (T19, T20), Store-Fassung als Testversion in SideStore (T23).
- **Beide Ausgaben:** Alle Verbesserungen gelten für die private App und den Store, sofern ein Ticket nichts anderes sagt.
- **Gestaltung:** Clean Liquid Design bleibt, geändert werden Kontrast, Erkennbarkeit und Einheitlichkeit.
- **Kommentare:** kein neuer Code-Kommentar.
- **Übersetzung:** neue Texte mit `tr` und englischer Fassung in der Datei, die das Ticket nennt; passt eine andere besser, darf sie genommen werden, solange kein Schlüssel doppelt vorkommt.
- **Dateigröße:** keine Datei in `lib` über 800 Zeilen; würde eine länger, wird sie im selben Ordner geteilt.
- **Sperren** gibt es auch in Squad-Lobby und Challenges; gesperrte Suchtreffer bleiben zum Entsperren sichtbar.

## Nicht im Umfang

- Einträge, die nur mit echten Konten gehen: Adressen in `store/store.json`, Kauf und Anmeldung im echten Store, Rechtstexte durch Anwalt
- Android-Widgets sofort nach dem Hintergrundabruf neu zeichnen (bleibt beim 30-Minuten-Intervall)
- Änderungen an Datenformaten, die ältere Sicherungen unlesbar machen

## Technischer Kontext

- Regeln in `AGENTS.md`, Gestaltung in `docs/roast/design-konzept.md`, Bausteine in `lib/ui`, Bilder über `test/screenshots/screenshots_test.dart`
- Store-Ausgabe in Tests und Bildern über `--dart-define=EDITION=store`, Englisch `ENGLISH=true`, US-Maße `US=true`

## Tickets

### T1: Health Connect auf Android liest und schreibt alles, was die App anzeigt

- **Status:** erledigt
- **Verbrauch:** 539963
- **Abhängig von:** –
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `lib/services/health`, `lib/features/settings/settings_sections.dart`, `android/app/src/main/AndroidManifest.xml`, `ios/Runner/Info.plist`, `ios/Runner/en.lproj`, `store/listing/angaben.md`, `test/services/health_import_test.dart`, `test/services/health_entitlement_test.dart`, `ios/Runner/de.lproj`, `packages/coach_core/lib/src/l10n/en/native.dart`

**Ziel:** Trainings aus Health Connect kommen mit Strecke und Kalorien an, Fahrten und Läufe lassen sich dort speichern, und die App meldet nur Rechte an, die sie nutzt.

**Kontext:** `lib/services/health/health_source.dart:104-117` fragt für Strecken nur die iOS-Typen `DISTANCE_WALKING_RUNNING`, `_CYCLING`, `_SWIMMING` an; `isDataTypeAvailable` filtert sie auf Android heraus. Laut README des Pakets `health` (Quelltext unter `~/.pub-cache/hosted/pub.dev/health-*`) bleiben `totalDistance` und `totalEnergyBurned` ohne die Rechte `READ_DISTANCE` und `READ_TOTAL_CALORIES_BURNED` leer, und `writeWorkoutData` mit Strecke scheitert ohne `WRITE_DISTANCE` und `WRITE_TOTAL_CALORIES_BURNED` ganz. Health Connect kennt für HRV nur RMSSD, nicht SDNN. Prüfe jede Annahme am Quelltext des Pakets, nicht aus dem Gedächtnis.

**Akzeptanzkriterien:**

- [ ] Android: angefragt und gelesen werden zusätzlich `DISTANCE_DELTA`, `TOTAL_CALORIES_BURNED`, Atemfrequenz, Sauerstoffsättigung, Grundumsatz und HRV als RMSSD, soweit das Paket sie auf Android anbietet; die Rechte dafür stehen im Manifest
- [ ] Android fragt `HEART_RATE_VARIABILITY_RMSSD` an, iOS `HEART_RATE_VARIABILITY_SDNN`; das Tagesmittel landet wie bisher nur ohne Garmin in `hrvLastNightAverage`, ohne Umrechnung
- [ ] Android: vor dem Speichern einer Fahrt oder eines Laufs werden Schreibrechte für Training, Strecke und Kalorien angefragt; im Manifest stehen `WRITE_DISTANCE` und `WRITE_TOTAL_CALORIES_BURNED`
- [ ] Android und iOS lesen `VO2_MAX` (Tagesmittel, `HealthDayValues.vo2Max`), `READ_VO2_MAX` bleibt. Entfernt werden `READ_EXERCISE_ROUTES`, `READ_POWER`, `READ_SPEED` und `WRITE_ACTIVE_CALORIES_BURNED`, sofern der Code sie nicht nutzt. `READ_HEALTH_DATA_HISTORY` wird über `requestHealthDataHistoryAuthorization` angefragt. Kein angefragtes Recht fehlt im Manifest, sonst öffnet sich der Dialog bei jedem Import
- [ ] `store/listing/angaben.md` nennt genau die Rechte des Manifests mit Begründung
- [ ] iOS-Verhalten außer VO2max unverändert; `NSHealthUpdateUsageDescription` nennt in beiden Sprachen Krafttrainings, Läufe, Spaziergänge und Fahrten mit Strecke, Energie und Puls
- [ ] Android: Grundumsatz ist je Tag das Mittel der Proben (kcal je Tag), nicht die Summe; 1700 und 1720 ergeben 1710. iOS summiert wie bisher

**Tests:** `health_import_test.dart`: Typenliste je Plattform; ein Test liest das Manifest und vergleicht es mit den angefragten Typen (scheitert bei fehlendem oder überzähligem Recht).

### T2: Worker: Sperren gilt auch für Kommentare, verlängertes Abo zählt sofort, Anbieter haben ein Zeitlimit

- **Status:** erledigt
- **Verbrauch:** 465281
- **Abhängig von:** –
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `worker`

**Ziel:** Gesperrte sehen sich auch unter Beiträgen gemeinsamer Freunde nicht, zahlende Personen verlieren bei der Verlängerung nichts, und ein hängender Anbieter hält keine Anfrage auf.

**Kontext:** Fundstellen: `worker/src/social.ts:555-597` (Kommentare, Reaktionen, Zähler), `worker/src/purchases.ts:256-261` (`planOf`), `worker/src/forecast.ts:150`, `worker/src/weather.ts`, `worker/src/whoop.ts:146`, Modelllisten in `gemini.ts` und `groq.ts`, `worker/src/ai.ts:64-67`. Regeln in `worker/AGENTS.md`; `VERSION` in `src/index.ts`, `package.json` und `package-lock.json` gemeinsam auf 0.25.0.

**Akzeptanzkriterien:**

- [ ] Kommentare, Kommentarzahl, Reaktionsliste, Reaktionszahl und die drei häufigsten Emojis (`social.ts:235-239`) lassen Personen weg, zwischen denen und der abfragenden Person in einer Richtung eine Sperre besteht
- [ ] `planOf`: lag die letzte Prüfung vor dem Ablauf und ist er vorbei, wird sofort nachgefragt; antwortet der Store nicht, frühestens nach `RETRY_MS` erneut. Nach erfolgreicher Prüfung nach dem Ablauf gilt die Stundenfrist
- [ ] Alle genannten Aufrufe brechen nach höchstens 10 Sekunden ab und liefern den vorhandenen Fehlerweg; eine hängende Modellliste lässt noch Zeit für den Ersatzanbieter
- [ ] Bei ungültigem JSON einer KI steht kein Ausschnitt der Antwort im Protokoll

**Tests:** Je Kriterium ein Fall in `social`, `purchases`, `providers-timeout` und `ai`-nahen Testdateien.

### T3: Demo und Datensicherung beeinflussen sich nicht

- **Status:** erledigt
- **Verbrauch:** 347962
- **Abhängig von:** –
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/report/app_backup.dart`, `packages/coach_core/test/app_backup_test.dart`, `lib/features/settings/demo_section.dart`, `lib/features/settings/backup_screen.dart`, `lib/app/user_session.dart`, `lib/services/demo`, `test/services/demo_seed_test.dart`, `packages/coach_core/lib/src/l10n/en/account.dart`, `test/features/backup_screen_test.dart`, `test/app/user_session_test.dart`

**Ziel:** Eine Sicherung kann den eigenen Benutzer nicht zur Demo machen, und ein abgebrochener Demo-Start sperrt niemanden aus.

**Kontext:** `coach.demo` gehört heute zur Sicherung (`app_backup.dart:414-421`, `excludedKeys`). `demo_section.dart:72-80` macht den Benutzer „demo“ aktiv, bevor der Schalter gesetzt ist. In `backup_screen.dart:108-111` stehen Dateiauswahl und Lesen außerhalb von `try`.

**Akzeptanzkriterien:**

- [ ] `coach.demo` wird weder gesichert noch eingespielt, auch nicht aus vorhandenen Sicherungen
- [ ] In der Demo sind Sichern und Einspielen gesperrt mit einem Satz, warum, und dem Weg „Demo beenden“
- [ ] Bricht die App während des Demo-Starts ab, führt der nächste Start zum bisherigen Benutzer oder in eine vollständige, beendbare Demo
- [ ] Eine unlesbare Datei beim Einspielen zeigt eine verständliche Meldung statt nichts
- [ ] `coach.demo` wird für den neuen Benutzer gesetzt, bevor er aktiv wird (etwa über einen Vorbereitungsschritt in `UserSession.add`); ein von Hand angelegter Benutzer „demo“ wird nie allein am Namen zur Demo und nie gelöscht

**Tests:** Kern: Rundlauf mit `coach.demo`. App: Sperre in der Demo, Abbruch nach dem Anlegen, unlesbare Datei.

### T4: Netz, Konto und Store-Texte: vier kleine Fehler

- **Status:** erledigt
- **Verbrauch:** 434622
- **Abhängig von:** –
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/services/http`, `lib/services/account/account_service.dart`, `lib/features/account/account_views.dart`, `lib/features/routes/watch_map_tile.dart`, `lib/features/evidence/evidence_views.dart`, `packages/coach_core/lib/src/l10n/store_texts.dart`, `packages/coach_core/lib/src/app/app_edition.dart`, `test/services/ai_account_test.dart`, `test/services/more_services_test.dart`, `test/app`, `test/features/account_views_test.dart`, `packages/coach_core/lib/src/l10n/en/services.dart`, `packages/coach_core/lib/src/nutrition/cook_plan.dart`, `packages/coach_core/test/ai_test.dart`, `lib/services/ai`, `lib/services/social`

**Ziel:** Fehlschläge werden gemeldet, und die Store-Ausgabe verspricht nichts, was es dort nicht gibt.

**Kontext:** `account_service.dart:303-310` verschluckt Fehler bei „Überall abmelden“. `http_transport.dart:80-90` setzt kein `connectTimeout`. `watch_map_tile.dart:140` fragt die Ausgabe nicht ab (das Datenfeld ist nicht veröffentlicht). `evidence_views.dart:81` nennt nur Gemini Flash. 

**Akzeptanzkriterien:**

- [ ] „Überall abmelden“ ohne Netz: Meldung mit „Erneut versuchen“, das Konto bleibt angemeldet; normales Abmelden geht weiter ohne Netz
- [ ] Verbindungsaufbau bricht nach höchstens 15 Sekunden ab, bei kürzerem Zeitlimit der Anfrage entsprechend früher
- [ ] Die Kachel „Karte auf die Uhr“ fehlt in der Store-Ausgabe (Schalter in `AppEdition`), die private App behält sie
- [ ] „Eigene Quellen“ spricht im Store neutral von der KI, auch auf Englisch
- [ ] HTTP 502, 503 und 504 bei Aufrufen, die nichts mit der KI zu tun haben (Freunde, Konto, Strecken), melden „Der Server ist gerade nicht erreichbar. Bitte versuche es in ein paar Minuten noch einmal. (Fehlercode {0})“ statt „Die KI ist gerade nicht erreichbar …“ (`cook_plan.dart:948`, `AIErrorText`); nur `v1/ai/generate` behält den KI-Text, Meldungen mit `sso_` und `claude_` bleiben

**Tests:** Je Kriterium ein Test; Ausgaben in `test/app/edition_test.dart`. Bilder: `94-konto`, `40-routen`.

### T5: Freunde: jede Person lässt sich sperren und melden, Fehler sind sichtbar

- **Status:** erledigt
- **Verbrauch:** 778703
- **Abhängig von:** –
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/social`, `lib/services/social/social_service.dart`, `test/features/social_views_test.dart`, `test/features/social_detail_test.dart`, `packages/coach_core/lib/src/l10n/en/account.dart`, `lib/features/indoor/squad_lobby_screen.dart`, `lib/features/game/game_views.dart`, `test/features/indoor_squad_test.dart`

**Ziel:** Wer belästigt wird, kann die Person überall dort sperren und melden, wo sie auftaucht. Das verlangt Apple (Richtlinie 1.2).

**Kontext:** `PersonScreen` in `social_comments_friends.dart:336,413` öffnet sich heute nur für bestehende Freunde. Fehler beim Sperren (`:428-433`), Beenden der Freundschaft (`:490-497`) und Löschen (`social_views.dart:235-239`) werden verschluckt. Kommentare (`:14-38`, `:109-116`) unterscheiden Laden, Leer und Fehler nicht. Zustände aus `lib/ui/state_views.dart`.

**Akzeptanzkriterien:**

- [ ] „Sperren“ und „Person melden“ sind aus Suchtreffern, Anfragen, Kommentaren anderer, der Squad-Lobby und den Challenge-Teilnehmern erreichbar (nie bei sich selbst); bei Fremden fehlen Trophäen und „Freundschaft beenden“
- [ ] Nach dem Sperren verschwinden Anfrage und Kommentare der Person ohne Neustart; der Suchtreffer bleibt und zeigt „Entsperren“
- [ ] Scheitert Sperren, Beenden oder Löschen, bleibt die Seite offen und zeigt den Fehler mit „Erneut versuchen“
- [ ] Kommentare: Laden, Leer und Fehler getrennt, ein alter Fehler verschwindet nach Erfolg
- [ ] Kein `setState` nach dem Schließen (`social_comments_friends.dart:586`); eine verspätete Suchantwort überschreibt keine neuere (`:210`)

**Tests:** Widget-Tests für Sperren aus Anfrage, Suche und Kommentar, für den Fehlerfall und die drei Zustände. Bilder: `20-freunde`, `21-spiel`.

### T6: Rangliste und Challenges bekommen immer den aktuellen Stand

- **Status:** erledigt
- **Verbrauch:** 347549
- **Abhängig von:** –
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `lib/features/game`, `lib/services/social/game_service.dart`, `lib/features/motivation/motivation_views.dart`, `lib/features/today/today_screen.dart`, `lib/services/social`, `test/features/game_views_test.dart`, `test/services/social_game_test.dart`, `lib/services/providers.dart`

**Ziel:** Wer Freunde hat, erscheint mit Punkten in der Rangliste, auch wenn der Bereich „Motivation und Begleiter“ auf „Heute“ ausgeblendet ist – das ist der Standard.

**Kontext:** Heute meldet nur der sichtbare Baustein `GameSection` (`game_views.dart:84`, `:163-183`), und beim ersten Melden ist die Challenge-Liste noch leer (`game_service.dart:72-118`).

**Akzeptanzkriterien:**

- [ ] Mit angemeldetem Konto meldet die App den Stand beim Öffnen von „Heute“ und von „Wettkampf“, unabhängig von den eingeblendeten Bereichen
- [ ] Challenges werden vor dem Berechnen geladen; nach „Mitmachen“, neuen Trainingsminuten oder einer neuen Challenge wird erneut gemeldet
- [ ] Unveränderter Stand löst keine zweite Anfrage aus; ohne Konto keine Anfrage
- [ ] Nach einem Benutzerwechsel meldet nichts mehr für den vorigen Benutzer
- [ ] Kein `setState` nach dem Schließen in `_NewChallengeScreenState` (`game_views.dart:581`) und `_JoinLeagueScreenState._join` (`motivation_views.dart:555`)

**Tests:** App-Test im Standard-Dashboard: `PUT score` und `PUT progress` gehen raus; Gegenproben für „unverändert“ und „ohne Konto“.

### T7: Verlassener Trainer, Pulssender und Squad bleiben verlassen

- **Status:** erledigt
- **Verbrauch:** 273654
- **Abhängig von:** –
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `lib/services/trainer/trainer_devices.dart`, `lib/features/indoor/squad_controller.dart`, `test/services/trainer_devices_test.dart`, `test/features/indoor_squad_test.dart`, `lib/services/heart_rate/heart_rate_monitor.dart`, `test/services/heart_rate_monitor_test.dart`

**Ziel:** Nach dem Verlassen belegt die App den Trainer nicht, und ein geschlossener Squad taucht nicht wieder auf.

**Kontext:** `trainer_devices.dart:517-526`: `_open` verbindet nach `_ready()` auch, wenn inzwischen `release()` lief. `squad_controller.dart`, `_pollLobby`: eine späte Antwort setzt den alten Squad wieder ein; `_report` macht es richtig vor. `heart_rate_monitor.dart:273-275` hat denselben Fehler wie der Trainer.

**Akzeptanzkriterien:**

- [ ] Trainer und Pulssender: `acquire()` und direkt `release()` ergibt keine Verbindung, Stand getrennt; erneutes `acquire()` verbindet normal
- [ ] Späte Lobby-Antwort nach `leave()` oder nach dem Öffnen eines anderen Squads wird verworfen

**Tests:** Je ein Test mit verzögerter Antwort.

### T8: Englische Fassung ohne deutsche Reste

- **Status:** erledigt
- **Verbrauch:** 274156
- **Abhängig von:** –
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/profile/run_plan.dart`, `packages/coach_core/lib/src/nutrition/product_search.dart`, `packages/coach_core/lib/src/trainer/erg_reader.dart`, `packages/coach_core/lib/src/motivation/companion.dart`, `packages/coach_core/lib/src/fuel/fuel_plan.dart`, `lib/features/fuel/fuel_plan_screen.dart`, `lib/features/indoor/squad_views.dart`, `lib/features/nutrition/own_foods_screen.dart`, `lib/features/nutrition/product_search_parts.dart`, `lib/features/nutrition/product_amount_sheet.dart`, `packages/coach_core/lib/src/l10n/en/plan.dart`, `packages/coach_core/lib/src/l10n/en/fuel.dart`, `packages/coach_core/lib/src/l10n/en/trainer.dart`, `packages/coach_core/test/l10n_test.dart`, `packages/coach_core/test/l10n_nutrition_test.dart`, `packages/coach_core/test/l10n_trainer_test.dart`, `packages/coach_core/lib/src/l10n/en/nutrition.dart`, `packages/coach_core/lib/src/l10n/en/companion.dart`

**Ziel:** Laufplan, Lebensmittel, Verpflegung und Trainer zeigen auf Englisch kein Deutsch mehr.

**Kontext:** Fundstellen: neun Texte in `run_plan.dart:226-242`; Portionsnamen in `product_search.dart:50,78` (Anzeige über `.label`, der Vergleich in `product_amount_sheet.dart:42` braucht weiter den deutschen Namen); `fuel_plan_screen.dart:415` „(gemessen)“; `fuel_plan.dart:874` Produktname; `erg_reader.dart:18` „oder“; `companion.dart:22` „(animiert)“; Platzhalter „z. B.“ in `_SquadCodeDialogState`; `own_foods_screen.dart:114` filtert nur den deutschen Namen. Gespeichert und verglichen wird immer deutsch.

**Akzeptanzkriterien:**

- [ ] Alle genannten Stellen sind auf Englisch vollständig englisch, Deutsch bleibt wörtlich gleich
- [ ] Eigene Lebensmittel findet man auf Englisch unter dem angezeigten und dem gespeicherten Namen
- [ ] `dart tool/missing_texts.dart` meldet 0 fehlende Texte, kein Schlüssel steht in zwei Dateien

**Tests:** Test, der alle Wochen von `RunPlanner.quality` auf Englisch prüft; Portionsname und Suche auf Englisch.

### T9: Ernährung erfassen: Barcodes, Mengen, Diktat und Tageswechsel stimmen

- **Status:** erledigt
- **Verbrauch:** 346695
- **Abhängig von:** T8
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/nutrition/capture_views.dart`, `lib/features/nutrition/meal_editor.dart`, `lib/features/nutrition/product_search_screen.dart`, `lib/features/nutrition/nutrition_controller.dart`, `lib/features/nutrition/nutrition_screen.dart`, `lib/features/nutrition/supplements_screen.dart`, `lib/services/speech/dictation.dart`, `packages/coach_core/lib/src/nutrition`, `packages/coach_core/test/product_search_test.dart`, `test/features/capture_views_test.dart`, `test/features/meal_portion_views_test.dart`, `test/features/product_search_test.dart`, `test/features/nutrition_controller_test.dart`, `test/features/body_views_test.dart`, `test/services/dictation_test.dart`, `packages/coach_core/lib/src/l10n/en/nutrition.dart`

**Ziel:** Beim Erfassen passt die Anzeige immer zu dem, was gespeichert wird.

**Kontext:** Fundstellen: `capture_views.dart:445,463` (UPC-E wird als EAN-8 geprüft und still verworfen; `04963406` entspricht UPC-A `049000006346`); `capture_views.dart:462` (Scanner-Controller entsteht in `build`); `meal_editor.dart:397,513,533,542` (Grammfeld alt nach `setPortions`); `capture_views.dart:70` und `dictation.dart` (kein Stopp beim Schließen); `nutrition_controller.dart:767` (KI-Auswertung ohne Tag); `supplements_screen.dart:24` (`_today` fest, `currentDayProvider` nutzen); `product_search_screen.dart:223-235` (überholte Antwort setzt Laden und Fehler).

**Akzeptanzkriterien:**

- [ ] Gescannt mit Format UPC-E wird immer zu UPC-A erweitert. Getippte acht Ziffern gelten als EAN-8, wenn die Prüfziffer stimmt, sonst bei führender 0 oder 1 als UPC-E (`04963406` wird `049000006346`). UPC-A und EAN-13 funktionieren weiter, UPC-A steht auch in der Formatliste des Scanners. Ein ungültiger Code zeigt einen Hinweis
- [ ] Der Scanner-Controller lebt so lange wie die Ansicht und wird entsorgt
- [ ] Nach „2 Portionen“ zeigt das Grammfeld die neue Menge, „+10“ rechnet von dort
- [ ] Schließen der Seite beendet das Mikrofon
- [ ] Die KI-Auswertung erscheint nur an dem Tag, für den sie erstellt wurde
- [ ] Supplemente über Mitternacht: „Heute“ ist der neue Tag; ein bewusst gewählter früherer Tag bleibt
- [ ] Eine überholte Suche ändert weder Ladeanzeige noch Fehler des neuen Begriffs

**Tests:** Je Kriterium ein Test mit fest gesetzter Zeit.

### T10: Ziele und Strecken bleiben genau so gespeichert, wie sie eingegeben sind

- **Status:** erledigt
- **Verbrauch:** 635236
- **Abhängig von:** T8
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/nutrition/nutrition_goal_screen.dart`, `lib/features/onboarding/onboarding_screen.dart`, `lib/features/onboarding`, `lib/features/fuel/fuel_scenario_screen.dart`, `packages/coach_core/lib/src/profile/goal_rules.dart`, `packages/coach_core/lib/src/l10n/en/onboarding.dart`, `test/features/nutrition_goal_screen_test.dart`, `test/features/fuel_planner_screen_test.dart`, `test/features/onboarding_diet_test.dart`

**Ziel:** Kein „Sichern“ überschreibt fremde Änderungen, löscht Werte still oder verfälscht sie durch Runden.

**Kontext:** Fundstellen: `nutrition_goal_screen.dart:123` schreibt den Aktivitätsfaktor von vor der Unterseite zurück, `:104-115` löscht bei ungültiger Eingabe das Zielgewicht; `onboarding_screen.dart:207` liest „1:45“ als 1 min 45 s; `fuel_scenario_screen.dart:83,110` rechnet die gerundete Anzeige zurück (1850 m wird 1900 m).

**Akzeptanzkriterien:**

- [ ] Aktivitätsfaktor auf der Unterseite von 1,4 auf 1,6 ändern, zurück, „Sichern“: gespeichert ist 1,6
- [ ] „Sichern“ ist bei ungültigem Zielgewicht gesperrt, der Hinweis steht am Feld, das alte Ziel bleibt
- [ ] Zweiteilige Zielzeit `a:b` (b < 60): bei Halbmarathon, Marathon, Triathlon und „Anderer Wettkampf“ Stunden:Minuten (`1:45` = 6300 s); bei 5 und 10 km ab a ≥ 10 Minuten:Sekunden (`22:30` = 1350 s), sonst Stunden:Minuten (`1:05` = 3900 s). Dreiteilig immer h:mm:ss. Unlesbares (auch `45`) meldet das Feld und sperrt „Weiter“
- [ ] Eine unveränderte Strecke bleibt auf den Meter gleich, in Kilometern und Meilen, und die Einheit gilt nicht als geändert

**Tests:** Je Kriterium ein Widget-Test, Strecke auch in Meilen. Bilder: `57-ernaehrungsziel`, `58-ernaehrungsziel-zieldatum`.

### T11: Grundbausteine: Auswahl, Chips, Balken und Abzeichen sind gut zu erkennen

- **Status:** erledigt
- **Verbrauch:** 854973
- **Abhängig von:** –
- **UI:** ja
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `lib/app/theme.dart`, `lib/ui`, `test/ui`, `lib/features/activities/activity_parts.dart`, `lib/features/today/now_views.dart`, `lib/features/onboarding/schedule_editor.dart`, `lib/features/ai/ai_screen.dart`, `lib/features/routes/routes_screen.dart`, `lib/features/nutrition/supplements_screen.dart`, `lib/features/today/today_screen.dart`

**Ziel:** Auf weißen Karten sieht man sofort, was gewählt ist, wie weit ein Balken ist und was ein Abzeichen sagt, hell und dunkel.

**Kontext:** Gesehen auf Bildern (`iphone15/hell`): In `SegmentedButton` auf Karten ist das gewählte Segment weiß auf Weiß ohne Rand (`06`, `36`, `85`, `97`, `99-atemuebung`); nicht gewählte Chips auf Karten sind unsichtbar (`85` „Schwimmen“, `93`, `98`). `LiquidProgressBar` verliert in Spalten mit `CrossAxisAlignment.start` seine Leiste, weil `DecoratedBox` um `FractionallySizedBox` bei losen Grenzen schrumpft (`22-trophaeen`, `01-heute`). Abzeichen (`_Badge`, `CoachChip`, `_SlotChip`) und Textwerte in Ampelfarbe liegen hell unter 4,5 : 1. Zähler auf der KI-Seite sind rot, laut Konzept neutral. Häkchen bei Supplementen sind auf iOS winzige Kästchen, weil `.adaptive` das Theme übergeht. Der Schalter „Gebiete anzeigen“ in den Routen ist nicht `.adaptive`; `routes_screen.dart`.

**Akzeptanzkriterien:**

- [ ] Gewähltes Segment hebt sich hell durch Rand oder Schatten und eine deutlichere Leiste ab, ohne dass sich die Höhe ändert; dunkel, Athletisch und Ausdauer bleiben gut lesbar
- [ ] Nicht gewählte Chips haben auf Karten eine sichtbare Fläche, auf dem Seitenhintergrund wie bisher
- [ ] `LiquidProgressBar` füllt immer die verfügbare Breite und zeigt seine Leiste auch bei 0
- [ ] Neue Rolle in `AppColors` für Ampelfarben als Text (`goodText`, `cautionText`, `alertText`), Kontrast ≥ 4,5 : 1 auf Karte und getönter Abzeichenfläche in hell und dunkel; `_Badge`, `CoachChip`, `SessionStatusBadge` und `_SlotChip` nutzen sie, Sportfarben darin sind ebenso lesbar. Weitere Texte in Ampelfarbe in den genannten Dateien ziehen mit, andere Seiten nicht
- [ ] Zähler auf der KI-Seite in Akzentfarbe statt Rot
- [ ] Supplemente auf Heute und auf der eigenen Seite mit rundem Häkchen wie bei Sätzen im Gym, ganze Zeile tippbar, für Bildschirmleser „abgehakt“/„nicht abgehakt“
- [ ] „Gebiete anzeigen“ nutzt den Schalter der Plattform

**Tests:** `test/ui`: Kontrast der Textrollen und Abzeichen rechnerisch, Breite der Leiste in einer Spalte mit `start`. Bilder: `01-heute`, `02-verlauf`, `06-auswertungen`, `10-ki-empfehlungen`, `22-trophaeen`, `85-ausdauerplan-neu`, `98-supplemente`, `99-atemuebung`, `99-heute-supplemente`.

### T12: Feinschliff der Seiten: nichts doppelt, nichts verrutscht

- **Status:** erledigt
- **Verbrauch:** 993414
- **Abhängig von:** T11
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/health`, `lib/features/training`, `lib/features/gym/gym_history_screens.dart`, `lib/features/gym/muscle_views.dart`, `lib/features/activities/activity_detail_screen.dart`, `lib/features/plan/plan_screen.dart`, `lib/features/plan/my_week_screen.dart`, `lib/features/today/week_overview.dart`, `lib/ui/large_title.dart`, `lib/ui/components.dart`, `lib/ui/chart_axes.dart`, `lib/ui/week_minutes_chart.dart`, `packages/coach_core/lib/src/analysis`, `packages/coach_core/lib/src/game`, `packages/coach_core/lib/src/l10n/en/activities.dart`, `test/features/health_screen_test.dart`, `test/features/training_screen_test.dart`, `test/features/trophy_views_test.dart`, `test/features/today_screen_test.dart`, `test/features/gym_library_test.dart`, `packages/coach_core/test/period_review_test.dart`, `packages/coach_core/lib/src/coach/period_review.dart`, `packages/coach_core/lib/src/l10n/en/coach.dart`, `lib/features/today/now_views.dart`

**Ziel:** Die auf den Bildern sichtbaren Unstimmigkeiten sind weg.

**Kontext:** Gesehen auf Bildern: `42-morning-report` Werte stehen in der Mitte statt rechts, mit großer Schrift bricht „Schlafdauer“ im Wort; `41-body-battery` Beschriftung der Achse und Gitterlinien des 30-Tage-Diagramms passen nicht zueinander (zwei Zeichenflächen ungleicher Höhe); `06-auswertungen` zeigt den Titel gleichzeitig klein und groß (`CollapsingTitle` ohne `LargeTitleScope`); `84-gym-verlauf` als einzige Liste ohne Karte; `83-gym-auswertung` „3 Sätze“ neben „noch nie“ (`muscle_views.dart:267`); `88-rueckblick` „649 % mehr Trainingszeit“; `23-trophaeen-laufen` auf US-Englisch „29,032 ft“ neben „760 / 8,849 m“; `01-heute` sonntags „Wochenrückblick“ und „Woche“ mit derselben Zahl; `30-plan-woche` Titel „W…“ bei großer Schrift; `80-aktivitaet` „Ø Herzfrequenz“ bricht im Wort.

**Akzeptanzkriterien:**

- [ ] Morgenbericht: Wert rechtsbündig neben der Beschriftung; passt beides nicht nebeneinander, steht der Wert darunter, kein Umbruch im Wort bei 320 pt und großer Schrift
- [ ] Achsenbeschriftung 0–100 liegt auf den Gitterlinien, Balken und Punkte stimmen mit der Achse überein (Test vergleicht Positionen)
- [ ] „Auswertungen“ zeigt den kleinen Titel erst nach dem Wegrollen
- [ ] Gym-Verlauf in einer Karte wie andere Listen
- [ ] Muskel mit Sätzen, aber ohne nennenswerte Belastung: „nur mitbelastet“ statt „noch nie“
- [ ] Rückblick: ab dem Dreifachen „7,5-mal so viel Trainingszeit …“, sonst Prozent wie bisher
- [ ] Trophäen in Höhenmetern zeigen Fortschritt und Ziel in derselben Einheit
- [ ] Zeigt „Heute“ den Wochenrückblick, entfällt die Karte „Woche“ am selben Tag, ihr Ziel bleibt aus dem Rückblick erreichbar
- [ ] Titel „Woche“ und Beschriftungen in der Aktivität sind bei großer Schrift auf 320 pt vollständig lesbar
- [ ] Große Schrift: Datumsangaben unter Diagrammen (`chart_axes.dart`, Bild `36-trends`) sind vollständig zu lesen
- [ ] „unter deinem Bereich“ auf `33-gesundheit` nutzt die Textrollen (`cautionText` …) mit Kontrast ≥ 4,5 : 1

**Tests:** Je Kriterium ein Test. Bilder: `01-heute`, `06-auswertungen`, `23-trophaeen-laufen`, `30-plan-woche`, `41-body-battery`, `42-morning-report`, `80-aktivitaet`, `83-gym-auswertung`, `84-gym-verlauf`, `88-rueckblick`.

### T13: Formulare: Eingabefelder und Auswahlzeilen sehen überall gleich aus

- **Status:** erledigt
- **Verbrauch:** 960204
- **Abhängig von:** T11, T9, T5
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/ui/chart_axes.dart`, `lib/features/account/account_views.dart`, `lib/features/gym/workout_parts.dart`, `lib/features/fuel`, `test/features/account_views_test.dart`, `test/features/social_views_test.dart`, `lib/ui/components.dart`, `lib/app/theme.dart`, `lib/features/ai/chat_screen.dart`, `lib/features/ai/prompt_library_screen.dart`, `lib/features/ai/coach_import_screen.dart`, `lib/features/social/social_comments_friends.dart`, `lib/features/gym/exercise_browser.dart`, `lib/features/indoor`, `lib/features/record`, `lib/features/nutrition/capture_views.dart`, `lib/features/nutrition/product_search_parts.dart`, `lib/features/settings`, `test/ui/app_fields_test.dart`, `test/ui/ui_tokens_test.dart`, `test/ui/chart_axes_test.dart`, `lib/features/nutrition/own_foods_screen.dart`, `lib/features/routes`

**Ziel:** Suchfelder, Textfelder und Zeilen mit Auswahlwert folgen einer Linie, statt teils eckig und teils rund zu sein.

**Kontext:** Gesehen: eckige Rahmen in `63-gym-uebungen`, `66-gym-auswahl` und `70-chat`, runde Fläche in `05-ich` und `55-erfassen`. Der Auswahlwert steht in `81-aufzeichnen` („Ziel“), `45-aironquads` („Verfügbare Zeit“) und `14-einst-ernaehrung` nicht rechtsbündig. `grep OutlineInputBorder lib/features` nennt alle Stellen.

**Akzeptanzkriterien:**

- [ ] Zwei Bausteine in `lib/ui/components.dart`: Suchfeld (`AppSearchField`) und mehrzeiliges Textfeld (`appFieldDecoration`), gefüllte, abgerundete Fläche ohne harten Rahmen, sichtbarer Fokus in Akzentfarbe
- [ ] Alle Suchfelder und alle Felder mit `OutlineInputBorder` in `lib/features` nutzen sie; Verhalten, Tastatur und Löschen-Knopf bleiben
- [ ] Die Auswahlzeilen „Ziel“ (`record_ready_view.dart`), „Verfügbare Zeit“ (`workout_library_screen.dart`) und die in `nutrition_settings_screen.dart` zeigen den Wert rechtsbündig mit demselben Abstand, bei großer Schrift darunter
- [ ] Platzhaltertext hat Kontrast ≥ 4,5 : 1 in hell und dunkel
- [ ] Große Schrift: In den Einstellungen „Laufen“ (`discipline_settings.dart`, Bild `93-einst-laufen`) bricht kein Wort in der Mitte um
- [ ] Personensuche: Scheitert Hinzufügen, Annehmen oder Entsperren, steht der Fehler direkt über dem betroffenen Treffer (`_failureFor` in `social_comments_friends.dart:232`), auch beim zehnten Treffer sichtbar
- [ ] Dialoge mit Textfeld entsorgen den Controller erst, wenn der Dialog ausgeblendet ist (heute direkt nach `showDialog`: `account_views.dart` `_delete`, `workout_parts.dart`, `users_screen.dart` `_rename`, `fuel_scenario_screen.dart` `_pickDuration`; weitere Stellen suchen). Ein gemeinsamer Weg statt vier eigener; Test: Konto löschen ohne Netz zeigt den Fehler und wirft nichts
- [ ] Konto: Während „Überall abmelden“ läuft, zeigt die Zeile einen kleinen Kreis; bei großer Schrift (`94-konto`, android-klein) sind Beschriftung „Anzeigename“ und Server-Platzhalter nicht abgeschnitten
- [ ] `AxisBarTick` und `AxisTick` (`lib/ui/chart_axes.dart`) messen jede Beschriftung je Diagramm höchstens einmal statt je Teilstrich erneut (heute n² Textmessungen, bei 26 Balken über 1.000 je Bildaufbau); Test zählt die Messungen oder prüft den Zwischenspeicher samt Wechsel von Schriftgröße und Sprache

**Tests:** `test/ui`: kein `OutlineInputBorder` mehr in `lib/features`; Kontrast des Platzhalters; Lage des Werts. Bilder: `05-ich`, `45-aironquads`, `55-erfassen`, `63-gym-uebungen`, `66-gym-auswahl`, `70-chat`, `81-aufzeichnen`.

### T14: US-Maße beim Trinken und ein erreichbarer Startknopf ohne Abo

- **Status:** erledigt
- **Verbrauch:** 749836
- **Abhängig von:** T9, T12, T17
- **UI:** ja
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/units`, `packages/coach_core/lib/src/nutrition/hydration.dart`, `packages/coach_core/lib/src/widgets`, `lib/features/nutrition`, `lib/features/today`, `lib/services/widgets`, `lib/services/background/voice_shortcuts.dart`, `packages/coach_core/test/units_test.dart`, `test/features/nutrition_screen_test.dart`, `test/features/today_start_button_test.dart`, `test/features/subscription_test.dart`, `packages/coach_core/lib/src/l10n/en/nutrition.dart`, `ios/CoachWidgets`, `android/app/src/main/kotlin/io/github/hkrb7p794w/aironludi`, `lib/features/plan/today_start.dart`, `lib/features/plan/start_unit.dart`, `test/native_texts_test.dart`, `packages/coach_core/lib/src/l10n/en/native.dart`

**Ziel:** In Meilen und Pfund zeigt die App Wasser in fl oz, und auf „Heute“ führt der große Knopf ohne Abo nicht auf den Kaufbildschirm.

**Kontext:** Gesehen auf US-Bildern der Store-Ausgabe: „Water 0 / 2.6 l“ und „+250 ml“; „Open Indoor Ride“ als Hauptknopf, obwohl Indoor Ride zum Abo gehört. Gespeichert wird weiter in ml. Vorbild für Umrechnung: `Units`. Hauptknopf: `today_start_button.dart`, Zugriff über den vorhandenen Abo-Zugang (`appAccess`, per Suche).

**Akzeptanzkriterien:**

- [ ] Bei US-Maßen: Stand, Ziel, Schnellknopf und Mengenauswahl in fl oz mit glatten Mengen (8, 12, 16, 24 fl oz), gespeichert in ml auf 1 ml genau; metrisch unverändert
- [ ] Bei US-Maßen nennen Heute, Ernährung (auch Einträge und „Rückgängig“-Meldung), Widgets und die gesprochene Siri-Antwort Wasser in fl oz. Der Widget-Stand trägt dafür ein optionales Feld. Der Wasserknopf im Widget trägt dann 237 ml ein und heißt „+8 fl oz“. Die festen Titel von Kontrollzentrum, Sperrbildschirm und Siri-Mengen (statische AppIntents) bleiben „250 ml“; Lebensmittelmengen in ml bleiben
- [ ] Gehört Indoor Ride nicht zum Zugang, ist „Ausfahrt aufzeichnen“ der große Knopf und Indoor Ride der kleine mit Schloss; mit Abo und in der privaten App wie bisher

**Tests:** Umrechnung hin und zurück; Anzeige US und metrisch; Knopf mit und ohne Abo. Bilder: `01-heute`, `04-ernaehrung`.

### T15: Gym: Fokus, Gewichte in Pfund und Meldungen stimmen in der laufenden Einheit

- **Status:** erledigt
- **Verbrauch:** 452265
- **Abhängig von:** –
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/gym/workout_flow.dart`, `packages/coach_core/lib/src/gym/gym_overview.dart`, `packages/coach_core/lib/src/gym`, `lib/features/gym/active_workout_controls.dart`, `lib/features/gym/active_workout_screen.dart`, `lib/features/gym/gym_controller.dart`, `lib/features/gym/workout_parts.dart`, `lib/features/gym/gym_library.dart`, `packages/coach_core/test/gym_flow_test.dart`, `packages/coach_core/test/gym_more_test.dart`, `test/features/gym_controller_test.dart`, `test/features/gym_focus_test.dart`, `packages/coach_core/lib/src/l10n/en/gym.dart`

**Ziel:** Die Live-Einheit führt nie auf eine übersprungene Übung, zeigt Pfund durchgehend und meldet nur, was zur laufenden Einheit gehört.

**Kontext:** Fundstellen: `workout_flow.dart` `afterCompleting` (Supersatz springt auf übersprungene Übung, Pause entfällt; `nextOpen` macht es richtig); `active_workout_controls.dart:711` und `gym_overview.dart:16` (Werte vom letzten Mal ohne `Units.fromKilograms`); `active_workout_screen.dart` `_showFinish` (`ref.read` nach `await`, StateError beim schnellen Schließen); `gym_controller.dart:193,764` (`message` bleibt bis in die nächste Einheit); `gym_controller.dart:376,303` (`lastDone` und `hold` merken nur die Satznummer); `workout_parts.dart:167-173` (nur Kilogramm-Stangen, `PlateCalculator.poundBars` gibt es); `gym_library.dart:354` (60 Sekunden Plank als „60 Wdh.“, Unterstützung fehlt; Vorbild `setValues`).

**Akzeptanzkriterien:**

- [ ] Supersatz mit übersprungener zweiter Übung: Fokus bleibt auf der ersten, die Pause läuft
- [ ] In Pfund stehen „Zuletzt“ und die Zielzeile ganz in Pfund. Umgerechnet werden nur Zahlen ohne „kg“ dahinter („letztes Mal {0} × {1}“, Spalte in `active_workout_controls.dart:711`); Texte mit „{0} kg“ rechnet `tr` selbst um. In Kilogramm unverändert
- [ ] Zusammenfassung sofort schließen löst keinen Fehler aus und aktualisiert die Erinnerungen
- [ ] Eine neue Einheit beginnt ohne alte Meldung
- [ ] Nach dem Löschen eines Satzes oder Einfügen von Aufwärmsätzen gelten RIR-Frage und Haltezeit weiter dem richtigen Satz oder verschwinden, wenn er weg ist
- [ ] In Pfund bietet das Stangenmenü 45, 35, 25 und 15 lb aus `PlateCalculator.poundBars`; 135 lb mit 45er-Stange geht glatt auf
- [ ] Halteübungen stehen in der Übungsübersicht in Sekunden, Unterstützung mit ihrem Gewicht

**Tests:** Je Kriterium ein Test, Pfund und Kilogramm.

### T16: Aktivitäten, Nachtragen, Atmen, Route und Räder: nichts geht verloren, nichts zählt doppelt

- **Status:** erledigt
- **Verbrauch:** 924844
- **Abhängig von:** T12
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/settings/users_screen.dart`, `lib/features/settings/discipline_settings.dart`, `lib/features/record/record_ready_view.dart`, `lib/features/activities/activities_screen.dart`, `lib/features/activities/activity_parts.dart`, `lib/features/gym/exercise_browser.dart`, `lib/features/social/social_views.dart`, `lib/features/gym/gym_session_edit_screen.dart`, `lib/features/gym/gym_controller_queries.dart`, `test/features/gym_library_test.dart`, `test/features/gym_controller_test.dart`, `lib/features/plan/my_week_screens.dart`, `lib/features/activities/activity_detail_screen.dart`, `lib/features/gym/gym_history_screens.dart`, `lib/features/health/breathing_screen.dart`, `lib/features/routes/route_draw_screen.dart`, `lib/features/gear/gear_screen.dart`, `lib/features/training/training_controller.dart`, `packages/coach_core/lib/src/l10n/en/training.dart`, `test/features/plan_screen_test.dart`, `test/features/activities_screen_test.dart`, `test/features/habits_review_test.dart`, `test/features/route_planner_screen_test.dart`, `test/features/gear_power_test.dart`

**Ziel:** Eingaben gehen weder doppelt noch verloren, und Fehler beim Laden sind sichtbar.

**Kontext:** Fundstellen: `my_week_screens.dart:57-67` (Doppeltipp speichert zwei Aktivitäten); `activity_detail_screen.dart:52-119` (`ref.read` nach dem Verlassen) und `:698` (Kilogramm bei Pfund); `gym_history_screens.dart:170` (Halteübungen als Wiederholungen); `breathing_screen.dart:55-73` (läuft im Hintergrund durch und gilt als geschafft); `route_draw_screen.dart:495-500` (Zurück verwirft die gezeichnete Route ohne Frage; `_reset` fragt); `gear_screen.dart:42-49` (Ladefehler verschluckt; Teile abgelegter Räder verschwinden); `training_controller.dart:201` („J.“ ohne `tr`).

**Akzeptanzkriterien:**

- [ ] Doppeltipp auf „Sichern“ speichert genau eine Aktivität und schließt genau eine Seite; ein Fehler beim Speichern wird gemeldet
- [ ] Aktivität sofort wieder verlassen: kein unbehandelter Fehler, der Bericht ist gespeichert
- [ ] Sätze im Verlauf und in der Aktivität: Pfund bei Pfund, Sekunden bei Halteübungen, Unterstützung mit Gewicht
- [ ] Atemübung hält im Hintergrund an und trägt die Gewohnheit nur nach vollem Ablauf im Vordergrund ein
- [ ] Gezeichnete Route: Zurück, Wischgeste und Wechsel zu „Automatisch“ fragen nach, solange Abschnitte da sind
- [ ] Schuhe & Räder: Ladefehler mit „Erneut versuchen“; aktive Teile eines abgelegten Rads stehen unter „Abgelegt“
- [ ] Fitnessalter auf Englisch mit englischer Einheit
- [ ] Halteübungen stehen auch in geteilten Einheiten (`social_views.dart:514`) und beim Berichtigen (`gym_session_edit_screen.dart:256`) in Sekunden, Unterstützung mit Gewicht (`exerciseSetValues`)
- [ ] Läuft ein Haltesatz, meint die Live-Aktivität denselben Satz wie die Fokus-Karte (`currentPosition` in `gym_controller_queries.dart`), auch nach eingefügten Aufwärmsätzen
- [ ] Kein Wortbruch auf kleinem Android: „bestimmen“ in der Standortmeldung (`record_ready_view.dart`) bei Schrift 1,3, Titel wie „Sonntagsrunde“ im Verlauf bei 1,3, „Bankdrücken“ in der Übungsliste bei 2,0; gemessen mit `widestWordWidth`/`WholeWordsText`, nicht nach Schriftfaktor
- [ ] Verlauf: Nach dem Wechsel zu „Freunde“ und zurück passen Suchfeld und Filter zusammen (Suchtext steht wieder im Feld); heute ist das Feld leer, der Filter wirkt aber weiter
- [ ] „Neuer Benutzer“ zeigt den Fehlertext vollständig (`errorMaxLines`); „Start der Runden“ in den Laufeinstellungen ist ein `MenuPickerTile`; „175 bpm“ bricht nicht zwischen Zahl und Einheit um

**Tests:** Je Kriterium ein Test. Bilder: `80-aktivitaet`, `84-gym-verlauf`, `99-atemuebung`.

### T17: Widgets, Mitteilungen und Wecker: richtiger Name, richtige Sprache, richtiges Datum

- **Status:** erledigt
- **Verbrauch:** 390331
- **Abhängig von:** –
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `ios/CoachWidgets`, `ios/Runner/AppDelegate.swift`, `android/app/src/main/kotlin/io/github/hkrb7p794w/aironludi`, `tool/store_build.dart`, `test/store_build_test.dart`, `test/native_texts_test.dart`, `lib/main.dart`, `lib/platform`, `lib/services/background/background_refresh.dart`, `lib/services/reminders/reminder_service.dart`, `lib/features/settings/lock_screen_settings.dart`, `lib/features/health/wake_alarm_section.dart`, `lib/services/alarm`, `test/services/reminder_service_test.dart`, `test/services/notification_setup_test.dart`, `test/services/wake_alarm_service_test.dart`, `store/listing/de.md`, `store/listing/en.md`, `packages/coach_core/lib/src/l10n/en/native.dart`, `packages/coach_core/lib/src/l10n/en/settings.dart`, `lib/app/root_shell.dart`, `lib/services/providers.dart`

**Ziel:** Was außerhalb der App erscheint, stimmt in beiden Ausgaben, Sprachen und Systemen.

**Kontext:** Fundstellen: „AIRONLUDI“ in `ios/CoachWidgets/HomeWidgets.swift:2250` und `HomeWidgets.kt:1092`, `tool/store_build.dart:109,197` ersetzt nur `AIronLudi`; `lib/main.dart:59` meldet Mitteilungsknöpfe an, bevor die Sprache steht, ebenso `background_refresh.dart:149`; `MealsLiveActivity.swift:21-30` nimmt „veraltet“ als neuen Tag (richtig: `MealsActivityView.isNewDay`); `reminder_service.dart:215` schaltet mit der Sperrbildschirm-Anzeige auch unter Android die Mahlzeiten-Mitteilungen ab, obwohl die Anzeige dort nur bei laufender App erneuert wird; `WakeAlarm.kt:49-68` verlangt die Mitteilungserlaubnis, ohne dass die App sie je anfragt; `WidgetCore.swift:199,204` und `HomeWidgets.kt:116,1369` schreiben Englisch immer `dd/MM`. Android kennt keine Sperrbildschirm-Widgets, `store/listing` verspricht sie. Swift lässt sich hier nicht übersetzen: klein halten, Muster aus derselben Datei nehmen.

**Akzeptanzkriterien:**

- [ ] Der Store-Lauf ersetzt genau `AIronLudi` und `AIRONLUDI` (durch den Namen in Großbuchstaben), `leftovers` meldet beide; Kanal- und Paketnamen in Kleinschreibung bleiben unverändert
- [ ] Mitteilungsknöpfe tragen die eingestellte Sprache, auch nach einem Sprachwechsel und nach dem Hintergrundabruf
- [ ] Dynamic Island zeigt die gegessenen Kalorien bis Mitternacht
- [ ] Android: Mahlzeiten-Mitteilungen kommen auch bei eingeschalteter Daueranzeige, der Einstellungstext beschreibt je System, was passiert
- [ ] Android-Wecker: fehlt die Mitteilungserlaubnis, fragt die App danach; bei Ablehnung steht ein Knopf zu den App-Einstellungen
- [ ] Englische Daten in Widgets: „25 Dec 2026“ bzw. „25 Dec“, bei Geräteregion US „Dec 25, 2026“ bzw. „Dec 25“; Deutsch unverändert
- [ ] `store/listing/de.md` und `en.md` nennen nur noch „Widgets für den Homescreen“ bzw. „Widgets for your Home Screen“

**Tests:** `store_build_test.dart` mit Großschreibung; Sprache der Knöpfe nach Wechsel; Mahlzeiten-Mitteilungen auf Android; Erlaubnis beim Wecker. Native Quelltexte wie in den vorhandenen Tests als Text prüfen.

### T18: KI: Fehler bleiben Fehler und neue Empfehlungen werden gezählt

- **Status:** erledigt
- **Verbrauch:** 764012
- **Abhängig von:** T13
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/ai`, `lib/services/ai/weekly_analysis_service.dart`, `packages/coach_core/lib/src/ai`, `lib/features/settings/data_sources_screen.dart`, `packages/coach_core/lib/src/l10n/en/ai.dart`, `packages/coach_core/test/chat_test.dart`, `packages/coach_core/test/insight_exchange_test.dart`, `test/features/ai_screen_test.dart`, `test/features/coach_exchange_test.dart`, `test/features/external_chat_test.dart`, `test/services/weekly_analysis_test.dart`, `packages/coach_core/test/ai_test.dart`, `test/features/data_sources_screen_test.dart`, `test/screenshots/screenshots_test.dart`

**Ziel:** Scheitert ein Abruf, sieht man es und kann es wiederholen; die eigene Frage geht nicht verloren.

**Kontext:** Fundstellen: `chat_screen.dart:81-83,118` speichert Fehler als Antwort und schickt sie mit; `ai_controller.dart:151-156` und `weekly_analysis_service.dart:56` zählen nur die Listenlänge; `coach_exchange.dart:210` und `data_sources_screen.dart:83-86` bleiben im Ladezustand; `coach_import_screen.dart` `_loadFile` und `ai_screen.dart` `_startFromShortcut` ohne `mounted`-Prüfung.

**Akzeptanzkriterien:**

- [ ] Ein Fehler im Chat (auch „KI-Worker nicht eingerichtet“) steht als Hinweis mit „Erneut versuchen“ und geht nicht in den Verlauf an die KI; die Frage bleibt stehen
- [ ] Als neu zählt eine Empfehlung mit neuer ID oder mit geändertem Text bzw. geänderter Richtung, die danach den Stand „neu“ hat; Unverändertes und weiter Verworfenes zählt nicht
- [ ] Scheitert der Export, erscheint der Fehlerzustand mit „Erneut versuchen“. Wirft „Jetzt alle abrufen“, ist der Knopf wieder bedienbar und die Meldung steht darunter; Fehler einzelner Quellen bleiben an der Quelle
- [ ] Kein Fehler nach dem Schließen der Seite während des Ladens

**Tests:** Je Kriterium ein Test. Neuer `Shot` `70-chat-fehler` mit dem Fehlerzustand; Bilder `70-chat`, `70-chat-fehler`.

### T19: Store: eigene Übersicht auf „Heute“ statt drei Ringen

- **Status:** erledigt
- **Verbrauch:** 509867
- **Abhängig von:** T12
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/app/app_edition.dart`, `lib/ui/balance_card.dart`, `lib/features/today/today_screen.dart`, `lib/features/today/today_dashboard_editor.dart`, `packages/coach_core/lib/src/l10n/store_texts.dart`, `test/ui/balance_card_test.dart`, `test/app/edition_test.dart`, `test/features/today_screen_test.dart`, `packages/coach_core/lib/src/l10n/en/coach.dart`

**Ziel:** Die Store-Ausgabe zeigt Schlaf, Erholung und Belastung in einer eigenen Form, die nicht an die drei Ringe anderer Anbieter erinnert.

**Kontext:** Ein Anbieter klagt seit März 2026 gegen eine App, deren Startseite drei Ringe für Schlaf, Erholung und Belastung zeigt. Unsere Übersicht ist genauso aufgebaut (`today_screen.dart`, `KpiRing`). Werte kommen weiter aus `TodayKpis` (`Kpi`: Wert, Anteil, geplanter Anteil, Status, Zeile darunter). Der Name der App ist eine Balance; die neue Form greift das auf. Die private App behält die Ringe.

**Akzeptanzkriterien:**

- [ ] `AppEdition.usesRings` (nur privat); im Store steht statt der Ringe `BalanceCard`
- [ ] `BalanceCard`: ein waagerechter Doppelbalken mit fester Mitte. Links füllt „Erholung“ von der Mitte nach außen, rechts „Belastung“ von der Mitte nach außen, Geplantes dahinter heller. Darüber je Seite Titel und Wert, darunter die Zeile aus `Kpi.caption`. Darunter eine eigene Zeile „Schlaf“ mit Symbol, Wert und schmalem Balken
- [ ] Balken in `kpiColor`, Werte in den Textrollen aus T11 (`goodText` …), `valueStatus` bleibt neutral wie beim Ring; keine Ringe und keine Kreise in der Karte, auch nicht im Platzhalter beim Laden (`_LoadingPlaceholder`)
- [ ] „Heute anpassen“ beschreibt den Bereich im Store ohne „Drei Ringe“ (`today_dashboard_editor.dart:13`)
- [ ] Antippen öffnet je Bereich dasselbe wie der bisherige Ring; jede Fläche mindestens 44 hoch und beschriftet wie `KpiRing` („Titel: Wert, Zusatz“)
- [ ] Ohne Daten bleiben die Balken leer, der Wert ist „–“; bei doppelter Schrift wird nichts abgeschnitten
- [ ] Privat unverändert

**Tests:** `balance_card_test.dart`: Anteile, Beschriftung, leere Werte, Antippen, große Schrift; `edition_test.dart`: Ringe nur privat. Bilder: `01-heute` in beiden Ausgaben.

### T20: Store: eigenständige Widgets ohne Ringe und ohne Werte, die es dort nicht gibt

- **Status:** erledigt
- **Verbrauch:** 646152
- **Abhängig von:** T14
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `ios/CoachWidgets`, `android/app/src/main/kotlin/io/github/hkrb7p794w/aironludi`, `android/app/src/main/res`, `android/app/src/main/AndroidManifest.xml`, `tool/store_build.dart`, `test/store_build_test.dart`, `test/native_texts_test.dart`, `test/services/widget_publisher_test.dart`, `packages/coach_core/lib/src/l10n/en/native.dart`

**Ziel:** Widgets der Store-Ausgabe haben eine eigene Gestaltung und zeigen von Haus aus nur Werte, die ohne Garmin ankommen können.

**Kontext:** Die Ring-Widgets (Übersicht, Drei Ringe, Schlaf, Erholung, Belastung, Fitnessalter) entstanden nach der Widget-Galerie eines Fitness-Armbands (`docs/decisions.md`, 2026-12-02). Das ist im Verkauf ein Risiko. Energiereserve (`bodyBattery`), Stress und Fitnessalter liefert nur Garmin. `tool/store_build.dart` passt native Dateien im Store-Lauf an; dort gibt es auch die Prüfung `leftovers`. Swift lässt sich hier nicht übersetzen: Muster aus derselben Datei nehmen, klein halten. Die Form entspricht `BalanceCard` aus T19: Doppelbalken mit Mitte, Erholung nach links, Belastung nach rechts, Schlaf als eigene Zeile.

**Akzeptanzkriterien:**

- [ ] Ein Schalter je Plattform (Swift und Kotlin), privat aus, vom Store-Lauf eingeschaltet; der Test prüft beide Richtungen
- [ ] Store, „Übersicht“: Doppelbalken, links und rechts die beiden wählbaren Werte (Voreinstellung Erholung und Belastung), darunter eine Zeile Schlaf mit schmalem Balken; mittelgroß dazu die zwei Zusatzwerte wie bisher. Kein geplanter Anteil, dafür hat `WidgetVitals` kein Feld
- [ ] Store, „Drei Ringe“ heißt „Drei Werte“ und zeigt drei waagerechte Balken untereinander, die drei Werte bleiben wählbar; „Schlaf“, „Erholung“ und „Belastung“ zeigen je einen großen Wert mit waagerechtem Balken
- [ ] Store: in den Widgets Heute, Ernährung, Gym und Gesundheit (`RingTile`, `WidgetRings.show`) werden Schlaf, Erholung und Belastung als Wert mit waagerechtem Balken gezeichnet; andere Werte (Kalorien, Eiweiß, Wasser, Sätze) behalten ihre Darstellung
- [ ] Store: runde Sperrbildschirm-Widgets für Schlaf, Erholung und Belastung zeigen Symbol und Wert ohne Bogen, rechteckige einen waagerechten Balken
- [ ] Store: „Fitnessalter“ (Home- und Sperrbildschirm, soweit vorhanden) und das Sperrbildschirm-Widget „Stress“ fehlen in Galerie und Manifest; `tool/store_build.dart` entfernt ihre Einträge
- [ ] Store: Energiereserve und Stress sind nirgends Voreinstellung (stattdessen Schritte, im Gesundheits-Widget Ruhepuls). Android bietet sie im Store auch nicht zur Wahl an; auf iOS bleiben sie wählbar
- [ ] Store: Beschreibungen in `widget_strings.xml` (beide Sprachen) und in Swift nennen weder Ringe noch Energiereserve
- [ ] Die privaten Widgets bleiben Zeile für Zeile gleich im Verhalten; Schlüssel der Kacheln und Widget-Kennungen ändern sich nicht
- [ ] Neue Texte in beiden Sprachen, `leftovers` meldet nichts

**Tests:** `store_build_test.dart`: Schalter, Voreinstellungen, fehlendes Fitnessalter; `native_texts_test.dart` grün. Übersetzung und Aussehen prüft der iOS- und Android-Lauf in GitHub Actions.

### T21: Ohne Garmin bleibt nichts leer: Fitness & Form rechnet selbst, Kacheln ohne Quelle verschwinden

- **Status:** erledigt
- **Verbrauch:** 888531
- **Abhängig von:** T12
- **UI:** ja
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/gym/gym_session.dart`, `packages/coach_core/lib/src/coach/fitness_form.dart`, `packages/coach_core/lib/src/profile/week_load.dart`, `packages/coach_core/lib/src/coach/weekly_report.dart`, `packages/coach_core/lib/src/analysis/activity_feed.dart`, `packages/coach_core/lib/src/health/morning_report.dart`, `packages/coach_core/lib/src/health/health_dashboard.dart`, `lib/features/training`, `lib/features/health`, `packages/coach_core/test`, `test/features/training_screen_test.dart`, `test/features/health_screen_test.dart`, `packages/coach_core/lib/src/l10n/en/activities.dart`, `packages/coach_core/lib/src/l10n/en/coach.dart`, `packages/coach_core/lib/src/l10n/store_texts.dart`, `packages/coach_core/lib/src/coach/recommendation.dart`, `lib/features/gym/gym_controller.dart`, `lib/features/ai/coach_facts.dart`, `lib/features/indoor/workout_library_screen.dart`, `lib/features/nutrition/nutrition_screen.dart`, `lib/features/today`

**Ziel:** Wer nur Apple Health oder Health Connect hat, bekommt Fitness, Ermüdung, Form und Wochenbelastung aus den eigenen Trainings und sieht keine Kacheln, die nie einen Wert bekommen.

**Kontext:** `FitnessForm.series` und `weekly_report.dart:92` zählen nur `trainingLoad`, das allein Garmin liefert; Trainings aus Health fallen heraus, `activity_feed.dart:296` sagt das sogar an. `WeekLoad.load` schätzt fehlende Werte schon aus Dauer und Intensität in der Größenordnung der Garmin-Belastung. Energiereserve, Stress, Trainingsbereitschaft und Regenerationszeit gibt es nur von Uhren mit Garmin-Zugang (`training_screen.dart:363-389`, `morning_report.dart:439`).

**Akzeptanzkriterien:**

- [ ] `FitnessForm` und Wochenbericht nehmen je Aktivität den Wert der Uhr; fehlt er und stammt die Aktivität nicht von Garmin, die Schätzung aus `WeekLoad.load`. Eine Stunde lockerer Lauf aus Health zählt 60. Garmin-Aktivitäten ohne Belastung zählen weiter nicht
- [ ] Gym-Einheiten der App zählen wie in `WeekLoad` (Minuten × `strengthPerMinute`), aber nur, wenn in den 42 Tagen vor und nach der Einheit keine Belastung von Garmin vorliegt und am selben Tag keine Kraft-Aktivität einer anderen Quelle zählt; alle Aufrufer von `FitnessForm` geben die Einheiten mit
- [ ] Stammt mehr als die Hälfte der Belastung der letzten 42 Tage aus Schätzungen, setzt die Form die Tagesampel nicht herab (`Recommendation.limitedByForm`)
- [ ] Doppelt gemeldete Trainings zählen weiter einmal
- [ ] Beruht mehr als die Hälfte der Belastung der letzten 42 Tage auf Schätzungen, steht bei „Fitness & Form“ „Aus Dauer und Intensität deiner Trainings geschätzt.“; die Hinweise „zählt nicht für Fitness & Form“ stehen nur noch bei Aktivitäten, die wirklich nicht zählen, und Texte, die Belastung nur der Uhr zuschreiben (`training_screen.dart:433`, `training_trend_pages.dart:168,250`), nennen beide Wege
- [ ] Energiereserve, Trainingsbereitschaft und Stress erscheinen im Reiter Training, im Morgenbericht und in Untertiteln nur, wenn in den letzten 30 Tagen ein Wert vorlag; sonst rückt der Rest ohne Lücke nach, statt „Keine …“ zu melden
- [ ] Die leeren Zustände von Fitness & Form, Gesundheit, Erholung, Schlaf-Coach und Morgenbericht sagen, woher Werte kommen können: im Store Apple Health bzw. Health Connect mit Uhr, dazu Aufzeichnen, Pulsgurt und Nachtragen ohne Uhr
- [ ] Mit Garmin-Werten ändern sich Zahlen und Anzeige nicht
- [ ] Herzfrequenz (`training_pages.dart`): Zonenbereiche bei Schrift 2,0 mit sichtbarem Abstand; „Schätzung (90 % HFmax)“ bricht nicht zwischen „90“ und „%“ um
- [ ] `GymSession.volumeKg` lässt eingebaute Halteübungen aus (`ExerciseLibrary`, `ExerciseTracking.time`); heute zählt eine Plank mit 10 kg und 60 s als 600 kg. Eigene Halteübungen bleiben unberührt, gespeicherte Daten ändern sich nicht

**Tests:** `coach_core`: Kurve nur aus Health-Trainings, gemischt, nur Garmin (unverändert), Doppelte. Widget-Tests: Training und Gesundheit ohne Garmin-Werte. Bilder: `38-fitness-form`, `33-gesundheit`, `03-plan`.

### T22: Morgen-Check ohne Uhr: Schlaf und Gefühl in zwei Tipps

- **Status:** erledigt
- **Verbrauch:** 1032020
- **Abhängig von:** T19, T21
- **UI:** ja
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/coach/morning_check.dart`, `packages/coach_core/lib/coach_core.dart`, `packages/coach_core/lib/src/coach/recommendation.dart`, `packages/coach_core/test/morning_check_test.dart`, `packages/coach_core/lib/src/health/morning_report.dart`, `lib/data/settings`, `lib/app/app_model.dart`, `lib/features/gym/gym_controller.dart`, `lib/features/indoor/workout_library_screen.dart`, `lib/features/nutrition/nutrition_screen.dart`, `lib/features/training/training_screen.dart`, `lib/features/health/morning_report_views.dart`, `lib/features/endurance/endurance_controller.dart`, `lib/features/today`, `lib/services/widgets/widget_publisher.dart`, `lib/features/ai/coach_facts.dart`, `packages/coach_core/lib/src/l10n/en/coach.dart`, `test/features/morning_check_test.dart`, `test/screenshots/screenshots_test.dart`

**Ziel:** Auch ohne Uhr und ohne Health zeigt die App Schlaf, Erholung und Tagesampel.

**Kontext:** Ohne Werte der letzten Nacht bleiben Schlaf und Erholung heute „–“. Nach den Grundregeln hat jede Funktion einen Weg ohne Health. `evidence.dart` (`recovery.subjective`) stützt das eigene Befinden. Die Regeln entscheiden, nicht die KI. Einstellungen `coach.*` liegen je Benutzer und sind in der Sicherung.

**Akzeptanzkriterien:**

- [ ] Fehlt für heute die gemessene Schlafdauer und gibt es heute weder Trainingsbereitschaft noch Energiereserve beim Aufwachen, bietet „Heute“ bis zur Eingabe die Karte „Wie geht es dir heute?“ an: Schlafdauer in Schritten von 15 Minuten (Start: letzter Wert oder das Schlafziel) und fünf Stufen „Erschöpft“, „Müde“, „Okay“, „Gut“, „Topfit“; „Speichern“ genügt, die Karte lässt sich für heute ausblenden
- [ ] Gespeichert je Benutzer unter `coach.morningChecks`, höchstens 60 Tage, in der Sicherung enthalten; alte Sicherungen ohne den Schlüssel bleiben lesbar
- [ ] Es zählen nur Messwerte von heute: Gemessener Schlaf ersetzt den eingegebenen, auch wenn er später ankommt. Die Eingabe von heute schlägt Messwerte von gestern. Das Gefühl kann die Ampel nur herabstufen, nie anheben
- [ ] Stufe 1 ergibt „Pause“, Stufe 2 „locker“, 3 bis 5 stufen nicht herab; die Schlafdauer gilt mit den bestehenden Grenzen (unter 5 h Pause, unter 6 h locker). Die Begründung nennt „Deine Angabe: …“
- [ ] Eine gemeinsame Funktion in `coach_core` ergänzt die Tageswerte um die Eingabe; Heute, Training, Gym, AIronQuads, Ernährung, Morgenbericht samt Mitteilung, Ausdauerplan, Widgets und Angaben an die KI nutzen sie; in Gesundheitsverläufe und Apple Health wird nichts geschrieben
- [ ] Eingabe lässt sich am selben Tag ändern

**Tests:** Logik in `morning_check_test.dart` mit allen Stufen, Vorrang gemessener Werte und Aufbewahrung; Screen mit Speichern, Ausblenden, Ändern; Sicherung hin und zurück. Neuer `Shot` `01-heute-ohne-uhr`.

### T23: Store-Fassung als Testversion in SideStore

- **Status:** erledigt
- **Verbrauch:** 351247
- **Abhängig von:** T2, T4
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `.github/workflows/ios-build.yml`, `.github/workflows/store.yml`, `lib/features/account`, `store/prepare.sh`, `store/README.md`, `tool/store_build.dart`, `test/store_build_test.dart`, `lib/services/store`, `lib/app/bootstrap.dart`, `lib/services/providers.dart`, `packages/coach_core/lib/src/app/app_edition.dart`, `packages/coach_core/lib/src/l10n/en/settings.dart`, `lib/features/settings`, `test/services/subscription_service_test.dart`, `test/app/edition_test.dart`, `worker/src/sidestore.ts`, `worker/test`, `docs/einrichtung.md`

**Ziel:** Die Store-Fassung lässt sich vor der Veröffentlichung neben AIronLudi über dieselbe SideStore-Quelle installieren und mit und ohne Abo ausprobieren.

**Kontext:** `ios-build.yml` baut nur die private App, `store.yml` legt nichts zum Installieren ab. In SideStore gibt es weder In-App-Käufe noch „Mit Apple anmelden“; kostenlose Apple-IDs verlieren außerdem HealthKit. `worker/src/sidestore.ts` liefert genau eine App aus KV (`release.json`, `Coach.ipa`, `icon.png`). Die Kennung der Store-Fassung kommt aus `store/store.json` bzw. `StoreBrand.defaultId`, sie unterscheidet sich von AIronLudi. Workers KV nimmt höchstens 25 MiB je Eintrag.

**Akzeptanzkriterien:**

- [ ] `ios-build.yml` hat bei „Run workflow“ die Auswahl `edition` (`private` als Voreinstellung, `store`). Mit `store` läuft `store/prepare.sh`, gebaut wird mit `--dart-define-from-file=store/store.json` und `--dart-define=STORE_TEST=true`; Signatur mit den Entitlements der angepassten Arbeitskopie; KV-Schlüssel `Store.ipa`, `store-icon.png`, `store-release.json`; das GitHub-Release heißt nach der Store-App, ist ein Pre-Release und nie „latest“. Der private Lauf bleibt gleich; `inputs.edition` gehört zur `concurrency`-Gruppe, damit sich die Läufe nicht abbrechen
- [ ] Vor `prepare.sh` leert der Testlauf `SSO_APPLE` und `SSO_GOOGLE_*` in seiner Arbeitskopie, damit die Berechtigung für Apple fehlt und die Anmeldung mit Benutzername erscheint
- [ ] Ist die IPA größer als 25 MiB, bricht die Bereitstellung mit klarer Meldung ab
- [ ] Der Worker nennt in `source.json` eine zweite App, sobald `store-release.json` da ist, mit Name und Kennung aus dieser Datei, und liefert `Store.ipa` und `store-icon.png` nur unter dem geheimen Pfad. Ohne die Datei ist die Antwort wie bisher
- [ ] `STORE_TEST=true` nur mit `EDITION=store` erlaubt, sonst bricht der Start ab. Dann ersetzt ein Test-Store die echten Käufe: Angebote 7,99 € im Monat und 49,99 € im Jahr, Kaufen und Wiederherstellen ohne Zahlung, in Ich › Allgemein ein Schalter „Testversion: Abo aktiv“. Server und Anmeldung mit Benutzername wie in der privaten App, damit KI und Freunde testbar sind
- [ ] Ohne `STORE_TEST` gibt es weder Schalter noch Test-Store; `tool/store_build.dart` lehnt `STORE_TEST` in `store/store.json` immer ab. Mit `STORE_TEST` liefert der Test-Store keinen Kaufnachweis (`proof()` ist `null`), Update-Hinweis und Bewertungsbitte sind aus
- [ ] `store/README.md` und `docs/einrichtung.md` beschreiben Installation und Grenzen (Health, Kauf und Anmeldung erst mit TestFlight, höchstens drei Apps mit kostenloser Apple-ID, beide Apps melden dieselben Link-Schemata an)

**Tests:** Dart: Test-Store, Schalter, Sperre bei falscher Kombination. Worker: Quelle mit und ohne zweite App, falscher Schlüssel liefert 404. `store_build_test.dart`: `STORE_TEST` in `store.json` wird abgelehnt; die Liste erlaubter Zusatzangaben ist `ENGLISH` und `STORE_TEST`.

### T24: Fehlermeldungen ohne technischen Rohtext

- **Status:** in Arbeit
- **Verbrauch:** 1160701
- **Abhängig von:** T14, T16, T18, T21, T22, T25
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/ui/error_text.dart`, `lib/app/app_model.dart`, `lib/features`, `lib/services`, `lib/data`, `packages/coach_core/lib/src/l10n/en`, `test/ui`, `test/features`, `test/services`, `test/data`

**Ziel:** Kein Fehlerhinweis zeigt technische Ausnahmen, Datenbankbefehle, Serveradressen oder persönliche Werte. Er sagt, was passiert ist und was man tun kann.

**Kontext:** T18 legt `userErrorText(Object error, String fallback)` in `lib/ui/error_text.dart` an. Viele weitere Stellen zeigen noch `'$error'` oder `tr('… {0}', [error])` (Suche nach `$error`, `$failure`, `[error]`), unter anderem `backup_screen.dart`, `app_model.dart`, `nutrition_controller.dart`, `ride_export.dart`, `health_import_service.dart`, `recipe_controller.dart`, `social_views.dart`; `BackupFolderError`, `GymBookReadError`, `NoRouteFound` und `RoutingUnavailable` enthalten teils Rohtext und werden von `userErrorText` nicht durchgereicht: Meldung trennen, dann durchreichen. `SqliteException.toString()` hängt bei schreibenden Befehlen die Werte an.

**Akzeptanzkriterien:**

- [ ] Alle angezeigten Fehlertexte laufen über `userErrorText` oder einen für Menschen geschriebenen Text der eigenen Fehlerklassen; Fehlerberichte und Protokolle dürfen den Rohtext nur behalten, wenn er weder an den Server noch auf den Schirm geht
- [ ] Verständliche Meldungen, die es heute schon gibt (keine Verbindung, Sitzung abgelaufen, Kontingent erreicht), bleiben wortgleich
- [ ] Ein Test durchsucht `lib` nach neuen Anzeigen von Rohtext und schlägt dort fehl, mit kurzer begründeter Ausnahmeliste

**Tests:** `userErrorText` je bekannter Klasse und für Unbekanntes; der Suchtest; je ein Screen-Test für Sicherung, Ernährung und Rezepte mit `SqliteException`.

### T25: Kartendienste im Store nur über den eigenen Server und nur mit gewerblicher Erlaubnis

- **Status:** erledigt
- **Verbrauch:** 1525108
- **Abhängig von:** T16, T21
- **UI:** ja
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `worker/src/maps.ts`, `worker/src/routing.ts`, `worker/src/index.ts`, `worker/src/types.ts`, `worker/src/legal.ts`, `worker/test`, `worker/package.json`, `worker/package-lock.json`, `worker/wrangler.jsonc`, `packages/coach_core/lib/src/app/app_edition.dart`, `packages/coach_core/lib/src/routes`, `packages/coach_core/lib/src/l10n/en/routes.dart`, `packages/coach_core/test/routes_test.dart`, `packages/coach_core/test/app_edition_test.dart`, `lib/services/routing`, `lib/features/routes`, `lib/features/settings/legal_screen.dart`, `lib/features/subscription`, `store/ready.sh`, `test/services`, `test/features/route_planner_screen_test.dart`, `test/app/edition_test.dart`

**Ziel:** Die Store-Ausgabe benutzt keinen Karten- oder Routendienst, dessen Bedingungen gewerbliche Nutzung ausschließen. Der Betreiber kann jeden Dienst ohne App-Update wechseln oder abschalten.

**Kontext:** Der Routenplaner ruft `valhalla1.openstreetmap.de` (Route, Höhen, Untergrund, Abbiegehinweise) direkt auf. FOSSGIS erlaubt gewerbliche Nutzung nur, wenn der Dienst keinen wesentlichen Teil des Angebots darstellt, und höchstens 10 Anfragen je Minute über alle Nutzer. Der kostenlose Tarif von MapTiler (`/v1/maps/tiles`, auch für Offline-Karten) gilt nur für nicht gewerbliche Nutzung. Nominatim verlangt, dass sich der Dienst ohne Update umstellen lässt, und empfiehlt einen Zwischenserver. OpenFreeMap erlaubt gewerbliche Nutzung, Offline-Downloads bis 3.000 Kacheln, 50 MB und vier Anfragen gleichzeitig. Bezahlte Anbieter mit Valhalla-Format gibt es (z. B. Stadia Maps), je Funktion mit eigener Adresse. `STORE_TEST` ist die nicht verkaufte Testversion.

**Akzeptanzkriterien:**

- [ ] Private App und `STORE_TEST` verhalten sich unverändert; der Schalter steht als Eigenschaft in `AppEdition` mit Test für beide Ausgaben
- [ ] Der Worker leitet Route, Höhen, Untergrund, Abbiegehinweise, Ortssuche und Overpass weiter: feste Liste erlaubter Vorgänge, Adresse je Vorgang aus der Umgebung (Schlüssel nur als Secret, nie in Antwort oder Protokoll), Größen- und Zeitgrenzen, geprüfte Eingaben, Zwischenspeicher ohne Personenbezug
- [ ] Ohne Anmeldung nutzbar mit Grenze je Anschluss und Tagesdeckel für alle zusammen; Begründung in `routing.ts`; ist der Deckel erreicht, kommt eine verständliche Meldung
- [ ] Route, Höhen, Untergrund und Abbiegehinweise haben keine voreingestellte Adresse: Ohne Einrichtung sind sie aus. `/v1/health` meldet, was für den Store freigegeben ist; Kacheln und Rundwege von MapTiler und openrouteservice nur, wenn der Betreiber sie dafür freigibt
- [ ] Im Store ruft die App Valhalla, BRouter, Photon, Nominatim und Overpass nie direkt auf (Suchtest oder Transport-Test). Fehlt die Routenberechnung, verschwinden Planer und davon abhängige Knöpfe; GPX laden, gespeicherte Routen, Karte, „Route folgen“ und Freihand zeichnen bleiben
- [ ] Offline-Karten im Store nur mit freigegebenen Kacheln; Kaufbildschirm und Store-Texte versprechen nichts, was dann fehlt
- [ ] Datenschutzseiten (deutsch, englisch) nennen genau die Empfänger der Store-Ausgabe: Kartendienste über unseren Server, OpenFreeMap direkt, Amazon Web Services für Geländedaten; Polar und intervals.icu nur, wenn der Store sie wirklich anbietet
- [ ] `store/ready.sh` warnt, wenn der Server keine freigegebene Routenberechnung meldet; Worker-Version um eine Nebenversion erhöht

**Tests:** Worker: erlaubte und unerlaubte Vorgänge, fehlende Adresse, Grenzen, Schlüssel nie in der Antwort. App: Store mit und ohne Routenberechnung, privat unverändert.
