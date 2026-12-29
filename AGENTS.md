# AGENTS.md – AIronLudi

Anweisungen für KI-Agenten (Claude Code, Codex, Copilot, Cursor …). `CLAUDE.md` bindet diese Datei nur ein; Änderungen
an den Regeln nur hier. Für den Worker gilt zusätzlich `worker/AGENTS.md`.

Flutter-App (Dart) für iPhone und Android: Garmin-Coaching, Ernährung und Gym-Logging. Entsteht als **1:1-Migration**
der nativen iPhone-App aus `hkrb7p794w-sys/Coach-App` (Swift, Stand `793d408`). Der Nutzer hat **keinen Mac**
(Windows-PC, iPad, iPhone): iOS wird ausschließlich in GitHub Actions gebaut und per SideStore installiert.

## Struktur

| Pfad | Inhalt |
|---|---|
| `packages/coach_core/` | Reine Logik **ohne Flutter** (Port von `CoachCore`), testbar mit `dart test`; Fixtures in `test/fixtures` |
| `lib/app/` | App-Widget, Router (`go_router`, fünf Reiter), Theme, Deep Links, Benutzerwechsel (`user_scope.dart`), Ausgabe privat/Store (`edition.dart`) |
| `lib/ui/` | Gemeinsame Bausteine; Designsystem „Clean Liquid Design“ in `liquid.dart`, Tokens in `tokens.dart` |
| `lib/data/` | Datenbank (drift), Einstellungen, sicherer Speicher, Repositories, Sicherung, Benutzer |
| `lib/services/`, `lib/platform/` | Dienste (Garmin, WHOOP, Health, KI, Mitteilungen …) und Plattformbrücken; Provider in `services/providers.dart` |
| `lib/features/<bereich>/` | Screens und Controller je Bereich (siehe Funktionsübersicht) |
| `ios/Runner/`, `ios/CoachWidgets/`, `android/app/` | Native Konfiguration; Widgets/Live-Aktivitäten bleiben nativ (Migrationsplan 4.2) |
| `worker/` | Cloudflare Worker „coach-ai“ (TypeScript): KI-Weiterleitung, Konten (mit Einladung, im Store auch Apple und Google: `src/sso.ts`), Freunde, Trophäen, Squads, Events, geteilte Strecken und Workouts für AIronQuads, Kartendienste, Uhr-Pakete, Windvorhersage für das Watt-Feld, SideStore-Quelle, Android-Download; Prompts in `src/tasks.ts` (seit 16.11.2026 hier statt in Coach-App) |
| `garmin/` | AIronLudi-Karte: Connect-IQ-Datenfeld (Monkey C) für Garmin-Uhren; Paketformat `garmin/FORMAT.md` gemeinsam mit `coach_core/src/routes/watch_package.dart` ändern. `garmin/power/`: AIronLudi-Watt, virtueller Wattmesser (Edge 540, Edge Explore 2, FR 265), eigenes Projekt |
| `docs/migrationsplan.md` | Audit und Checkliste – bei jeder PR den Stand (Abschnitt 8) nachführen |
| `docs/decisions.md` | Begründete Abweichungen und Entscheidungen (ein Abschnitt `## JJJJ-MM-TT – Titel` je Entscheidung) |
| `docs/FUEL_PLANNER_SCIENCE.md` | Wissenschaftliche Grundlage und Regeln des Fuel Planners (`coach_core/src/fuel`) – Zahlen nur dort und in den Tests ändern |
| `docs/aironquads-konzept.md` | AIronQuads (bis 13.12.2026 „Rolle“, am 13./14.12. „AIronSquads“), Zwift-Funktionen ohne Abo: Geräte, Schaltung, Teilphasen, Rennstrecken; Fremdcode-Hinweise in `THIRD_PARTY_NOTICES.md` |
| `docs/roast/` | UI-Prüfung vom 24.11.2026: `design-konzept.md` (Designregeln, Glossar), `umsetzungsplan.md`, Screenshots |
| `.claude/skills/`, `.claude/agents/` | Software Factory: `/grill-me` macht aus einer Idee eine Spec, `/software-factory` baut deren Tickets, `/factory-issue` startet beides per Issue-Label (siehe „Software Factory“) |
| `docs/specs/` | Specs mit Tickets und Stand; Format `.claude/skills/grill-me/spec-template.md`, gelesen von `factory.mjs` – beides gemeinsam ändern |
| `store/` | Store-Ausgabe: Name, Kennung und Adressen **nur** in `store.json`, eigenes Symbol (`icon/`, erzeugt nach `overlay/`); `tool/store_build.dart` trägt alles in die nativen Teile ein (nur im Store-Lauf, nie einchecken). `listing/`: Texte, Bilder (`render.sh`) und Antworten für die Stores |
| `docs/release-roadmap.md`, `docs/betrieb.md` | Weg der Store-Ausgabe bis zur Veröffentlichung mit Stand; Betrieb, Notschalter, Datenpannen |
| `docs/einrichtung.md`, `docs/anleitung.md` | Einrichtung für die Betreiberin bzw. den Betreiber; Installationsanleitungen |

## Funktionsübersicht

Fünf Reiter (`lib/app/router.dart`, `AppTab`; Pfade `/heute`, `/plan`, `/verlauf`, `/ernaehrung`, `/ich`), jeder
mit eigenem Navigationsstapel; alte Pfade `/aktivitaeten` und `/training` leiten weiter. Beim ersten Start der
Einrichtungsassistent (`/einrichtung`, `features/onboarding`), davor ohne Ausnahme die Zustimmung (`/einwilligung`, Store) und
„Wichtige Hinweise“ (`/hinweise`, beide Ausgaben; bei neuem Text `ConsentKind`-Version erhöhen). Hintergrund: `docs/decisions.md`, „Fünf Reiter“.

| Reiter | Einstieg / Ordner unter `lib/features/` | Inhalt |
|---|---|---|
| Heute | `today` | Kopfbild zur Einheit des Tages (nur sportliche Designs), Ringe Schlaf/Erholung/Belastung (im Store stattdessen `BalanceCard`, `AppEdition.usesRings`), Morgen-Check mit Schlaf und Gefühl, solange Messwerte von heute fehlen (`MorningCheck`, überall als „Deine Angabe“), Tagesampel, „Jetzt dran“ mit Startknopf in die Vorschau der Einheit (Kraft, Rad drinnen oder draußen, Lauf), Ernährung heute mit häufigen Mahlzeiten zum Eintragen mit einem Tipp, Wochenüberblick, Hinweis auf alte Datensicherung, Supplemente abhaken, anpassbares Dashboard |
| Training (Pfad `/plan`) | `TrainingScreen` (`TrainingSection.plan`); `plan`, `endurance`, `gym`, `record`, `indoor`, `routes`, `fuel` | Belastung heute, Wochenplan, Saison, adaptiver Ausdauerplan, Aufzeichnen unterwegs (Laufen, Gehen und Radfahren mit dem GPS des Telefons, frei oder entlang einer Route mit Navigation; Ansage je Runde, Ziel, Zielpace, geführte Intervalle auch aus dem Plan, automatische Pause, Fortsetzen nach einer Unterbrechung, Live-Aktivität, Leiste über den Reitern; `coach_core/src/record`, `features/record`), Gym-Logging (Live-Einheit mit Werten vom letzten Mal und Bestwert-Hinweis, gespeicherte Einheit berichtigen, wiederholen oder als Trainingsplan speichern, Übungssuche auch mit englischen Namen (`exercise_synonyms.dart`), 3D-Animation der Ausführung zu jeder Übung: Abläufe in `coach_core/src/gym/motion`, Zeichner `lib/ui/figure_renderer.dart`; neue Übung = Ablauf in `ExerciseMotions.table`, bei Mobility in `MobilityMotions.table`), AIronQuads (Smart-Trainer, eigener Wattmesser und Trittfrequenzsensor, Zwift Click (beide Hälften, Tasten frei belegbar, linke Hälfte auch ohne Zwift-App), schwerste Gänge einstellbar, ERG, Zone-2-Modus (locker Grundlage nach Zeit, km oder Strecke, Watt dem Puls folgend), Feste Watt (Schalten hebt und senkt die Zielleistung), Radtyp für die Fahrphysik (Rennrad bis MTB; auch am Trainer spürbar, abschaltbar), automatische Pause, FTP-Test (Rampe oder 20 Minuten) mit Erinnerung zum Aktualisieren, Kalibrieren per Spin-Down, Ansagen und Töne, Fahrt auf dem Sperrbildschirm, Strecken mit GPX (für alle mit Konto geteilt, je Strecke „Nur für mich“), Katalog aller Ironman-, 70.3- und Challenge-Rennen, dazu Mallorca 312 und die Etappen der Tour de France 2027 (Strecke meist bei Ride with GPS oder von anderen geteilt, gespeichert direkt beim Rennen), Höhen aus dem Geländemodell, Wind, Widerstand an Steigungen über die Grenze des Trainers, nächster Anstieg, nach Kilometern ab einem Startpunkt oder nach Zeit fahren (auf Wunsch danach weiter), Rennplan (Watt je Abschnitt für eine Zielintensität), eigene Workouts nach Watt, % FTP oder Pulszone (auch als `.zwo`, `.erg`, `.mrc` oder `.fit`, oder als Text geschrieben; mit Freunden teilbar), Workout-Bibliothek mit Vorschlag für heute nach Erholung, Plan und Zeit, im ERG oder in der Simulation (während der Fahrt Watt in 5-%-Schritten ändern, Abschnitt überspringen, auf der Strecke danach weiterfahren), Verpflegung zur Fahrt mit Erinnerungen und Abhaken ins Ernährungstagebuch, Bestzeiten je Strecke und Anstieg mit Ghost, Squads mit Freunden (Code, Link, Freundesliste, live auf Karte und Profil, auch als gemeinsames Workout im ERG nach der eigenen FTP), offene Events mit fester Startzeit für alle mit Konto (beitreten ohne Code, Erinnerung vorher), Karte in 3D (MapLibre GL JS und three.js in `assets/map3d`) oder als 2D-Navigation (auch im Vollbild), Aufzeichnung als FIT nach Verlauf, Garmin, Health und intervals.icu, fehlende Fahrten zurückholen, angefangene Strecken weiterfahren, ERG und Simulation während der Fahrt umschalten, Leistungsband in Zonenfarben, geschätzte Zeit je Strecke, FTP nur für eine Fahrt; `docs/aironquads-konzept.md`), Routenplaner (Rundweg, Runden im Wald oder um einen See, Hin & zurück, zum Ziel, helle Straßenkarte aus OpenFreeMap-Daten, GPX-Dateien laden, mit Untergrund & Schwierigkeit, Sprachnavigation bei „Route folgen“, Offline-Karten), Verpflegung (Fuel Planner), Gesundheit |
| Verlauf | `activities`; Auswertungen über `TrainingSection.history` (`training`, `health`); `gear` | Aktivitäten aus Garmin, Health, WHOOP, Nachgetragenem und Gym, eigene Notiz je Aktivität; Gesundheit, Erholung, Herzfrequenz, Trends, Schlaf, Fitness & Form, Rad-Leistungskurve, Schuhe & Räder mit Kilometern und Wechselhinweis, Gewohnheiten und ihr Zusammenhang mit der Erholung, geführte Atemübungen, Wochenbericht, Monats- und Jahresrückblick, Disziplinen |
| Ernährung | `nutrition`, `recipes` | Tagebuch (gegessene Menge ¼ bis 2 je Eintrag, ganzen Tag kopieren, „Rückgängig“), Erfassen (ein Korb für Suche, Foto/Text per KI und Barcode; Haushaltsmaße; Reste-Foto, Diktat, Siri), BLS und Open Food Facts, eigene Lebensmittel verwalten, Tagesziele, Gewicht, Körpermaße, Supplemente mit Erinnerung, Rezepte, Angebote der Woche (automatisch per Google-Suche oder Prospekt), Vorrat, Kochplan, Teilen |
| Ich | `me` (Einstellungen als Reiter); `settings`, `account`, `social`, `game`, `ai` | Profil und Ziele, weitere Wettkämpfe (A/B/C, zählen für Plan, KI und Export), Datenquellen, Konto, Freunde & Liga (Feed, Rangliste, Challenges), Trophäen je Disziplin (Bronze bis Platin mit Punkten, für Freunde sichtbar und vergleichbar, abschaltbar; Katalog `coach_core/src/game/trophy_catalog.dart`, Kennungen nie ändern), KI (Empfehlungen, Chat, Export/Import; Import auch per Teilen einer Textdatei aus Claude, Rad-Workouts landen in AIronQuads), Mitteilungen (alle an einem Ort, jede einzeln schaltbar), alle Einstellungen |

Querschnitt: Siri-Kurzbefehle (iOS: Plan, Erholung, Ernährung und Woche vorlesen; Mahlzeit, Wasser und Gewicht eintragen; Bereich öffnen; Daten aktualisieren; `services/background/voice_shortcuts.dart`), Knöpfe für Sperrbildschirm, Kontrollzentrum und Aktionstaste (iOS, `ios/CoachWidgets/Controls.swift`: Mahlzeit erfassen oder fotografieren, Barcode, Wasser, Training, Aufzeichnen, AIronQuads, Bereich nach Wahl), `motivation` (Begleiter), `evidence` (eigene Quellen für die KI; angezeigt nur im Store unter „Rechtliches“). Logik dazu liegt in
`packages/coach_core/lib/src/<bereich>/` mit gleichem Namen. Wo eine Funktion herkommt, zeigt der Swift-Code in
Coach-App; was schon portiert ist, Abschnitt 8 des Migrationsplans.

## Grundregeln

- **Keine Funktion darf verloren gehen.** Quelle der Wahrheit ist der Swift-Code in Coach-App. Logik wird 1:1
  portiert, **mit den Swift-Tests** als Dart-Tests (gleiche Fälle, gleiche Fixtures). Abweichungen nur mit
  Begründung in `docs/decisions.md`.
- **Regeln entscheiden, KI formuliert.** Tagesampel, Ziele und Progression sind deterministisch und getestet.
- **KI-Aufrufe und KI-Keys nur im Cloudflare Worker** (`worker/` in diesem Repo). **Alle Änderungen nur in
  AIronLudi** (Auftrag des Nutzers vom 16.11.2026) – Coach-App wird nicht mehr geändert, auch nicht der Worker
  dort. Garmin-Key und Tokens nur im sicheren Speicher (`flutter_secure_storage`). Datenschutzmodus „reduziert“ ist
  Standard.
- **Keine Secrets im Repo** – das Repo ist öffentlich.
- **Health ist optional** (Apple Health / Health Connect): jede Funktion hat einen Weg ohne.
- **Zwei Modi** (`UserProfile.mode`): Saisonplan und persönlich; keine Saisonwerte für andere Personen anzeigen.
  Gewichtsziele nur mit den Schutzgrenzen aus `GoalRules`.
- **Datenformate bleiben kompatibel:** `AppBackup` (Umzug von der Swift-App), Mahlzeit-Teilen, Coach-Export,
  Einstellungsschlüssel `coach.*`, Link-Schemata `coach://` und `ironludi://` (Android, bisherige App).
  Bundle-/Application-ID nicht ändern (die Flutter-App ersetzt die bisherigen Apps).
- UI-Texte auf Deutsch mit echten Umlauten, Bezeichner auf Englisch, Kommentare auf Deutsch.
- **Zweisprachig** (Auftrag vom 25.12.2026): Neue angezeigte Texte als `tr('Noch {0} km', [rest])` schreiben und die
  englische Fassung in `coach_core/src/l10n/en/` eintragen; `l10n_test.dart` prüft Vollständigkeit und Platzhalter.
  Gespeichert, verglichen und gerechnet wird immer mit dem deutschen Text.
  Werkzeuge: `tool/wrap_texts.dart` (Texte umstellen), `tool/wrap_fields.dart` (Enums, feste Listen), `tool/missing_texts.dart`
  (was noch keine englische Fassung hat). Native Texte (Swift, Kotlin, `Info.plist`): `tr("…")`, Englisch in
  `l10n/en/native.dart`, danach `dart run tool/native_texts.dart`. Datum und Uhrzeit nur über `dateFormat`/`pickerLocale` (`lib/ui/dates.dart`).
- **Einheiten** (26.12.2026): Speichern, Rechnen, Export und KI immer metrisch. `tr` rechnet fertige Texte in Meilen und Pfund um;
  Texte ohne `tr` durch `Units.text`, getrennte Werte `Units.pair`, Diagramme `Units.number`, Eingaben `Units.to…`/`from…`.
  Uhrzeiten über `GermanFormat.clock` oder `dateFormat`.
- iOS 18+, Android 8.0+ (minSdk 26), Telefone nur Hochformat. Tablets (iPad, Android ab 600 dp) drehen frei: Seiten stehen als
  Spalte in der Mitte (`WideLayout`), mit `WideContent` über die ganze Breite (AIronQuads im Querformat).

## Architektur

- **Wohin mit Code:** Rechnen, Regeln, Parser, JSON → `coach_core` (kein `import 'package:flutter/…'`). Netzwerk,
  Speicher, Plattform → `lib/services` bzw. `lib/data`. Nur Darstellung und Zustand des Screens → `lib/features`.
- **Zustand:** Controller sind `ChangeNotifier` (Ports der Swift-ViewModels), bereitgestellt über Riverpod-Provider.
  Dienste kommen nur über Provider (`lib/services/providers.dart`), nie direkt instanziiert in Widgets.
- **Mehrere Benutzer:** Jeder Benutzer hat eigene Datenbank, Einstellungen und einen eigenen Provider-Container
  (`UserScope`, `UserSession`). Neue Daten strikt je Benutzer speichern; nichts global zwischenspeichern, was nach
  einem Benutzerwechsel sichtbar bliebe.
- **Datenbank (drift):** Bei Schemaänderungen `schemaVersion` erhöhen, Schritt in `onUpgrade` ergänzen, Test mit
  SQLite schreiben; neue Tabellen in `AppBackup` aufnehmen, ohne das bisherige Format zu brechen. Nach Änderungen an
  Tabellen `dart run build_runner build --delete-conflicting-outputs`; `database.g.dart` wird eingecheckt.
- **Native Brücken:** `MethodChannel`s `aironludi/widgets`, `aironludi/activities`, `aironludi/alarm`,
  `aironludi/refresh` (nur iOS: Kurzbefehl „Daten aktualisieren“, eigene Engine ohne Oberfläche), `aironludi/siri` (nur iOS: Siri-Kurzbefehle, ebenso),
  `aironludi/files` (GPX/ZIP, `.zwo`, `.erg`, `.mrc` und Text-/Markdown-/JSON-Dateien mit KI-Antworten von außen: „Öffnen in“, „Teilen › AIronLudi“) – Namen auf Dart-,
  Swift- und Kotlin-Seite gemeinsam ändern. Ohne native Gegenseite (Tests) gilt „nicht unterstützt“.
- **Homescreen-Widgets:** Der Stand (`WidgetSnapshot`) enthält auch die nächsten sieben Tage und die Wettkämpfe. Felder in
  `widget_snapshot.dart`, `WidgetCore.swift` und `HomeWidgets.kt` gemeinsam ändern, neue nur optional; Kacheln tragen
  auf beiden Plattformen dieselben Schlüssel (`test/services/widget_publisher_test.dart`).

- **Zwei Ausgaben aus einem Code** (`AppEdition` in `coach_core/src/app/app_edition.dart`): ohne Angabe die private App mit
  allen Funktionen, mit `--dart-define=EDITION=store` die Store-Fassung. Was im Store fehlt, steht nur dort. Dienste und
  Screens lesen `editionProvider`; Tests für beide Ausgaben in `test/app/edition_test.dart`. Neue Funktionen mit
  inoffiziellen Zugängen oder fremden Marken gleich dort eintragen. Alles Neue für den Store (Englisch, Verbesserungen)
  bekommt bis auf weiteres auch die private App (SideStore; Auftrag vom 26.12.2026). Ein eigener Store-Wortlaut zu einem deutschen Text
  steht in `storeTexts`; Pflichtangaben zu Lizenzen unter „Rechtliches“ (`legal_screen.dart`). Den Namen der App setzt `tr` je Ausgabe ein;
  ohne `tr` `AppTerms.appName` bzw. `AppTerms.indoor` nehmen. Fremde Marken und
  Skalen in Texten nur über `AppTerms.pick(privat, store)` (`test/app/store_terms_test.dart` prüft das); die Belastung zeigt
  der Store als 0–100, gerechnet und gespeichert wird immer 0–21.
  Kartendienste ruft der Store nur über `/v1/routing/…` im Worker ab, angeboten wird nur, was `/v1/health` freigibt.
  `STORE_TEST` gibt es nur in der Testversion für SideStore.

## UI-Regeln

Grundlage: `docs/roast/design-konzept.md` (Abschnitt 3 und Glossar).

- **Designs** (`AppDesign`, Ich › Allgemein): „Schlicht“ (Standard), „Athletisch“ und „Ausdauer“ (immer dunkel,
  eigener Akzent aus `DesignTheme` in `lib/ui/design_theme.dart`). Farben nur über Theme und Tokens lesen, dann passen
  neue Screens in jedes Design.

- In `lib/features` **keine rohen Farben** (`Colors.*` außer `transparent`, `Color(0x…)`) und **keine festen
  Schriftgrößen** (`fontSize:`). Stattdessen `AppColors` (`good`/`caution`/`alert`/`info`, `muted`), `AppPalette`
  (benannte Kategorie-, Karten- und Diagrammfarben) und `AppText` (`lib/ui/tokens.dart`), Kennzahlen `LiquidText.kpi`,
  Abstände `LiquidSpacing`, Radien `LiquidRadii`, Bewegung `LiquidMotion` (`lib/ui/liquid.dart`).
  `test/ui/ui_tokens_test.dart` prüft das ohne Ausnahme (nur die Daisy-Illustration und die Sperrbildschirm-Vorschau
  sind begründet ausgenommen).
- Vorhandene Bausteine verwenden (`LiquidCard`, `LiquidSurface`, `LiquidMetric`, `LiquidPressable`, `KpiRing`,
  `lib/ui/components.dart`, Diagramm-Achsen `chart_axes.dart`), statt eigene zu bauen. Symbole über `AppSymbols`
  (SF-Symbol-Namen wie in Swift).
- Ampelfarben nur für Bewertungen, nie für Mengen ohne Bewertung (Belastung 0,0 ist neutral).
- Jeder datengetriebene Baustein hat die Zustände Laden, Leer (ein Satz + ein Knopf) und Fehler (was ist passiert,
  was kann ich tun, „Erneut versuchen“). Fehlertexte nur über `userErrorText` (`lib/ui/error_text.dart`), nie `'$error'`.
- **Barrierefreiheit:** Tap-Flächen ≥ 44 pt, jede Tap-Fläche beschriftet, Kontrast ≥ 4,5 : 1 hell und dunkel, nichts
  unter 12 pt, Ringe und Balken mit `Semantics(label: …)`, große Schrift ohne Abschneiden (geprüft in `test/a11y/`
  und `test/features/layout_overflow_test.dart`). Knöpfe mit weißer Schrift auf Ampelfarbe nutzen
  `AppColors.goodFill`/`alertFill`, tonale Knöpfe `tonalButtonStyle` (`test/ui/tonal_button_test.dart`).
- **Begriffe** (eine Schreibweise je Sache): KI, Belastung (0–21), Erholung, Einheit (geplant) / Aktivität
  (aufgezeichnet), Kraft (Sportart) / Gym (Live-Einheit), Verpflegung, Morgenbericht. Krafteinheiten heißen Push, Pull,
  Lower und Pull & Push (`WorkoutNames`).
- **Keine Quellen oder Literaturangaben in der UI** (Wunsch vom 25.11.2026): Belege bleiben in `coach_core` für KI und
  Export, die App zeigt sie nicht an. Einzige Ausnahme (26.12.2026): die Seite „Wissenschaftliche Quellen“ unter „Rechtliches“ in
  der Store-Ausgabe (`SourceTopics`); neue Studien dort nur mit geprüfter Angabe aus PubMed.
- Eine Linie für beide Plattformen mit iOS-Grammatik; plattformgerecht nur bei Schaltern, Zurück-Geste,
  Datums-/Zeitwählern, Teilen und Haptik.

## Befehle

```sh
flutter pub get
dart format lib test packages
flutter analyze            # muss „No issues found!“ melden
flutter test
cd packages/coach_core && dart test
cd worker && npm ci && npm run lint && npm run typecheck && npm test   # Node 22
node --test .claude/skills/software-factory/scripts/factory.test.mjs    # Software Factory
```

Flutter-Version: 3.47.9 (in allen Workflows festgelegt). Zeilenenden: LF (`.gitattributes`), auch unter Windows.
Tests müssen auch unter Windows laufen (Pfade mit `package:path`, Temp-Ordner über `Directory.systemTemp`).
Widget-Tests starten die App über `app(onboarded: …, overrides: …)` aus `test/app_test.dart`.

Screenshot-Prüfstand (nicht im normalen Testlauf; Bilder und Übersicht in `docs/roast/`; meldet Überläufe in
`screenshots/layoutfehler.md` und abgeschnittene Texte in `screenshots/abgeschnitten.md`):

```sh
flutter test --tags screenshots --dart-define=SCREENSHOTS=true --update-goldens test/screenshots
bash test/screenshots/make_index.sh
```

Mit `--dart-define=ENGLISH=true` entstehen englische Bilder in `build/screenshots-en` (nicht eingecheckt), dazu `deutsch.md` mit
Texten, die noch deutsch sind. `EDITION=store` zeigt die Store-Ausgabe (`build/screenshots-store`, `namen.md` mit fremden Marken),
`LARGE=200` doppelt große Schrift (`build/screenshots-schrift`), `SHOTS=…` nur einzelne Bilder, `TABLET=true` dazu ein Tablet hoch und quer. Bei großer Schrift helfen `CompactText`,
`StackingTile` (Knopf rechts), `SegmentLabel` und `CenteredScroll` (`lib/ui/components.dart`).

## CI

- `flutter.yml`: Format, Analyse, Tests (Linux, jeder PR und `main`); Fehler als PR-Kommentar.
- `android.yml`: Release-APK als Artefakt; Bereitstellung nur mit `vars.DEPLOY_ANDROID == 'true'`.
- `store.yml`: Store-Ausgabe (Android-Bundle, auf Wunsch iOS ohne Signatur) per „Run workflow“ oder Label `store-build`; lädt nur mit dem Haken „Hochladen“ und nur von `main` hoch, reicht nichts ein.
- `worker.yml`: Lint, Typen, Tests bei PRs mit Änderungen in `worker/`; Bereitstellung auf `main` bzw. per
  „Run workflow“, sofern die Secrets gesetzt sind (`docs/einrichtung.md`). `worker-smoke.yml`: Prüfung gegen den
  bereitgestellten Worker, nur manuell.
- `ios-build.yml`: unsignierte IPA (pseudo-signiert mit `ldid` und den Entitlements) per Label `ios-build` und
  per „Run workflow“ auf `main` (das bringt die neue Version zu SideStore), nicht nach jedem Merge; Auswahl `edition`: `private` oder `store` (zweite App in derselben Quelle). Bereitstellung nur mit `vars.DEPLOY_SIDESTORE == 'true'`.
- `garmin.yml`: strenge Typprüfung und Build der Datenfelder (Karte, Watt samt Testbuild) bei Änderungen in `garmin/`; mit Garmin-Zugang
  (Secrets `GARMIN_USERNAME`/`GARMIN_PASSWORD`, Variable `CIQ_AGREEMENT_HASH`) offizielle Gerätedateien, sonst minimale
  Beschreibung aus `garmin/ci/devices`; `.prg` immer als Artefakt (ohne Zugang `aironludi-karte-test`). Die
  Lizenz bestätigt nur der Nutzer (der Lauf zeigt den aktuellen Hash in der Zusammenfassung).
- `device-test.yml`: Gerätetests (`integration_test/device_test.dart`) auf Android-Emulator und iOS-Simulator per
  Label `device-test` (Android läuft dann bei jedem Push des PRs), nach jedem Merge nach `main` mit Änderungen an der App,
  „Run workflow“ und montags. iOS läuft wegen der Kosten nur beim Setzen des Labels und per „Run workflow“. Bildschirmfotos als Artefakt, bei Fehlschlag im iOS-Lauf das Simulator-Protokoll. Label
  vor Änderungen an nativen Brücken, Start, Speicher oder Benutzerwechsel setzen.
- **PRs merged der Agent selbst und automatisch** (Auftrag des Nutzers vom 13.11.2026): sobald `check` und `apk`
  grün sind (bei Änderungen an `ios/` zusätzlich der iOS-Build per Label), per Merge-Commit. Gestapelte PRs danach
  auf `main` umstellen.
- **Ohne Rückfrage weiterarbeiten** (Auftrag des Nutzers vom 13.11.2026): nach dem Merge direkt die nächste
  Teilphase aus dem Migrationsplan beginnen, nicht auf „weiter“ warten.
- Aus Claude-Code-Cloud-Sitzungen ist die Actions-API gesperrt: Builds per Label starten, Ergebnisse über
  Check-Runs, PR-Kommentare und Releases lesen.

## Software Factory

1. `/grill-me <Idee>` fragt nach, bis Ziel und Umfang klar sind, und schreibt `docs/specs/<slug>.md`.
2. `/software-factory docs/specs/<slug>.md` baut die Tickets auf dem aktuellen Feature-Branch: höchstens vier Subagenten
   gleichzeitig, jedes Ticket in einer eigenen Arbeitskopie unter `.factory/`, danach Code- und UI-Review mit
   Nachbesserung, am Ende eine PR für die ganze Spec.

Ohne Sitzung: Issue mit der Idee anlegen und das Label `factory` setzen. Die Cloud-Routine „Software Factory per Issue“
(`/factory-issue`) schreibt zuerst eine Spec mit Fragen ins Issue und baut nach der Antwort, sobald das Label erneut gesetzt
ist. Sie bearbeitet nur Issues des Eigentümers.

Vor dem Start prüft ein Agent die Spec (`factory.mjs approve` vermerkt es; ohne Vermerk startet nichts). Neue Tests müssen
ohne die Änderung scheitern (`factory.mjs prove`). Wiederkehrende Funde aus Reviews stehen in
`.claude/skills/software-factory/lehren.md`.

Code aus der Factory enthält keine neuen Kommentare (Auftrag vom 24.12.2026); `factory.mjs verify` prüft das. Rollen der
Agenten: `.claude/agents/factory-*.md`.

## Konventionen

- Conventional Commits (`feat:`, `fix:`, `chore:`, `docs:`, `ci:`, `test:`, `refactor:`), Scope optional
  (`feat(core): …`, `feat(gym): …`).
- Eine PR je Teilphase (Reihenfolge im Migrationsplan, Abschnitt 6), bei der Software Factory je Spec.
- Jede PR: Zeile in Abschnitt 8 von `docs/migrationsplan.md`; bei Abweichungen vom Swift-Verhalten oder neuen
  Funktionen ein Abschnitt in `docs/decisions.md`.
- Neue Funktion = Test dazu (Logik in `packages/coach_core/test`, Screens in `test/features`).
