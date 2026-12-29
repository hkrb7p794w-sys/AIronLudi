# Entscheidungen

## 2026-12-26 – Benutzer trennen, Sicherungen ganz oder gar nicht, Links fragen nach

Prüfung der App vor dem Store auf Mandantentrennung und Datenintegrität. Datenbank, Schlüssel, Ordner und Provider waren
schon je Benutzer getrennt; geändert ist, was bei Fehlern passiert:

- **Benutzerliste:** `users.json` hat eine Kopie. Sind beide unlesbar, findet die App weitere Benutzer über ihre Ordner
  wieder (als „Benutzer 2“ …). Bisher verschwanden sie aus der Liste, obwohl ihre Daten noch da waren.
- **Benutzer löschen:** erst der Speicher, dann der Eintrag. Scheitert das Löschen, geht „Erneut versuchen“ wirklich.
- **Wechsel scheitert:** Die App läuft beim bisherigen Benutzer weiter statt ohne Daten.
- **Sicherung einspielen** gilt ganz oder gar nicht, Einstellungen eingeschlossen. Ist schon ein Server eingerichtet, bleibt
  er: Der gespeicherte Zugang ginge sonst an die Adresse aus der Datei.
- **Sicherung schreiben:** Die beiden bisherigen Dateien bleiben liegen, bis die neue fertig ist. Rezeptplan, Kochplan,
  Angebote, Strecken, Offline-Karten und Fehlerprotokoll werden ebenso erst daneben geschrieben (`atomic_file.dart`).
- **Links:** „In der App verbinden“ fragt mit Name des Servers nach. Einladungen auf einen anderen Server melden niemanden
  mehr von seinem Konto ab.
- **Android:** Cloud-Sicherung nur, wenn das Gerät sie verschlüsselt (Displaysperre). Der Umzug von Gerät zu Gerät bleibt.
- **iOS:** Datenschutz-Manifest nennt die Einstellungen (`UserDefaults`), die Apple verlangt.

## 2026-11-13 – Migration nach Flutter

- **Auftrag:** Die native iPhone-App (Coach-App) vollständig nach Flutter migrieren, eine Codebasis für iOS und
  Android, 100 % Funktionsumfang. Audit und Checkliste: `migrationsplan.md`.
- **Flutter 3.47.9** (Dart 3.13.7) statt der zwei Tage alten 3.50.0: zwei Wochen alt, Patch-Stand, auf allen
  Runnern verfügbar. Quelle: <https://docs.flutter.dev/release/archive>.
- **Logik als eigenes Dart-Paket** (`packages/coach_core`, ohne Flutter) wie `CoachCore` als Swift-Paket: läuft
  mit `dart test` auf Linux, die Swift-Tests werden mit übertragen.
- **State Management Riverpod 3, Navigation go_router** (`StatefulShellRoute.indexedStack` = Reiter mit eigenem
  Stapel wie `TabView` + `NavigationStack`). Quellen: <https://riverpod.dev>,
  <https://pub.dev/documentation/go_router/latest/go_router/StatefulShellRoute-class.html>.
- **Gleiche App-Identität:** iOS `io.github.hkrb7p794w.coach`, Android `io.github.hkrb7p794w.gym`; Android
  `versionCode` = 10 000 + Laufnummer, iOS-Version 2.0.x (über der Swift-App 0.x), damit beide Stores (SideStore,
  Android-Paketinstallation) die Flutter-App als Update erkennen. Android verlangt dafür denselben Schlüssel.
  Quelle: <https://developer.android.com/studio/publish/app-signing#app-signing-google-play>.
- **Bereitstellung hinter Repo-Variablen** (`DEPLOY_SIDESTORE`, `DEPLOY_ANDROID`): Solange die Migration nicht
  fertig ist, darf kein Build die genutzten Apps ersetzen.
- **`MainActivity` erbt von `FlutterFragmentActivity`:** Voraussetzung des Pakets `health` für Health Connect.
  Quelle: <https://pub.dev/packages/health#android>.
- **Health-Connect-Datenschutz-Activity** (`ACTION_SHOW_PERMISSIONS_RATIONALE`, ab Android 14 `activity-alias` mit
  `VIEW_PERMISSION_USAGE`). Quelle: <https://developer.android.com/health-and-fitness/guides/health-connect/develop/get-started>.
- **Geheimnisse von Android-Backups ausgeschlossen** (`FlutterSecureStorage.xml`), wie in der Kotlin-App.
- **Native Teile, die nativ bleiben:** Widgets (SwiftUI/Glance), Live-Aktivitäten, App Intents, AlarmKit, Ordner-
  Sicherung mit Bookmark – Begründung und Ersatz in `migrationsplan.md`, Abschnitt 4.2.
- **Native Registrierung im `AppDelegate`** (workmanager, Mitteilungs-Delegate) kommt mit den Diensten, nicht
  vorab: Ohne Mac lässt sich Swift-Code nur im iOS-Build prüfen, also jeweils zusammen mit der Funktion.

## 2026-11-13 – JSON lesen wie Swift-`Codable`

- **Gleiches Verhalten bei unbekannten Werten:** Synthetisiertes `Decodable` in Swift verwirft eine ganze Liste bzw.
  ein ganzes Objekt, wenn ein Element nicht lesbar ist (z. B. `sports: ["x"]` → Standard `[run, strength]`); eigene
  `init(from:)` mit `try?` fallen je Feld auf den Standard zurück. Der Dart-Port bildet beides nach
  (`enumListStrict`, `listStrict`, je Feld tolerant), damit Sicherungen der Swift-App gleich gelesen werden.
- **Unveränderliche Wertobjekte**, wo Swift `struct` mit `let` nutzt; `WeekSchedule.set` wird zu `withSlots` (Kopie).
  Veränderliche Einstellungen (`UserProfile`, `NutritionSettings`) bleiben veränderlich wie die Swift-`var`-Felder,
  mit `copy()` für Kopien.

## 2026-11-13 – Rundung und Entpacken wie im Original

- **Bankers Rounding** (`roundHalfEven`): Swift nutzt in den Analysen `.toNearestOrEven`, weil die Regeln aus dem
  Python-Altbestand stammen (`round()` rundet dort zur geraden Zahl). Dart `round()` rundet von null weg; ohne eigene
  Rundung wichen Pace-Check und Entkopplung in Grenzfällen ab. Geprüft mit den Referenzfällen aus
  `analysis-cases.json`.
- **Eigener Inflate statt Paket `archive`:** `archive` liefert bei ungültigen Blöcken leere Daten statt eines Fehlers.
  Der Port der Swift-Umsetzung (nach `puff.c`) erkennt kaputte Daten wie bisher.

## 2026-11-13 – Datenschicht (Phase 2f)

- **Einstellungen als typisierte Werte in drift** (`SettingRecords`: Schlüssel, Typ, Bytes) statt in
  `shared_preferences`: Jeder Wert bleibt wie in den UserDefaults der Swift-App erhalten (`data`, `string`, `bool`,
  `int`, `double`) und geht unverändert in die Sicherung (`AppBackup.Value`). Gerätestand (`garmin.lastSync`,
  `gym.activeSession` …) liegt in derselben Tabelle, `AppBackup.isBackedUp` filtert ihn beim Sichern heraus.
- **Payload-Spalten bleiben Bytes** (JSON), wie die `Data`-Felder der SwiftData-Modelle. Eingespielte Einträge der
  Swift-App behalten ihre Bytes unverändert; die Dart-Modelle lesen Zeitpunkte als ISO-Text und als Sekunden seit 2001
  (Standard-`JSONEncoder`).
- **Richtung Flutter → Swift:** Die Dart-Modelle schreiben Zeitpunkte als ISO-Text. Eine Sicherung aus der
  Flutter-App lässt sich in der Swift-App einspielen, deren Standard-`JSONDecoder` liest Zeitpunkte in Einstellungen
  und Payloads aber nur als Zahl. Betroffen sind nur Werte mit Datum (z. B. Empfehlungen, KI-Protokoll); der Umzug
  ist ohnehin für die Richtung Swift → Flutter gedacht (`CLAUDE.md`).
- **Rückfall im Arbeitsspeicher** (`AppStorage.open`): Lässt sich die Datei nicht öffnen, startet die App mit einer
  leeren Datenbank im Speicher und zeigt das Warnbanner – wie `CoachSchema.makeContainer` in Swift.
- **Sicherungsordner:** Statt eines Security-Scoped Bookmarks speichert die App den Pfad (`backup.folder`); die
  Ordnerwahl mit dauerhaftem Zugriff folgt mit der Oberfläche (iOS-Bookmark bleibt nativ, Migrationsplan 4.2).

## 2026-11-13 – Netzwerk-Clients (Phase 2g)

- **Eine HTTP-Schicht für alle Dienste** (`HttpTransport`, umgesetzt mit dio): Jeder Status ist eine Antwort, nur
  fehlende Antworten werfen (wie `URLSession`). Tests ersetzen den Transport durch `FakeHttpTransport` statt
  `StubURLProtocol`. Eine Anmeldung bekommt einen eigenen Transport mit Cookie-Speicher (wie eine eigene
  `.ephemeral`-Sitzung).
- **Geheimnisse synchron lesbar** (`Secrets`): Der sichere Speicher von Flutter ist asynchron. Die App lädt alle
  Schlüssel beim Start einmal; danach liest sie synchron wie `SecretStore.string(for:)`, und Schreiben speichert
  sofort. So bleiben Abfragen wie `isConfigured` und `isLoggedIn` wie in Swift Eigenschaften.
- **Query-Parameter an den Worker** werden streng kodiert (`percentEncodeUnreserved`). `URLQueryItem` ließe `+`
  stehen, und der Worker würde es als Leerzeichen lesen.
- **Kaputte Antworten** von Garmin gelten als `GarminAPIError.invalidResponse`, die des Workers als
  `AIClientError.network("Unerwartete Antwort des Workers.")`. In Swift erscheint hier der englische Text des
  `DecodingError`.
- **Swift-Test `aiClientMapsUnauthorized`:** Dort liegt das App-Token vor dem ersten `configure`. Der Aufruf gilt dann als
  Serverwechsel und löscht das Token, sodass `notConfigured` statt `unauthorized` käme. Der Dart-Test setzt das Token
  deshalb mit der Adresse; das Verhalten von `configure` bleibt unverändert.
- **Swift-Test `syncStoresDaysActivitiesAndProfile`:** Er erwartet `activitiesUpdated == 1`. Der portierte Ablauf zählt
  dieselbe Aktivität im einmaligen 13-Wochen-Nachladen (`garmin.activityBackfill`) aber noch einmal, so wie der
  Swift-Code es auch tut. Der Dart-Test erwartet deshalb 2 und prüft zusätzlich, dass die Aktivität nur einmal
  gespeichert ist. Am Ablauf ändert sich nichts.
- **Gerätestand mit Datum** (`garmin.lastSync`) liegt als ISO-Text in den Einstellungen statt als `Date`-Objekt der
  UserDefaults. Diese Schlüssel gehören nicht zur Sicherung. Listen (`garmin.reportFailures`) werden als JSON
  gespeichert.

## 2026-11-13 – App-Einstellungen (Phase 2h)

- **`CoachSettings` speichert beim Zuweisen** (wie `didSet`). Swift-Strukturen sind Werttypen: Dort speichert
  schon eine geänderte Eigenschaft (`settings.league.code = …`). In Dart sind es Objekte, deshalb wird nach einer
  Änderung neu zugewiesen (`settings.league = settings.league..code = …`) oder eine Kopie gesetzt. Die Schlüssel und das JSON-Format
  bleiben gleich wie in Swift.
- **Optionale Werte** (`coach.illnessDay`, `coach.importedNotes`) werden beim Leeren entfernt, nicht als JSON
  `null` gespeichert. Beides liest sich als „nicht gesetzt“.
- `ReminderSettings`, `LeagueSettings` und `ImportedNotes` lagen in Swift in der App. Sie sind reine Datentypen
  und stehen deshalb in `coach_core` (`settings/app_settings.dart`).

## 2026-11-13 – Erinnerungen (Phase 2j)

- **Mitteilungen über `flutter_local_notifications`** hinter der Brücke `NotificationCenterBridge`. Das Plugin
  arbeitet mit Zahlen als Kennung. Die Text-Kennungen der Swift-App (`coach.reminder.…`) liegen deshalb in der
  Nutzlast, die Zahl ist ein stabiler 31-Bit-FNV-Hash davon.
- **Erlaubnis:** Das Plugin unterscheidet nicht zwischen „noch nicht gefragt“ und „abgelehnt“. Die App fragt deshalb,
  wenn eine Erinnerung gewünscht ist und keine Erlaubnis vorliegt. Bleibt sie aus, gilt der Stand als „abgelehnt“
  (iOS zeigt die Abfrage ohnehin nur einmal).
- **Mitteilungen in der Vergangenheit** werden nicht eingetragen, bei iOS würden sie nie auslösen.
- **Ausgelieferte Mitteilungen entfernen** heißt beim Plugin: die Kennung zurückziehen, geplant und ausgeliefert.
  Nach „Auslassen“ ist beides gewollt.

## 2026-11-13 – Health (Phase 2k)

- **Paket `health`** (HealthKit auf iOS, Health Connect auf Android) hinter der Schnittstelle `HealthSource`. Das
  Paket liefert Rohproben, keine HealthKit-Statistikabfragen. Deshalb rechnet die App die Tageswerte selbst
  aus, je Tag in der Zeitzone des Geräts:
  - **Summen** (Schritte, Energie): HealthKit führt Uhr und iPhone ohne Doppelzählung zusammen. Hier zählt
    stattdessen je Tag die Quelle mit der größten Summe.
  - **Mittel und Minimum** (Ruhepuls, HRV, Atemfrequenz, SpO₂) werden über alle Proben des Tages gebildet.
- **Was das Paket nicht liefert** (gegenüber Swift fehlt es):
  - VO2max, Lauf- und Radleistung.
  - Strecke (GPS) eines Workouts, Runden und Pausen, Höhenmeter.
  - Zuordnung von Proben zu einem Workout. Puls und Distanz für den Verlauf kommen deshalb aus dem Zeitraum des
    Workouts; bei mehreren Distanzquellen zählt die mit der größten Strecke.
  - Das nachzurüsten braucht eine eigene native Brücke (Migrationsplan 4.2).
- **Workout-Kennungen**, die keine UUID sind (manche Health-Connect-Quellen), werden stabil in UUID-Form gebracht,
  damit die Aktivitäts-ID wie in Swift entsteht (`HealthImport.activityID`).
- **Krafteinheit schreiben** (`writeWorkoutData`) ohne `HKMetadataKeyExternalUUID`; das Paket bietet keine Metadaten.
  Die Einheit trägt Titel, Start und Ende.
- **Wecker zur Aufstehzeit** (AlarmKit, iOS 26) bleibt eine native Funktion und folgt mit den Plattformbrücken.

## 2026-11-13 – GymBook und Diktat (Phase 2l)

- **GymBook-Backup** wird über das Paket `sqlite3` gelesen (ist schon über drift im Projekt), nur lesend und aus
  einer Kopie im Temp-Ordner, wie in Swift.
- **Diktat über `speech_to_text`.** Das Plugin sagt nicht, ob die Erkennung auf dem Gerät möglich ist. Deshalb wird
  keine Erkennung auf dem Gerät erzwungen, sondern wie beim Diktieren der Tastatur gearbeitet; `isOnDevice` bleibt
  `false`. Swift erzwingt sie, wenn das Gerät sie unterstützt. Das ließe sich mit einer nativen Brücke nachrüsten.

## 2026-11-13 – Ernährung (Phase 3d)

- **Swift-Test `PersonalizationAppTests.nutritionUsesTheOwnWeekPlan`:** Er erwartet für einen geplanten harten Lauf
  den Tagestyp `.hard`. `SessionSlot.plannedDayType` liefert für `.hard` aber `.moderate`, nur `.long` ergibt `.hard`.
  Swift und Dart sind dabei Zeile für Zeile gleich. Der Dart-Test erwartet deshalb `.moderate`; die Regel bleibt
  unverändert.
- **Fotos für die KI** werden vor dem Controller verkleinert und neu kodiert (ohne EXIF/GPS, wie `MealPhoto`). Der
  Controller bekommt fertige JPEG-Daten.

## 2026-11-14 – Erfassen (Phase 3d-3)

- **Fotos:** `image_picker` mit `requestFullMetadata: false`, danach `MealPhoto` mit dem Paket `image` (rein Dart, im
  Isolate): Ausrichtung übernehmen, längste Seite 1280 px, JPEG-Qualität 70, EXIF/ICC/Text verworfen. So verlässt wie
  in Swift (`UIGraphicsImageRenderer` + `jpegData(0.7)`) kein Standort das Gerät; `image_picker` allein garantiert das
  auf iOS nicht.
- **Barcode:** `mobile_scanner` statt VisionKit, gleiche Formate (EAN-13, EAN-8, UPC-E) und Eingabe von Hand mit
  Prüfziffer. Ohne Kamera zeigt die Ansicht wie Swift „Kamera-Scan nicht verfügbar“.
- **Diktat-Hinweis:** Swift unterscheidet „läuft auf dem iPhone“ und „Apple wandelt um“. `speech_to_text` meldet das
  nicht (siehe Phase 2l); der Hinweis lautet neutral „Die Spracherkennung des Geräts wandelt die Sprache in Text um“.
- **Abfolge der Bildschirme:** Swift wartet 450 ms zwischen zwei Sheets. In Flutter liefert der Erfassen-Bildschirm
  ein Ergebnis (`CaptureResult`), danach öffnet die Ernährungsansicht den nächsten Bildschirm – ohne Wartezeit.

## 2026-11-14 – Ernährungsplan, Gewicht und Teilen (Phase 3d-4)

- **Diagramme:** `fl_chart` statt Swift Charts. Im Wochendiagramm kennt `fl_chart` keine Punkte über Balken; das
  Tagesziel steht deshalb als „◆ kcal“ unter dem jeweiligen Balken statt als Raute im Diagramm. Inhalt und
  Bedienungshilfe-Text („Raute = Ziel, orange = Trainingstag“) bleiben gleich.
- **Wochen-Check-in beim Öffnen des Gewichtsverlaufs:** Swift setzt `lastCheckInDay` in `onAppear`. In Flutter darf
  ein Provider nicht während des Aufbaus geändert werden; die App setzt den Tag nach dem ersten Bild
  (`addPostFrameCallback`). Für die Person gleich.
- **„Im Feed mit Freunden teilen“** im Teilen-Bildschirm folgt mit der Social-Phase (`ShareWithFriendsSheet`), der
  Link „Rezeptideen für die kommende Woche“ mit der Rezepte-Phase. Teilen per Code und Link funktioniert bereits.

## 2026-11-14 – Gym-Logik der App (Phase 3e-1)

- **`GymViewModelTests.finishSavesDoneSetsAndWritesHealth`** erwartet nach `setWeight(50, set: 0)` noch
  `[50, 50, 50]`. `WorkoutEdits.setWeight` ändert in Swift aber seit dem Gerätetest bewusst nur den einen Satz
  (Kommentar dort: „das frühere Mitziehen der Folgesätze überschrieb gewollte Werte“). Die App-Tests laufen nur im
  Simulator und wurden nicht nachgezogen. Der Dart-Test erwartet das heutige Verhalten `[50, 0, 0]`.
- **Laufende Einheit** liegt wie in Swift unter `gym.activeSession` (jetzt im Einstellungsspeicher statt in den
  UserDefaults); `AppBackup` und Umzug bleiben kompatibel.
- **Pause vorbei:** `LocalNotification` kennt jetzt Sekunden, „exakt“ (Android `exactAllowWhileIdle`), „ohne Ton“ und
  einen eigenen Ton. iOS spielt eigene Töne nur aus dem Bundle oder `Library/Sounds`; die App kopiert die drei Töne
  beim Start dorthin. Android nutzt den Ton des Mitteilungskanals (eigene Töne je Mitteilung erlaubt Android 8+
  nicht); in der geöffneten App spielt `audioplayers` den gewählten Ton mit `ambient` wie in Swift.
- **Mitteilungszentrale:** `notificationCenterProvider` war bisher nirgends gesetzt – Erinnerungen wären auf dem Gerät
  nie geplant worden. `main` richtet jetzt `DeviceNotificationCenter` ein und reicht Antworten an `ReminderService`
  weiter (auch solche, die vor dem Start eintreffen). Dazu setzt der iOS-`AppDelegate` den Delegate der
  Mitteilungszentrale, wie es `flutter_local_notifications` verlangt.

## 2026-11-14 – Laufende Einheit (Phase 3e-3)

- **„Pause starten“:** Ist die automatische Pause aus, merkt sich `GymViewModel` die Pause (`pendingRest`) und die
  Einstellung verspricht „erscheint nach dem Satz ‚Pause starten‘“ – die Swift-Ansicht zeigt den Knopf aber nirgends.
  Flutter zeigt ihn an der Stelle des Pausenfelds.
- **Zeiten:** Swift nutzt `Text(timerInterval:)` und `TimelineView`; Flutter aktualisiert Uhr der Einheit,
  Pausen-Countdown und Stoppuhr mit einem Sekundentakt. Vorwarnung 10 s vor Pausenende und Signal am Ende wie in Swift
  (`HapticFeedback` statt `sensoryFeedback`).
- **Gym-Eintrag im Reiter Training:** Status („Einheit starten“ bzw. „läuft“) steht als Untertitel statt rechts neben
  dem Titel – auf iPhone-Breite passte beides nicht in eine Zeile (im Widget-Test gefunden).
- **Menü „Anleitung und Verlauf“** folgt mit der Übungsbibliothek (3e-4), **„Mit Freunden teilen“** im Abschluss mit
  der Social-Phase.

## 2026-11-14 – Gym-Bibliothek (Phase 3e-4)

- **Verlaufsdiagramme:** Swift Charts scrollt die X-Achse nativ; mit `fl_chart` verschiebt ein Wisch- bzw.
  Zwei-Finger-Gestenerkenner den sichtbaren Ausschnitt (Zeitraum, Zoom um die Mitte und Y-Achse aus `ChartZoom` wie in
  Swift). Das Balkendiagramm der bewegten Last zeigt die Einheiten des Ausschnitts gleichmäßig verteilt statt auf
  einer Zeitachse.
- **Auswahl im KI-Plan:** „Ziel“ und „Erfahrung“ stehen als Auswahl über die volle Breite statt rechts neben dem
  Titel – auf iPhone-Breite passten die langen Bezeichnungen nicht (im Widget-Test gefunden).
- **Trainingspläne sortieren:** Swift nutzt „Bearbeiten“ mit Ziehen; Flutter zeigt einen Griff je Plan. Duplizieren
  per langem Druck statt Kontextmenü.
- **GymBook-Import** und **Gym-Einstellungen** (Link in der Bibliothek) gehören in Swift zu Einstellungen ›
  Disziplinen und folgen dort.

## 2026-11-14 – Reiter „Heute“ (Phase 3f-2)

- **Bereiche aus anderen Phasen** (Morning Report, verpasste Einheiten, „Nach dem Training“, Motivation und
  Rangliste, KI-Empfehlungen, Chat, „An die Uhr senden“, Mobility, „Anpassen“ eines Vorschlags und „Nächste Woche
  planen“) hängen in Swift an Ansichten der Bereiche Health, Plan, Training, Motivation und AI. Sie kommen mit diesen
  Bereichen dazu; „Heute“ zeigt bis dahin alles Übrige.
- **„Heute erledigt“** zeigt die Einträge des gemeinsamen Verlaufs noch ohne Link zur Aktivität; der Link folgt mit
  dem Reiter „Aktivitäten“.
- **Verschieben/Auslassen** als Chips, die bei wenig Platz umbrechen (statt `ViewThatFits`).

## 2026-11-14 – Reiter Training (Phase 3g-2)

- **Tägliche Erinnerung:** `LocalNotification.repeatsDaily` plant wie `UNCalendarNotificationTrigger` mit
  `repeats: true` jeden Tag zur selben Uhrzeit (`matchDateTimeComponents: time`). Liegt die Uhrzeit heute schon hinter
  uns, beginnt die Wiederholung morgen. Genutzt von der Schlafenszeit-Erinnerung des Schlaf-Coachs.
- **Diagramme:** `fl_chart`; Balken auf einer Zeitachse (Form, Fitness & Form) als senkrechte Linien je Tag, weil
  `BarChart` keine Datumsachse kennt. Gestapelte Minuten je Sportart mit `rodStackItems`, Legende darunter.
- **Übersicht:** Wert und Erklärung stehen rechts, kürzen aber bei Platzmangel (statt umzubrechen wie bei sehr großer
  Schrift in Swift).


## 2026-11-14 – Disziplinseiten (Phase 3g-3)

- Swift-Charts der Testverläufe, Kilometer, VO2max und Kopplung sind `fl_chart`-Diagramme; bei Paces (kleiner ist
  besser) wird die Achse wie in Swift umgedreht, indem die Werte negiert und die Beschriftung zurückgerechnet wird.
- Die Testeingaben (`TestEntrySection`) sind Textfelder mit Ziffern, Doppelpunkt und Komma; die Auswertung liegt je
  Seite in einem `evaluate`-Rückruf, gespeichert wird wie in Swift über `settings.record(TestKind, Wert)`.
  `TimeText` kommt aus `coach_core`.
- Die Übernahme im Pace-Check gibt eine Haptik (`HapticFeedback.mediumImpact`) statt `sensoryFeedback(.success)`.
- `DisclosureGroup` wird zu `ExpansionTile`; der Evidenz-Hinweis steht in der Sektion statt im Footer.

## 2026-11-14 – Plan (Phase 3g-4)

- Sheets der Swift-App (`NextWeekPlanSheet`, `ManualActivitySheet`, `ScheduleEditorSheet`, `SendToWatchSheet`) sind
  Vollbild-Dialoge (`fullscreenDialog`); die Saisonübersicht ist ein ziehbares Bottom-Sheet.
- `swipeActions` in „Meine Woche“ werden zu `Dismissible`: nach links auslassen, nach rechts auf den besten Tag
  verschieben; die Zeile bleibt stehen (`confirmDismiss` gibt `false` zurück), die Änderung kommt über die Einstellungen.
  Dieselben Aktionen bietet das Menü je Tag.
- Außerplanmäßige und nachgetragene Einheiten zeigen vorerst eine einfache Zeile ohne Detailseite; die Aktivitätsdetails
  folgen mit Phase 3g-5. Nachgetragene lassen sich über ein Löschen-Symbol statt Wischen entfernen.
- `FitnessGoal.symbol` fehlte im Kern-Port und ist ergänzt (wie `UserProfile.swift`).
- Aus Mitteilungen geöffnete Sheets (`AdjustDaySheet`, „Nächste Woche planen“) zeigt `RootShell`, sobald der
  `ReminderService` sie meldet – auch wenn die Antwort vor dem ersten Bild kam.

## 2026-11-14 – Aktivitäten (Phase 3g-5)

- Die Karte der Strecke nutzt `flutter_map` mit OpenStreetMap-Kacheln (eigener User-Agent, Quellenangabe
  „© OpenStreetMap-Mitwirkende“), Start- und Zielmarke wie bei MapKit. Gezeigt wird nur die aufgezeichnete Strecke.
- Diagramme des Verlaufs: `fl_chart` statt Swift Charts; Pace mit umgedrehter Achse über negierte Werte. Die Runden
  sind eine horizontal scrollbare `DataTable` statt `Grid`.
- Suche im Verlauf über ein Suchfeld in der App-Leiste (statt `.searchable`); Filter als Menü wie in Swift.
- Beiträge der Freunde stehen in der Zeitleiste vorerst als einfache Karte (Name, Zeit, Überschrift, Kennzahlen,
  Anzahl der Reaktionen und Kommentare). Reagieren, Kommentieren, Mahlzeit übernehmen, Beitrag löschen, Freunde und
  automatisches Teilen kommen mit der Social-Phase.
- Der leere Platzhalter (`PlaceholderView`) ist entfernt; alle vier Reiter haben Inhalt.

## 2026-11-14 – Gesundheitsbereich (Phase 3h-1)

- Widget-Raster: zwei Spalten über `Wrap` mit halber Breite statt `LazyVGrid`; Mini-Verläufe und Verlauf je Wert mit
  `fl_chart`, der eigene Bereich als graues Band (`HorizontalRangeAnnotation`).
- Editor: `ReorderableListView` mit Ziehgriff; Entfernen über ein Papierkorb-Symbol statt Wischen (wie in den anderen
  Listen der Flutter-App).
- Body Battery öffnet bis Phase 3h-2 den Verlauf des Werts; die eigene Seite, Mobility und der Wecker folgen dort.
- Der Morning Report im Gesundheitsbereich rechnet „heute geplant“ wie in Swift über den `TodayController`, wenn er
  nicht aus „Heute“ geöffnet wird.

## 2026-11-14 – Body Battery, Mobility, Wecker (Phase 3h-2)

- `Gauge(.accessoryCircular)` wird zu einem Ring (`CircularProgressIndicator`) mit Farbstufen nach
  `BodyBatteryAnalysis.band`. Im 30-Tage-Diagramm ist der Aufwachwert eine kurze dunkle Marke im Tagesbalken
  (`fl_chart` kennt keine Punkte im Balkendiagramm).
- Wecker: `WakeAlarmService` (Dart) entspricht der Swift-Klasse (höchstens ein Wecker, gleicher Schlüssel
  `coach.wakeAlarm`, gleiches JSON, Abgleich mit dem Schlaf-Coach). Der Systemwecker läuft über den `MethodChannel`
  `aironludi/alarm` (`state`, `alarms`, `schedule`, `cancel`). Die native Gegenseite (AlarmKit ab iOS 26,
  `AlarmManager.setAlarmClock` auf Android) kommt mit den nativen Teilen (Widgets, Live-Aktivitäten); bis dahin meldet
  die Brücke „nicht unterstützt“ und die App zeigt wie in Swift unter iOS 18–25 den Hinweis auf die Uhr-App.
- Der Selbsttest „Stufen“ nutzt `RadioGroup` statt eines Inline-Pickers.

## 2026-11-14 – KI-Empfehlungen und Chat (Phase 3i-1)

- `swipeActions` und `contextMenu` der Empfehlungen werden zu `Dismissible` (rechts umgesetzt, links verwerfen; die
  Zeile bleibt, der Status kommt aus den Einstellungen) und einem Aktionsmenü per langem Druck.
- Der Chat-Verlauf bleibt wie in Swift nur im Speicher, solange der Chat offen ist. Lange auf eine Nachricht drücken
  kopiert sie (statt `textSelection`; der Text ist zusätzlich markierbar).
- `RecipeViewModel.gaps` ist als `nutritionGaps` in `lib/features/ai/coach_facts.dart` portiert, weil Regeln und
  Analyse es vor der Rezepte-Phase brauchen.
- Die Links „Rezeptideen“, „Prompt-Bibliothek“, „Export“ und „Import“ in „Weitere KI-Funktionen“ kommen mit den
  jeweiligen Phasen dazu.

## 2026-11-14 – Externe KI: Prompts, Export, Import (Phase 3i-2)

- Dateien für Export und Prompts entstehen in einem eigenen temporären Ordner (`ki-export`, alte werden ersetzt) und
  werden über `share_plus` geteilt (statt `ShareLink`); Kopieren über die Zwischenablage.
- Wasser-Einträge (Glas-Knopf) gehen wie in der Mahlzeitenliste nicht in den Export.
- Pickers mit Menü werden zu `DropdownButtonFormField`, Stepper zu Plus/Minus-Knöpfen.

## 2026-11-14 – Konto (Phase 3j-1)

- Links von außen, die keine Reiter-Route sind, landen in `incomingLinkProvider`; `RootShell` übernimmt
  Konto-Einladungen. Liga-Einladungen, geteilte Mahlzeiten und Kochpartner-Links folgen mit ihren Bereichen.
- Bestätigungsdialog und Lösch-Abfrage mit Passwortfeld sind `AlertDialog`s; der Wiederherstellungscode lässt sich
  wie in Swift erst nach Bestätigung schließen (`PopScope`).
- Der Schalter „Trainings automatisch teilen“ in „Konto verwalten“ kommt mit dem Port von `SocialAutoShare` (3j-2).

## 2026-11-14 – Freunde und Teilen (Phase 3j-2)

- `SocialAutoShare` ist ein Dienst (`socialAutoShareProvider`) statt eines statischen Typs; Schlüssel wie in Swift
  (`social.autoShare`, `social.autoShareSince` in Sekunden seit 1970).
- Freunde öffnen sich über das Personen-Symbol links in der App-Leiste des Reiters Aktivitäten (wie die Schaltfläche
  oben links in Swift), mit Zahl der Anfragen. Die Seite „Wettkampf“ folgt mit dem Spiel (3j-3).
- Wischaktionen (Freund entfernen, Kommentar löschen) werden zu Symbolen bzw. zur Profilseite; Bestätigungen sind
  `AlertDialog`s.

## 2026-11-14 – Spiel (Phase 3j-3)

- `MotivationSections` zeigt vorerst nur den Fortschritt (Serie, Stufe, Abzeichen); Begleiter und Liga folgen in 3j-4.
- Der Stand wird wie in Swift (`.task(id:)`) nur gemeldet, wenn sich Punkte, Serie, Mahlzeit- oder Trainingstage
  ändern (Schlüssel im Zustand des Abschnitts, Meldung nach dem Aufbau des Bilds).
- Abzeichen als `Wrap` statt `LazyVGrid`; Wischen zum Verlassen einer Challenge wird zu einem Symbol mit Bestätigung.

## 2026-11-14 – Begleiter und Liga (Phase 3j-4)

- Daisy wird mit `CustomPainter` gezeichnet (statt `Canvas` in `TimelineView`); ein `Ticker` liefert die Zeit für
  `DaisyGeometry.pose`, bei `MediaQuery.disableAnimations` steht sie still. Farben und Pfade sind 1:1 übernommen.
- Das Begleiter-Foto liegt wie in Swift als `companion.jpg` im App-Support-Ordner (höchstens 600 px, JPEG 0,8) und
  wird über `image_picker` aus der Mediathek gewählt.
- Liga-Einladungen (`coach://join`) öffnet `RootShell` über `incomingLinkProvider`, wie die Konto-Einladungen.

## 2026-11-14 – Rezeptideen (Phase 3k-1)

- Der Plan liegt wie in Swift als `recipes.json` im App-Support-Ordner (gleiches JSON); Zeitraum und abgehakte
  Einträge unter den bisherigen Schlüsseln (`recipes.periodStart`, `recipes.periodDays`, `recipes.checked`).
- Die Teilabfragen laufen mit `Future.wait` nebeneinander (statt `Task`s), der zweite Versuch bei 502/503/504 nach zwei
  Sekunden wie in Swift.
- „Als Mahlzeit eintragen …“ öffnet den Mahlzeiten-Entwurf mit einem eigenen `NutritionController` (wie das eigene
  `NutritionViewModel` in Swift); nichts landet ungefragt im Tagebuch.
- Wischen zu „Habe ich da“ wird zu einem Kisten-Symbol in der Zeile.

## 2026-11-14 – Gemeinsam kochen (Phase 3k-2)

- Die Kochpläne stehen in einem eigenen `CookPlanController` statt im Rezept-Controller; die eigenen Tagesziele kommen
  weiterhin aus den Rezeptideen (`RecipeController.targets`), die Datei bleibt `cook-plans.json` im gleichen JSON.
- Verbindungen und eigene Freigabe liegen unter den bisherigen Schlüsseln `coach.cookPartners` und `coach.cookRelease`.
- Picker werden zu Auswahlfeldern, der Stepper der Anzahl und der Zutatenmengen (5-g-Schritte, 5–1.000 g) zu
  Minus/Plus-Knöpfen, „Lösen“ per Wischen zu einem Knopf in der Zeile.
- Links: `coach://cook/<code>` öffnet „Gemeinsam kochen“ mit abgerufener Freigabe, `coach://open/cookShare` die eigene
  Freigabe (wird vor den Reiter-Zielen geprüft wie in `RootView`), `coach://meal/<code>` die empfangene Mahlzeit.
- Der Mahlzeiten-Controller im Rezeptdetail wird erst beim Eintragen angelegt (in `dispose` ist `ref` nicht nutzbar).

## 2026-11-14 – Einstellungen nach Disziplin und Diagnose (Phase 3l-1)

- Picker werden zu Auswahlfeldern, Stepper zu Minus/Plus-Knöpfen (`StepperRow`, `HeartRateRow`); „automatisch“ steht
  beim Pulswert als Untertitel, der Knopf heißt „eigenen Wert setzen“ (passt so in die Zeile).
- Der Ton am Pausenende wird beim Wählen probeweise abgespielt; dafür gibt es `restSoundPlayerProvider`, den auch die
  Gym-Einheit nutzt.
- Die Diagnose-Seite heißt wie in Swift „HealthKit“ und nutzt `HealthProbe` (Apple Health bzw. Health Connect); die
  Version kommt aus `package_info_plus`. Der Status steht unter der Beschriftung statt rechts daneben.
- GymBook-Import über `file_picker` (beliebige Datei, wie `.item` in Swift).

## 2026-11-14 – Widget-Stand und App Group (Phase 3m-1)

- Die App Group ermittelt Dart wie Swift aus `embedded.mobileprovision` (`AppGroupProfile`); der `AppDelegate` liefert
  nur das Profil und den Ordner je Kandidat. Dateien schreibt Dart selbst (temporär schreiben, dann umbenennen statt
  `.atomic`); nur das Entfernen aus der Warteschlange läuft nativ unter `NSFileCoordinator`, weil das Widget
  gleichzeitig schreiben kann.
- Die Brücke steht im `AppDelegate.swift`, damit das Xcode-Projekt nicht für eine neue Datei geändert werden muss.
- Android schreibt in den Datenordner der App; die Glance-Widgets (3m-3) lesen ihn im selben Prozess.
- Statt `scenePhase` lauscht `RootShell` mit `AppLifecycleListener`: beim Zurückkehren Wasser übernehmen, schreiben,
  abrufen, Erinnerungen planen, erneut schreiben; beim Verlassen schreiben. Die Live-Aktivität „Mahlzeiten heute“
  folgt mit der Widget-Erweiterung (3m-2).

## 2026-11-14 – Widget-Erweiterung (Phase 3m-2)

- Die Widgets bleiben SwiftUI (Migrationsplan 4.2). Statt das ganze Swift-Paket CoachCore (≈ 25 700 Zeilen) ins Repo zu
  holen, enthält `ios/CoachWidgets/WidgetCore.swift` nur die Typen, die die Widgets lesen (`WidgetSnapshot`,
  `WidgetActionQueue`, `AppGroupProfile`, `MealHeadline`, `CalendarDay`, `MealCategory`, `MealSplit`,
  `RecoveryLevel`, `GermanFormat`, `AppRoute`, Einordnung des Morning Reports). Die Rechnung macht die Flutter-App.
- `WidgetStore.swift` liegt nur in der Erweiterung (die App schreibt über `aironludi/widgets` aus Dart);
  `Shared/` mit den Live-Aktivitäts-Attributen und Intents gehört zu App und Erweiterung, weil `LiveActivityIntent`
  im Prozess der App läuft.
- Ohne Mac fügt `ios/scripts/add_widget_extension.rb` das Ziel mit dem Gem `xcodeproj` ein (einmalig, Ergebnis
  eingecheckt). Die Erweiterung erbt nur `Flutter/Generated.xcconfig` (Versionsnummern), nicht die Pod-Einstellungen.

## 2026-11-14 – Live-Aktivitäten aus der App (Phase 3m-3)

- Statt des Pakets `live_activities` eine eigene kleine Brücke im `AppDelegate` (`ActivityBridge`): Die Attribute und
  Intents aus `ios/Shared/` bleiben unverändert, nur die Inhalte rechnet Dart (`WorkoutLiveState`, `MealsLiveState`)
  und schickt sie als Wörterbuch. So passen App und Erweiterung ohne doppelte Typen zusammen.
- Die Knöpfe laufen weiter als `LiveActivityIntent` im Prozess der App; `WorkoutActions.handler` meldet sie als
  `workoutAction` an Dart, `GymController.perform` führt sie aus, der neue Stand geht über `RootShell` zurück.
- Der Schalter „Mahlzeiten auf dem Sperrbildschirm“ schreibt sofort neu (wie `onChange` in Swift).

## 2026-11-14 – Laufende Mitteilung der Gym-Einheit unter Android (Phase 3m-4)

- Kein Foreground-Service: Die Einheit läuft in der App, die Mitteilung zeigt nur ihren Stand (Kanal „Laufende
  Einheit“, leise, dauerhaft). Gebaut mit `android.app.Notification` (minSdk 26), ohne zusätzliche Abhängigkeit.
- Android zeigt höchstens drei Knöpfe: „Satz erledigt“ und in der Pause „Pause überspringen“, sonst Gewicht − und +.
  Wiederholungen ± bleiben der App vorbehalten.
- Die Knöpfe gehen per `BroadcastReceiver` an Dart; läuft keine Flutter-Engine, merkt sich die App sie
  (`SharedPreferences`) und führt sie beim nächsten Öffnen aus.
- „Mahlzeiten heute“ gibt es unter Android nicht als laufende Mitteilung; die Mahlzeiten zeigt das Widget (3m-5).

## 2026-11-14 – Android-Widgets (Phase 3m-5)

- RemoteViews statt Jetpack Glance: kein Compose-Compiler und keine neue Abhängigkeit im Gradle-Build, dieselben
  fünf Widgets mit Texten statt Ringen und Balken. Glance bleibt eine spätere Verbesserung.
- Die Widgets lesen dieselbe Datei wie unter iOS (`widget-snapshot.json`, hier im Datenordner der App) und rechnen nur
  den Tageswechsel ein (wie `WidgetSnapshot.display(on:)`). Wasser merken sie in `widget-actions.json` vor
  (Zeitpunkt in Sekunden seit 2001, ID als UUID), die App übernimmt es beim Öffnen wie unter iOS.
- Konfiguration je Widget (iOS: Widget bearbeiten) entfällt unter Android vorerst; die Widgets zeigen die Standard-
  Auswahl der iOS-Widgets.

## 2026-11-14 – Wecker-Brücke (Phase 3m-6)

- iOS: AlarmKit wie in Swift (`IronLudiAlarm`), im `AppDelegate` hinter `#if canImport(AlarmKit)` und
  `#available(iOS 26.0, *)`. Die Wecker-ID kommt aus Dart (`coach.wakeAlarm`, UUID in Großbuchstaben wie
  `uuidString`).
- Android: `AlarmManager.setAlarmClock` (erscheint als nächster Wecker, klingelt im Ruhemodus) statt eines Wecker-Pakets.
  Beim Klingeln eine Vollbild-Mitteilung im Kanal „Wecker“ (Weckton, `FLAG_INSISTENT` bis „Aus“). Wiederholungen
  stellt der Empfänger auf den nächsten passenden Tag, nach Neustart und Update ebenso. Ohne Erlaubnis für genaue
  Wecker (Android 12+) meldet der Kanal `denied`.

## 2026-11-14 – Feinschliff Teil 1 (Phase 3n-1)

- Schnellaktionen über `quick_actions` ohne eigene Symbole (das Paket erwartet Bild-Assets statt SF Symbols); Titel
  und Untertitel wie in Swift. Antippen läuft über denselben Weg wie `coach://open/<route>` (`openRoute`).
- „Bildschirm anlassen“ über `wakelock_plus`, an- und abgeschaltet aus `RootShell` wie `isIdleTimerDisabled` in
  `RootView`.
- Beim Verlassen der App (`AppLifecycleListener.onHide`) wie `.background` in `CoachApp`: Ordner-Sicherung, Widgets,
  Schnellaktionen, dazu den Hintergrundabruf planen.
- Hintergrundabruf über `workmanager` (iOS: `BGAppRefreshTask` mit der Kennung der Swift-App; Android: WorkManager,
  periodisch alle 2 Stunden, nur mit Netz). Der Durchlauf startet den Container wie `main` (`createAppContainer`, ohne
  Mitteilungszentrale), ruft ab, wenn fällig, und versorgt die Widgets. Unter Android zeichnen sich die Widgets nach
  einem Abruf im Hintergrund erst mit dem nächsten Aktualisierungsintervall (30 Minuten) bzw. beim Öffnen neu, weil
  die Kanäle der `MainActivity` in der Hintergrund-Engine fehlen.

## 2026-11-14 – WHOOP (offizielle API v2)

- **Wie Garmin:** Die App ruft die Daten selbst bei `api.prod.whoop.com/developer/v2` ab; nur die Anmeldung (OAuth
  2.0, Authorization Code) läuft über den Worker, weil WHOOP das Client-Secret verlangt und kein PKCE anbietet
  (`hkrb7p794w-sys/Coach-App`, `worker/src/whoop.ts`, Einrichtung in `docs/whoop.md`). Rücksprung über
  `https://<worker>/w/whoop` → `coach://whoop?code&state`; die App prüft den `state`.
- **Tokens** (`WhoopToken`) nur im sicheren Speicher (`SecretKey.whoopToken`). WHOOP rotiert das Refresh-Token bei
  jedem Refresh: Die App erneuert genau einmal gleichzeitig (gemeinsamer Future) und speichert das neue sofort. Ein
  abgelehntes Refresh-Token oder ein zweites 401 trennt lokal mit „Bitte neu verbinden“.
- **Abbildung** (`WhoopImport` in coach_core, Felder laut OpenAPI): Recovery → Ruhepuls, HRV (RMSSD wie Garmin),
  Trainingsbereitschaft (Recovery-Score, Stufe ab 67/34 %), SpO2; Hauptschlaf (ohne Nickerchen, längster der Nacht)
  → Dauer, Phasen, Wachzeit, Schlaf-Score (Schlafleistung), Atemfrequenz, Zeiten; Zyklus → Gesamtkalorien
  (kJ ÷ 4,184), Schritte, Max-HF. Zugeordnet zum Aufwachtag (Ende plus sechs Stunden wie beim Health-Import).
  Trainings → Aktivitäten mit Herkunft WHOOP (stabile negative ID aus der UUID, Sportart auf Garmin-Typen, Zonen 1–5,
  Strain als „WHOOP-Strain x,y“). Day-Strain hat kein Gegenstück in den Tageswerten und entfällt.
- **Zusammenführen** wie bei Apple Health über das Herkunftsverzeichnis (`SourceStore.ingestDays`,
  `recordActivities`): Welche Quelle je Datenart zählt, regeln die Quellen-Einstellungen (WHOOP-Stärken: Schlaf,
  HRV, Ruhepuls, Recovery); doppelte Trainings mit Garmin oder Health entfernt `deduplicateActivities`.
- **Abruf:** nach Garmin, vor Health; erster Abruf 90 Tage, danach ab dem letzten mit zwei Tagen Überlappung (WHOOP
  bewertet nachträglich). Seiten zu 25 Einträgen, höchstens so viele Seiten wie für den Zeitraum nötig (Limit 100
  Anfragen je Minute). Auch im Hintergrundabruf.
- **Trennen** widerruft bei WHOOP (`DELETE /v2/user/access`) und löscht Tokens und Profil; übernommene Werte bleiben.
- Körperwerte (Größe, Gewicht, Max-HF) werden angezeigt, aber nicht in Profil oder Gewichtsverlauf übernommen (keine
  Datierung, die eigenen Angaben haben Vorrang).


## 2026-11-15 – Sperrbildschirm, Teilen, Kühlschrank-Rezepte (Erweiterungen ohne Swift-Gegenstück)

Neue Funktionen auf Wunsch des Nutzers; die Swift-App hat sie nicht. Datenformate bleiben kompatibel (neue Felder sind
optional, alte Stände lesen sich wie bisher). Tests: `packages/coach_core/test/lock_screen_share_pantry_test.dart`,
`test/features/pantry_controller_test.dart`, Ergänzungen in `live_activities_test.dart` und
`reminder_service_test.dart`.

- **Vorrang der Gym-Einheit** (`LockScreenActivities`): Sobald die Live-Aktivität der Einheit läuft (eingeschaltet,
  erster Satz gemacht), endet „Mahlzeiten heute“; nach der Einheit startet sie mit dem nächsten Stand wieder. Dart
  entscheidet (`WidgetPublisher.showsMealsActivity`), `RootShell` stößt beim Wechsel neu an – erst Mahlzeiten beenden,
  dann die Einheit starten. Als Sicherheitsnetz beendet auch der `AppDelegate` Mahlzeiten-Aktivitäten, solange eine
  Einheit läuft, und Android nimmt die Mahlzeiten-Mitteilung beim Start der Einheits-Mitteilung weg.
- **Doppelte „Mahlzeiten heute“**: Ursache war das asynchrone `end` – bis es durch war, stand die alte Aktivität noch in
  `Activity.activities`; der nächste Aufruf (beim Öffnen kommen zwei `publish` kurz hintereinander) hielt sie für die
  laufende, fand sie zu alt und startete eine weitere. Jetzt merkt sich die Brücke angestoßene Enden (`ending`), zählt
  nur aktive/veraltete, behält die neueste und beendet alle übrigen. Gleiches für die Einheit.
- **Einstellungen › Sperrbildschirm**: Schalter je Bereich (Gym = `GymSettings.liveActivity`, Ernährung =
  `mealsLiveActivity`), Ansicht der Gym-Karte (`GymSettings.liveActivityLayout`: `timer`, `exercise`, `combined`;
  Standard `combined` wie bisher) und „Erinnerung an Mahlzeiten auf dem Sperrbildschirm statt als Mitteilung“
  (`mealsLiveReminders`). Die bisherigen Schalter unter Gym und Ernährung verweisen dorthin. Die Ansicht geht als
  `layout` an die Live-Aktivität (fehlt = beides) und an die Android-Mitteilung.
- **Erinnerung auf dem Sperrbildschirm** (`MealLiveReminder`): nächste offene Mahlzeit nach den eingeschalteten
  Essenszeiten, ohne eingeschaltete die gewohnten Hauptmahlzeiten (8:00, 12:30, 19:00); eine offene Mahlzeit bleibt
  drei Stunden „fällig“, dann rückt die nächste nach. Live-Aktivitäten können sich nicht selbst zeitgesteuert ändern:
  Der Stand gilt deshalb ab der Essenszeit als veraltet (`staleDate`), iOS zeichnet die Karte neu und sie zeigt „Zeit
  fürs Mittagessen – jetzt eintragen?“. „Neuer Tag“ gilt erst ab `dayEndsAt` (Mitternacht), nicht mehr bei jedem
  Veralten. Mit dem Schalter plant `ReminderService` keine Mitteilungen für Mahlzeiten mehr. Grenze: Öffnet man die
  App länger nicht, beendet iOS die Karte nach etwa acht Stunden – dann gibt es auch keine Erinnerung (im Fußtext
  genannt). Unter Android aktualisiert sich die Mitteilung nur beim Öffnen bzw. mit dem nächsten Stand der App.
- **„Mahlzeiten heute“ unter Android**: bisher nicht vorhanden (Abschnitt 4.2), jetzt als dauerhafte, lautlose
  Mitteilung (Kanal `meals`, `IMPORTANCE_LOW`) mit Kopfzeile, kcal je Mahlzeit und einem Knopf „… eintragen“.
- **Einheit teilen** (`GymShareText`, `RoutineLink`): über das Teilen-Menü des Systems als Text, ohne Körperwerte und
  RIR. Abgeschlossene Einheit (Abschluss-Bildschirm „Teilen …“, Verlauf) und Trainingsplan (Liste der Pläne). Dazu ein
  Link `coach://routine/<base64url(JSON)>` mit kurzem JSON (`n`, `i` als Listen), ohne Server; `RootShell` zeigt ihn
  als „Geteilter Trainingsplan“ zum Übernehmen (neue Kennungen, Werte begrenzt, höchstens 20 Übungen). Aus einer
  Einheit wird die Routine aus den erledigten Sätzen gebildet (Sätze, Wiederholungsbereich, schwerster Satz).
- **Rezepte aus dem Kühlschrank-Foto** (`PantryRecipes`, Worker-Aufgabe `pantry_recipes`, Art „planning“): Foto plus
  Ernährungsweise, Allergene, Abneigungen, Vorrat aus der Einkaufsliste; bei „Neu vorschlagen“ die korrigierte Liste
  und die Antworten (`erkannt`, `bestaetigt`, `nicht_da`). Die KI nennt je Gericht unter `fehlt` höchstens zwei kleine
  Standardzutaten; die App fragt „Ist noch Butter da?“ (häufigste zuerst, höchstens vier Fragen). Antworten wirken
  sofort und ohne neue Anfrage (bereit / wartet / geht nicht). Regeln wie bei allen Rezepten (Ernährungsweise,
  Allergene, unplausible Nährwerte); mehr als zwei fehlende Zutaten verwirft die App, Zutaten aus Vorrat, Foto oder
  bestätigten Antworten gelten nicht als fehlend. Die Aufgabe muss im Worker (Coach-App) ergänzt werden; Vertrag in
  `docs/worker-pantry-recipes.md`. Bis dahin meldet die App den Fehler des Workers.

## 2026-11-15 – Mehrere Benutzer auf einem Gerät, strikt getrennt

Auf Wunsch des Nutzers; die Swift-App kennt nur einen Benutzer. Tests: `packages/coach_core/test/user_directory_test.dart`,
`test/app/user_session_test.dart`.

- **Trennung über den Speicherort statt über eine `username`-Spalte.** Jeder Benutzer hat eine eigene Datenbankdatei
  (`coach-<id>.sqlite`), eigene Schlüssel im Schlüsselbund (`u.<id>.<name>`) und eigene Ordner (`users/<id>/` in
  App-Support und Cache: Rezepte, Kochplan, Begleiter-Foto, Auswertungen, FIT-Dateien, wartende Fotos). Eine Spalte
  in allen Tabellen hätte bei jeder einzelnen Abfrage einen Filter verlangt – eine vergessene Bedingung, und Daten
  wären übergreifend sichtbar. Mit getrennten Dateien kann keine Abfrage die Daten eines anderen erreichen; die
  Tabellen, das Sicherungsformat (`AppBackup`) und alle Repositories bleiben unverändert. Skaliert ohne Kosten: Offen
  ist immer nur der Speicher des aktiven Benutzers (höchstens 20 Benutzer je Gerät).
- **Benutzer ↔ Speicher über eine feste Kennung (UUID)**, nicht über den Namen. Der Benutzername ist eindeutig auf dem
  Gerät, folgt den Regeln der Konten (`AccountRules`, passt also zu einem Konto am Worker) und ändert sich nie; der
  Anzeigename schon. Verzeichnis in `users.json` (`UserDirectory`) – nur Kennung, Benutzer- und Anzeigename.
- **Bestehende Installationen:** Ohne `users.json` gehört der vorhandene Speicher dem ursprünglichen Benutzer
  (`legacyID`, Name „ich“) an den bisherigen Stellen (Datenbank `coach`, Schlüssel ohne Präfix, Ordner direkt im
  App-Support). Nichts wird verschoben, nichts geht verloren. Dieser Benutzer lässt sich nicht löschen (sein Speicher
  liegt zwischen den Verzeichnissen der anderen und ließe sich nur unsicher entfernen); umbenennen geht.
- **Ein Provider-Container je Benutzer** (`createAppContainer(user:)`, `UserSession`): Alle Controller, Zwischenspeicher
  und die im Arbeitsspeicher gehaltenen Geheimnisse hängen am Container. Wechsel: aufräumen (Wasser aus dem Widget
  noch dem bisherigen Benutzer gutschreiben, Live-Aktivitäten beenden, alle geplanten Mitteilungen entfernen,
  Widget-Stand löschen), Einstellungen schließen (späte Schreibvorgänge werden ignoriert), Container verwerfen,
  Datenbank schließen, Bild-Zwischenspeicher leeren; dann neuer Container und die Oberfläche mit neuem Schlüssel
  (`UserScope`) – jeder Bildschirm entsteht neu. Spät eintreffende Antworten (KI, Garmin, WHOOP) des alten Containers
  schreiben in eine geschlossene Datenbank und landen nirgends. Mitteilungs-Antworten gehen immer an den aktiven
  Container. Hintergrundabruf und Widgets arbeiten mit dem aktiven Benutzer.
- **Kein Benutzername an die KI.** Die Anfrage war, KI-Aufrufen den Benutzernamen mitzugeben, damit Ergebnisse in der
  richtigen Historie landen. Das ist bereits durch den Aufbau gesichert: Jeder Container hat sein eigenes App-Token,
  seine eigene Konto-Sitzung und schreibt Ergebnisse (Rezepte, Empfehlungen, Verlauf) nur in den eigenen Speicher.
  Den Namen zusätzlich an Worker und KI-Anbieter zu schicken, brächte keine Trennung, widerspräche aber dem
  Datenschutzmodus „reduziert“ (CLAUDE.md) – deshalb nicht.
- **Ordner-Sicherung:** Weitere Benutzer sichern als `IronLudi-Sicherung-<benutzername>.json`, damit zwei Benutzer im
  selben Ordner sich nicht überschreiben; der ursprüngliche behält den Namen der Swift-App.
- **Bewusst gerätebezogen** (keine Nutzerdaten): Darstellung (hell/dunkel), mitgelieferte Tabellen (BLS, Saisonplan),
  das Verzeichnis selbst. Homescreen-Widgets und Live-Aktivitäten zeigen den aktiven Benutzer. Ein mit AlarmKit
  gestellter Wecker ist ein System-Wecker und bleibt beim Wechsel bestehen. Apple Health / Health Connect sind Daten
  des Geräts: Ein neuer Benutzer startet mit ausgeschaltetem Import und sollte ihn nur einschalten, wenn es seine
  Daten sind.

## 2026-11-16 – Worker zieht nach AIronLudi

- Auf Wunsch des Nutzers erfolgen **alle Änderungen nur noch in AIronLudi**. Der Worker wurde dafür unverändert aus
  Coach-App (`d29c61f`) übernommen (`worker/`, `.github/workflows/worker.yml`, `worker-smoke.yml`,
  `.github/scripts/worker-smoke.mjs`). Name (`coach-ai`), Bindungen (KV, D1, Workers AI) und Secrets bleiben, damit
  Adresse, Konten, Ranglisten, Gastzugänge und die SideStore-Quelle weiter gelten. Coach-App bleibt als Altbestand
  zum Lesen; ihr Worker-Workflow läuft nur bei Änderungen an ihrem `worker/` und darf deshalb nicht mehr angefasst
  werden. Eine Git-Anbindung bei Cloudflare („Workers Builds“) muss der Nutzer trennen (`docs/einrichtung.md`).
- Neue Aufgabe `pantry_recipes` (Kühlschrank-Foto, `docs/worker-pantry-recipes.md`): Bildmodelle zuerst (Gemini,
  GitHub Models, Mistral, Groq-Vision, Workers AI), Cerebras ausgelassen (keine Fotos). Der Worker prüft nur die Form
  (Liste, höchstens vier Gerichte); Ernährungsweise, Allergene und die Zahl fehlender Zutaten prüft die App.
- **WHOOP zentral:** eine Developer-App der Betreiberin bzw. des Betreibers im Worker; jede Person verbindet nur ihr
  eigenes WHOOP-Konto (eigene Tokens). So wie die Swift-App es vorsah.
- **Lücke festgehalten:** Die Flutter-App liest die Sicherung der Kotlin-App „IronLudi“ noch nicht. Bis das
  nachgerüstet ist, sollen Android-Nutzer:innen nicht umsteigen (`docs/anleitung.md`, B2).

## 2026-11-16 – Neuer Android-Signaturschlüssel

- Für AIronLudi wurde ein neuer Keystore angelegt (Alias `aironludi`, Commit `e1fce6a` aus einer anderen Sitzung);
  der Schlüssel der Kotlin-App (Alias `ironludi`) wird nicht verwendet. Folge: Android installiert die neue App
  nicht als Update über die Kotlin-App „IronLudi“ (gleiche Application-ID, andere Signatur). Umstieg also: in der
  alten App sichern, alte App deinstallieren, neue App installieren, Sicherung einspielen – Letzteres erst, wenn die
  Flutter-App die Kotlin-Sicherung lesen kann (offen, `docs/anleitung.md` B2). Ab jetzt darf der Schlüssel nicht mehr
  wechseln.

## 2026-11-16 – Sicherung der Android-App einlesen

- `KotlinBackup` (coach_core) liest `AppData` der Kotlin-App (Coach-App `android/core/.../Model.kt`, kotlinx mit
  `encodeDefaults`). Mahlzeit-Positionen, eigene Rezepte und Lebensmittel haben dasselbe JSON wie hier und werden
  direkt gelesen; Trainings, Pläne und eigene Übungen werden umgesetzt (Satz `warmup` → `SetKind.warmup`, Gruppe =
  deutscher Name wie `MuscleGroup.rawValue`, Routine-Kennung als `workoutKey` `routine-<id>`, Pause aus
  `settings.restSeconds`). Kennungen werden wie in der App großgeschrieben (Kotlin schreibt UUIDs klein), damit
  erneutes Einspielen nichts doppelt anlegt.
- **Zusammenführend** wie `restore`: Vorhandenes bleibt. Einstellungen nur, wo noch nichts eingerichtet ist
  (Körperwerte ohne Gewicht, Rezept-Wünsche im Standard, keine Mahlzeiten-Erinnerung an). **Ziel und Tempo werden
  nicht übernommen** – sie laufen über die Einrichtung und damit über die Schutzgrenzen (`GoalRules`).
- Nicht übernommen (Hinweis nach dem Einspielen): laufendes Training, Tagestypen (gibt es hier nicht), Rezeptideen der
  Woche, wartende KI-Auswertungen.
- Die Testdatei ist von Hand nach den Datenklassen gebaut (Gradle-Lauf der Kotlin-App in der Sitzung nicht möglich);
  ein Abgleich mit einer echten Sicherung steht beim Gerätetest an.

## 2026-11-16 – Android-APK über ein privates Release-Repo

- Die universelle APK (alle Prozessortypen, auf Wunsch des Nutzers keine Beschränkung auf arm64) ist rund 109 MB groß,
  Workers KV nimmt höchstens 25 MiB je Wert. Statt R2 (verlangt vermutlich ein Zahlungsmittel) oder öffentlichen
  GitHub-Releases (APK auffindbar) liegt sie als Release in einem privaten Repo (`aironludi-releases`, Variable
  `RELEASES_REPO`). AIronLudi bleibt öffentlich, damit die macOS-Minuten kostenlos bleiben.
- `android.json` in KV bekommt `asset` (`repo`, `id`); der Worker holt die Datei mit `RELEASES_READ_TOKEN` über die
  GitHub-API und folgt der Weiterleitung auf die signierte Adresse **ohne** Token. Stände ohne `asset` kommen wie
  bisher aus KV. Die letzten drei Releases bleiben (Rückweg). Neuer Dateiname `AIronLudi.apk`, der alte Pfad
  `IronLudi-Gym.apk` funktioniert weiter. Die IPA (rund 16 MB) bleibt in KV.
- `ironludi://connect?worker=…&token=…` (Knopf „In der App verbinden“ der Download-Seite) wertet jetzt auch die
  Flutter-App aus (`AndroidConnectLink`, gleiche Regeln wie Einladungen: ein Haupt-Token wird nie durch einen Link
  für einen anderen Server ersetzt). Bisher war das Schema nur im Manifest angemeldet.

## 2026-11-16 – Design wie die Swift-App

- Rückmeldung des Nutzers: Seit der Umstellung sah die App anders aus (Material 3 mit oranger Grundfarbe). Die
  Swift-App nutzt den SwiftUI-Standard ohne eigene Akzentfarbe, also `systemBlue`, gruppierte Listen
  (`systemGroupedBackground`, `secondarySystemGroupedBackground`), iOS-Schriftgrößen und die iOS-Tab-Leiste.
- `AppTheme` bildet das zentral nach (Farben aus den Human Interface Guidelines, „Color“), statt jede Seite einzeln
  umzubauen: `FormSection` zeichnet Trennlinien wie `Form`, `CupertinoTabBar` ersetzt `NavigationBar`, die vier
  Hauptseiten zeigen große Überschriften (`LargeTitleScope`), Pfeile am Zeilenende sind grau (`DisclosureChevron`).
- Gilt auf beiden Plattformen gleich, damit die App überall gleich aussieht; nur die Schalter sind adaptiv
  (`SwitchListTile.adaptive`: iOS-Schalter auf dem iPhone, Material-Schalter unter Android). Schrift ist die des
  Systems (SF Pro auf dem iPhone, Roboto unter Android).

## 2026-11-16 – Update-Hinweis der Android-App (neu, kein Swift-Vorbild)

- Die Android-App kommt nicht aus dem Play Store und aktualisiert sich nicht selbst; still installieren erlaubt
  Android außerhalb des Play Stores nicht. Deshalb ein Hinweis: `AppUpdateService` fragt beim Start und beim
  Zurückkehren (höchstens alle sechs Stunden) `GET /v1/app/android` und zeigt oben „Neue Version … verfügbar“ mit
  „Jetzt laden“ (Download-Seite im Browser) und „Später“ (diese Version ausblenden, eine neuere erscheint wieder).
- Der Endpunkt verlangt eine Anmeldung (Haupt-, Gast- oder Sitzungs-Token) und gibt den geheimen Pfad der
  Download-Seite heraus. Das ist vertretbar: Gäste haben den Android-Link ohnehin bekommen, Konten entstehen nur mit
  Einladung. Ohne Anmeldung bleibt der Pfad geheim.
- Verglichen wird `versionCode` (CI: 10000 + Laufnummer) mit `PackageInfo.buildNumber`. Prüfzeitpunkt und ausgeblendete
  Version (`update.lastCheck`, `update.dismissedVersion`) sind Gerätestand und gehören nicht zur Sicherung.
- iPhone: nichts Neues, Updates meldet weiterhin SideStore. Fehler (kein Netz, alter Worker, keine Version) bleiben still.


## 2026-11-16 – Adaptiver Ausdauerplan (Laufen, Rad/Zwift, Schwimmen)

- **Neue Funktion ohne Swift-Gegenstück** (Auftrag des Nutzers): Trainingsplan auf ein Ziel (5 km bis Langdistanz,
  Radrennen, Schwimmwettkampf; Datum, optionale Zielzeit) oder für einen Zeitraum (4/8/12 Wochen, Grundlage oder
  Formsteigerung). Bestehende Funktionen (Saisonplan, eigener Wochenplan) bleiben unverändert; der Plan ist ein
  zusätzlicher Eintrag „Ausdauerplan“ im Reiter Training.
- **Regeln entscheiden** (`TrainingPlanEngine` in `coach_core`, deterministisch, Tests in `endurance_test.dart`):
  - Periodisierung: Grundlage → Aufbau → Spitze → Tapering → Wettkampfwoche, 3:1 mit Entlastungswoche; Tapering je
    Distanz 1–3 Wochen (Mujika & Padilla 2003, Bosquet et al. 2007: 40–60 % weniger Umfang bei gleicher
    Intensität). Umfang steigt höchstens 5 Prozentpunkte je Woche (unter der üblichen 10-%-Grenze).
  - Intensität nach Zonen relativ zur Schwelle: Rad % FTP (Coggan), Laufen/Schwimmen % der Schwellen- bzw.
    CSS-Geschwindigkeit, ersatzweise % Schwellenpuls (Friel). Ohne Werte nur Zonen als Notiz.
  - Belastung als Training Stress Score (TSS, rTSS, sTSS, hrTSS), Fitness/Ermüdung/Form nach dem
    Impulse-Response-Modell (CTL 42, ATL 7 Tage). Ohne Messwerte eine Schätzung je Stunde und Sportart.
  - Anpassung jeden Tag vom ursprünglichen Plan aus (entfällt der Grund, gilt wieder der Plan): ausgefallene
    Schlüsseleinheit einmal je Woche nachholen, ohne harte Tage zu stapeln (ausgefallener Grundlagenumfang wird
    bewusst nicht nachgeholt); deutlich mehr Belastung als geplant (> 25 TSS bzw. 30 %) entschärft die nächste
    Einheit, **gleich welcher Disziplin**; Form unter −30 nimmt Intensität heraus; Erholung heute über
    `RecoveryEvaluator` (gleiche Ampel wie „Heute“) plus Body Battery beim Aufwachen (< 25 Ruhetag, < 40 locker).
    Wettkämpfe ändert die App nie selbst. Jede Änderung steht mit Grund im Anpassungsverlauf.
  - Health ist optional: Die Tageswerte kommen zusammengeführt aus Garmin, Health und WHOOP; ohne Werte entfällt
    nur die Erholungsregel.
- **Export und Synchronisation** (`WorkoutExport`, `WorkoutExporterService`):
  - Garmin: über den Garmin-Connect-Kalender wie schon `GarminWorkoutService` (inoffizielle `workout-service`-
    Schnittstelle), jetzt mit Zielen je Schritt (`pace.zone`, `power.zone`, `heart.rate.zone`). Die offizielle
    „Garmin Training API“ setzt eine Partner-Freigabe durch Garmin voraus und kommt daher nicht in Frage.
    Automatischer Abgleich (abschaltbar, Standard aus) hält die nächsten 14 Tage aktuell: Fingerabdruck je
    Einheit, geänderte werden ersetzt, zu Ruhetagen gewordene gelöscht.
  - FIT-Workout-Datei (`file_id` Typ 5, `workout`, `workout_step` mit Wiederholungen und Zielen) zum Teilen;
    `FitEncoder` kann dafür jetzt Textfelder.
  - Zwift: `.zwo` (Leistung als Anteil der FTP, `IntervalsT` für Intervalle) zum Teilen. Zwift bietet keine
    öffentliche Schnittstelle zum Hochladen; die Datei kommt in `Dokumente/Zwift/Workouts/<Zwift-ID>/`.
- **Mehrbenutzer-Trennung:** Der Plan liegt unter `coach.endurancePlan` in der Datenbank des Benutzers und trägt den
  `username`; `EndurancePlan.fromJson` und `EndurancePlanStore` weisen fremde Pläne ab, `WorkoutExporterService`
  arbeitet nur mit Plänen seines Benutzers und mit dessen Garmin-Anmeldung (Schlüssel im sicheren Speicher je
  Benutzer). Kennungen der übertragenen Workouts und der Anpassungsverlauf gehören zum Plan. Folge: Eine Sicherung
  bringt den Plan nur beim gleichen Benutzernamen zurück – sonst wird neu geplant.
- **Vorschläge für Schwellen** nur im Modus Saisonplan aus `SeasonConfig` (keine Saisonwerte für andere Personen).

## 2026-11-17 – KI-Empfehlungen von einem stärkeren Modell prüfen lassen

- Auftrag des Nutzers: Die Empfehlungen im Bereich „AI“ (heute von frei verfügbaren Modellen über den Worker) sollen
  beim manuellen Export an eine externe KI (Claude, ChatGPT …) mit dem Auftrag gehen, sie zu prüfen; beim Import
  entscheidet die Person, was überschrieben wird.
- **Export:** Mit Antwortformat enthält die Datei den Abschnitt „Empfehlungen der App (bitte prüfen)“: alle offenen,
  noch gültigen Empfehlungen (höchstens 30, wichtigste zuerst) mit ID (`thema.betreff`), Herkunft (Regeln bzw. KI mit
  Modell), Priorität, Richtung und Belegen. Neue Felder im Block: `empfehlungen` (mit `id` = ersetzt diese
  Empfehlung, ohne = neu), `verwerfen` (IDs), `modell`. Gilt automatisch für alle künftigen Empfehlungen.
- **Import:** Empfehlungen werden als `origin: ki` mit dem Modellnamen aus der Antwort gespeichert (kein neuer
  Rohwert für `InsightOrigin`, damit Sicherungen mit der Swift-App lesbar bleiben); die Begründung der KI ist der
  Beleg. Vorschau je Empfehlung mit „Überschreibt: …“ bzw. „Neu“ zum Abhaken, dazu die zu verwerfenden.
- **Regeln entscheiden:** Empfehlungen der Regeln sind weder zum Überschreiben noch zum Verwerfen vorausgewählt;
  ausdrücklich angehakt werden sie trotzdem ersetzt (die Person entscheidet). Übernommene Empfehlungen ersetzen
  widersprechende KI-Empfehlungen, nie Regel-Empfehlungen ohne Haken.

## 2026-11-17 – Ausdauerplan nach den Zielen der App

- Rückmeldung des Nutzers: Beim Erstellen fehlten die Ziele und Wettkämpfe, die in der App schon gepflegt sind.
- `EnduranceGoals` (coach_core) leitet die Vorgaben ab: Wettkampf aus der Einrichtung (`UserProfile.event`, Art aus
  `EventKind`, beim Triathlon aus dem Namen), im Modus Saisonplan zusätzlich Marathon und Hauptrennen aus
  `SeasonConfig` (sonst nie – keine Saisonwerte für andere Personen); Ausdauersportarten aus dem Profil, Tage, langer
  Tag und Zeit je Woche aus dem Wochenplan; ohne Wettkampf ein Zeitraum-Plan, Schwerpunkt nach dem Hauptziel.
- Bekannte Wettkämpfe stehen beim Erstellen oben zur Auswahl (vorausgewählt der nächste), „Anderes Ziel“ bleibt.
  Der Name des Wettkampfs wird im Plan gespeichert (`eventName`). Ändert sich das Ziel in der App, zeigt die
  Übersicht „Neues Ziel …“ mit dem Weg zu einem neuen Plan; ersetzt wird nichts automatisch.

## 2026-11-17 – Rückmeldung: Fehler, geräteunabhängige Texte, Ernährung, Belastung und Übersichten

- **Fehler „Entfernen“ im Wochenplan:** Der Menüeintrag hatte den Wert `null`; Flutter wertet `null` als Abbruch
  (`onSelected` wird nicht aufgerufen). Jetzt eigene Aktionswerte; gleicher Fehler bei „Freies Training“ im Gym.
- **Veraltete Trainingstage:** Folge des obigen Fehlers (der Tag wurde nie entfernt). Zusätzlich verwirft ein neuer
  dauerhafter Wochenplan Wochenpläne und Ausnahmen ab der laufenden Woche (`PlanAdjustments.dropFrom`), weil sie sich
  auf den alten Stand bezogen – Abweichung von Swift, dort blieben sie stehen.
- **Fettabbau ohne Überschuss:** `Personalization.fitnessGoal` bildete „Muskelaufbau + Nebenziel Fettabbau“ auf
  Überschuss ab; jetzt Rekomposition wie schon bei „Kraftsteigerung + Fettabbau“. Gespeicherte Profile werden beim
  Laden korrigiert (Ernährungsziel neu berechnet).
- **Geräteunabhängige Texte:** Werte kommen aus Garmin, WHOOP oder den Gesundheitsdaten des Telefons; Texte sprechen
  von Uhr, Datenquellen bzw. Gesundheitsdaten. „Garmin“ bleibt, wo das Garmin-Konto ausdrücklich genutzt wird
  (Anmeldung, Personal API, Diagnose, Garmin-Kalender, Krafteinheiten-Abgleich, Herkunft einzelner Werte). Der
  Gesundheitsspeicher heißt unter Android „Health Connect“ (`healthStoreName`).
- **Ernährung:** Anpassungen für einzelne Tage (Refeed: kein Defizit, Plus als Kohlenhydrate; Ruhetag; ±500 kcal) und
  eigene Makros (Protein 1,2–2,4 g/kg, Fettanteil 20–35 %, ACSM 2016) – die Schutzgrenzen in `NutritionPlanner`
  (höchstens 25 % Defizit, Energieverfügbarkeit ≥ 30 kcal/kg FFM) bleiben vorrangig.
- **Realistische Hochrechnung** (`IntakeForecast`): Schnitt der letzten 14 erfassten Tage, Ausreißer auf ±40 % des
  Medians begrenzt, höchstens 1 % Abnahme bzw. 0,5 % Zunahme des Körpergewichts pro Woche (`GoalRules`), nicht über 4
  Wochen, mit Hinweis auf Wasser/Glykogen (Hall et al. 2011). Die KI darf keine eigenen Gewichtsprognosen mehr nennen
  (Worker: `GROUNDING_SYSTEM`, Chat); die Ernährungs-Auswertung setzt keinen Triathleten mehr voraus.
- **„Meine Belastung heute“** (`DailyStrainRules`): erledigte Punkte (TSS wie im Ausdauerplan) plus geplante (Ausdauerplan,
  sonst Schätzung je Sportart und Intensität des Wochenplans) gegen den üblichen Tag (CTL, mindestens 25); ohne Verlauf
  feste Stufen 40/80/120. Ampel aus derselben Erholungsbewertung wie „Jetzt dran“; „Pause“ streicht Geplantes. Auf
  „Heute“ und im Reiter Training.
- **Weniger Text im Reiter Training:** Kacheln statt Listenzeilen mit Erklärtext, Trainingszeit der letzten 8 Wochen als
  gestapeltes Balkendiagramm; Details erst beim Antippen.

## 2026-11-18 – Import von KI-Antworten nachsichtig lesen

- Rückmeldung: Ein Trainingsplan aus Claude kam nicht an. Nachgestellt mit typischen Antworten: Übungsnamen statt IDs
  („Bankdrücken (Langhantel)“, „Kniebeugen“, „Klimmzüge“) wurden entfernt und die Routine **still** verworfen; JSON mit
  Kommentaren, Kommas vor Klammern oder „“ war „ungültig“; englische Schlüssel, JSON ohne Codeblock oder ein Block auf
  einer Zeile wurden nicht gefunden; „Übernehmen“ stand unter einer langen Vorschau außer Sicht.
- `ImportJson`: Codeblöcke mit ```/~~~ (mit oder ohne Sprache), sonst ganzer Text bzw. größtes `{…}`; Kommentare,
  überzählige Kommas und typografische Anführungszeichen werden repariert; Schlüssel-Synonyme Deutsch/Englisch
  (`routines`, `exercises`, `sets`, `reps: "6-8"`, `weekly_plan`, `monday` …), Übungen als Text, Tage als Text.
- `CoachImport.resolve`: genaue ID, gleicher Name, englische Namen (Bench Press …), ohne Klammerzusatz, Wortstämme
  (Plural, Umlaut), sonst die Übung, deren Namenswörter alle vorkommen. Jede Zuordnung steht in der Vorschau
  („„Kniebeugen“ als Kniebeuge übernommen“); eine Routine ohne bekannte Übung wird gemeldet.
- Die Regeln bleiben unverändert: nur Übungen der eigenen Ausstattung, Grenzen für Sätze/Wiederholungen/Pausen, im
  Saisonplan kein Wochenplan (mit Hinweis). Neu in der App: „Aus Datei laden“, fester Knopf „Auswahl übernehmen“ und
  nach dem Übernehmen Wege zu Trainingsplänen und Wochenplan.
- Nachtrag: Pläne kommen auch als Markdown-Tabelle (.md-Datei aus Claude, ohne JSON). `MarkdownPlan` liest Tabellen
  mit Wochentagen in der ersten Spalte. Die Überschrift darüber entscheidet: „Diese Woche“ gilt nur für die laufende
  Woche (neues Feld `diese_woche`, auch im JSON). „Nächste Woche“ gilt für die nächste Woche, sonst dauerhaft.
  Fließtext und die Spalte „Hinweis“ werden zu Hinweisen. Tabellen ohne Wochentage (z. B. Verlauf je Woche) werden
  übergangen. Einheiten werden wie beim JSON erkannt, auch mehrere je Tag („Schwimmen + Kraft“). Ruhetage („Frei“,
  „Regeneration“) bleiben frei. „Krafttraining“ ohne Zusatz ist die normale Krafteinheit, nicht „Kraft leicht“.
  Ein JSON-Block hat weiter Vorrang.
- Eine Tabelle ist der ganze Plan und überschreibt den bisherigen Wochenplan: Tage, die sie nicht nennt, werden frei
  (bei „Diese Woche“ ab heute; vergangene Tage bleiben). Ein JSON-Block ändert weiterhin nur die genannten Tage, wie
  es die Export-Anleitung beschreibt; mit `"vollstaendig": true` ersetzt auch er alle Tage. Wochenpläne und Ausnahmen
  ab dieser Woche fallen wie bei jeder Änderung des dauerhaften Plans weg.

## 2026-11-18 – „Heute“ entschlackt, Sportarten, Makroziele, Produktsuche

- **Kennzahlen oben (`TodayKpis`):**
  - **Schlaf:** Schlafwert der Uhr bzw. WHOOP (grün ab 80, gelb ab 60), sonst die Dauer gegen das Schlafziel.
  - **Erholung:** WHOOP-Recovery bzw. Training Readiness (grün ab 67, gelb ab 34, wie bei WHOOP), sonst Body
    Battery beim Aufwachen, sonst nur die Tagesampel. Die Farbe ist nie besser als die Tagesampel der App
    (Regeln entscheiden).
  - **Strain 0–21:** `21 × (1 − e^(−Punkte/91))` auf den Trainings-Stress-Punkten von „Meine Belastung heute“,
    logarithmisch wie bei WHOOP. 100 Punkte (eine Stunde an der Schwelle) ≈ 14. WHOOP liefert den Tages-Strain zwar,
    er gilt aber nur für WHOOP-Daten; die eigene Skala gilt für alle Quellen gleich und auch für einzelne Einheiten.
    Farbe aus der Einordnung gegen den üblichen Tag; „hoch“ bei eingeschränkter Erholung ist rot.
- **Bereiche (`TodayDashboard`, Schlüssel `coach.todayDashboard`):**
  - Gespeichert werden die ausgeblendeten Bereiche; die Reihenfolge ist fest (Kennzahlen, Training, AI, Vorschläge …).
  - Standardmäßig aus: Morning Report, Belastungs-Detailkarte, Nach dem Training, Motivation, Hinweise.
  - Die AI-Empfehlungen lassen sich ganz ausblenden; Export und Import für externe KI bleiben in den Einstellungen.
  - Der Morning Report bleibt unter Training › Gesundheit.
- **Sportarten (`ActivityKind`):** feinere Einordnung aus Typ und Name, ohne das gespeicherte `ActivitySport` zu
  ändern (Datenformat). Bouldern, Klettern, Yoga, HIIT, Rudern, Wandern & Co. zählen als Training, auch ohne Eintrag
  im Plan; Gehen und Unbekanntes wie bisher nur, wenn geplant. Health: Klettern, Paddeln, Tanzen, Kampfsport und
  Treppensteigen haben eigene Typen. Namen werden nur am Wortanfang erkannt („Abendrunde“ ist kein Lauf).
- **Eigene Makroziele:** in Gramm oder Prozent, auf Wunsch eigene Werte für Ruhetage. Die Schutzgrenzen bleiben:
  - nicht unter dem größten erlaubten Defizit bzw. der Energieverfügbarkeit (sonst Kohlenhydrate und Fett anteilig
    angehoben);
  - ohne Gewichtsziel kein Defizit;
  - mindestens 20 % Fett;
  - ohne Gewichtsziele (Schutzeinstellung) gilt die automatische Rechnung.
  Jede Anpassung steht als Hinweis im Reiter Ernährung.
- **Produktsuche:** eigene Lebensmittel und BLS sofort beim Tippen, Open Food Facts (`de.openfoodfacts.org`,
  `cgi/search.pl`) erst nach 0,7 s Pause und ab drei Zeichen, je Suchbegriff gemerkt. Grund: Open Food Facts erlaubt
  nur wenige Suchen je Minute. Filter nach Herkunft, „Viel Protein“ (≥ 15 g/100 g) und „Kalorienarm“
  (≤ 100 kcal/100 g); Nährwerte je 100 g und je Portion. Übernommene Markenprodukte merkt sich die App wie nach einem
  Scan.

## 2026-11-18 – Erfassen mit Suche zuerst

- Rückmeldung mit Screenshot einer anderen App: Die Lebensmittelsuche soll die Startansicht beim Erfassen sein.
  Umgesetzt als eigene Gestaltung, keine Nachbildung:
  - „+“ im Reiter Ernährung öffnet die Suche; Scannen, KI (Foto/Text), Nur kcal und Manuell sind Reiter darüber.
  - Ohne Suchbegriff: „Vorschläge · Mahlzeit“ (`ProductSearch.picks`) und „Zuletzt verwendet“.
  - Jede Zeile hat eine Kurzzeile mit kcal, P, K, F und der Menge.
  - „+“ legt mit der üblichen Menge in den Korb; Antippen öffnet die Mengenwahl.
  - Unten Korb mit Summe, Suchfeld und „Eintragen (n)“; oben Mahlzeit und Tageskalorien einschließlich Korb.
- **Vorschläge:** einzelne Lebensmittel, die zur gewählten Mahlzeit in den letzten 60 Tagen am häufigsten gegessen
  wurden, mit der zuletzt gegessenen Menge; aufgefüllt mit dem Häufigsten der anderen Mahlzeiten. Wasser zählt nicht.
- **Übliche Menge für „+“:** bei eigenen Lebensmitteln die zuletzt gegessene Menge, bei Markenprodukten die
  Packungsportion, sonst 100 g.
- **Eintragen:** direkt als Mahlzeit, mit „Rückgängig“ wie bei der Schnell-Leiste, ohne den Editor.
- **Symbole:** nach Art statt Emojis (Getränk, eiweißreich, fettreich, leicht, kohlenhydratreich). Die
  KI-Erfassung bleibt unverändert erreichbar.

## 2026-11-18 – „Clean Liquid Design“ (löst „Design wie die Swift-App“ ab)

- Auftrag des Nutzers: die ganze App durchgängig in einem cleanen Liquid Design (Glasflächen wie iOS/visionOS,
  weiche Radien, fließende Bewegung). Das ersetzt die Entscheidung vom 16.11.2026, das SwiftUI-Standardaussehen
  nachzubilden. Funktionen, Texte, Abläufe und Datenformate bleiben unverändert – es ändert sich nur die Darstellung.
- Zentral in `lib/ui/liquid.dart` (Werte und Bausteine) und `AppTheme` (Material-Theme mit `LiquidTheme` als
  Theme-Erweiterung), damit alle Seiten über die gemeinsamen Bausteine umgestellt werden statt einzeln:
  - Hintergrund: ruhiger Verlauf mit vier weichen Lichtflecken (`LiquidBackground`), hell und dunkel. Seiten sind
    durchsichtig; den Hintergrund malt der Seitenübergang (`LiquidPageTransitionsBuilder`, sonst der native von iOS)
    und als Grundschicht `MaterialApp.builder`.
  - Glas: `LiquidSurface`/`LiquidCard` – transluzente Füllung, Hintergrund-Unschärfe (`BackdropFilter.grouped` in
    einer `BackdropGroup` je Seite, damit lange Listen nicht für jede Karte neu lesen), 1-px-Lichtkante als Verlauf,
    sehr weicher Umgebungsschatten. „Kontrast erhöhen“ macht das Glas deckend. `FormSection` (über 500 Abschnitte)
    und das Karten-Theme nutzen es, so wirkt jede Seite gleich.
  - Radien 24 (Karten), 14 (innere Flächen), 28 (Sheets, Dialoge), Pillen für Knöpfe, Marken, Segmente und die
    Tab-Auswahl.
  - Status bleibt deterministisch und gleich eingeordnet (Ampel, Strain-Stufen, Makros); die Farben erscheinen als
    leuchtende Verläufe in Ringen (`ProgressRing`, Bogenverlauf mit Glühen), Balken (`StrainBar`,
    `LiquidProgressBar`) und Symbolen.
  - Bewegung: Federkurve aus einer echten Federsimulation (`LiquidSpringCurve`); Ringe und Balken füllen sich, Module
    unter „Heute“ erscheinen nacheinander, die Auswahl der Tab-Leiste gleitet. Bei „Bewegung reduzieren“ entfällt
    alles (`LiquidMotion.of`). Keine endlos laufenden Animationen (Akku, Tests mit `pumpAndSettle`).
  - Berührung: Karten, Ringe und Reiter sinken leicht ein und federn zurück (`LiquidPressable`, fängt keine Gesten
    ab), Knöpfe leuchten beim Drücken auf, gefüllte Knöpfe haben einen Glanz.
  - Tab-Leiste: schwebende Glas-Kapsel (`LiquidTabBar`) statt `CupertinoTabBar`, gleiche vier Reiter und Abzeichen.
- Schrift bleibt die des Systems (SF Pro auf dem iPhone, Roboto unter Android); keine gebündelte Schrift (Größe,
  Lizenzpflege). Kennzahlen mit gleich breiten Ziffern und engerer Laufweite (`LiquidText.kpi`), Labels dezent.
- Neu: Vorschau der Live-Aktivität unter Einstellungen › Sperrbildschirm (`LiveActivityPreview`, Beispielwerte je
  gewählter Ansicht). Die echten Widgets und Live-Aktivitäten bleiben nativ (Migrationsplan 4.2) und sind nicht Teil
  dieser Umstellung.

## 2026-11-19 – Daily Strain läuft über den Tag mit; Markenprodukte in der Schnellsuche

**Daily Strain (Ring „Strain“ unter „Heute“, „Meine Belastung heute“ unter „Heute“ und „Training“)**

- Ursache: Beide Seiten luden ihre Daten nur beim Öffnen, um Mitternacht und wenn sich `AppModel.lastSync` änderte.
  `lastSync` ist der Zeitpunkt des letzten **Garmin**-Abrufs. Abrufe nur von WHOOP oder Apple Health / Health
  Connect, nachgetragene Aktivitäten und gesicherte Gym-Einheiten änderten ihn nicht – der Wert blieb auf dem Stand
  vom Morgen. Blieb die App offen, wurde außerdem nicht weiter abgerufen.
- Jetzt: `trainingDataChangesProvider` meldet jede Änderung der Tabellen für Tageswerte, Aktivitäten und
  Gym-Einheiten (drift `tableUpdates`), gleich welche Quelle schreibt. „Heute“ und „Training“ laden dann neu
  (`TrainingDataReload`, 0,6 s nach der letzten Änderung, damit ein Abruf mit vielen Zeilen nur einmal neu lädt).
  Gerechnet wird bei jedem Neuladen frisch; es gibt keinen Zwischenspeicher für den Wert.
- Abruf: wie bisher beim Start, beim Zurückkehren in die App und per „Ziehen zum Aktualisieren“; neu zusätzlich alle
  15 min, solange die App im Vordergrund ist (`RootShell`, über `syncIfDue` mit Mindestabstand und Wartezeit nach
  Fehlern). Im Hintergrund bleibt es beim Hintergrundabruf des Systems.
- Datenquellen (unverändert, `DailyStrainRules.compute`): erledigt = Belastungspunkte der heutigen Aktivitäten aus
  allen Quellen (Garmin, WHOOP, Health, nachgetragen; Doppelte einmal) aus Leistung, Tempo bzw. Puls, sonst aus Dauer
  und Sportart (`TrainingLoad`), dazu abgeschlossene Gym-Einheiten der App ohne Uhr-Aufzeichnung (35 Punkte je
  Stunde). Geplant = offene Einheiten aus Ausdauerplan bzw. Wochenplan. Üblicher Tag und Ermüdung aus dem Verlauf
  (42 bzw. 7 Tage); Erholungsampel aus den Tageswerten. Strain 0–21 = `TodayKpis.strainOf` der erledigten Punkte.

**Lebensmittelsuche**

- Ursache: Die Lupe im Reiter Ernährung (Schnellsuche) durchsuchte nur eigene Lebensmittel, frühere Mahlzeiten und
  den BLS – keine Produktdatenbank. „Nutella“ & Co. gab es nur unter „+“ › Suchen.
- Jetzt zeigt die Schnellsuche darunter „Markenprodukte“ aus Open Food Facts (`BrandProductResults`, ab drei
  Zeichen, nach 0,7 s Tipp-Pause) mit kcal, Protein, Kohlenhydraten und Fett je Portion bzw. 100 g und je 100 g.
  „+“ trägt mit der Packungsportion (sonst 100 g) ein, Antippen öffnet den Entwurf. Eingetragene Produkte merkt sich
  die App als eigenes Lebensmittel (stehen beim nächsten Mal oben, ohne Netz).
- Suche robuster (`OpenFoodFactsClient.search`): zuerst die Volltextsuche „Search-a-licious“
  (`search.openfoodfacts.org/search`), bei Fehler oder ohne Treffer die klassische `cgi/search.pl`. Bisher ergab eine
  Fehlerseite (HTML, 5xx) still „Keine Markenprodukte gefunden“ – jetzt eine Meldung mit „Erneut“. Ergebnisse je
  Suchbegriff gemerkt (Sitzung, höchstens 40), Fehler nicht. `brands` als Liste (Search-a-licious) wird gelesen.

## 2026-11-20 – Strain wie bei WHOOP (Puls über den ganzen Tag)

- Wunsch des Nutzers: Strain soll wie bei WHOOP entstehen. Bisher zählten nur Trainings (Belastungspunkte →
  0–21); ohne aufgezeichnetes Training stand der Ring auf 0,0, Alltagsbewegung zählte nie.
- Reihenfolge der Quellen (neue Datenart `DataKind.strain`, einstellbar unter Datenquellen; Standard WHOOP, Garmin,
  Apple Health / Health Connect):
  1. **WHOOP verbunden:** der Tages-Strain des WHOOP-Zyklus (`WhoopCycle.strain` → `DailyMetrics.dayStrain`), also
     genau der Wert der WHOOP-App.
  2. **Pulsverlauf:** Garmin `dailyHeartRate` (alle 2 min, gestern und heute bei jedem Abruf) bzw. Herzfrequenz aus
     Apple Health / Health Connect (in 2-Minuten-Fenster gemittelt) → `DailyMetrics.heartRateCurve`, kompakt als
     `[Minute, Puls, …]` gespeichert. Daraus `HeartRateStrain.compute`.
  3. **Ohne Pulsverlauf:** wie bisher aus den Trainings (`DailyStrainRules`, Belastungspunkte).
- Berechnung (`HeartRateStrain`): Anteil an der Herzfrequenzreserve je Minute, Ruhepuls des Tages (sonst 60),
  HFmax aus den Einstellungen, sonst höchster Lauf-/Radpuls der letzten 12 Monate, sonst 208 − 0,7 × Alter (Garmin-
  Profil), sonst 190 – nie unter dem heute gemessenen Höchstwert. Zonen wie bei WHOOP (50–60 … 90–100 % HRR) mit
  Gewicht 1–5 (Edwards), Alltagsbewegung 30–50 % mit 0,1, darunter 0. Lücken über 10 min zählen nicht (Uhr
  abgelegt). Skala: Strain = 21 × (1 − e^(−gewichtete Minuten / 170)) – wächst anfangs schnell und wird nach oben
  immer schwerer zu steigern.
- WHOOP veröffentlicht seine Formel nicht. Die Skala ist an WHOOPs Einordnung kalibriert (leicht 0–9, mittel 10–13,
  hoch 14–17, all out 18–21) und getestet: ruhiger Tag ≈ 4, dazu 1 h locker ≈ 13, 1 h zügig ≈ 15, 1 h Intervalle
  ≈ 17, Marathon ≥ 20. Abweichungen zur WHOOP-App sind möglich; mit WHOOP gilt dessen Wert.
- Ring „Strain“: gemessener Wert, Beschriftung mit der Quelle („WHOOP“, „Puls ganztags“); noch Geplantes hell
  obendrauf (Belastungspunkte × 2,5 als gewichtete Minuten). Antippen zeigt Ruhepuls, HFmax und Minuten je Zone.
  Ampel, „Meine Belastung heute“ und der übliche Tag rechnen weiter mit den Trainings (Vergleich mit dem Verlauf).

## 2026-11-20 – Prüfung der Ernährungsrechnung (Ziele und Ist-Werte)

Auftrag des Nutzers: Grundumsatz, Bedarf, Ziel-Anpassung, Makros, Mikros und die Summe der Lebensmittel prüfen. Die
Rechnung bleibt in `NutritionPlanner` (Port von Swift, kein neuer „Service“-Name, damit Swift-Tests und Bezeichner
zuordenbar bleiben); die Tagessumme läuft neu über `FoodAggregation`. Abweichungen von Swift:

- **Training doppelt gezählt (Fehler):** Netto-kcal einer Aktivität = Uhr-kcal − Grundumsatz/1440 × Minuten. Der PAL
  enthält für diese Minuten aber schon den Alltag (Grundumsatz × PAL). Jetzt wird Grundumsatz × PAL abgezogen; bei
  geplanten Einheiten MET × kg × h − Grundumsatz × PAL / 24 × h statt (MET − 1) × kg × h. Beispiel 80 kg, PAL 1,4,
  60 min Lauf mit 700 kcal: 596 statt 626 kcal Training.
- **Aufbauen ohne Überschuss an Trainingstagen (Fehler):** Der Tagestyp-Faktor „fuel for the work“ (an harten Tagen
  0) galt auch für Überschüsse – an harten Tagen gab es keinen, an moderaten nur die Hälfte. Er gilt jetzt nur für
  Defizite. Der Überschuss ist ein fester Betrag: 10 % des Bedarfs ohne Sport (80-kg-Mann ≈ 250 kcal, 62-kg-Frau
  ≈ 190 kcal) bzw. aus dem Wochentempo (höchstens 15 % des Bedarfs ohne Sport), an jedem Tag gleich.
- **Untergrenze unter dem Grundumsatz (Fehler):** Die Untergrenze war 30 kcal/kg fettfreie Masse + Training. Bei
  niedrigem PAL und viel Körperfett lag sie unter dem Grundumsatz (Frau 62 kg, 32 % Fett, PAL 1,2: 1265 < 1347 kcal).
  Jetzt gilt das Höhere von beiden, nie über dem Bedarf.
- **Abnehmen ohne Defizit am Ruhetag (Fehler):** Bei kleinen, wenig aktiven Personen fraßen 2,2 g/kg Protein, 3 g/kg
  Kohlenhydrate und 20 % Fett das ganze Defizit (Ziel = Bedarf). Am Ruhetag im Defizit dürfen Kohlenhydrate jetzt auf
  2 g/kg sinken, mindestens 130 g (Glukosebedarf des Gehirns, IOM 2005). An Trainingstagen bleiben die Spannen nach
  Thomas et al. 2016.
- **kcal ≠ Summe der Makros (Ungenauigkeit):** kcal und Gramm wurden getrennt gerundet (bis 8 kcal Abweichung). Jetzt
  sind die kcal genau 4 × P + 4 × KH + 9 × F der angezeigten ganzen Gramm; die Kohlenhydrate nehmen den Rest auf
  (abgerundet, höchstens 4 kcal unter dem Ziel, nie darüber).
- **Fehlende Mikros als 0 (Fehler in der Anzeige):** „Alle Nährstoffe“ zeigte fehlende Werte als 0 – ein Riegel aus
  Open Food Facts ohne Eisenangabe sah wie ein Mangel aus. `FoodAggregation.of` zählt die Lücken je Nährstoff: „–“
  und „Keine Angabe in den Einträgen“, wenn niemand einen Wert hat, „≥ x“ und „n von m Einträgen ohne Angabe“ bei
  Lücken. Flüssigkeit in der Tagessumme wie im Wasser-Ring (Getränke ohne Wasserwert mit ihrer Menge).
- **Einheiten fremder Quellen (Absicherung):** `NutrientPlausibility.per100g` verwirft für Open Food Facts,
  Etikett-Foto und KI-Schätzung, was physikalisch nicht geht: über 900 kcal oder über 100 g eines Stoffs je 100 g
  (typisch: mg ins Gramm-Feld getippt, Faktor 1.000), mehr Zucker als Kohlenhydrate, mehr gesättigte Fette als Fett.
  Open Food Facts: Natrium aus Salz (÷ 2,5), wenn nur Salz angegeben ist.
- **Aktivitätsfaktor:** Hinweis in den Einstellungen, dass er nur Alltag und Beruf meint (1,4 / 1,6 / 1,8) – das
  Training rechnet die App selbst dazu.

Geprüft und unverändert (plausibel): Mifflin-St Jeor in kg/cm/Jahren; Defizit −15 % (Abnehmen) bzw. −5 %
(Umformen), höchstens 25 %; Protein 1,8–2,2 g/kg (ab BMI 30 auf das Referenzgewicht); Fett mindestens 20 % der
Energie (ACSM 2016, bei −15 % etwa 0,6 g/kg); Mikro-Referenzwerte der DGE in den Einheiten von `Nutrient` (mg/µg,
Vitamin D 20 µg = 800 IE); Ballaststoffe fest 30 g (DGE-Richtwert, nicht je 1.000 kcal, damit lange Trainingstage
keine 50 g verlangen); Flüssigkeit 35 ml/kg + 10 ml je Minute Ausdauer; Umrechnung je 100 g → Menge, Portionen,
Packungsportion, Rezepte je 100 g des fertigen Gerichts; Open Food Facts g → mg (× 1.000) bzw. µg (× 1.000.000);
Tagessumme wird bei jeder Änderung aus den gespeicherten Mahlzeiten neu gebildet (Bearbeiten, Löschen).

Beispiel (Mann 80 kg, 180 cm, 30 J., PAL 1,4; Grundumsatz 1780 kcal):

| Tag | Ziel | Bedarf | kcal | Protein | KH | Fett |
|---|---|---|---|---|---|---|
| Ruhetag | Abnehmen | 2492 | 2118 (−374) | 176 | 241 | 50 |
| Ruhetag | Halten | 2492 | 2489 | 144 | 260 | 97 |
| Ruhetag | Aufbauen | 2492 | 2739 (+247) | 160 | 284 | 107 |
| Lauf 60 min (700 kcal) | Abnehmen | 3088 | 2880 (−208) | 176 | 400 | 64 |
| Lauf 60 min (700 kcal) | Halten | 3088 | 3085 | 144 | 472 | 69 |
| Lauf 60 min (700 kcal) | Aufbauen | 3088 | 3334 (+246) | 160 | 480 | 86 |
| Rad 120 min (1500 kcal) | Abnehmen | 3784 | 3784 (kein Defizit am harten Tag) | 176 | 581 | 84 |
| Rad 120 min (1500 kcal) | Aufbauen | 3784 | 4033 (+249, vorher +0) | 160 | 639 | 93 |

Tests: `packages/coach_core/test/nutrition_audit_test.dart` (alle Ziele × Tagestypen × Mann/Frau, Makrosumme,
Untergrenzen, Mikros, Skalierung, Einheiten, Lücken, Tagessumme).

## 2026-11-20 – Ernährungsrechnung, zweite Runde

Auftrag des Nutzers: weiter verbessern, Mikros nachrangig. Ergänzend zur ersten Runde:

- **Verbrauchsabgleich mit falschem Formel-Bedarf (Fehler):** „Gemessener Verbrauch vs. Formel“ verglich mit dem
  kcal-Ziel eines Tages mit Ziel „Halten“. Mit eigenen Makros in Gramm ist das die selbst gewählte Zahl, nicht der
  Bedarf – der Vorschlag zur Anpassung war dann falsch. Neu: `NutritionTargets.maintenanceKilocalories`
  (Grundumsatz × PAL + Training netto, ohne Ziel, Anpassungen und eigene Makros) als Vergleichswert.
- **KI-Tagesauswertung bekam 0 für fehlende Werte (Fehler):** Unbekannte Nährstoffe gehen jetzt als `null`
  („unbekannt“), Summen mit Lücken mit der Zahl der Einträge ohne Angabe („mindestens …“) an den Worker; der Prompt
  sagt, dass beides kein Mangel ist. Kleine Werte mit einer Nachkommastelle (2,4 µg statt 2 µg).
- **Lückenliste für Rezepte (Fehler):** `RecipePlanner.gaps` zählte fehlende Werte als 0 und meldete z. B.
  „Eisen 20 %“, wenn Produkte keine Eisenangabe hatten. Jetzt zählen nur Tage mit bekanntem Wert (mindestens drei),
  und `FoodIntake.completeTotals` lässt Nährstoffe weg, deren Einträge ohne Angabe mehr als 10 % der Energie
  ausmachen. Reines Wasser zählt bei Lücken nicht mit.
- **Budget-Karte:** Mit Einträgen ohne Angabe heißt es „noch höchstens 62 g“ bzw. „mind. 18 g drüber“.
- **Fett mindestens 0,7 g/kg** (Referenzgewicht) zusätzlich zu 20 % der Energie, auch bei eigenen Makros (mit
  Hinweis). Vorher lag Fett bei −15 % am Ruhetag bei 0,58–0,63 g/kg. Die Kohlenhydrate geben dafür nach (am
  Ruhetag im Defizit bis 2 g/kg, mindestens 130 g).
- **Eisen:** Frauen ab 51 Jahren 14 mg (DGE/ÖGE 2024: nach der Menopause), sonst 16 mg; Männer 11 mg.
- **Natrium als Richtwert:** 1500 mg plus Schweißverlust (500 mg je Stunde Ausdauer, 250 mg je Stunde anderes
  Training, auf 50 mg gerundet). Keine Obergrenze mehr (vorher rot ab 1500 mg – irreführend für Ausdauersport),
  in der Anzeige ohne Ampelfarbe, für die KI „(Richtwert)“.

Bewusst nicht geändert: eine Prüfung auf „mögliche, aber unwahrscheinliche“ Mikrowerte je 100 g (z. B. Vitamin D in
mg statt µg). Nahrungsergänzungen haben je 100 g echte Werte in dieser Höhe; eine Grenze würde sie verwerfen.
Wasser- und Natriumzuschlag zählen nur aufgezeichnetes Training, nicht geplantes (wie bisher beim Wasser).

Tests: `nutrition_audit_test.dart` (Gruppen „Auswertungen über Tage“, Natrium, Eisen), Widget-Test „Nur Kalorien:
Makros und Mikros ohne Angabe zeigen keinen Mangel“, Worker `nutrition.test.ts`.

## 2026-11-21 – Routenplaner (OpenStreetMap) und optionale Gebiete

Auftrag des Nutzers: Routenplaner für Laufen und Radfahren auf OSM-Basis mit Rundweg, Strecke zum Ziel bzw. in eine
Richtung, Wunschdistanz und Höhenmetern, 2–3 Vorschlägen, Höhenprofil, Übernahme in eine Einheit, GPX/FIT-Export
und einem abschaltbaren Gebiete-Modul (Prinzip von Territory-Apps). Neu in AIronLudi, keine Swift-Vorlage.

- **Router ohne Schlüssel, direkt aus der App:** Valhalla auf dem Server der FOSSGIS (`valhalla1.openstreetmap.de`,
  `/route` und `/height`), bei Störung BRouter (`brouter.de`, Höhen in der Antwort). Beide sind kostenlos und
  brauchen keinen API-Key; daher kein Umweg über den Worker (die Regel „Keys nur im Worker“ betrifft hier nichts).
  OpenRouteService/GraphHopper bräuchten einen Schlüssel – sollte das nötig werden, gehört der Aufruf in den Worker.
  Rate-Limit: höchstens etwa eine Anfrage je Sekunde je Dienst (`RateGate`), `Retry-After` bei 429, gestörte Router
  werden einige Minuten übersprungen, gleiche Anfragen kommen aus dem Zwischenspeicher. „Kein Weg“ (z. B. Wegpunkt im
  See) führt nicht zum Ausweichen, sondern zu einem gedrehten Wegpunkt.
- **Regeln entscheiden, Router routet:** Wegpunkte (Kreis mit leicht unregelmäßigen Punkten für Rundwege, Ellipse
  für den Umweg zum Ziel, Endpunkt in der Himmelsrichtung) werden deterministisch aus einem Startwert erzeugt
  („Neu würfeln“ = anderer Startwert). Nach jeder Antwort wird die Größe proportional zur Abweichung nachgeführt,
  höchstens drei Anfragen je Variante; Toleranz ±7 %. Bewertung (`RouteScore`): Distanz, Höhenvorgabe (beim
  Höhenmeter-Fokus doppelt) und doppelt gelaufene Abschnitte. Wegbevorzugung über die Valhalla-Kosten
  (`pedestrian` mit `use_tracks`/`walkway_factor`, `bicycle` mit `bicycle_type` Road/Cross/Mountain, `use_roads`,
  `avoid_bad_surfaces`, `use_hills` aus der Höhenvorgabe je km).
- **Dauer:** Laufen mit lockerer Pace (Schwellen-Pace × 1,25, sonst 6:00 /km) und 8 m Flachstrecke je Höhenmeter
  (Naismith/Scarf); Rad 25 km/h (Rennrad) bzw. 19 km/h (Gravel) plus halbe Steigzeit bei 700 bzw. 550 hm/h.
- **Höhen:** Anstieg mit 3 m Hysterese gegen Rauschen; Höhen für höchstens 400 Stützpunkte, dazwischen interpoliert.
- **Speicher strikt je Benutzer:** `coach.routes`, `coach.exploration` und `coach.routePlanner` in der Datenbank des
  Benutzers (wie alle `coach.*`-Schlüssel in der Sicherung). Routen und Erkundung tragen zusätzlich den `username`;
  ein Stand eines anderen Benutzers wird weder angezeigt noch überschrieben (wie `coach.endurancePlan`).
- **Gebiete:** standardmäßig aus. Raster aus OSM-Kacheln der Zoomstufe 17 (in Mitteleuropa etwa 190 × 190 m).
  Eine Runde gilt als geschlossen bei höchstens 150 m (bzw. 3 % der Länge) zwischen Start und Ende, mindestens
  1 km Länge und mindestens 2 ha Fläche (kein „hin und zurück“); eroberte Fläche = Kacheln mit Mittelpunkt im
  Gebiet (Überschneidungen zählen einmal). Quellen sind die zwischengespeicherten FIT-Dateien der Aktivitäten (keine
  zusätzlichen Downloads); jede Aktivität zählt einmal.
- **FIT-Kurs:** Dateityp 6 (`course`) mit Runde, Start/Stopp und Punkten (Halbkreise, Strecke, Höhe); Zeitstempel
  aus der geschätzten Dauer. Dafür neu `FitBaseType.sint32`.
- **Standort:** `geolocator`, nur im Vordergrund und nur auf Antippen; ohne Freigabe bleibt der Pin auf der Karte.
- **Kartenkacheln:** wie die bestehende Streckenkarte `tile.openstreetmap.org` (Tile Usage Policy: geringe Nutzung,
  Quellenangabe). Bei wachsender Nutzung auf einen eigenen bzw. kommerziellen Kachel-Anbieter umstellen.

Tests: `packages/coach_core/test/routes_test.dart` (Geometrie, Wegpunkte, Router-Formate, Planer mit Test-Router,
Export, Gebiete), `test/services/routing_service_test.dart` (Ausweichen, Rate-Limit, Benutzer-Trennung),
`test/features/route_planner_screen_test.dart` (Ablauf vom Reiter Training bis zur Übernahme und Gebieten).

## 2026-11-22 – Routenplaner: Ansichtsmodus, Wegearten, ±2,5 %, Richtungspfeile, frei planen

Auftrag des Nutzers: Fehler „Antippen beim Zoomen löscht die Route“ beheben, Umgebung wählbar (Wald, Wasser,
Straße, Mix), Distanz enger einhalten, Richtungspfeile, Modus „Frei planen / zeichnen“.

- **Ansichts- und Bearbeitungsmodus:** Sobald Vorschläge vorliegen, verschiebt ein einfaches Antippen der Karte keine
  Punkte mehr (auch der erste Tipp eines Doppeltipps zum Zoomen löste bisher `onTap` aus). Punkte setzen dann nur
  **langes Drücken**, **„Startpunkt ändern“** (der nächste Tipp setzt den Punkt) oder **Planer zurücksetzen**.
- **Wegearten (`RoutePreference`):** Mehrfachauswahl Wald & Natur, Am Wasser, Straße & Asphalt; keine Auswahl =
  ausgewogener Mix. Natur und Asphalt schließen sich aus. Umgesetzt in zwei Stufen:
  1. **Router-Gewichtung:** Valhalla `pedestrian` (`use_tracks`, `walkway_factor`, `sidewalk_factor`,
     `use_living_streets`) bzw. `bicycle` (`bicycle_type`, `use_roads`, `avoid_bad_surfaces`); BRouter-Profile
     (`mtb`, `gravel`, `fastbike-lowtraffic`, `trekking-noferries`, `trekking`, `shortest`; ursprünglich `mtb-zossebart`, das es auf brouter.de nicht gibt – siehe Echttest 2026-11-22).
  2. **Wegpunkte auf passende Wege (Overpass):** Valhalla kennt kein „nah am Wasser“. Daher sucht der Planer über die
     Overpass-API (`overpass-api.de`, ohne Schlüssel, höchstens eine Anfrage je 2 s, Ergebnisse zwischengespeichert)
     Wege der Art im Umkreis – Pfade/Tracks/Fuß- und Radwege höchstens 40 m neben `waterway=canal|river` bzw.
     `natural=water`, unbefestigte `highway=path|track|bridleway` und `leisure=park`, beim Rad mit Asphalt
     `highway=cycleway` – und zieht die Zwischenpunkte auf den nächsten solchen Weg (höchstens 45 % des
     Schleifenradius bzw. 12 % der Strecke). Der Anteil der Strecke in 150 m Nähe solcher Wege fließt leicht in die
     Bewertung ein und wird angezeigt („ca. 62 % Am Wasser“). Fällt Overpass aus, routet der Planer nur mit der
     Gewichtung. **„Am Wasser“ heißt entlang, nie durch:** Als Anziehungspunkte dienen Knoten *auf* den Wegen
  (`node(w)`, auf 80 m ausgedünnt), nicht der Mittelpunkt ihres umgebenden Rechtecks – der läge bei einem Uferweg in
  einer Flussbiegung im Wasser. Fähren sind bei Valhalla abgewertet (`use_ferry` 0); meldet die Antwort trotzdem
  `has_ferry` bzw. enthält eine BRouter-Strecke `route=ferry`, wird sie verworfen und mit gedrehtem Wegpunkt neu
  geplant. Brücken bleiben erlaubt. Waldflächen als Polygone (`landuse=forest`, `natural=wood`) werden nicht abgefragt, weil
     `map_to_area` auf dem öffentlichen Server zu langsam ist; Wald- und Forstwege sind fast immer `track`/`path`.
- **Distanz ±2,5 %** (vorher ±7 %): bis zu sechs Anfragen je Variante; nach der ersten Antwort proportional, sobald
  eine zu kurze und eine zu lange Antwort vorliegen, per Sekantenverfahren dazwischen. Offene Ziele (Richtung) werden
  bewusst etwas zu lang geplant und **exakt** auf die Wunschdistanz gekürzt. Strecken zum festen Ziel, deren
  Luftlinie schon länger ist, bleiben unverkürzbar (Hinweis in der Anzeige).
- **Richtungspfeile:** etwa alle 90 Bildpunkte (zoomabhängig, höchstens 80) auf der gewählten Route, gedreht nach der
  Fahrtrichtung des Abschnitts; die Karte dreht sich nicht, daher genügt die Richtung über Grund.
- **Frei planen:** eigener Bildschirm, umschaltbar mit „Automatisch“. Werkzeuge *Punkte* (Antippen, Doppeltipp-Zoom
  aus, damit kein Punkt doppelt entsteht) und *Zeichnen* (Karte steht still; der Strich wird vereinfacht und mit
  höchstens 16 Wegpunkten geroutet). Jeder Abschnitt wird mit Sportart und Wegearten auf OSM-Wege gelegt, Höhen über
  Valhalla `/height`. Rückgängig entfernt den letzten Abschnitt, „Rundweg schließen“ routet zum Start. Gespeichert
  als `RouteShape.drawn` mit `username` wie alle Routen.

Tests: `routes_test.dart` (Gruppen „Wegarten, Pfeile, Zeichnen“ und „Planer mit Wegarten und exakter Distanz“,
u. a. nichtlinearer Test-Router auf ±2,5 %), `routing_service_test.dart` (Wegarten an beide Router, Overpass),
`route_planner_screen_test.dart` (Ansichtsmodus beim Antippen, Wegarten, frei planen bis zum Speichern).

## 2026-11-22 – Routenplaner: Start und Ziel per Adresszeile

Auftrag des Nutzers: Start und Ziel individuell als Adresse eingeben.

- **Dienste ohne Schlüssel:** Photon (`photon.komoot.io`, OSM-Daten) für Vorschläge beim Tippen – erst nach 450 ms
  Pause und ab drei Zeichen, höchstens eine Anfrage je 600 ms, nach Nähe sortiert (Start bzw. Kartenmitte).
  Nominatim (`nominatim.openstreetmap.org`) nur bei ausdrücklicher Suche (Eingabetaste) und nur, wenn Photon nichts
  liefert oder ausfällt: Die Nutzungsregeln der OSM Foundation verbieten Vorschläge beim Tippen und erlauben höchstens
  eine Anfrage je Sekunde. Ergebnisse werden zwischengespeichert; Koordinaten („52.52, 13.40“) gehen ohne Anfrage.
- **Ausdrückliche Eingabe:** Eine gewählte Adresse setzt den Punkt auch über vorhandenen Vorschlägen (wie langes
  Drücken) und verwirft sie; ein Pin oder der Standort leert das Adressfeld wieder.
- **Frei planen:** Lupe in der Leiste – ohne Start wird die Adresse zum Start, sonst wird die Route auf Wegen bis zu
  ihr verlängert.

Tests: `routes_test.dart` (Gruppe „Adresssuche“: Photon, Nominatim, Koordinaten), `routing_service_test.dart`
(Photon zuerst, Nominatim nur ausdrücklich, Zwischenspeicher), `route_planner_screen_test.dart` (Start mit
Vorschlägen, Ziel per Eingabetaste, Planen).

## 2026-11-22 – Routenplaner: Vollbild-Karte, Favoriten, „Gravel“, Spazieren

Auftrag des Nutzers: Karte beim Antippen im Vollbild, Orte als Favoriten, „Gravel“ statt „Gravel/Allround“,
Disziplin „Spazieren“ (Gassi mit dem Hund).

- **Antippen = Vollbild, langes Drücken = Punkt.** Damit ändert sich die Belegung aus #96: Ein Tipp auf die kleine
  Karte setzt keinen Punkt mehr, sondern öffnet `FullscreenRouteMap` (Vorschläge mit Pfeilen, Auswahl unten, langes
  Drücken setzt den Punkt und plant neu). Punkte setzen weiterhin: langes Drücken, Adresszeile, Standort und
  „Startpunkt ändern“ (danach setzt ein Tipp den Punkt). Die Detailseite öffnet ihre Karte ebenso im Vollbild. Beim
  freien Planen bleibt Tippen = Wegpunkt, die Karte füllt dort ohnehin den Bildschirm.
- **Favoriten (`coach.favoritePlaces`)** mit `username` wie Routen; ein fremder Stand wird weder angezeigt noch
  überschrieben. Speichern über den Stern in der Adresszeile (bei gesetztem Start bzw. Ziel, mit Namen), anzeigen beim
  Antippen der Adresszeile (leer: alle, sonst passende), verwalten unter *Routen › Favorisierte Orte*. Ein Favorit
  höchstens 30 m neben einem anderen ersetzt diesen, höchstens 40 Favoriten.
- **Spazieren als eigene Disziplin** statt über „Laufen“: Das Wegenetz ist dasselbe (Fußwege), aber Dauer (4,5 km/h,
  600 hm je Stunde statt Lauf-Pace), Grenzen (30 km, 1000 hm) und Wegwahl unterscheiden sich – ruhige Fußwege, Parks
  und Wohnstraßen, sanfte Steigungen (`use_hills` 0,2, `walkway_factor` 0,7, `use_living_streets` 0,9). Export als
  `walking` (GPX) bzw. Sportart 11 (FIT). Spaziergänge haben keine Einheiten im Ausdauerplan; „In Einheit übernehmen“
  bietet daher nur Tage an.
- **„Gravel“:** nur die Bezeichnung; der gespeicherte Rohwert bleibt `gravel`.

## 2026-11-22 – Routenplaner: Archiv, Kilometermarken, An Uhr senden

Auftrag des Nutzers: abgeschlossene, vorab geplante Routen im Archiv; Kilometermarken auf allen Routen; Frage, ob
sich Routen an die Uhr übertragen lassen.

- **Archiv:** Eine Route mit geplantem Tag gilt als abgeschlossen, sobald an diesem Tag eine Aktivität mit passender
  Sportart (Laufen, Rad, Gehen/Wandern für Spazieren) und 50–150 % der geplanten Distanz vorliegt (ohne Distanz
  genügt die Sportart; je Aktivität höchstens eine Route). Geprüft beim Öffnen von *Routen* und bei jedem Neuladen
  von *Training*. Von Hand: „Als erledigt markieren“ bzw. zurück in die Planung. Abgeschlossene Routen verschwinden
  aus „Route für heute“ und der offenen Liste, stehen im Archiv (`completedAt`, `activityID` in `coach.routes`) und
  zählen getrennt (60 offene, 200 im Archiv).
- **Kilometermarken:** auf der gewählten Route jeder Karte (Planer, Vollbild, Detail, frei planen), mindestens 56 px
  auseinander – sonst alle 2, 5, 10, 20 bzw. 50 km. Keine Marke direkt vor dem Ziel.
- **An Uhr senden:** über das Teilen-Menü an die App des Herstellers, mit kurzer Anleitung je Marke (Garmin als
  FIT-Kurs, alle anderen als GPX). Eine **direkte Übertragung zu Garmin** ginge über den inoffiziellen
  Garmin-Connect-Zugang der App (Kurs anlegen im `course-service`, wie „An Uhr senden“ beim Ausdauerplan); das
  Format dieser Schnittstelle ist nicht dokumentiert und ließ sich hier nicht prüfen. Deshalb vorerst nicht eingebaut.

## 2026-11-22 – Routenplaner: „Mein Standort“ auf jeder Karte

Auftrag des Nutzers: Symbol zum Finden des eigenen Standorts wie bei Google Maps. Knopf ◎ auf allen Routenkarten
(Planer, Vollbild, frei planen, Gebiete): bestimmt den Standort (Freigabe wie beim Start), zentriert die Karte
(mindestens Zoom 15) und zeigt einen blauen Punkt. Er setzt bewusst keinen Start – dafür gibt es „Aktueller
Standort“ bzw. langes Drücken. Der Punkt folgt nicht laufend (keine Ortung im Hintergrund, kein Akkuverbrauch);
erneutes Antippen aktualisiert ihn.

## 2026-11-22 – Echttest des Routenplaners gegen die öffentlichen Dienste

Mit Netzfreigabe für die Dienste lief `packages/coach_core/tool/live_check.dart` (von Hand, nicht in CI) gegen die
echten Server. Ergebnisse und Folgen:

- **Planer auf echten Wegen (Berlin, Valhalla):** Rundweg Laufen 10 km → 9,95 / 9,81 / 9,84 km, Rennrad 40 km →
  40,23 / 40,37 / 40,77 km, Spazieren Richtung 4 km → 3,99 km, Gravel zum Ziel 15 km → 15,01 / 14,69 / 15,15 km. Alle
  Varianten in ±2,5 %; 6–13 Anfragen und 11–25 s je Planung (Rate-Limit). Valhalla `/route` und `/height` für alle
  vier Disziplinen in Ordnung.
- **BRouter:** `mtb-zossebart` gibt es nicht (Status 500) → `mtb` (Gravel + Natur), `gravel` (Gravel), neu
  `trekking-noferries` für „Am Wasser“ beim Rad. Alle übrigen Profile lieferten Strecke mit Höhe.
- **Höhenmeter waren zu hoch:** Das Geländemodell misst auch Bäume, Gebäude und Brücken. Für 9 km durch Berlin
  ergab die Rohsumme 184 hm, die bisherige 3-m-Schwelle 132 hm. Jetzt werden die Höhen vorher über 200 m Strecke
  geglättet (gleitender Mittelwert) – 61 hm, realistisch. Echte Anstiege bleiben erhalten (Test: 100 hm auf 2 km).
- **Overpass** war aus der Cloud-Umgebung nicht erreichbar (overpass-api.de bricht ab, die Spiegel antworten nicht,
  auch nicht auf eine Minimalabfrage) – vom Handy aus erwartet erreichbar, aber hier ungeprüft. Neu: zwei öffentliche
  Spiegel (`overpass.kumi.systems`, `overpass.private.coffee`) als Ausweich; ein gestörter Server wird 3 Minuten
  übersprungen. Antwortet keiner, meldet die Quelle jetzt einen Fehler statt still nichts.
- **Photon** antwortete, aber nicht jedes Mal (Verbindungsabbruch). **Nominatim** antwortete (einmal mit 629, beim
  nächsten Mal korrekt). Neu: bei Verbindungsabbruch ein zweiter Versuch nach 0,6 s für alle Router und die
  Adresssuche (`sendWithRetry`).

## 2026-11-22 – Routenplaner: Controller, Vorschläge einzeln, Einheiten, Hinweise, Bearbeiten

Umsetzung der Verbesserungsliste, Punkte 2–6 und 14:

- **Controller (Punkt 14):** `RoutePlannerController` (Riverpod, im Container des Benutzers) hält Vorgaben, Punkte und
  Vorschläge; der Bildschirm zeigt nur an. Er liest den Routen-Speicher, ohne ihn zu beobachten – sonst entstünde
  er bei jedem Speichern neu und die Vorschläge wären weg.
- **Vorschläge einzeln (Punkt 2):** `RoutePlanner.generate(onRoute:)` meldet jeden fertigen Vorschlag sofort; die
  Planung braucht auf echten Wegen 11–25 s (siehe Echttest), der erste Vorschlag steht nach etwa einem Drittel.
- **Stand bleibt (Punkt 3):** Vorschläge, Start und Vorgaben überdauern das Verlassen des Planers; eine laufende
  Planung rechnet weiter. Geänderte Vorgaben verwerfen eine laufende Planung (Lauf-Zähler), „Zurücksetzen“ leert alles.
- **Aus der Einheit planen (Punkt 4):** In einer Einheit des Ausdauerplans „Route dazu planen“. Distanz: geplante
  Strecke, sonst Dauer × lockeres Tempo (Schwellen-Pace × 1,25, sonst 6:00 /km) bzw. 25 km/h beim Rad
  (`RouteForWorkout`); Laufen auf halbe, Rad auf ganze km gerundet. Gespeicherte Vorschläge tragen Tag, Einheit und
  Titel; zugeordnete Routen stehen in der Einheit.
- **Hinweis bei Wegarten (Punkt 5):** Sind die Wegdaten nicht erreichbar oder gibt es in der Nähe kaum passende Wege,
  meldet der Planer das über den Vorschlägen (`onNotice`), statt still ohne Wegart zu planen.
- **Bearbeiten beim freien Planen (Punkt 6):** `DrawnRoute` kennt Wegpunkte, Zwischenpunkte je Strich und einen
  Verlauf (50 Schritte). Punkt antippen wählt ihn (Fangbereich ≈ 28 px), dann verschieben oder löschen; langes
  Drücken auf die Linie fügt einen Punkt ein. Neu geroutet werden nur die betroffenen Abschnitte (verschieben: beide
  Nachbarn, löschen: die neue Verbindung, einfügen: beide Hälften); misslingt das, wird die Änderung zurückgenommen.
  „Rückgängig“ nimmt jede letzte Aktion zurück, auch „Zurücksetzen“.

## 2026-11-22 – Routenplaner: Gassi-Extras und „Route folgen“

Punkte 7 und 8 der Verbesserungsliste.

- **Hundewiese (nur Spazieren):** Wegart `dogPark`. Overpass sucht `leisure=dog_park`; die nächste Wiese wird fester
  Wegpunkt der Runde (`PreferenceSnapper.force`), unabhängig von den übrigen Wegarten. Ohne Treffer ein Hinweis.
  Wechselt man die Disziplin, fällt die Wegart weg.
- **Punkte unterwegs:** Trinkbrunnen (`amenity=drinking_water`) bei allen Disziplinen, beim Spazieren zusätzlich
  Hundewiesen und Kotbeutel (`vending=excrement_bags`, `amenity=dog_toilet`). Abgefragt im Rechteck der Route,
  angezeigt nur bis 120 m neben der Linie, je Art höchstens einer je 300 m. Fehlt Overpass, fehlen nur die Symbole.
- **Vorlagen (`coach.routeTemplates`, mit `username`):** Disziplin, Form (Rundweg/Richtung), Distanz, Wegarten und
  Start; Name vorgeschlagen aus Favorit bzw. Adresse („Gassi 3 km ab Zuhause“). Antippen unter *Routen* plant sofort.
- **Route folgen:** Fortschritt als Projektion auf die Linie, gesucht nur im Fenster 150 m zurück bis 1,5 km voraus –
  sonst gälte ein Rundweg am Start sofort als fertig. Abseits ab 50 m (Rad 60 m) nach zwei Messungen in Folge
  (GPS-Sprünge), dann starke Vibration; Ankunft, wenn weniger als 30 m fehlen. Ortung nur im Vordergrund
  (`geolocator`-Stream, alle 5 m), Bildschirm bleibt an. **Bewusst nicht:** Ortung bei gesperrtem Bildschirm – das
  bräuchte unter iOS `UIBackgroundModes: location` und „Immer“-Freigabe, unter Android einen Vordergrunddienst, und
  kostet Akku.

## 2026-11-23 – Routenplaner: Kurs direkt an Garmin Connect

Punkt 9 der Verbesserungsliste.

- **Weg:** derselbe inoffizielle Garmin-Connect-Zugang wie bei den Workouts (`GarminConnectSession.sendJson`), POST
  an `/course-service/course` im Format, das Garmin Connect beim Anlegen eines Kurses selbst schickt (`geoPoints` mit
  Strecke und Höhe, höchstens 1000 Punkte; Typ Laufen 1, Rad 2, Gehen 9). Antwort `courseId`.
- **Erneut senden** löscht den alten Kurs (`DELETE /course-service/course/<id>`) und legt ihn neu an; die ID steht in
  der Route (`garminCourseID`, optional im JSON – ältere Stände bleiben lesbar).
- **Ausweichen:** ohne Anmeldung, bei Ablehnung oder Fehler steht die Meldung im Blatt „An Uhr senden“, darunter der
  bisherige Weg über die FIT-Datei. Auf die Uhr kommt der Kurs weiterhin über „An Gerät senden“ in Garmin Connect;
  einen dokumentierten Weg, ihn direkt aufs Gerät zu schieben, gibt es nicht.

## 2026-11-23 – Routenplaner: Kartendienste mit Schlüssel über den Worker

Punkt 10 der Verbesserungsliste.

- **Schlüssel nur im Worker** (`ORS_API_KEY`, `MAPTILER_API_KEY`, `worker/src/maps.ts`), Zugriff nur mit Anmeldung
  (Haupt-, Gast- oder Sitzungs-Token). Beide optional: ohne sie bleibt alles wie bisher.
- **openrouteservice nur als Ausweich für Rundwege:** Liefern Valhalla und BRouter für eine Rundweg-Variante nichts
  (gestört oder kein Weg), fragt der Planer `round_trip` von openrouteservice, Länge bis zu dreimal proportional
  nachgeführt. Bewusst nicht als erster Weg: Die Wegpunkt-Planung kennt Wegarten, Hundewiese, Varianten und die
  ±2,5 %-Regel; `round_trip` trifft die Länge nur grob.
- **Kacheln von MapTiler** (Raster 256 px; `streets-v2`, `streets-v2-dark`, `outdoor-v2`): im Dunkelmodus der dunkle
  Stil. Die App fragt `/v1/health` einmal je Sitzung; meldet der Worker keine Kacheln, bleibt es bei OSM. Das Token
  geht als `Authorization`-Header nur an den eigenen Worker.
- **Zwischenspeicher:** Cloudflare-Cache-API (Rundwege 1 Tag, gerundeter Start ~10 m; Kacheln 7 Tage), damit die
  freien Kontingente reichen. In den Cache kommt die Antwort mit `public`, an die App geht sie mit `private`.
- **Tageslimit:** Rundwege je Person 200/Tag (KV `LEAGUE`, Schlüssel `maps:<Tag>:<Person>`), Kacheln ohne Limit.

## 2026-11-23 – Routenplaner: Wetter und Wind für den geplanten Tag

Punkt 11 der Verbesserungsliste.

- **Quelle:** Open-Meteo (frei, ohne Schlüssel, direkt aus der App), stündlich am Start der Route für den geplanten
  Tag (sonst heute); Vorhersage bis 15 Tage voraus, sonst nur ein Hinweis. Eine halbe Stunde im Speicher.
- **Spanne:** wählbare Startzeit (7, 10, 13, 16, 19 Uhr; heute die nächste) über die geschätzte Dauer: Temperatur
  von–bis, schlechtestes Wetter, höchste Regenwahrscheinlichkeit, mittlerer Wind (Richtung als Vektor gemittelt),
  Böen.
- **Wind je Hälfte:** Gegenwind-Anteil = Windstärke × cos(Fahrtrichtung − Herkunft des Winds), nach Streckenlänge
  gemittelt. Ab 10 km/h ein Hinweis. Rundweg mit mindestens 6 km/h mehr Gegenwind in der zweiten Hälfte:
  „Richtung umkehren“ (Gegenwind, solange man frisch ist). Umkehren behält ID und Planung; ein Garmin-Kurs passt
  dann nicht mehr und wird vergessen.
- **Bewusst nicht:** Wetter beim Planen selbst (Wind ändert die Vorschläge nicht – die Regeln für Distanz und Wegarten
  bleiben vorn).

## 2026-11-23 – Routen in eigener Tabelle (Schema 2)

Punkt 12 der Verbesserungsliste.

- **Warum:** Alle Routen lagen als ein JSON-Wert `coach.routes` in den Einstellungen; jedes Speichern schrieb bis zu
  260 Routen mit je bis zu 2000 Punkten neu. Jetzt `RouteRecords` (Schlüssel Benutzer + ID, `savedAt`, JSON
  `PlannedRoute`): Speichern schreibt nur die eine Zeile.
- **Upgrade:** Schema 1 → 2 legt die Tabelle an. Beim ersten Öffnen übernimmt der Routen-Speicher den Stand unter
  `coach.routes` (nur Routen des eigenen Benutzers, Reihenfolge bleibt) und entfernt den Schlüssel. Ein Stand eines
  anderen Benutzers bleibt unberührt liegen (wie bisher).
- **Sicherung unverändert:** `BackupService.make` schreibt die Routen aus der Tabelle als `coach.routes` – gleiches
  Format wie vorher, ältere Sicherungen bleiben einspielbar. Beim Einspielen landet der Wert in den Einstellungen und
  wird sofort zusammengeführt: **fehlende Routen kommen dazu, vorhandene bleiben** (wie Krafteinheiten und
  Mahlzeiten; vorher ersetzte die Sicherung alle Routen).
- **Isolation je Benutzer:** Zeilen tragen den Benutzer; ein anderer Benutzer sieht und ändert sie nicht, kann aber
  eigene Routen speichern (vorher sperrte ein fremder Stand das Speichern ganz).
- Gebiete, Favoriten, Vorlagen und Planer-Einstellungen bleiben in den Einstellungen (klein bzw. als Ganzes genutzt).

## 2026-11-23 – Gebiete ohne vorheriges Öffnen der Aktivitäten

Punkt 13 der Verbesserungsliste.

- **Still nach jedem Abruf** (Reiter Training): Aktivitäten, deren FIT-Datei schon im Zwischenspeicher liegt (der
  Abruf lädt die der letzten Wochen ohnehin für Runden und Splits), kommen ohne Download in die Erkundung.
- **Auf Wunsch** (*Meine Karte › Letzte 12 Wochen laden*): fehlende Dateien von Garmin, jüngste zuerst, höchstens 15
  je Durchgang mit 1,5 s Pause; nach zwei Fehlern in Folge (abgemeldet, gedrosselt) hört der Durchgang auf. Was fehlt,
  meldet die App („… fehlen noch“). Nur Garmin-Aktivitäten (Apple Health liefert keine Strecke als Datei).
- **Bewusst nicht:** Laden im Hintergrund bei geschlossener App und ohne Wunsch ältere Monate – Garmin drosselt den
  inoffiziellen Zugang, und die Gebiete sind optional.


## 2026-11-23 – Fuel Planner (Verpflegung vor, während und nach dem Training)

Neu in AIronLudi (keine Entsprechung in der Swift-App). **Research-First:** Die Regeln stehen mit Quellen in
`docs/FUEL_PLANNER_SCIENCE.md` (ACSM 2016/2007, ISSN 2017/2021, Jeukendrup 2014/2017, Burke 2011, Podlogar 2022,
Morton 2026, Pfeiffer 2012, Barnes 2019, Moore 2015, King 2022 – über PubMed geprüft); jede Zahl ist in
`packages/coach_core/test/fuel_planner_test.dart` abgesichert.

- **Regeln entscheiden:** `FuelRules` (reines Dart) rechnet Kohlenhydrate je Stunde aus einer Tabelle nach Dauer und
  Intensität, begrenzt durch Magen-Verträglichkeit (Einsteiger 60, Gewohnt 90, Gut-Trained 120 g/h) und Disziplin
  (Laufen 90, Rad 120, Triathlon 100, Schwimmen 60); Krafttraining nur bei langen/nüchternen Einheiten 30 g/h. Dazu
  Glukose-Fruktose-Verhältnis, Schweißrate (gemessen oder geschätzt), Trinken (Verlust < 2 %, nie mehr als
  geschwitzt), Natrium, Koffein (3–6 mg/kg, ⅔ vorher und ⅓ im letzten Drittel ab 150 min), Pre-Zeitpunkte,
  Carboloading und Post (Doppeltag ≤ 8 h: 1,0–1,2 g/kg/h). Keine KI.
- **Wettkampf als Schalter**, nicht als vierte Intensität: Ein Ironman ist kein Schwellentraining, braucht aber die
  höchste Verpflegung. Aus dem Ausdauerplan: Einheit „Wettkampf“ → Schwelle + Wettkampf.
- **Produkte zuordnen deterministisch:** erstes Getränk für die Flüssigkeit (so viel, wie die Kohlenhydrate zulassen),
  Gels/Riegel in ganzen Portionen über einen laufenden Saldo im Wechsel, Salztabletten über den Natrium-Saldo,
  Rest Wasser. Packliste mit Flaschen und Pulver für eigene Mischungen. Mitgelieferte Produkte sind markenneutral
  mit typischen Etikettwerten.
- **DIY-Mischungen:** Maltodextrin 95 %, Dextrose (Monohydrat) 91 %, Zucker zur Hälfte Fruktose, Kochsalz 39,3 %
  Natrium; Hinweis über 10 % Konzentration.
- **Tagebuch:** Vorher/danach als ein Eintrag „(Plan)“ mit den Makros plus Wasser (die Lebensmittel stehen noch nicht
  fest), unterwegs mit den echten Produkten. Kategorie Snack, Uhrzeit aus Startzeit und Phase, auf dem Tag des Plans.
  Die „(Plan)“-Einträge kommen nicht in die Liste eigener Lebensmittel. Die Ernährung lädt jetzt bei jeder Änderung
  der Mahlzeiten-Tabelle neu (`mealDataChangesProvider`), damit Einträge aus dem Ausdauerplan sofort erscheinen.
- **Speicher:** `coach.fuelPlanner` in den Einstellungen des Benutzers (klein, als Ganzes genutzt, landet so
  automatisch in der Sicherung) mit `username` wie die Favoriten des Routenplaners: fremder Stand wird nicht geladen
  und nicht überschrieben. Gespeichert wird das Szenario samt Produkt-IDs; der Plan wird immer neu gerechnet, damit
  Regeländerungen alte Pläne mitnehmen.
- **Einstiege:** Ernährung › Fuel Planner (frei) und jede Einheit des Ausdauerplans (› Verpflegung planen, übernimmt
  Sportart, Dauer, Strecke, Intensität, Tag und Gewicht aus den Ernährungseinstellungen bzw. der Uhr).
- **Bewusst nicht (vorerst):** Wetter automatisch (Temperatur ist eine Eingabe; die Vorhersage des Routenplaners
  braucht einen Ort), Einstieg aus dem Wochenplan für Krafteinheiten (manuell mit Sportart Kraft), Mitteilungen
  während der Einheit.

## 2026-11-23 – Fuel Planner, zweite Runde (nach eigener Kritik)

Eine kritische Durchsicht des ersten Stands fand echte Fehler; alle behoben, die Zahlen stehen in
`docs/FUEL_PLANNER_SCIENCE.md`.

- **Koffein (Sicherheitsfehler):** Mit nur einem Koffein-Gel gewählt plante der Planer 1275 mg (21 mg/kg). Jetzt hat
  unterwegs nur das Budget des letzten Drittels Platz; Koffein-Produkte erst ab dann, höchstens 20 % über dem Rest
  und nie über 6 mg/kg bzw. 400 mg im ganzen Plan; sonst ein Gel ohne Koffein. Koffein aus = keine Koffein-Produkte.
- **Keine Sprünge mehr:** Kohlenhydrate, Pre- und Post-Kohlenhydrate, Trink-Untergrenze und Natrium-Anteil sind
  linear zwischen Stützstellen (89 vs. 90 min locker: vorher 0 vs. 40 g/h, jetzt 40 vs. 40). Carboloading bleibt in
  Stufen – es ist eine Entscheidung, kein Messwert.
- **Triathlon in Abschnitten:** Im Wasser keine Einnahme (vorher „Minute 20: Iso-Drink“), Rad- und Laufgrenzen je
  Abschnitt, Gel vor dem Start. Eigene Schwimm- und Radminuten möglich.
- **Trinken mit Saldo:** Flüssigkeit wie Kohlenhydrate über einen laufenden Saldo (vorher je nach Takt 86–114 %).
- **Mehrere Getränke** im Wechsel Flasche für Flasche (vorher wurde das zweite still ignoriert).
- **Tagebuch ohne Doppelzählung:** Vorher/danach sind markierte Platzhalter, die einer echten Mahlzeit im Zeitfenster
  weichen (Regel in `FuelDiary.replaces`, Aufruf in `NutritionController.log/save`); schon eingetragene Mahlzeiten
  wählen die Phase beim Übernehmen ab; erneutes Übernehmen ersetzt die eigenen Einträge (IDs im gespeicherten Plan,
  Markierung im Hinweis); „Rückgängig“ stellt alles wieder her. Bearbeitete Einträge verlieren die Markierung.
- **Veraltete Pläne:** Plan zu einer Einheit erkennt Änderungen (Sportart, Dauer, Strecke, Intensität, Wettkampf,
  Tag) und bietet „anpassen“ an; gelöschte Produkte werden gemeldet, Löschen warnt vor genutzten Produkten.
- **Weniger Text:** Dauerhinweise („nicht mehr trinken als geschwitzt“, Natrium je Liter) stehen jetzt bei den Ringen;
  Warnungen als Karten, übrige Hinweise eingeklappt. Gut-Training nur, wenn die Verträglichkeit das Ziel begrenzt.
- **Editor:** Vorlagen (Halbmarathon, Marathon, Mitteldistanz, Kraft …), Dauer mit ±5 min, Schnellwahl und h:mm statt
  Schieber 15–720 min, Selten-Genutztes eingeklappt.
- **Neu:** Wetter aus der Vorhersage (Open-Meteo bekommt `relative_humidity_2m`; Ort Route › „Zuhause“ › Standort)
  und Einstieg aus dem Wochenplan (alle Sportarten außer „Anderes“, auch Kraft; Minuten aus dem Laufplan der Woche).
- **Ehrlichkeit:** Abschnitt 9 der Spezifikation trennt belegte, abgeleitete und selbst geschätzte Zahlen.
- **Durch Screenshots gefunden (Testbilder mit echter Schrift):** Neben einem kohlenhydratreichen Getränk kamen
  gewählte Gels nie dran, und das Koffein-Budget des letzten Drittels ging verloren. Jetzt deckt ein Getränk mit
  gewählten Gels/Riegeln höchstens die Hälfte der offenen Kohlenhydrate, und im letzten Drittel kommt das
  Koffein-Produkt vor dem Getränk. Außerdem: Abschnitt (Rad/Laufen) als eigene Zeile im Zeitstrahl, Schnellwahl
  „1:15 h“ statt „1,3 h“, unten genug Abstand über der Tab-Leiste.

## 2026-11-23 – Fuel Planner: wie man es zu sich nimmt, Vorrat, Alltagslebensmittel

Auf Wunsch des Nutzers: nicht nur *was*, sondern *wie* – und mit dem, was da ist.

- **Lebensmittel aus dem BLS:** 28 Lebensmittel mit BLS-Code und Werten je 100 g in `FuelFoods`, per Test gegen
  `assets/bls.tsv` geprüft – so stimmen Plan und Ernährungstagebuch überein. Fruktose fehlt im BLS-Auszug und ist
  geschätzt (Spezifikation 9/10.1).
- **Vorschläge statt nur Grammzahlen:** Vorlagen je Zeitpunkt, skaliert auf das Ziel (Protein zuerst, Kohlenhydrate
  gleichmäßig), drei Vorschläge mit „Andere Idee“; die Wahl wird im Plan gespeichert (`mealChoices`). Im Tagebuch
  bleiben vorher/danach Platzhalter (die echte Mahlzeit ersetzt sie wie bisher).
- **„Nur was ich zu Hause habe“** im Profil: fehlende Zutaten fallen weg, „Aus dem, was du da hast“ kombiniert alles
  Vorhandene; der Plan zeigt ehrlich, wie viel Prozent gedeckt sind.
- **Alltag unterwegs:** Umschalter Sportnahrung | Alltag. Alltags-Snacks sind `FuelProduct`s (`food.*`), laufen
  durch denselben Planer (Salden, Koffein-Budget – Cola zählt) und landen als BLS-Lebensmittel im Tagebuch.
- **Reihenfolge:** Vorrat zuerst, dann feste Kost in der ersten Hälfte, Gels danach, beim Laufen nur Leichtes.
- **Vorrat:** `FuelStock` (Anzahl, Mindesthaltbarkeit) je Produkt; „Vorrat zuerst aufbrauchen“ (Standard an) plant
  Vorrätiges automatisch ein, bald ablaufendes zuerst; Packliste mit Vorrat/Einkauf; Abbuchen beim Übernehmen,
  `consumedStock` im Plan, damit erneutes Übernehmen und „Rückgängig“ genau zurückbuchen. Leere Einträge bleiben mit
  Mindesthaltbarkeit stehen.
- **So nimmst du es:** `FuelHowTo` – Tipps je Produktart/Snack, Sportart und Phase.
- **Natrium-Ring** bis 150 % grün (Überdeckung unkritisch, anders als bei Flüssigkeit).
- **Gefunden beim Testen:** Schnelles Doppeltippen auf „+“ im Vorrat zählte nur einmal (alter Stand im Knopf) –
  jetzt wird beim Tippen der aktuelle Stand gelesen.

## 2026-11-24 – WHOOP-Recovery mit WHOOP-Skala in der Tagesampel (Roast B-09)

- Bisher stand WHOOPs Recovery als `trainingReadiness` mit den Stufen `HIGH/MODERATE/LOW` in den Tageswerten, und
  die Ampel wandte Garmins Readiness-Stufen an (< 25 Pause, < 50 locker). Eine WHOOP-Recovery von 30 („rot“) ergab so
  nur „locker“, eine von 45 („gelb“, bei WHOOP „normal belasten“) dagegen schon „locker“.
- Jetzt trägt WHOOP eigene Stufenwerte (`WhoopRecoveryLevel`: `WHOOP_GREEN/YELLOW/RED`), und `RecoveryEvaluator`
  nutzt dafür WHOOPs Skala: rot (< 34) → Pause, gelb und grün stufen nicht herab. Garmin bleibt unverändert.
- Die Schwellen 34/67 sind Herstellerangaben von WHOOP, kein Studienwert. Schon gespeicherte WHOOP-Tage behalten die
  alten Werte bis zum nächsten Abruf. Die Kennzahl oben auf „Heute“ (67/34 für beide Quellen) bleibt vorerst gleich.
## 2026-11-24 – Designsystem-Tokens als Sperrklinke (Roast B-05, Stufe 2)

- `lib/ui/tokens.dart`: `AppColors` (gut, eingeschränkt, handeln, Info – iOS-Systemfarben hell/dunkel) und
  `AppText` (Rollen von 34 bis 12 pt aus dem `TextTheme`). Abstände und Radien bleiben in `LiquidSpacing`/`LiquidRadii`.
- `test/ui/ui_tokens_test.dart` zählt rohe Farben und feste Schriftgrößen je Datei in `lib/features` gegen
  `test/ui/ui_tokens_baseline.json`: mehr ist ein Fehler, weniger verlangt das Neuschreiben des Bestands. So wird der
  Bestand (beim Einführen 473 Farben, 56 Hex-Werte, 279 Schriftgrößen) Bereich für Bereich abgebaut, ohne dass neue
  Rohwerte dazukommen. Sportfarben (`sport_style.dart`) und `kpiColor` liegen in `lib/ui` und zählen nicht.

## 2026-11-24 – HRV-Trend für WHOOP und Health (Roast B-08)

- Bisher wertete die Tagesampel HRV nur über Garmins „HRV-Status“ aus. Wer WHOOP, Apple Health oder Health Connect
  nutzt, lieferte HRV-Werte, die keine Regel einordnete.
- Neu `HrvTrend` (coach_core): Mittel von ln(HRV) über die letzten 7 Tage gegen die eigene Basis (Tag −60 bis −8, mind.
  4 bzw. 14 Werte). Unter „Basis − 1 SD“ → „locker“ mit Zahlen im Grund. Gilt nur ohne Garmin-Status (`NONE` zählt
  als „ohne“); Garmins Status hat Vorrang.
- Grundlage: Plews et al. 2013 (Int J Sports Physiol Perform 8:688–691). Die Schwelle 1 SD ist eine Annahme (Plews
  nennt teils 0,5 SD als kleinste relevante Änderung) – bewusst vorsichtig, um bei Messrauschen nicht ständig
  herabzustufen.
- Bekannte Grenze: Apple Health liefert SDNN, WHOOP und Garmin RMSSD; je Tag zählt die bevorzugte Quelle. Wechselt man
  die Quelle, mischt die Basis bis zu 60 Tage lang beide Maße.
## 2026-11-24 – Kontrast und Tap-Flächen (Roast Stufe 2 / PR 12)

- `test/a11y/accessibility_test.dart` prüft die vier Reiter mit `iOSTapTargetGuideline` (44 pt),
  `labeledTapTargetGuideline` und `textContrastGuideline`. Androids 48-dp-Richtlinie gilt bewusst nicht: Die App
  nutzt auf beiden Plattformen iOS-Zeilenhöhen von 44 pt.
- Gefunden und behoben (nur heller Modus, Dunkel unverändert): Nebentexte (`onSurfaceVariant`, iOS „secondaryLabel“
  60 %) erreichten auf dem Glas ~3,3 : 1 → 74 % Deckkraft; Akzent #007AFF → #0066D6 (Link-Text 3,7 → ≥ 4,5 : 1);
  Text auf getönten Flächen (`onPrimaryContainer`) #00509E. Tab-Leiste: Beschriftung 12 statt 10,5 pt, nicht gewählte
  Reiter 72 % statt 60 %, gewählter in `onPrimaryContainer`; ein Symbolsatz (Material) statt Cupertino und Material
  gemischt. Segmentauswahl mindestens 44 pt hoch (vorher 40).

## 2026-11-24 – Fünf Reiter (Roast Stufe 4, F-2 nach Empfehlung)

- Auftrag des Nutzers: Stufe 4 ohne weitere Rückfrage umsetzen; offene Fragen nach den Empfehlungen des Konzepts.
- Reiter **Heute · Plan · Verlauf · Ernährung · Ich** (`AppTab.today, plan, history, nutrition, me`; Pfade `/heute`,
  `/plan`, `/verlauf`, `/ernaehrung`, `/ich`; alte Pfade `/aktivitaeten` und `/training` leiten weiter).
- **Plan** = bisheriger Reiter Training im Teil `TrainingSection.plan`: Belastung heute, Woche, Ausdauerplan, Gym,
  Routen, Verpflegung (neu als Kachel), Saison (im Saisonplan, F-4).
- **Verlauf** = bisherige Aktivitäten (Titel „Verlauf“) mit „Auswertungen“ oben rechts: `TrainingSection.history`
  mit Wochenminuten, Gesundheit, Erholung, Herzfrequenz, Trends, Schlaf, Fitness & Form, Wochenbericht, Disziplinen
  bzw. Sportarten.
- **Ich** = bisherige Einstellungen als Reiter, oben „Freunde & Liga“ und „KI“; das Abzeichen für Freundschaftsanfragen
  sitzt jetzt am Reiter Ich. Das Zahnrad auf „Heute“ entfällt.
- Links und Schnellaktionen: `gym`/`startWorkout` → Plan, `health` → Verlauf, Rest unverändert (`coach://open/…` bleibt
  kompatibel).
- Keine Funktion entfällt; alle Unterseiten sind dieselben wie vorher (Nachweis: docs/roast/design-konzept.md,
  Abschnitt 7).

## 2026-11-24 – Demo-Modus (Roast F-1 nach Empfehlung)

- Bisher toter Code: `AppModel.isDemo` war nie `true`, `coach.demo` wurde nie gelesen.
- Jetzt: *Ich › Technik › Demo ansehen* legt einen eigenen Benutzer „Demo“ (Benutzername `demo`) an, schreibt
  `coach.demo = true` in dessen Einstellungen und füllt ihn mit den Demo-Daten (`lib/services/demo/demo_seed.dart`,
  dieselben wie im Screenshot-Prüfstand). `appModelProvider` liest den Schlüssel; im Demo-Modus gilt das bisherige
  Verhalten von `isDemo`: kein Abruf, keine Sicherung, kein automatisches Teilen, keine Widgets, kein Update-Hinweis.
- Trennung wie bei jedem Benutzer; zurück und löschen über *Ich › Benutzer*. Ein zweites „Demo ansehen“ wechselt nur.
## 2026-11-24 – Anatomische Körperkarte statt schematischer Figur

- Wunsch des Nutzers: Die Muskel-Heatmap soll wie eine anatomische Zeichnung aussehen (einzelne Muskeln mit
  Schattierung und Faserstruktur, vorn und hinten zum Blättern) statt der Rechteck-Figur aus `BodyMapView`.
- Eigene Vektorzeichnung (`tool/body_map_art.py` → `lib/ui/body_map_art.dart`), keine fremden Bilder: Die
  Vorlage aus einer anderen App ist urheberrechtlich geschützt, das Repo ist öffentlich. Rund 30 Muskeln je Seite,
  davon einige nur zur Darstellung (z. B. Sartorius, Sägemuskel, Schienbeinmuskel) und immer grau.
- Logik unverändert: dieselben 17 `Muscle`-Werte, dieselbe Farbskala gelb → rot (`MuscleLoad.intensity`), dieselben
  eigenen Farben für „Erholung“. Neu: Vorder- und Rückseite blättern (Wischen oder Pfeil); zuerst die Seite mit mehr
  Last auf Muskeln, die nur dort zu sehen sind (Zugübungen zeigen den Rücken).

## 2026-11-24 – Körperkarte: Kraft, Kardio, Dehnen

- Wunsch des Nutzers: unter der Körperkarte zwischen Kraft, Kardio und Dehnen umschalten (wie in der Vorlage).
- Ort: Gym › Auswertung › Muskeln, weil es nur dort Daten für alle drei gibt. Trainingspläne enthalten nur
  Kraftübungen; ein Umschalter dort wäre bei Kardio und Dehnen immer leer.
- Kardio (`CardioLoad`): Minuten Laufen, Rad und Schwimmen aus den gespeicherten Aktivitäten, je Muskel gewichtet
  wie beim Krafttraining (Hauptmuskel 1, mitarbeitend 0,5). Laufen: Oberschenkel vorn und hinten, Gesäß, Waden
  (Adduktoren halb); Rad: Oberschenkel vorn, Gesäß (hinten und Waden halb); Schwimmen: Latissimus (Schultern, Brust,
  Trizeps halb). Volle Farbe ab 150 min pro Woche (WHO, Regel `activity.who`). Praxis-Zuordnung, keine Messung.
- Dehnen (`StretchLoad`): Minuten aus dem Mobility-Protokoll, gleichmäßig auf die Schwerpunkte der Einheit verteilt;
  Schwerpunkt → Muskeln als Gegenstück zu `MobilityArea.forMuscle`. Volle Farbe ab 5 min pro Woche und Muskel
  (Praxiswert: zwei bis drei Einheiten mit je etwa einer Minute je Muskel, Regel `mobility.stretching`).
- „Erholung“ gibt es nur für Kraft; „7 Tage“ und „Ø 4 Wochen“ gelten für alle drei.

## 2026-11-24 – Routenplaner: Luftlinie, lauffreundliche Wege, „Zum Ziel“ ohne Wunschdistanz

Wunsch des Nutzers: An einer Brücke, die OSM nach einer Baustelle noch als gesperrt führt, ließ sich keine Route
planen; dazu Joggen von Start zu Ziel.

- **Luftlinie in „Frei planen“** (`DrawnSegment.direct`): Abschnitte ohne Router, gestrichelt gezeichnet. Umschalter
  für die nächsten Punkte, Umstellen eines Abschnitts über seinen Endpunkt, und wenn der Router keinen Weg findet,
  bietet die Meldung „Luftlinie“ an. Verschieben, Einfügen und Löschen behalten die Art (zwei Luftlinien bleiben eine).
  Die Länge der Luftlinien steht in der Leiste. Bewusst nur in „Frei planen“: Im automatischen Planer würde eine
  Luftlinie die Regeln (Distanz, Wegarten) unterlaufen.
- **Lauffreundliche Gewichtung** (Valhalla `pedestrian` für Laufen): Fußwege `walkway_factor` 0,75 (Im Grünen 0,6),
  Straßen mit Gehweg 1,2 (1,4) – also eher Park- und Uferwege als Hauptstraßen –, Wald- und Feldwege 0,75,
  Hinterhöfe und Einfahrten gemieden. Gilt für alle Laufrouten.
- **„Zum Ziel“ ohne Wunschdistanz** (`RouteRequest.direct`, Einstellung `directToDestination`): je Variante eine
  Anfrage direkt von Start zum Ziel (Varianten unterscheiden sich nur in der Gewichtung), keine ±2,5 %-Regel; die
  Distanz ist nur eine Schätzung (Luftlinie × 1,25). Mit Wegart ein Zwischenpunkt auf einem passenden Weg nahe der
  Mitte (höchstens 20 % der Luftlinie abseits). Grenze: Luftlinie höchstens Höchstdistanz / 1,25.


## 2026-11-24 – Glas dosieren (Roast F-3 nach Empfehlung)

- Karten (`LiquidSurface` ohne `strong`) sind nahezu deckend (hell #F2FFFFFF, dunkel #F21C1F27) und ohne
  Hintergrund-Unschärfe; Unschärfe bleibt für deckendes Glas (`strong`: Tab-Leiste, schwebende Leisten, Sheets).
- Gründe: ruhigeres Bild, Textkontrast unabhängig vom Lichtfleck dahinter, weniger GPU-Last auf kleinen Android-Geräten
  (vorher Unschärfe auf jeder der über 500 `FormSection`s). Lichtkante, Radien, Bewegung und Hintergrund bleiben.
- Entscheidung „Standard-Ernährungsweise“ (F-5) bewusst **nicht** umgesetzt: Fehlt der Wert, liest die App
  „pescetarisch“; ein anderer Standard würde Bestandsnutzer ohne gespeicherte Einstellung still umstellen.

## 2026-11-25 – Designsystem-Regel ohne Bestand (Roast PR 10b)

- Der Bestand der Sperrklinke ist abgebaut: keine rohen Farben und festen Schriftgrößen mehr in `lib/features`.
  Neu `AppPalette` (benannte Kategorie-, Karten-, Schatten- und Diagrammfarben, gleiche Werte wie vorher) neben
  `AppColors` (Bewertungen). Große Zahlen der Live-Einheit über `LiquidText.kpi`, Titel 20–26 pt als `AppText.title`,
  Knopftexte 18 pt als `headline` (17 pt).
- `test/ui/ui_tokens_test.dart` prüft jetzt ohne Bestandsliste (`ui_tokens_baseline.json` entfällt). Ausnahmen:
  Daisy-Illustration und Sperrbildschirm-Vorschau (bilden etwas mit festen Farben/Größen nach).

## 2026-11-25 – Kein Abschneiden bei großer Schrift

- Der Prüfstand meldet zusätzlich abgeschnittene Texte (`docs/roast/screenshots/abgeschnitten.md`). Vorher: über 100
  Fundstellen, danach zwei gewollte (Platzhalter im Routenplaner, gekürzte KI-Vorschau auf „Heute“).
- Kurze Beschriftungen (Tab-Leiste, Untertitel der Ringe, Kategorie in „Erfassen“) werden bei großer Schrift leicht
  verkleinert statt abgeschnitten, wie die Tab-Leiste von iOS; Werte und Namen in Listen und Kacheln dürfen zwei Zeilen
  haben.
- Untertitel des Erholungsrings „Messwert“ statt „Erholungswert“ (zeigt die Herkunft; „Erholung“ steht schon darüber).
- „Fuel Planner“ in Untertiteln durch „Vor, während und nach dem Training“ ersetzt (Glossar: Verpflegung).
- Knopftexte im Theme mit der Schriftfamilie des Themes (vorher ohne, im Prüfstand als Blöcke gerendert).
- `ui_tokens_test.dart`: keine feste Schriftgröße unter 12 pt in ganz `lib/` (Diagrammachsen nutzen `AxisLabel`).

## 2026-11-25 – Deutsche Begriffe statt englischer

- Nach dem Glossar (`docs/roast/design-konzept.md`): „Morgenbericht“ statt „Morning Report“, „Verpflegung“ bzw.
  „Verpflegungsplan“ statt „Fuel Planner“ (auch in Hinweisen neuer Tagebucheinträge; erkannt werden Einträge weiter
  nur an der Markierung `[fuel:…]`, alte Einträge bleiben gültig).
- In deutschen Sätzen: „Trainingsbereitschaft“ (Garmins deutscher Name) statt „Readiness“, Stufen „niedrig“/„sehr
  niedrig“ statt „Low“/„Poor“; „Normalbereich“ statt „Baseline“; „Erholung“ statt „Recovery“ (WHOOP-Anmeldung nennt
  „Erholung (Recovery)“); „Einheit“ (geplant), „Aktivität“ (aufgezeichnet) bzw. „Trainings“ (Apple Health) statt
  „Workout“. Unverändert bleiben Produkt- und Markennamen (Body Battery, Endurance Score, Zwift-Workouts, Feed,
  Challenge).
- Health-Import meldet nicht lesbare Daten mit deutschen Namen statt interner Bezeichner (`respiratoryRate`).
- **Datenschutz:** Im Modus „reduziert“ ging die Begründung „WHOOP-Recovery 30 % (rot)“ mit Zahl an die KI. Jetzt
  „WHOOP-Erholung niedrig“ wie bei der Trainingsbereitschaft (Test in `recovery_test.dart`).
- Verlauf: Wochenzeilen auch in der Standardansicht „Alle“ mit Anzahl und Dauer (nur eigene Trainings, Freunde zählen
  nicht mit); gezählt werden „Aktivitäten“ (aufgezeichnet), Dauer als „1:47 Std.“ (in Großbuchstaben lesbar).

## 2026-11-25 – Bildschirme laden bei neuen Trainingsdaten neu

- Bisher luden nur „Heute“ und die Plan-Übersicht bei jeder Änderung der Trainingsdaten neu (`TrainingDataReload`);
  Verlauf, Ernährung (Trainingskalorien), Plan-Seite, Woche und Gesundheit hörten nur auf den Garmin-Abruf. Nach einer
  gespeicherten Gym-Einheit, einem WHOOP-/Health-Import oder einem nachgetragenen Training zeigten sie bis zum
  Herunterziehen den alten Stand. Jetzt nutzen sie denselben Baustein (Test in `activities_screen_test.dart`).
- Der Gym-Bildschirm bleibt ohne: Er lädt nach jeder Einheit beim Zurückkehren ohnehin neu, und ein Neuladen während
  des Abschlussbildschirms störte dessen Ablauf.
- Ein gemeinsamer Zwischenspeicher für alle Bildschirme (Befund B-16) bleibt bewusst aus: Die Stände sind über das
  Änderungssignal gleich, und das mehrfache Lesen aus SQLite kostet nur Millisekunden.

## 2026-11-25 – Durchläufe mit Demo-Daten (Ernährung)

Neue Widget-Tests unter `test/walkthrough/` bedienen Funktionen mit Demo-Daten bis zum Ende (echte Schrift Inter,
BLS geladen wie in `bootstrap.dart`). Gefunden und behoben in der Ernährung:

- **Suche „Brokkoli“ fand nichts:** Der BLS schreibt „Broccoli“. Die Schreibweisen-Tabelle (`Tokens.aliases`) galt
  nur für die KI-Zuordnung (`BLS.match`), jetzt auch für die Suchleiste (`BLS.search`).
- **Früher Gegessenes war in „Erfassen“ nicht suchbar:** Durchsucht wurden nur gespeicherte eigene Lebensmittel; die
  Vorschläge verschwanden beim Tippen. Jetzt zusätzlich alles aus den letzten 60 Tagen (ohne Doppelte), wie es die
  Doku von `ProductSearchScreen.own` schon beschrieb.
- **Wasser:** Nach einem Glas stand „0,3 l“ (Rundung auf eine Stelle), jetzt „0,25 l“.
- **„Sichern“ statt gemischt „Speichern“/„Sichern“** auf Knöpfen (wie im deutschen iOS; vorher 12 : 7).

## 2026-11-25 – Durchläufe auf kleinem Android mit großer Schrift

Die Durchläufe (`test/walkthrough/`) laufen jetzt je zweimal: iPhone 15 und kleines Android (360 × 640) mit Schrift
1,3; eine Dauer-Animation (nie zur Ruhe kommend) zählt als Fehler. Neu: Plan (Training nachtragen, Wochenzeiten,
nächste Woche; Gym mit Übungsverlauf, Auswertung, Trainingsplan anlegen und starten, Einheit löschen) und Verlauf
(Aktivität, Filter, alle Auswertungen bis zum Ende). Gefunden und behoben:

- **Mahlzeiten-Editor** lief bei großer Schrift über („427 kcal danach 1554 übrig“ in einer Zeile): Die Zeile bricht
  jetzt um. Zahl und Einheit bleiben zusammen („9 g P“ nicht mehr auf zwei Zeilen).
- **„Abbrechen“ brach mitten im Wort um** („Abbrec|hen“) in 20 Leisten: neuer Baustein `BarTextButton`
  (`lib/ui/components.dart`), der sich leicht verkleinert.

## 2026-11-25 – Durchlauf „Ich“: Datensicherung findbar und je Benutzer

Neuer Durchlauf `test/walkthrough/me_walkthrough_test.dart` (beide Geräte): alle neun Bereiche unter „Ich“ bis zum
Ende, Datensicherung erstellen, Datenquellen, Benutzer, Konto ohne Worker. Gefunden und behoben:

- **Datensicherung war unter „KI und Automatisierung“ versteckt.** Jetzt unter *Ich › Allgemein › Daten* (wie
  iOS: Allgemein › Übertragen); Export und Import für die KI bleiben bei der KI. Anleitung angepasst.
- **Datenschutz:** Die Sicherungsdatei zum Teilen (alle Daten des Benutzers) lag im gemeinsamen Temp-Ordner und blieb
  nach einem Benutzerwechsel liegen. Jetzt im Export-Ordner `sicherung-export`, den `clearSharedExports` beim Wechsel
  löscht (wie die KI- und Routen-Exporte seit B-23).

## 2026-11-25 – Durchlauf Einrichtung und Heute

Neuer Durchlauf `test/walkthrough/today_walkthrough_test.dart` (beide Geräte): Einrichtung vom ersten Start bis
„Los geht’s“ wie eine neue Person, danach „Heute“ mit Demo-Daten (KI-Empfehlungen ohne Worker, Mobility, Verschieben,
Heute anpassen, Woche). Gefunden und behoben:

- **Einrichtung, Schritt Wochenplan:** Nach dem Antippen der freien Tage blieb „Weiter“ gesperrt, bis man zusätzlich
  „Wochenplan vorschlagen“ tippte – obwohl der Fußtext „Die App verteilt passende Einheiten auf diese Tage“ verspricht.
  Jetzt reicht die Tagesauswahl; „Weiter“ schlägt den Plan dann vor (der Knopf bleibt für einen neuen Vorschlag).

## 2026-11-25 – Routenvorschläge zu geplanten Läufen

Wunsch des Nutzers: zu jeder geplanten Laufeinheit eine passende Route vorschlagen, annehmen oder ablehnen,
Gelände in den Einstellungen, Abwechslung von Woche zu Woche.

- **Regeln je Einheit** (`RunRouteBriefs`, deterministisch): Distanz wie „Route dazu planen“ (Strecke bzw. Dauer im
  lockeren Tempo). Tempo, Schwelle, VO2max und „Intensiv“: flach (etwa 4 hm/km), damit die Abschnitte vergleichbar
  bleiben. Regeneration: flach und – außer bei gewähltem Asphalt – Wald & Natur. Grundlage, „Locker“, lange Einheit:
  nur die eigenen Vorlieben. Ruhetag und Wettkampf: kein Vorschlag. Immer Rundwege.
- **Abwechslung** (`RouteVariety`): Spuren der letzten 28 Tage (gespeicherte und gelaufene Routen, abgelehnte
  Vorschläge). Die Runde zeigt in die am wenigsten genutzte von acht Himmelsrichtungen (Nachbarrichtungen zählen halb,
  nur Spuren bis 3 km vom Start); von den Varianten des Planers gewinnt die mit der geringsten Überschneidung
  (Raster ≈ 110 × 70 m, Unterschiede unter 5 Prozentpunkten entscheiden nicht).
- **Annehmen/Ablehnen:** Der offene Vorschlag bleibt gespeichert (`coach.runRouteSuggestions`, je Benutzer, in der
  Sicherung), bis er angenommen (Route mit Tag und Einheit in die Ablage) oder abgelehnt wird (Spur gemerkt, nächster
  Würfelwurf). „Für diese Einheit keine Route“ blendet ihn aus. Vorschläge nur für heute und kommende Tage und nur,
  solange der Einheit keine Route zugeordnet ist; Einträge und Spuren älter als 28 Tage fallen weg.
- **Start:** gewählter Favorit, sonst Favorit „Zuhause“, sonst der eigene Standort (höchstens 20 s); ohne beides ein
  Hinweis statt eines Fehlers.
- **Standard an**, abschaltbar unter *Ich › Disziplinen › Laufen*. Bewusst nicht: Vorschläge im Hintergrund für alle
  Einheiten der Woche (Rate-Limits der freien Router); geplant wird beim Öffnen der Einheit.

## 2026-11-25 – Durchläufe Konto, Freunde, Liga und Quellen gegen einen nachgebauten Worker

Neue Testnaht `workerTransportProvider` (`lib/services/providers.dart`, Standard `null` = echter Transport) und ein
nachgebauter Worker `test/walkthrough/fake_worker.dart` (Konto, Freunde, Feed, Kommentare, Reaktionen, Suche,
Rangliste, Challenges im Speicher, Antwortformate wie `AccountService`/`SocialService`/`GameService` sie lesen).
Durchgespielt auf beiden Geräten: Konto anlegen (mit Wiederherstellungscode), Freundschaftsanfrage annehmen, Feed,
Reaktion, Kommentar, jemanden suchen und anfragen, Rangliste, Challenge mit Freundin, abmelden; Trainings automatisch
teilen; Quellen und eigene Quelle anlegen/löschen. Abdeckung: Freunde 28 → 67 %, Konto 38 → 65 %, Quellen 5 → 93 %,
Spiel 56 → 86 %.

Gefunden und behoben:

- **„Freunde & Liga“ und „Verlauf“ meldeten mit Konto einen Fehler beim Öffnen** („Tried to modify a provider while
  the widget tree was building“): `SocialService.refresh` meldete „lädt“ sofort, aufgerufen aus `initState`. Ohne Konto
  (alle bisherigen Tests) trat es nie auf. Jetzt meldet `refresh` nach dem laufenden Frame; Freunde und Spiel laden
  zusätzlich erst nach dem ersten Frame.
- Geprüft und so belassen: Automatisch geteilt wird nur, was nach dem Einschalten begann (ein nachgetragenes Training
  mit Beginn vor einer Stunde bleibt privat); der geteilte Inhalt enthält keine Körperwerte; nichts wird doppelt geteilt.

## 2026-11-25 – Gerätetests auf Android-Emulator und iOS-Simulator

`integration_test/device_test.dart` startet die echte App (`main()`, Benutzersitzung, echte Datenbank, Ordner,
Schlüsselbund bzw. sicherer Speicher) auf Android 14 (Emulator) und iOS (Simulator, Xcode 26) in GitHub Actions
(`device-test.yml`, per Label `device-test`, „Run workflow“ und montags) – ohne eigenen Mac. Geprüft: Einrichtung bis
„Los geht’s“, alle Reiter, Datensicherung als Datei, Demo mit echtem Benutzerwechsel, native Brücken (Wecker,
Live-Aktivitäten, Widgets) antworten, Live-Einheit mit erledigtem Satz. Bildschirmfotos als Artefakt. Nicht prüfbar:
Garmin und WHOOP mit echtem Konto, echte Uhr, SideStore, Verhalten auf dem eigenen Gerät.

Gefunden und behoben: **Direkt nach der Einrichtung zeigte „Heute“ „Verpasst“** (Einrichtung am Mittwoch: die
Einheit vom Montag galt als verpasst). Neuer Wert `coach.scheduleSince` (gesetzt, wenn sich der dauerhafte
Wochenplan ändert, also auch bei der Einrichtung); `MissedSessions.open(since:)` zählt Tage davor nicht. Bestehende
Benutzer ohne den Wert behalten das bisherige Verhalten.
- Demo-Daten: Bankdrücken steigt jetzt in ganzen 2,5-kg-Schritten (vorher krumme Werte wie „73,93 kg“ als Vorschlag
  in der Live-Einheit, im Gerätetest aufgefallen). Prüfstand neu gerendert.

## 2026-11-25 – Durchläufe Rezepte, Garmin und WHOOP

- **Rezepte** (`recipes_walkthrough_test.dart`): eigenes Rezept anlegen, gewogen eintragen, bearbeiten, löschen;
  Rezeptideen mit Kochplan und Vorrat. Behoben: „Eigene Rezepte“ hatte im leeren Zustand nur einen Text-Hinweis aufs
  Gedrückthalten im Tagebuch (UI-Regel: ein Satz + ein Knopf). Jetzt „Aus einer Mahlzeit anlegen“ (auch oben als „+“):
  zeigt die Mahlzeiten der letzten 60 Tage zur Auswahl.
- **Garmin** (`sources_sync_walkthrough_test.dart`, nachgebauter Server `fake_garmin.dart`): Konto anmelden mit
  Bestätigungscode, „Jetzt abrufen“, Lauf und Ruhepuls kommen an, Lauf im Verlauf, abmelden. Testnähte
  `garminTransportProvider`, `garminPauseProvider` (Standard: echte Verbindung, zufällige Pausen).
- **WHOOP** (nachgebaute API `fake_whoop.dart`, Worker-Endpunkte im `fake_worker.dart`): verbinden, Browser öffnet die
  Freigabe, Rücksprung `coach://whoop` über den Link-Weg der App, Token-Tausch über den Worker, Abruf mit Erholung,
  Schlaf und Training. Testnaht `whoopTransportProvider`.
- Routen: nicht erneut durchgespielt – 16 End-to-End-Tests decken Planen, Sichern, Zuordnen, Zeichnen und Folgen ab.

## 2026-11-25 – Android-Widgets mit Ringen und Einstellung, Wiederholungen ± in der Gym-Mitteilung

- **Widgets** (`HomeWidgets.kt`): Ringe wie unter iOS – Heute (Training, Kalorien, Body Battery, Woche), Ernährung
  (Kalorien, Protein, Wasser), Mahlzeiten (je Mahlzeit ein Ring, Tippen öffnet das Erfassen), Health (bis zu vier
  Werte), Gym (Woche). Gezeichnet als Bild in den bestehenden `RemoteViews` statt mit Glance: keine neue Bibliothek
  und kein Compose-Umbau, gleiche Wirkung.
- **Einstellung je Widget** (`WidgetConfigActivity`, „Widget bearbeiten“, beim Hinzufügen optional): dieselben
  Optionen wie unter iOS – Heute: Kalorien / Body Battery zeigen; Ernährung: verbleibende Kalorien, Tageskalorien,
  Protein, letzte Mahlzeit; Health: welcher Wert oben; Gym: nächstes Training, letzte Einheit, Wochenfortschritt.
- **Gym-Mitteilung:** ausgeklappt Gewicht ± und Wiederholungen ± (vorher nur Gewicht ± als Knopf unten, Android
  erlaubt höchstens drei Knöpfe). Unten bleiben „Satz erledigt“ und „Pause überspringen“.
- „Recovery“ heißt in den Health-Widgets beider Plattformen jetzt „Erholung“ (Glossar).

## 2026-11-25 – Rückmeldungen zu Plan, Ernährung, Almere und KI-Einstellungen

Acht Punkte des Nutzers aus Bildschirmfotos (iPhone):

- **Plan-Kacheln gleich groß:** Das Raster misst den längsten Kernwert und Bereichstext und reserviert diese Höhe in
  jeder Kachel (`_HubGrid` in `training_screen.dart`); vorher richtete sich jede Kachel nach ihrem Text. Untertitel
  kürzer: „Laufen & Rad“ (ohne „auf OpenStreetMap“), Verpflegung „Rund ums Training“.
- **Namen der Krafteinheiten:** überall Push, Pull, Lower und Pull & Push (`WorkoutNames` in `coach_core`). Der
  Standardplan, die GymBook-Vorlagen, der Saisonplan („Heute“, Wochenziele, Phasentexte, `season-plan.json`), der
  Marathon-Hinweis und das Athletenprofil im Worker nutzen die neuen Namen; „Beine“ als Einheit heißt jetzt „Lower“
  (als Muskelgruppe bleibt es „Beine“). Gespeicherte Einheiten und Routinen mit alten Namen („Push A“, „Push & Pull
  B“, „Push + Pull“, „Beine“) heißen beim Lesen wie heute – wie `ExerciseAliases` ohne die gespeicherten Daten
  umzuschreiben; Routinen werden beim nächsten Sichern mit dem neuen Namen gespeichert. Der Schlüssel des
  GymBook-Imports (`gymbook:Tag:Name`) bleibt unverändert, damit nichts doppelt importiert wird. Die Fixture
  `today-cases.json` aus der Swift-App ist entsprechend angepasst (nur die Namen).
- **Musterwoche** steht nicht mehr im Wochenplan; „Wenn die Zeit knapp ist“ bleibt.
- **Wasser:** kleiner Knopf „+250 ml“ ohne doppeltes Plus, Menge und Ziel im gleichen Format, damit die Zeile nicht
  umbricht.
- **Plan erstellen:** Die lange Einheit lässt sich nur auf gewählte Trainingstage legen; fällt ihr Tag weg, rückt sie
  auf den letzten gewählten Tag.
- **Keine Grundlagen und Quellen mehr in der App:** Literaturangaben (Verpflegung „Grundlage“, Klammern wie „(ACSM
  2009)“), die aufklappbaren „Quellen“ unter Empfehlungen, „Belege“ im Chat und die Seite „Quellen und Regeln“ samt
  Schalter sind entfernt. Die Regeln und ihre Belege bleiben in `coach_core` (KI-Fakten, Worker-Prüfung, Export);
  „Eigene Quellen“ für die KI bleibt unter „KI und Automatisierung“. Der Einstellungswert `coach.showsEvidence` bleibt
  nur für unveränderte Sicherungen.
- **Zeitrechner:** Almere („Was bringt eine Verbesserung?“) mit Reglern für Schwimm-Pace, Rad-Geschwindigkeit,
  Lauf-Pace und Wechselzeit (`TriathlonTimes`, gleiche Formeln wie `RaceEstimate`); Marathon mit Regler für die Pace
  (Endzeit, 10 km, Halbmarathon, 30 km) und für eine Halbmarathonzeit (Spanne × 2,15–2,2, `MarathonTimes`). Regler
  nach rechts heißt immer schneller; „Zurücksetzen“ holt die Ausgangswerte, gespeichert wird nichts.
- **KI-Einstellungen:** Auswahl im Menüstil (`MenuPickerTile`): Titel links, Wert rechts, Erklärung in voller Breite
  darunter, statt einer Ausklappliste, die den Text auf eine schmale Spalte drückte.

## 2026-11-26 – Fotos gehen bei fehlgeschlagener Auswertung nicht mehr verloren

Rückmeldung des Nutzers (iPhone): Fotos wurden teils lange ausgewertet, dann schlug die Analyse fehl und das Foto war
weg; außerdem hing das gewählte Foto im Erfassen-Bildschirm ohne Rahmen zwischen den Knöpfen.

- **Foto gesichert, bis die Auswertung klappt:** `NutritionController.analyze` legt Foto und Beschreibung vor dem
  Aufruf der KI in der Warteschlange ab und löscht sie erst nach dem Erfolg (bzw. nach dem Eintragen). Vorher
  landete nur bei reinen Netzfehlern etwas in der Warteschlange; bei Zeitüberschreitung, „KI überlastet“ (502/503/504)
  oder ausgeschöpftem Kontingent (429) war das Foto verloren. Fällt die App während der Auswertung aus, bleibt das
  Foto ebenfalls erhalten.
- **Nach einem Fehlschlag** fragt ein Sheet (`AnalysisFailureSheet`): „Erneut versuchen“ (ohne neues Foto, öffnet wie
  bisher den Editor), „Später automatisch eintragen“ (nur bei vorübergehenden Fehlern: Netz, Zeitüberschreitung, 408,
  429, 5xx – nicht, wenn die KI auf dem Foto nichts erkannt hat oder die Anmeldung abgelehnt wurde) und „Verwerfen“.
  Schließen ohne Wahl lässt das Foto unter „Wartet auf Auswertung“ stehen; dort zeigt die Zeile Vorschaubild, Stand
  und Uhrzeit der Aufnahme, Antippen wertet sofort aus, Wischen löscht. Die frühere Meldung „Ohne Netz gespeichert“
  entfällt, weil ohne Netz dasselbe Sheet erscheint.
- **Automatisch eintragen** (`PendingMealService`): Gericht, Mengen und Makros aus der KI, Tag und Uhrzeit der
  Aufnahme (gewählter Tag zur Uhrzeit des Fotos), Mahlzeit wie vorgewählt, sonst laut KI, sonst nach Uhrzeit;
  bekannte eigene Lebensmittel haben Vorrang wie im Editor. Der Hinweis „Automatisch nachgetragen – bitte prüfen.“
  steht an der Mahlzeit. In der App läuft das beim Öffnen der Ernährung und bei Rückkehr in die App (mit
  „Rückgängig“), bei geschlossener App im Hintergrund: Android als einmalige WorkManager-Arbeit mit Netz und
  wachsendem Abstand, iOS als `BGProcessingTask` mit Netz (`io.github.hkrb7p794w.coach.meals`, in `Info.plist` und
  `AppDelegate` registriert); der regelmäßige Abruf (`BackgroundRefresh.run`) nimmt fällige Fotos zuerst mit.
  Eingetragene Mahlzeiten meldet eine Mitteilung („Mahlzeit nachgetragen“). Wann iOS die Aufgabe ausführt, entscheidet
  das System – meist, wenn das Gerät ruht und Netz hat. Automatische Versuche warten nach Fehlschlägen 2, 5, 15, 30,
  dann 60 Minuten (`PendingMealRetry`); bei einem nicht vorübergehenden Fehler hört das automatische Eintragen auf und
  das Foto wartet auf den Nutzer. Die Anfrage zählt als vom Nutzer ausgelöst (`AITrigger.user`), weil er sie gewählt
  hat. Im Hintergrund nur für den aktiven Benutzer.
- **Ablage als Dateien statt Einstellungen:** Je Mahlzeit eine JSON-Datei neben dem Foto im Ordner `pending-meals` des
  Benutzers. Der Hintergrundabruf läuft in einem eigenen Isolate mit eigenem Zwischenspeicher der Einstellungen; eine
  Liste in `nutrition.pendingAnalyses` hätte die App mit veraltetem Stand zurückgeschrieben und Mahlzeiten doppelt
  eingetragen. Eine Sperrdatei (`.lock`, exklusiv angelegt) verhindert, dass App und Hintergrund dieselbe Mahlzeit
  gleichzeitig auswerten; liegengebliebene Sperren (älter als 4 Minuten) werden übernommen. Die alte Liste wird beim
  ersten Laden in Dateien übernommen und der Schlüssel entfernt. Die Warteschlange war und ist nicht Teil von
  `AppBackup`.
- **Gewähltes Foto als Karte** (`SelectedPhotoCard`) mit Abstand zu den Knöpfen, Vorschau, Satz „Wird mit der
  Beschreibung ausgewertet und bis dahin gesichert.“ und „Entfernen“; während der Auswertung steht unter „Wird
  ausgewertet …“ zusätzlich „Foto ist gesichert“.

## 2026-11-27 – Bouldern aus WHOOP und im Wochenplan; kein Import aus dem WHOOP Strength Trainer

Rückmeldung des Nutzers: Bouldern, in WHOOP so erfasst und im eigenen Plan vorgesehen, wurde nicht als Sportart
erkannt; Wunsch, die Übungen des WHOOP Strength Trainers (Gewicht, Sätze) zu übernehmen.

- **WHOOP-Sportarten:** `WhoopImport.typeKey` bildet „rock climbing“/„climbing“ auf Klettern ab und jeden Namen mit
  „boulder“ auf Bouldern; „Climber“ und „Stairmaster“ sind Stepper (Cardio). Liefert WHOOP nur einen allgemeinen Namen
  („activity“, „other“) oder keinen, entscheidet die Sport-ID (Tabelle der WHOOP-Dokumentation, z. B. 60 = Rock
  Climbing, 123 = Strength Trainer). WHOOP kennt Bouldern inzwischen als eigene Sportart; die Liste der Sport-IDs in
  der Entwicklerdoku ist älter und führt sie nicht. `sport_name` ist Freitext (Beispiel der API: „running“), erkannt
  wird jeder Name mit „boulder“, unabhängig von Schreibweise und Zusätzen.
- **Einheit „Anderes“ mit Art:** Im Wochenplan lässt sich bei „Anderes“ die genaue Art wählen (Bouldern, Klettern,
  Yoga …; `SessionSlot.activity`, neu und optional im JSON, `id` unverändert). Der Plan zeigt dann „Bouldern“ statt
  „Yoga / Beweglichkeit / Wandern“. Abgleich: dieselbe Art ist erledigt; ein anderes Training aus „Anderes“ (Yoga statt
  Bouldern) zählt als „anders gemacht“, ein Spaziergang nicht. Ohne gewählte Art bleibt alles wie bisher. Eine eigene
  Sportart „Bouldern“ neben Laufen, Rad, Schwimmen und Kraft hätte das Profilformat (`TrainingSport`) und alle
  Auswertungen je Sportart verändert; die Art an der Einheit genügt für Plan und Abgleich.
- **Strength Trainer:** Die öffentliche WHOOP-API (v2) gibt zu Trainings nur Sportart, Zeiten, Strain, Puls, Energie,
  Strecke und Pulszonen heraus – keine Übungen, Sätze, Wiederholungen, Gewichte oder Volumenlast. Ein Import ist
  deshalb nicht möglich. Übungen mit Gewicht protokolliert die App selbst (Gym, Live-Einheit); die WHOOP-Aufzeichnung
  desselben Tages zählt mit ihr nur einmal.

## 2026-11-27 – „Route folgen“ bei gesperrtem Bildschirm

Wunsch des Nutzers; löst die Entscheidung vom 22.11.2026 („bewusst nicht: Ortung bei gesperrtem Bildschirm“) ab.

- **Ortung im Hintergrund nur während „Route folgen“:** iOS `UIBackgroundModes: location`, Freigabe „Beim Verwenden
  der App“ reicht (Ortung startet im Vordergrund, blaue Standortanzeige, `activityType: fitness`, keine automatische
  Pause an Ampeln). Android als Vordergrunddienst (`FOREGROUND_SERVICE_LOCATION`, geolocator) mit dauerhafter
  Mitteilung „Route folgen“; keine Freigabe „Immer“ nötig. Beenden stoppt die Ortung.
- **Warnung:** im Vordergrund Vibration wie bisher; ist die App im Hintergrund oder der Bildschirm gesperrt, eine
  Mitteilung „Abseits der Route“ bzw. „Ziel erreicht“ mit Ton und Vibration (Kanal `coach.route`, Wichtigkeit max).
  Zurück auf der Route oder wieder im Vordergrund wird sie entfernt.
- **Bildschirm:** bleibt nicht mehr automatisch an (Akku); der Sonnen-Knopf lässt ihn auf Wunsch an.
- **Garmin-Uhr:** Für Navigation am Handgelenk bleibt der Kurs (An Uhr senden). Laut Handbuch der Forerunner 265:
  *Navigation › Alarme* mit „Kursabweichung“ (Off Course) und „Abbiegehinweise“ (Turn Prompts), *Navigation ›
  Datenseiten* mit Karte, „Vorschau“ (Up Ahead), Kompass und Höhenprofil.

## 2026-11-27 – Karte auf der Garmin-Uhr (Schritt 1: Paket, Worker, Datenfeld-Grundgerüst)

Wunsch des Nutzers: auf der Forerunner 265 (ohne eingebaute Karten) eine Karte zum Navigieren – als Datenseite in
der normalen Laufaktivität, zurück zur Route bei Abweichung, Route unterwegs ändern, **ohne Handy** während des Laufs.

- **Datenfeld statt eigener App:** Laut SDK (Gerätereferenz) hat die 265 für Datenfelder 256 KB, ab API 5.0 dürfen
  Datenfelder im Vordergrund `makeWebRequest` nutzen. Die Laufaktivität bleibt Garmins eigene (Aufzeichnung, Runden,
  Pace); die Karte ist eine Datenseite. Tasten bekommt ein Datenfeld nicht, nur – je nach Uhr – Antippen.
- **Ohne Handy unterwegs:** Alles kommt vorher auf die Uhr: Route, Varianten (±2/±4 km bei Rundwegen) und das
  Wegenetz in einem Streifen von 400 m (Overpass, begehbare Wege und Straßen, Kreuzungen und auf 5 m vereinfachte
  Zwischenpunkte). Ein 10-km-Lauf im dichten Raster ergab rund 2500 Knoten und 28 KB.
- **Format `AIW1`** (`garmin/FORMAT.md`): binär, Meter um den Start als 16-Bit-Zahlen, Abbiegungen an Kreuzungen
  (ab 30° Richtungsänderung) und die Zuordnung Knoten → Routenabschnitt für den späteren Rückweg. Übertragung in
  Base64-Teilen zu 6000 Bytes (Größe einer Antwort an die Uhr ist nicht dokumentiert).
- **Kopplung ohne Eingabe auf der Uhr:** Die Uhr meldet ihren Geräteschlüssel (`uniqueIdentifier`) und zeigt einen
  Code (15 Minuten gültig); die App koppelt ihn mit dem Konto. Der Worker speichert nur den Hash des Schlüssels,
  höchstens fünf Routen je Person für 60 Tage (`worker/src/watch.ts`, KV `LEAGUE`).
- **Build:** Garmins Gerätedateien gibt es nur mit Garmin-Konto und bestätigter SDK-Lizenz; das entscheidet der
  Nutzer (Secrets). Ohne sie prüft CI mit einer minimalen eigenen Gerätebeschreibung (`garmin/ci/devices`) streng die
  Typen (Stufe 3) – installiert wird nur, was mit den offiziellen Dateien gebaut ist.
- **Schritt 1 enthält:** Koppeln, Laden, Karte in Laufrichtung (Netz, Route, Gelaufenes, Position), Restdistanz,
  Pace, Distanz, Hinweis 150 m vor Abbiegungen, Abseits-Warnung (roter Rand, Linie zum nächsten Routenpunkt),
  Antippen wechselt den Maßstab. **Folgt:** Rückweg über das Wegenetz (kürzester Weg), Wechsel auf Varianten und
  „Abkürzen zum Start“, Vibration, schnellere Darstellung (Raster statt aller Kanten je Bild) – erst nach dem Test auf
  der echten Uhr.

## 2026-11-27 – Garmin-Build: Testversion ohne Zugang, Lizenz-Hash im Lauf

Rückfrage des Nutzers zu Lizenz-Hash und Garmin-Passwort in GitHub.

- **Testversion ohne Garmin-Zugang:** Der Lauf legt die `.prg` immer als Artefakt ab (`aironludi-karte-test`, gebaut
  mit der minimalen Gerätebeschreibung), damit das Datenfeld ohne Konto und Lizenz ausprobiert werden kann.
- **Lizenz:** Der Lauf zeigt Link und aktuellen Hash in seiner Zusammenfassung, bestätigt aber nichts. Bestätigt wird
  nur über die Variable `CIQ_AGREEMENT_HASH`, die der Nutzer selbst setzt.
- **Zugangsdaten:** Empfehlung eines eigenen Garmin-Kontos nur für die Gerätedateien (ohne Zwei-Faktor-Anmeldung,
  die das Werkzeug nicht kann), damit das Konto der Uhr nicht in GitHub liegt. Das Werkzeug ist auf v0.8.4 festgelegt
  statt `master`. Korrektur: der Parameter heißt `--agreement-hash`.
- **Entwicklerschlüssel optional:** Zum Kopieren per USB reicht ein Schlüssel je Lauf.


## 2026-11-27 – Garmin: Worker-Adresse fest im Code statt nur als Einstellung

Erster Test auf der Forerunner 265: Das Datenfeld zeigte „Worker-Adresse fehlt“, obwohl der Build die Adresse in die
Einstellung `workerUrl` geschrieben hatte. Die Uhr behält gespeicherte Einstellungen, wenn die App ersetzt wird; der
Platzhalter der ersten Version blieb so stehen.

- Der Build setzt die Adresse jetzt in `garmin/source/WorkerConfig.mc` ein (Konstante `WORKER_URL`).
- Die Einstellung `workerUrl` ist standardmäßig leer und dient nur noch als Abweichung; steht dort nichts Gültiges
  (leer, Platzhalter, keine `http`-Adresse), gilt die eingebaute.
- Außerdem: Der Workflow ruft das Werkzeug unter seinem richtigen Namen `connect-iq-sdk-manager` auf und meldet eine
  fehlende Worker-Adresse in der Zusammenfassung.

## 2026-11-28 – Garmin: Uhr fragt selbst wieder nach Routen

Erster Test mit Kopplung: Die Uhr fragte nach dem Koppeln einmal nach Routen und danach nicht mehr; eine kurz darauf
gesendete Route kam erst nach einem Neustart der Laufaktivität an. Außerdem wurde der Hinweis „Keine Route …“ am
runden Rand abgeschnitten.

- Die Uhr fragt jetzt wieder nach: ohne Route alle 30 s, mit Route alle 2 min, solange das Handy verbunden ist.
- Läuft die Aktivität (Timer gestartet) und liegt eine Route vor, bleibt sie unverändert – unterwegs keine Abfragen
  und kein Austausch der Route mitten im Lauf.
- Statustexte werden mit `Graphics.fitTextToArea` umgebrochen und notfalls gekürzt.
- **Ohne Wegenetz weiter:** War Overpass nicht erreichbar, scheiterte „Karte auf die Uhr“ ganz. Jetzt geht die Route
  trotzdem auf die Uhr (mit Varianten, ohne Wege drumherum); die App sagt das dazu. Abbiegungen kommen dann aus der
  Form der Route (Knicke ab 55°, „leicht“ wäre bei kurvigen Wegen zu häufig).
- **Leichtere Abfrage:** Bis 16 km² fragt die App ein Rechteck ab statt Streifen um Route und Varianten (für Overpass
  viel leichter; beim Packen wird ohnehin auf 400 m um die Linien zugeschnitten). Grenze je Abfrage 40 s, je Spiegel
  50 s statt 90 s.

## 2026-11-29 – Neues App-Icon „AL-Flow“

Das bisherige Icon (vier Bildviertel mit Figuren) wird durch ein eigenes Zeichen ersetzt, das der Nutzer gewählt hat:
eine Linie, die als Welle (Schwimmen) beginnt und in ein A übergeht (Laufen), ein Laufrad als Querbalken (Rad) und ein
L, dessen Fuß in Hantelscheiben endet (Gym); A und L sind die Initialen. Farbverlauf Türkis → Blau → Violett → Pink →
Orange.

- **Quellen:** `docs/branding/` (SVG hell, dunkel und vereinfacht für kleine Größen). Daraus werden alle PNGs erzeugt.
- **iOS:** `AppIcon.png` (hell) und `AppIcon-Dark.png` für das dunkle Erscheinungsbild ab iOS 18; das getönte Symbol
  erzeugt das System. Der Worker übernimmt das Icon für die SideStore-Quelle wie bisher beim iOS-Deploy.
- **Android:** Bisher nur quadratische Bitmaps; ab Android 8 setzt der Launcher die in eine Maske und verkleinert sie.
  Jetzt Adaptive Icon (`mipmap-anydpi-v26`) mit weißem Hintergrund, Vordergrund in der Sicherheitszone und
  `monochrome`-Ebene für Themen-Symbole ab Android 13. Die Bitmaps `ic_launcher.png` bleiben als Rückfall.
- **Mitteilungen:** bisher `@mipmap/ic_launcher` als kleines Symbol. Android zeigt dort nur die Silhouette (farbiges
  Icon = weißes Quadrat), und ein Adaptive Icon als kleines Symbol führt unter Android 8.0/8.1 zu Abstürzen. Deshalb
  eigenes weißes Symbol `@drawable/ic_notification`; `res/raw/keep.xml` schützt es vor dem Ressourcen-Shrinking.

## 2026-11-29 – Mobility: Übungen als animierte Strichfigur

Wunsch des Nutzers: Bei Mobility-Übungen soll die Übung animiert zu sehen sein, so dass man wirklich erkennt, was zu
tun ist. Neue Funktion (die Swift-App zeigte nur die Schritte als Text).

- **Eigene Zeichnung statt Videos oder Bilder:** Keine fremden Inhalte (Lizenz), keine Assets, offline, hell und
  dunkel, jede Größe. Die Figur ist eine Strichfigur mit Kopf, gebogener Wirbelsäule (Katze und Kuh) und
  Gelenkpunkten; hinten liegende Glieder sind heller.
- **Bewegung als Daten in coach_core** (`DrillMotion`, `DrillMotions`): je Übung zwei bis acht Schlüsselbilder mit
  Haltezeiten. Hände und Füße werden als Zielpunkte angegeben, Ellbogen und Knie per inverser Kinematik berechnet –
  so bleiben Füße am Boden und Hände an Wand oder Bank, während sich der Körper bewegt; beim Umsetzen heben Füße kurz
  ab. Wo ein Glied in die Tiefe zeigt (90/90, Türrahmen, Wand-Slides, Taube), sind Ellbogen bzw. Knie fest vorgegeben.
- **Lesbarkeit:** Wo die Übung wirkt, ist türkis hervorgehoben; bei Schwung- und Kreisbewegungen zeigt eine
  gepunktete Bahn den Weg von Hand bzw. Fuß. Hilfsmittel (Wand, Bank, Türrahmen) sind gezeichnet. Seitenansicht ist
  Standard; 90/90 von oben, Offenes Buch vom Kopfende, Wand-Slides von vorne – jeweils mit Hinweis unter der Figur.
- **Halteübungen** zeigen das Hineingehen in die Position und halten sie dann etwa 2,5 s, dynamische Übungen laufen
  durchgehend. Bei „Bewegung reduzieren“ steht die Figur in der Zielhaltung. Für Bildschirmleser: „Animation: Name“.
- Tests: jede Übung hat einen Ablauf, Ziele sind erreichbar, nichts sinkt in den Boden.

## 2026-11-29 – Garmin: virtueller Wattmesser „AIronLudi-Watt“

Neue Funktion (Wunsch des Nutzers), kein Vorbild in Coach-App. Ein zweites Connect-IQ-Datenfeld zeigt die Leistung in
Watt ohne Hardware-Powermeter – auf Edge 540, Edge Explore 2 und Forerunner 265.

- **Eigenes Projekt** `garmin/power/` mit eigener App-ID statt einer Seite in der Karte: anderes Gerätespektrum
  (Edge), keine Kopplung, kleiner Speicherbedarf für den Edge Explore 2 (Geschwindigkeit, Höhe und Sensoren kommen
  über `Activity.Info`). Berechtigungen `FitContributor` sowie – für die Windvorhersage, siehe nächster Abschnitt –
  `Communications` und `Positioning`; `minApiLevel` 3.2.0 (`Activity.getProfileInfo` für die automatische Sportart).
- **Logik auf dem Gerät, nicht in `coach_core`:** Das Feld läuft ohne Handy, die Rechnung muss in Monkey C sein. Tests
  deshalb als Connect-IQ-Unit-Tests (`PowerTests.mc`); CI baut den Testbuild mit (Typprüfung). Ausführen geht nur im
  Simulator mit Garmins Gerätedateien (README, Abschnitt 5).
- **Modell:** Rad klassisch (Roll-, Hangabtriebs-, Beschleunigungs- und Luftwiderstand, Antrieb 97,5 %); Lauf mit
  ECOR 1,04 J/kg/m und Minettis Steigungskurve als Faktor, damit es bergab keine negativen Werte gibt. Laufdynamik
  bleibt außen vor (nur mit Zubehör, kaum Einfluss). Formeln und Standardwerte: `garmin/power/README.md`.
- **Echter Wattmesser zuerst** (abschaltbar): Liefert `currentPower` einen Wert (Pedale, FR-265-Laufleistung), zeigt
  das Feld ihn – ein Feld für alle Räder.
- **FIT-Feld ohne `nativeNum`:** Die virtuelle Leistung erscheint in Garmin Connect als eigenes Diagramm, aber nicht
  als „Leistung“, damit sie echte Messwerte nicht überschreibt und Belastungswerte (TSS, Strava) nicht verfälscht.
- **Puls-Anker** standardmäßig aus: Er macht Wind sichtbar, setzt aber FTP und Schwellenpuls voraus und reagiert
  träge; begrenzt auf ±30 %.
- **CI:** Bei den Edge-Geräten skaliert der Compiler das 60-px-Startsymbol und warnt; diese eine Warnung bricht den
  Build des Watt-Felds nicht ab (Datenfelder zeigen dort kein Symbol), alle anderen schon.

## 2026-11-29 – Garmin-Watt: Wind aus der Vorhersage und Selbstkalibrierung des CdA

Wunsch des Nutzers: eine verlässliche Alternative ohne Wattmesser. Die größten Fehler der virtuellen Watt im Flachen
sind Wind und der geschätzte CdA (`garmin/power/README.md`).

- **Wind aus der Vorhersage** (Standard): Der Worker liefert für ein 3×3-Raster (≈ 28 km Abstand) um den Startort den
  stündlichen Wind von Open-Meteo (frei, ohne Schlüssel, für nicht kommerzielle Nutzung) für eine Stunde zurück bis
  acht voraus. Geladen wird beim Öffnen des Profils mit Handy, gespeichert auf dem Gerät – unterwegs geht es ohne
  Handy, mit Handy wird alle 15 min nachgeladen. Gegenwind aus Fahrtrichtung, auf Fahrerhöhe umgerechnet (Faktor 0,65 /
  0,5 / 0,35 je Strecke statt eines festen Werts, weil Windschutz stark schwankt).
- **Endpunkt ohne Anmeldung** (`/v1/weather/wind`): Das Datenfeld hat kein Token und keine Kopplung (anders als die
  Karte). Vertretbar, weil nur öffentliche Wetterdaten herausgehen; der Ort kommt auf 0,1° gerundet an (auch die Uhr
  rundet schon), wird weder gespeichert noch protokolliert, und je Rasterzelle geht höchstens alle 30 min eine Anfrage
  an Open-Meteo (Cache-API). Worker-Version 0.6.0.
- **Selbstkalibrierung über die Energiebilanz je Rollabschnitt** statt über die momentane Verzögerung: Die gefilterte
  Beschleunigung hinkt 2–3 s nach und verstärkt GPS-Rauschen; in der Nachrechnung lag sie rund 6 % daneben, die Bilanz
  bei etwa 2–3 %. Nur mit Trittfrequenzsensor (sonst ist Rollenlassen nicht erkennbar). Median der letzten
  15 plausiblen Abschnitte ab 8, damit gebremste Abschnitte nicht durchschlagen. Vorrang: eigener CdA > gelernter >
  Liste. Gelernt wird auf dem Gerät; die Garmin-Connect-App zeigt den Wert nur an.
- Beim Rollenlassen kein Puls-Anker mehr (sonst hätte er 0 W wieder angehoben).

## 2026-12-02 – Widget „Erholung & Belastung“

Wunsch des Nutzers (Bildschirmfoto eines anderen Homescreen-Widgets): Erholung und Belastung als Widget wie die Ringe
auf „Heute“. Neue Funktion, kein Gegenstück in der Swift-App.

- **Inhalt:** außen der Erholungsring, innen der Belastungsring (0–21), links Erholung mit HRV der letzten Nacht,
  rechts Belastung mit den heute verbrannten Aktivkalorien, oben klein Wasser und Body Battery. Klein: nur die Ringe
  mit beiden Werten. Antippen öffnet „Heute“.
- **Gleiche Rechnung wie der Reiter:** `TodayController.strain` (aus `TodayScreen` herausgezogen) und
  `TodayKpis.recovery`/`strain`; der Widget-Stand bekommt das optionale Feld `vitals` (`WidgetVitals`, Texte fertig
  formatiert, Einordnung als `KpiStatus`). Ältere Stände ohne das Feld bleiben lesbar; am neuen Tag zeigt das Widget
  nichts Geschätztes, sondern bittet ums Öffnen.
- **Farben:** Erholung nach Einordnung (Ampel), Belastung blau – eine Menge ohne Bewertung (UI-Regel).
- **Begriff HRV** statt „HFV“ wie im Vorbild, damit überall dieselbe Schreibweise steht (Glossar).
- Das zweite Widget auf dem Bildschirmfoto (Einheit, Kalorien übrig, Woche) ist das bestehende Widget „Heute“
  (mittelgroß, Body Battery in den Widget-Optionen abschaltbar).

## 2026-12-02 – Ring-Widgets: Übersicht, Schlaf, Erholung, Belastung, Fitnessalter

Wunsch des Nutzers (Bildschirmfotos der Widget-Galerie eines Fitness-Armbands): dieselbe Auswahl an Ring-Widgets für
den Homescreen. Übernommen werden Aufbau und Inhalte, nicht Marke, Logo oder Name (in der Mitte bzw. Ecke steht das
eigene Symbol `bolt.heart.fill`, in der Kopfzeile „AIRONLUDI“).

- **Widgets** (iOS und Android, dunkle Karte): „Übersicht“ klein (Doppelring, unten Erholung und Belastung) und
  mittelgroß (links Erholung mit HRV, rechts Belastung mit Aktivkalorien; HRV/Kalorien in den Widget-Optionen
  abschaltbar), „Schlaf, Erholung, Belastung“ (mittelgroß, drei Ringe), „Schlaf“, „Erholung“, „Belastung“ (je ein Ring),
  „Fitnessalter“ (Wert der Uhr, „x Jahre jünger/älter“ gegen das Lebensalter aus dem Garmin-Profil).
- **Kopfzeile aller Ring-Widgets:** Serie mit Flamme links (wie die übrigen Widgets), Body Battery rechts (statt des
  Akkus des Armbands; vom Vortag nicht gezeigt). Wasser steht nicht mehr in der Übersicht.
- **Daten:** `WidgetVitals` hat zusätzlich Schlaf (`TodayKpis.sleep`), Fitnessalter (jüngster Wert der letzten
  120 Tage) und Lebensalter; das JSON bleibt flach und rückwärtskompatibel (Stände der ersten Version ohne Schlaf und
  Fitnessalter bleiben lesbar).
- **Farben:** Erholung nach Einordnung, Belastung blau, Schlaf blaugrau (Mengen ohne Bewertung nicht in Ampelfarben).

## 2026-12-02 – Sperrbildschirm-Widgets im Stil der Ring-Widgets

Wunsch des Nutzers (Bildschirmfotos der Sperrbildschirm-Galerie eines Fitness-Armbands), nur iOS – Android kennt keine
Sperrbildschirm-Widgets.

- **Rund:** Schlaf, Erholung, Belastung (voller Ring mit Symbol und Wert), Stress (offener Bogen, Garmin-Durchschnitt
  0–100), Schritte (Ring zum Ziel 10.000; die App hat kein eigenes Schrittziel, daher fest in `WidgetVitals.stepGoal`).
- **Rechteckig:** „Tageszusammenfassung“ (Schlaf, Erholung, Belastung) und „Leistung“ (Aktivkalorien, HRV der letzten
  Nacht, Ø-Puls von heute aus dem Pulsverlauf), je drei Spalten mit Trennlinien.
- **Farben:** dieselben wie bei den Ring-Widgets (Erholung nach Einordnung, Belastung blau, Schlaf blaugrau, Stress
  orange, Schritte grün). iOS zeichnet Sperrbildschirm-Widgets einfarbig; Farben erscheinen nur, wo das System farbig
  darstellt (`widgetRenderingMode == .fullColor`), sonst bleibt alles einheitlich weiß.
- **Daten:** `WidgetVitals` um Schritte, Stress und Ø-Puls erweitert (optional, rückwärtskompatibel).

## 2026-12-02 – Live-Aktivität der Krafteinheit im Stil von Trainings-Armbändern

Wunsch des Nutzers (Bildschirmfotos von Live-Widgets eines Fitness-Armbands: Puls mit Zonen, Lauf mit Strecke und
Tempo, Krafttraining mit Satz/Pause).

- **Umgesetzt – Krafteinheit:** dunkle Karte; oben Übung, „→ nächste Übung“ und Plakette SATZ/PAUSE/FERTIG; in der
  Mitte Satz „3/5“, Wiederholungen und Gewicht groß, rechts die Uhr im Ring (Pause zählt herunter, ein laufender
  Satz zählt seit Pausenende bzw. letztem Satz hoch); unten Gewicht ± und Wdh. ± (ohne Entsperren), „Pause
  überspringen“ und „Satz“. Neue Felder `setNumber`, `setCount`, `setStartedAt` (optional, ältere Aktivitäten bleiben
  lesbar); `GymController.activeSince` merkt den Beginn des Satzes. Android: Uhr zählt im laufenden Satz hoch,
  „Satz 3/5“ in der Kopfzeile.
- **Nicht umgesetzt – Puls mit Zonen und Lauf/Rad live:** Die App zeichnet keine Ausdauer-Einheiten auf und hat keine
  Live-Pulsquelle; Puls, Strecke und Tempo kommen erst nach dem Sync von Garmin, Health oder WHOOP. Eine Live-Anzeige
  bräuchte eine Bluetooth-Verbindung zu einem Pulssender (Garmin „Herzfrequenz übertragen“, Brustgurt) bzw. eine
  eigene GPS-Aufzeichnung – doppelt zur Uhr und nur auf einem echten Gerät prüfbar. Vorgemerkt als eigener Schritt:
  Pulssender per Bluetooth, dann Puls und Zone auch in der Kraft-Karte.

## 2026-12-02 – Gewichte automatisch anpassen abschaltbar

Wunsch des Nutzers: Die Vorbelegung der Gewichte hatte nach einer Pause von über drei Wochen etwa 10 % weniger
angesetzt (Wiedereinstieg), und im Plan erhöhte Gewichte wurden vom Verlauf überdeckt. Neue Einstellung, kein
Gegenstück in der Swift-App.

- **Schalter** unter Einstellungen → Kraft, neben „Aufwärmsätze vorschlagen“: „Gewichte automatisch anpassen“
  (`GymSettings.adjustsWeights`, JSON-Schlüssel `adjustsWeights`, Standard an – ältere Daten verhalten sich wie bisher).
- **An:** unverändert die Doppelprogression (`GymProgression`): Steigerung, Wiedereinstieg mit −10 %, sonst wie beim
  letzten Mal.
- **Aus:** Gewicht und Wiederholungen aus Plan bzw. Routine; hat die Übung dort kein Gewicht, Arbeitssätze der
  letzten Einheit (ohne Aufwärmsätze). Übungen mit Unterstützung (negatives Gewicht) bleiben wie beim letzten Mal.
- Die Empfehlungen in der Progressionsübersicht bleiben sichtbar; der Schalter betrifft nur die Vorbelegung.

## 2026-12-02 – Widgets: Anzeigen frei wählbar, jede Anzeige springt an ihre Stelle

Wunsch des Nutzers: Die einzelnen Anzeigen der Widgets sollen gegen andere austauschbar sein (keine Doppelungen bei
mehreren Widgets), und Antippen soll direkt ins Erfassen, in die Gym-Einheit, den Trainingsplan oder die Gesundheit
führen statt auf „Heute“.

- **Katalog** `WidgetTile` (Swift) bzw. `WidgetTiles` (Kotlin), gleiche Schlüssel: Training heute, Gym, Kalorien
  übrig, Protein, Wasser, Woche, Body Battery, Erholung, Belastung, Schlaf, HRV, Schritte, Stress, Aktivkalorien,
  Ø Puls. Jede Anzeige kennt Wert, Ring, Farbe und Ziel.
- **Frei wählbar:** Heute (vier Plätze, klein die ersten beiden), Übersicht (zwei Zusatzwerte), Drei Ringe (drei
  Plätze), Schlaf/Erholung/Belastung als Einzelring (je ein Platz, eigener Standard), Sperrbildschirm rund (je ein
  Platz) und rechteckig (drei Plätze). iOS: „Widget bearbeiten“; Android: Auswahl beim Hinzufügen bzw. „Widget
  bearbeiten“ (Liste der Plätze, Antippen wählt die Anzeige). Ernährung, Mahlzeiten, Gym und Health bleiben
  Themen-Widgets mit ihrer bisherigen Auswahl.
- **Ziele:** neue Routen `plan` (Reiter Plan), `week` („Deine Woche“ bzw. Saisonplan), `sleep` (Schlaf-Coach),
  `bodyBattery` (Body Battery). Kalorien → Erfassen, Protein/Wasser → Ernährung, Gym → Einheit starten bzw.
  fortsetzen, Training → Trainingsplan, Erholung/HRV/Schritte/Stress/Ø Puls → Gesundheit, Belastung/Aktivkalorien →
  Heute. Health-Widget nach gewähltem Wert, Gym-Widget „Nächstes Training“ → Einheit starten.
- **Grenze von iOS:** Nur mittelgroße und große Widgets können je Bereich ein eigenes Ziel haben. Kleine Widgets und
  Sperrbildschirm-Widgets haben genau ein Ziel – das der gewählten bzw. ersten Anzeige (Heute klein: „Heute“;
  Ernährung klein und Sperrbildschirm: Erfassen). Android erlaubt je Anzeige ein Ziel in allen Größen.
- **Routen ohne eigene Ansicht** (Heute, Ernährung, Trainingsplan) wählen nur den Reiter und bleiben nicht mehr als
  offene Aktion stehen (`openRoute`).

## 2026-12-02 – Widget-Darstellung: Automatisch, Liquid Glass, Dunkel; Anzeigen ausblenden

Rückmeldung des Nutzers: Das obere Widget (Übersicht) war „plötzlich dunkel“ – die Ring-Widgets hatten bewusst eine
feste dunkle Karte, passten aber nicht zu den übrigen Widgets im hellen Design.

- **Standard „Automatisch“** für alle Homescreen-Widgets: Hintergrund und Texte folgen dem System (hell/dunkel) wie
  die übrigen Widgets; Ringfarben hell kräftiger (Kontrast auf hellem Grund), dunkel leuchtender
  (`Color.adaptive`, Android `values-night`).
- **„Liquid Glass“** (wählbar): wie das Clean Liquid Design der App (`LiquidTheme`) – ruhiger Grund mit weichen
  Farbflächen, halb deckende Glasschicht, Lichtkante; hell und dunkel. Deckend gerendert, damit Text auf jedem
  Hintergrundbild lesbar bleibt (iOS kann Widgets nicht durchscheinen lassen; im iOS-Modus „Klar“/„Getönt“ legt das
  System selbst echtes Glas darüber).
- **„Dunkel“** (wählbar): die bisherige dunkle Karte. Unter Android nur für die Ring-Widgets; die übrigen
  Android-Widgets haben Automatisch und Liquid Glass.
- **„Leer (ausblenden)“** als Anzeige: blendet einen Platz aus (Heute, Drei Ringe, Zusatzwerte der Übersicht,
  Sperrbildschirm rechteckig).
- **Android-Einstellungen** als Menü je Widget (Anzeigen, Darstellung, Ein/Aus); alle Widgets sind über „Widget
  bearbeiten“ einstellbar.
- **Mehrere Benutzer:** Die Einstellung gehört zum platzierten Widget (iOS speichert sie selbst, Android je
  Widget-ID); die Werte kommen immer vom angemeldeten Benutzer – beim Benutzerwechsel wird der Stand geleert und neu
  geschrieben (`UserSession`).

## 2026-12-02 – Ecken oben links und rechts der Ring-Widgets wählbar

Rückmeldung des Nutzers: In der Übersicht ließen sich die Anzeigen oben links (Serie) und oben rechts (Body Battery)
nicht anpassen.

- Neue Plätze „Oben links“ (Standard Serie) und „Oben rechts“ (Standard Body Battery) für alle Ring-Widgets
  (Übersicht, Drei Ringe, Schlaf/Erholung/Belastung, Fitnessalter); jede Anzeige des Katalogs oder „Leer“.
- Neue Anzeige „Serie“ im Katalog (`streak`), auch für alle anderen Plätze nutzbar.
- Mittelgroß (iOS) und immer unter Android öffnet jede Ecke ihre Seite; ohne Wert bleibt die Ecke frei.

## 2026-12-02 – Alle Widgets vollständig anpassbar

Wunsch des Nutzers: bei allen Widgets alles individuell anpassen können.

- **Übersicht:** auch die Ringe sind wählbar („Ring außen“, Standard Erholung; „Ring innen“, Standard Belastung);
  die großen Werte links und rechts gehören zu den Ringen.
- **Ernährung (mittel):** vier Plätze (Standard Kalorien, Protein, Wasser-Knopf, Erfassen); neue Anzeigen
  „Wasser +250 ml (Knopf)“ (trägt direkt ein, auch in Heute nutzbar) und „Mahlzeit erfassen“. Sperrbildschirm
  rechteckig: die ersten drei Werte. Android: drei Ringe wählbar, der Wasser-Knopf bleibt darunter.
- **Mahlzeiten:** jede Mahlzeit ein-/ausblendbar (alle aus zeigt alle).
- **Gym (mittel, iOS):** drei Plätze aus Nächstes Training, Letzte Einheit, Woche.
- **Kopfzeile rechts** (Standard Serie bzw. Mahlzeiten-Serie) wählbar bei Heute, Ernährung, Mahlzeiten und unter iOS
  auch bei Health und Gym; neue Anzeige „Mahlzeiten-Serie“.
- **Drei Ringe:** Titel ein/aus.
- Fest bleiben nur Inhalte, die das Widget ausmachen: Tagesampel als Überschrift (Heute), Hauptwert-Auswahl bei
  Ernährung/Health/Gym (wie bisher), das Fitnessalter selbst. Android Health und Gym zeigen rechts oben weiter
  „von gestern“ bzw. nichts.

## 2026-12-02 – Schritte und Kalorien: eine 0 sperrt keine andere Quelle mehr

Rückmeldung des Nutzers: Schritte im Widget auf 0. Garmin liefert die Schritte (`totalSteps` der
Tageszusammenfassung); bis die Uhr mit Garmin Connect synchronisiert, steht dort für heute aber 0. Die
Zusammenführung nahm je Datenart die erste Quelle mit Wert – eine 0 von Garmin sperrte so echte Werte aus Apple
Health bzw. Health Connect.

- **Zählwerte** (Schritte, Kalorien): Hat die bevorzugte Quelle nur 0, zählt die nächste Quelle mit echtem Wert;
  haben alle nur 0, bleibt es bei der bevorzugten (`MetricsMerge`, Abweichung von `DataSourceTests.swift` um diesen
  Fall erweitert, die bisherigen Fälle gelten unverändert).
- **Aktivkalorien im Widget:** fehlen sie, aus Gesamt- minus Grundumsatz (Garmin liefert teils nur diese).
- **Schritte von Garmin** werden unter `totalSteps` (Connect) und `steps` (Tageszusammenfassungen der Garmin-APIs) gelesen.

## 2026-12-02 – Garmin-Konto: Tageszusammenfassung, Stress, SpO2, VO2max zuverlässig

Rückmeldung des Nutzers: Schritte, Aktivitäts- und Ruhekalorien, Stress, SpO2 und VO2max kamen nicht an, Puls,
Schlaf und Trainingsbereitschaft schon. Abgleich mit python-garminconnect:

- **Profilname:** Die Tageszusammenfassung (`/usersummary-service/usersummary/daily/{Profilname}`: Schritte,
  Kalorien, Stress) braucht den Profilnamen. Er wurde nur bei der Anmeldung gespeichert; fehlte er, wurde die
  Zusammenfassung ohne Meldung übersprungen. Jetzt wird er bei jedem Abruf bei Bedarf über `socialProfile`
  nachgeladen (`ensureDisplayName`, wie `_require_display_name`); fehlt er weiter, meldet der Abruf das.
- **Ohne Profilnamen** zusätzlich über das Konto: Schritte je Tag (`/usersummary-service/stats/steps/daily`), Stress
  (`/wellness-service/wellness/dailyStress`), SpO2 (`/wellness-service/wellness/daily/spo2` – der bisherige Pfad
  `spo2acclimation` liefert die Höhenanpassung), VO2max (`/metrics-service/metrics/maxmet/daily`) und Fitnessalter
  (`/fitnessage-service/fitnessage/{Tag}`). Die bisherigen Abrufe bleiben; spätere Antworten ergänzen sie.
- **Garmin-Diagnose:** Antworten des Kontos werden wie die übrigen abgelegt („Konto /…“), damit Feldnamen sichtbar
  sind.

## 2026-12-02 – Garmin-Karte: Wegenetz im Raster statt alles je Bild

Erster Lauftest auf der Forerunner 265 (19 KB, drei Varianten): Das Datenfeld stürzte ab, sobald die Karte gezeichnet
wurde. `CIQ_LOG.YML`: zweimal „Watchdog Tripped Error – Code Executed Too Long“ in `drawMap`, in der Schleife über alle
Wegstücke. Jedes Bild ging durch das ganze Netz (rund 2000 Wegstücke) und las jede Koordinate über drei verschachtelte
Aufrufe aus dem ByteArray; der Sichtbereich war zudem doppelt so groß wie nötig.

- Route beim Laden in Listen ausgepackt; Wegenetz in Portionen (600 Knoten bzw. 300 Wegstücke je Sekunde aus
  `compute()`), dabei in ein Raster aus 200-m-Kacheln einsortiert. Bis das fertig ist (wenige Sekunden), zeigt die
  Karte nur die Route.
- Gezeichnet werden nur Kacheln im Sichtbereich (halbe Bildschirmbreite, wegen der Drehung × 1,42), höchstens 600
  Wegstücke je Bild.
- Wegstücke, deren beide Enden mehr als eine Kachel außerhalb des Sichtbereichs liegen, fehlen dann am Rand – bei
  Wegstücken unter 200 m kommt das praktisch nicht vor.
- **Rundweg am Start:** Der zweite Test zeigte „noch 0,0 km“ am Start einer Runde – Start und Ziel liegen am selben Ort,
  der Abgleich nahm das Ende. Abschnitte mehr als 150 m vor dem bisherigen Fortschritt zählen jetzt schlechter
  (0,2 m Abstand je Meter Sprung, abseits der Route 0,05), der Anfang gewinnt.

## 2026-12-02 – Reiter „Plan“ heißt „Training“, Gesundheit auch dort; Schritte violett

Rückmeldung des Nutzers: Gesundheit unter „Plan“ nicht zu finden; „Plan“ passt als Name nicht.

- **Reiter „Training“** statt „Plan“ (wie in der Swift-App, Pfad bleibt `/plan`, Links und Routen unverändert): er
  enthält Belastung, Woche, Ausdauerplan, Gym, Routen und Verpflegung – also mehr als den Plan.
- **Kachel „Gesundheit“** auch im Reiter Training (Morgenbericht, Body Battery); im Verlauf bleibt sie.
- **Schritte in den Widgets violett** statt grün: Grün ist eine Bewertung (Ampel), Schritte sind eine Menge.

## 2026-12-02 – Überschrift des Heute-Widgets wählbar, Anzeige „Ruhepuls“

- **Überschrift** des Heute-Widgets (Standard: Tagesampel mit Empfehlung, z. B. „Locker / verkürzt“) ist frei
  wählbar: jede Anzeige des Katalogs („Erholung 77 %“) oder „Leer“; neue Anzeige „Tagesampel (Empfehlung)“.
- **Ruhepuls** als Anzeige im Katalog (Wert des Morgenberichts mit Einordnung) – damit auch in der Übersicht (Ringe,
  Zusatzwerte, Ecken) und allen übrigen Plätzen wählbar.

## 2026-12-02 – Belastungsring: Kraft zählt mit, Rot nur bei echtem Zuviel, „Jetzt dran“ erledigt

Rückmeldung des Nutzers: Nach „Pull“ stand im Belastungsring 2,1 in Rot, darunter „Locker / verkürzt“ mit
„Geplante Einheit erledigt“. Ursache: Der Wert kam aus dem Puls über den ganzen Tag, die Farbe aus der Einordnung der
Belastungspunkte gegen den üblichen Tag („hoch“ an einem lockeren Tag war immer rot).

- **Kraft im Strain aus dem Puls:** Der Puls zeigt Muskelarbeit kaum. Beim Strain aus dem Pulsverlauf kommen die
  Punkte des heutigen Krafttrainings (Uhr und Gym der App, `DailyStrain.strengthDone`) mit derselben Umrechnung wie
  Geplantes obendrauf (2,5 gewichtete Pulsminuten je Punkt); Zeile unter dem Ring „Puls + Kraft“. WHOOP-Werte
  bleiben unverändert. Abweichung vom Swift-Verhalten, dort gab es den Strain aus dem Puls nicht.
- **Farbe:** „Hoch“ ist nur noch rot an einem Pausetag oder an einem lockeren Tag mit noch Geplantem; ist alles
  erledigt, orange (Hinweis). „Sehr hoch“ bleibt rot.
- **„Jetzt dran“ (Saisonplan):** Ist alles Geplante erledigt, heißt die Überschrift „Erledigt – Rest locker“ bzw.
  „Erledigt – Rest erholen“; die Tagesampel steht darunter („Erholung: Locker / verkürzt“). Die Begründung der Ampel
  beginnt mit „Grund:“, damit sie nicht als Erklärung des Belastungsrings gelesen wird.

## 2026-12-02 – App-Icon überarbeitet: Welle im A, Rad als Punkt, Laufschuhe

Auf Wunsch des Nutzers (Skizze) wird „AL-Flow“ umgebaut; Farbverlauf, Strichstärken, weißer Hintergrund und das L mit
Hantelscheiben bleiben.

- **Schwimmen:** Die Welle vor dem A entfällt; stattdessen bilden zwei Wellenlinien („≈“) den Querstrich des A.
- **Rad:** steht als Punkt zwischen A und L auf der Grundlinie, mit gleichem Abstand zum A-Bein, zur Schuhspitze und
  zum L.
- **Laufen:** Die Beine des A tragen Laufschuhe (gewölbte Schnürpartie, runde Zehenbox, Sohle mit Zwischensohlen-Linie,
  runde Ferse).
- **Kleine Größen:** vereinfachte Fassung (`app-icon-klein.svg`: kräftigere Striche, Rad ohne Speichen, eine
  Hantelscheibe) für Android mdpi/hdpi, Themen-Symbol und Mitteilungssymbol; dort ohne Sohlenlinie, weil die nur als
  Aussparung funktioniert.
- Technischer Aufbau (Adaptive Icon, `monochrome`, `ic_notification`, `keep.xml`, iOS hell/dunkel) unverändert.

## 2026-12-03 – Trainings verschwinden nicht mehr; Hinweis, wenn Freunde die eigenen Trainings nicht sehen

Rückmeldung: Eingetragene Trainings (Schwimmen am Dienstag, Kraft am Montag) verschwanden ein bis zwei Tage später; der
Wochenplan meldete sie danach als verpasst. Außerdem sah eine befreundete Person Ludis Trainings, Ludi ihre aber nicht.

- **Ursache WHOOP-Abruf:** Abgefragt wurde ab dem letzten Abruf minus zwei Tage – mit Uhrzeit (z. B. Dienstag 9:30).
  Als „bei WHOOP gelöscht“ galten aber alle fehlenden Trainings ab dem ganzen Tag (Dienstag 0:00). Ein Training vom
  Morgen des Starttags kam also nicht mit und wurde entfernt, sobald nach einem früheren Abruf am selben Tag erneut
  abgerufen wurde – praktisch jedes Training rund zwei Tage später. Jetzt: Abfrage ab Mitternacht des Starttags,
  gelöscht wird erst ab dem Tag danach (`WhoopImport.syncRange`; ein Tag Abstand, weil WHOOP-Tage in der Zeitzone des
  Trainings stehen, der Abfragebeginn in der des Geräts). Eine fehlende oder unlesbare Seite (z. B. 404) gilt als
  unvollständig und löscht nichts.
- **Wiederherstellung:** Einmalig nach dem Update ruft der WHOOP-Abgleich die Trainings der letzten 90 Tage erneut ab
  (`whoop.workoutsRestored`). Zu Unrecht entfernte kommen so zurück. Wer inzwischen von Hand nachgetragen hat, hat die
  Einheit danach unter Umständen doppelt (die nachgetragene lässt sich im Wochenplan löschen; liegt sie zeitlich auf
  dem WHOOP-Training, entfernt sie die Erkennung doppelter Einheiten von selbst).
- **Leerer Abruf löscht nichts** (`SyncLedger.reconcile`): Liefert ein vollständiger Abruf kein einziges Element, ist
  das fast immer „nicht lesbar“ (Health-Freigabe nach dem Neusignieren mit SideStore weg – iOS meldet dann still eine
  leere Liste –, Anbieter gestört), kaum „alles gelöscht“. Preis: Wer beim Anbieter das einzige Training im Zeitraum
  löscht, behält es in der App.
- **Ersetzt nur, solange das Original da ist** (`SourceStore.recordActivities`, `ActivityMerge.hasDuplicate`): Bisher
  blieb eine Doppelte (z. B. Health-Kopie eines WHOOP-Trainings) für immer ersetzt. Verschwand das Original, fehlte die
  Einheit ganz. Liefert der Anbieter eine ersetzte Aufzeichnung erneut und gibt es keine Doppelte eines anderen
  Anbieters mehr, gilt sie wieder. Abweichung vom Swift-Verhalten (dort „bleibt ersetzt“).
- **Freunde:** Trainings gehen nur mit „Trainings automatisch teilen“ (Standard aus, Datenschutz) von selbst an
  Freunde; die befreundete Person hatte es aus, Ludi an. Der Standard bleibt aus. Neu: Im Verlauf („Alle“, „Freunde“)
  steht mit Freunden und ausgeschaltetem Teilen der Hinweis „Freunde sehen deine Trainings nicht“ mit „Automatisch
  teilen“ und „Nicht jetzt“ (`social.autoShareHintDismissed`). Der Text unter dem Schalter im Konto nennt den Reiter
  jetzt „Verlauf“ statt „Aktivitäten“.

## 2026-12-04 – Garmin-Karte: Route gilt für einen Lauf

Rückmeldung: Eine irgendwann gesendete Route startete mit jeder Laufeinheit, auch ohne Absicht, sie zu laufen. Ursache:
Das Datenfeld behielt die zuletzt geladene Route für immer; auch eine leere Liste beim Worker ließ sie stehen.

- **Ein Lauf** (`MapField.onTimerReset`, `WatchSync.finish`): Endet eine Aktivität (gespeichert oder verworfen), in
  der die Route geladen war, und war man wirklich unterwegs (ab 1 km oder 10 Minuten), merkt sich die Uhr die Route
  als gelaufen (Kennung und Sendezeit, `done`) und löscht sie. Sie lädt sie danach nicht wieder; erst eine neu
  gesendete Route erscheint – auch dieselbe Route, noch einmal gesendet (neue Sendezeit). Gezählt wird jede Aktivität,
  nicht nur eine, die der Route gefolgt ist: Wer die Route nicht wollte, ist ihr gerade nicht gefolgt.
- **Von der Uhr nehmen** (App, *An Uhr senden*): löscht alle für die Uhr bereitliegenden Routen beim Worker (alle,
  damit keine ältere nachrückt). Steht beim Worker keine Route mehr, vergisst die Uhr ihre bei der nächsten Abfrage
  (Datenfeld offen, Handy in der Nähe, nicht während einer Aktivität mit Route).
- **Ohne Route** zeigt die Seite Pace und Distanz wie ein normales Datenfeld, darüber „Keine Route“.
- Verworfen: Ablaufdatum je Route (eine am Vorabend gesendete Route soll am Morgen noch da sein; „ein Lauf“ deckt den
  Fall ab) und Abfrage auf der Uhr beim Start (Datenfelder haben auf der FR265 keine Eingabe vor dem Start).

## 2026-12-04 – „Am Wasser“: Runde folgt dem Ufer

Rückmeldung: Mit *Am Wasser* geplante Runden führten nicht an den nahen Kanal und auch sonst an kein Gewässer.
Ursachen in der bisherigen Umsetzung (Abschnitt „Wegarten“ oben):

1. **Abfrage abgeschnitten:** `out skel qt 2000` sortiert nach Kacheln; die Höchstzahl schnitt damit eine Ecke des
   Suchgebiets ab, oft nicht die am Start. Jetzt ohne `qt` (Sortierung nach Kennung, über das Gebiet verstreut) und
   höchstens 4000 Knoten.
2. **Punkte weit weg vom Wasser:** Gewählt wurden ganze Wege, die irgendwo 40 m ans Wasser reichen, mit **allen**
   Knoten – auch Brücken und lange Wege, die das Wasser nur kreuzen. Jetzt nur Knoten bis 60 m neben dem Wasser
   (`node(w.ws)(around.w:60)`), ohne Brücken (`[!"bridge"]`).
3. **Uferwege fehlten:** Betriebswege an Kanälen sind oft `highway=service`, Uferstraßen `residential`; breite Flüsse
   und große Seen sind Multipolygone (ihre Mittellinie liegt zu weit vom Ufer). Jetzt zählen alle begehbaren Wege
   außer Parkplatzgassen und Zufahrten, dazu die Außenlinien von `natural=water`-Relationen. Teiche, Becken,
   Brunnen und Gräben (`water=pond|basin|…`) zählen nicht.
4. **Nur ein Punkt am Wasser:** Der Planer zog einzelne Punkte einer Runde mit zufälliger Richtung ans Wasser; lag
   das Ufer auf der anderen Seite, blieb die Runde ganz ohne Wasser.

**Neu für Rundwege** (`WaterCourse`, `WaterLoop` in `coach_core`): Die Abfrage liefert auch die Gewässer als Linien
(`out skel geom`). Der Planer geht vom Start zum nächsten Ufer (höchstens 35 % der Wunschdistanz entfernt), folgt
ihm Schritt für Schritt (150–450 m je Schritt, je Schritt höchstens 70° Richtungsänderung) und kehrt dann zum Start
zurück. Kein Schritt schneidet eine Gewässerlinie, so bleibt die Route am selben Ufer und springt nicht über den Kanal.
Die Länge am Ufer wird wie bisher bis ±2,5 % der Wunschdistanz nachgeführt; der letzte Schritt ist nur so lang wie
nötig. Endet das Ufer, geht es vom Einstieg aus in die andere Richtung, sonst über einen Bogen landeinwärts.
Varianten: Ausgewogen in die eine, Höhenmeter-Fokus in die andere Richtung, Im Grünen in beide; „Neu würfeln“ wählt
einen anderen Einstieg. Ist das Ufer zu weit weg, steht ein Hinweis da und die Runde wird wie bisher geplant; ist nur
ein Stückchen Ufer erreichbar (unter 1 km bzw. 30 % der Uferlänge), ebenfalls. „Zum Ziel“ und „Richtung“ bleiben beim
bisherigen Verfahren, jetzt mit den saubereren Punkten.

Nicht live geprüft: Die öffentlichen Overpass-Server waren aus der Entwicklungsumgebung nicht erreichbar. Die
Abfrage folgt der dokumentierten Overpass-QL; scheitert sie, zeigt der Planer wie bisher den Hinweis „Die Wegdaten
… sind gerade nicht erreichbar“.

## 2026-12-05 – „Am Wasser“: Abfrage in zwei Schritten, höchstens 10 Wegpunkte

Rückmeldung nach der Änderung vom 4.12.: Auch eine 10-km-Runde führte nicht an den nahen Kanal. Gemessen am
5.12.2026 (Schweizer Overpass-Server mit gleicher Software, Werkzeug `packages/coach_core/tool/water_check.dart`;
den Hauptserver erreichen weder die Entwicklungsumgebung noch GitHub, die beiden Spiegel lieferten Datenbankfehler):

1. **Abfrage brach ab:** Der Abstand zu einer *Menge* von Wegen (`way(around.w:50)`, `node(around.w:60)`) rechnet
   Overpass so langsam, dass die Abfrage nach über 90 s noch lief (trotz `[timeout:25]`). Die App gab nach 40 s auf;
   ein Abbruch mit Status 200 galt bis #185 sogar als „keine Wege am Wasser“. Damit plante der Planer ohne Wasser.
   **Jetzt zwei Abfragen** (`OverpassFormat.load`): erst die Gewässer als Linien (gut 1 s), dann Knoten begehbarer
   Wege bis 70 m neben diesen Linien, die Linien als Koordinaten in `around` (vereinfacht auf 15 m, nächstes Ufer
   zuerst, höchstens 1500 Punkte bzw. 60 km Uferlinie; gut 5 s). Weiterhin ohne Brücken.
2. **Zu viele Wegpunkte:** Valhalla (FOSSGIS) nimmt höchstens 10 Wegpunkte je Route (Fehler 150). Die Uferrunde
   schickte bis zu 26; jede Ablehnung galt als „kein Weg“ und kürzte die Runde um 20 % (6 statt 10 km). Jetzt
   höchstens 10 mit Start und Ende (`ValhallaFormat.maxLocations`); die Testattrappe lehnt mehr ab wie der Server.
3. **Hauptserver unter Last:** Aus GitHub gemessen brauchte overpass-api.de je Schritt 35–57 s (Warteschlange; zum
   Teil „at capacity“, Status 502), die App wartete nur 40 s. Jetzt 75 s je Anfrage; bei 429/502–504 oder einer
   Fehlerseite statt JSON nach 4 s bis zu zwei weitere Versuche beim selben Server (Spiegel wie kumi.systems verteilen
   auf mehrere Rechner, am 5.12. antwortete nur etwa jeder sechste ohne Datenbankfehler), und jede Abfrage meldet
   nur 64 MB Speicher an (`[maxsize]`, sonst 512 MB) – solche Abfragen nimmt der Server unter Last eher an; beide
   Schritte brauchen auch bei 12 km Umkreis unter 32 MB. Höchstens 1000 Uferpunkte in der zweiten Abfrage.

Ergebnis 10-km-Rundlauf (Valhalla echt): Zürich Limmat 9,6–10,0 km, 71–76 % am Wasser; Bern Aare 10,0–10,2 km,
89–92 %; Basel Rhein 9,9–10,0 km, 68–83 %; Luzern Reuss 9,9–10,4 km, 86–100 %. Vorher (zweite Abfrage schon neu,
26 Wegpunkte) 4,6–7,0 km. Aus GitHub gegen den Hauptserver: Münster Dortmund-Ems-Kanal 9,8–10,1 km, 53–79 % am
Wasser; Hannover Leine 9,8–11,2 km, 65–84 % (Berlin und Gelsenkirchen: Server ausgelastet, daher Punkt 3).
`routing-live.yml` prüft jetzt zusätzlich Zürich und Bern gegen den Schweizer Server.

## 2026-12-06 – Freunde sehen Trainings mit allen Werten

Wunsch des Nutzers: Bei Freunden soll man zu einer Aktivität alle Daten sehen wie bei eigenen Einheiten, nicht nur
„Spin · WHOOP, 67 min“. Bisher ging beim Teilen bewusst nur Sportart, Dauer, Strecke, Höhenmeter und bei Krafteinheiten
Sätze und Übungsnamen mit; der Worker verwarf alles andere (Swift-Stand, `WorkoutShare`).

- **Was mitgeht** (`WorkoutDetail` in `coach_core/src/social/social_detail.dart`): die Aktivität mit allen Kennzahlen
  (Puls, Zonen, Kalorien, Tempo, Leistung, Trainingseffekt, WHOOP-Strain …; ohne fremde Kennung `externalID`), die
  gespeicherte Auswertung der Uhr (`ActivityReport`: Verlauf, Runden, Abschnitte), die Strecke aus der Datei der Uhr
  und bei Krafteinheiten jeder abgehakte Satz mit Gewicht, Wiederholungen, Art und RIR. **Nie:** Gewicht, HRV, Schlaf.
- **Strecke ohne Haustür:** Die ersten und letzten 200 m um Start und Ziel fallen weg, der Rest wird vereinfacht
  (höchstens 800 Punkte, Polyline mit 5 Stellen). Das JSON ist auf 60 000 Zeichen begrenzt; passt es nicht, wird erst
  die Strecke gröber, dann fallen die Runden, zuletzt die Auswertung weg.
- **Getrennt gespeichert:** Der Worker legt die Werte in der neuen Tabelle `post_details` ab (generisch geprüft: nur
  Zahlen, Wahrheitswerte, kurze Texte, begrenzte Listen und Tiefe, höchstens 64 000 Zeichen) und meldet im Feed nur
  `hasDetail`. Die App lädt sie erst beim Öffnen des Beitrags (`GET /v1/social/posts/<id>/detail`), damit eine
  Feed-Seite mit 30 Beiträgen klein bleibt. Anfragen dürfen dafür 96 KB groß sein (vorher 32 KB). Löschen, Ablauf nach
  90 Tagen und Kontolöschung nehmen die Werte mit.
- **Darstellung:** Die eigene Detailseite ist jetzt ein Baustein (`ActivityDetailContent`), den die Beitragsseite
  der Freunde mit denselben Abschnitten nutzt (ohne eigene Anstrengung und ohne Hinweise auf fehlende Werte).
  Beiträge aus älteren Versionen zeigen „… hat für dieses Training nur die Eckdaten geteilt“.
- **Einwilligung:** Puls und Kalorien sind Gesundheitsdaten, und wer „Automatisch teilen“ eingeschaltet hatte, las
  bisher „Puls, Kalorien … bleiben auf deinem Gerät“. Deshalb ein eigener Schalter **„Alle Werte teilen“**
  (`social.shareSummaryOnly`, Standard an, wie gewünscht) beim Teilen, in Konto unter „Trainings automatisch teilen“
  und im Menü des Verlaufs; alle Texte sagen jetzt, was Freunde sehen. Aus = nur Eckdaten wie bisher.

## 2026-12-06 – Ernährungsziel: Richtung, Korridor, Zeitplan und Prognose passen zusammen

Rückmeldung: Ein Tester mit dem Ziel „Zunehmen“ sah bei 3.400 kcal am Tag „−1,3 kg in 8 Wochen“. Ursachen laut Audit:
„Wenn du weiter so isst“ verglich das Gegessene mit dem Formelbedarf (Grundumsatz × Alltagsfaktor bis 2,0 plus
Training aus der Uhr), ohne Anpassung aus dem Verlauf und ohne Bezug zum Ziel – 3.400 kcal lagen unter diesem Bedarf.
Eine Zielprognose gab es nur fürs Abnehmen (`WeightForecast`). Die Anpassung aus dem Verlauf (bis −500 kcal) blieb beim
Wechsel der Richtung stehen, eigene Makros konnten das Ziel umdrehen, ein realistischer Zeitraum fehlte, und das Ziel
ließ sich nur im Profil-Assistenten ändern. Neu (Abweichung von Swift, alles in `coach_core`, getestet in
`goal_plan_test.dart`):

- **Rechenweg** (`NutritionPlanner`): Bedarf = Grundumsatz (Mifflin-St Jeor) × Alltagsfaktor + Training netto;
  kalibrierter Bedarf = Bedarf + Anpassung aus dem Verlauf (`NutritionTargets.adjustedMaintenanceKilocalories`). Die
  tägliche Bilanz des Ziels kommt aus `EnergyCorridor`: Zunehmen +200 bis +500 kcal (höchstens 0,5 % des Gewichts pro
  Woche), Abnehmen −300 bis −700 kcal (höchstens 1 % pro Woche und ein Viertel des Bedarfs; bei leichten Personen
  mindestens 0,5 % statt 300 kcal), Umformen −100 bis −300 kcal, Halten 0. Die pauschalen −15 %/+10 % gelten nur
  noch ohne Tempo, begrenzt auf den Korridor. Defizit wie bisher voll an Ruhe- und leichten Tagen, halb an moderaten,
  keins an harten.
- **Richtungsregel:** Zunehmen liegt nie unter dem kalibrierten Bedarf, Abnehmen und Umformen nie darüber – außer eine
  Untergrenze (Grundumsatz, Energieverfügbarkeit) hebt das Ziel (`safetyLimited`, wird angezeigt). Eigene Makroziele
  bleiben im Korridor des Ziels; beim Halten höchstens ±10 % um den Bedarf je Tag (feste Gramm gelten an Tagen mit und
  ohne Training, deren Bedarf 15–20 % auseinanderliegt). Wechselt die Richtung, beginnt die Anpassung aus dem Verlauf
  bei 0 (`GoalRules.apply`).
- **Tempo und Zeitraum** (`GoalRules.assess`, `GoalTimeline`): aus Zielgewicht und Zieldatum bzw. Wochen (Tempo in % des
  jeweils aktuellen Gewichts), sonst aus der Tempo-Stufe (Abnehmen langsam/moderat/ambitioniert 0,25/0,5/0,75 %,
  Zunehmen 0,25/0,35/0,5 % pro Woche), sonst Standard – immer im Korridor, damit der Verlauf mit dem tatsächlich
  geplanten Tempo vergleicht. Zu schnell: Hinweis mit nötigem Defizit bzw. Überschuss, realistischem Zeitraum (moderates
  Tempo) mit Datum und frühestem Zeitraum; zu langsam: Mindesttempo. Folgen: 68 kg, 10 kg in 4 Wochen → 0,94 statt
  1,0 % (700-kcal-Grenze); 4 kg in 10 Wochen → 0,60 statt 0,59 %; Muskelaufbau bei 68 kg 0,27 statt 0,25 %
  (Mindestüberschuss 200 kcal).
- **Profil:** `UserProfile.nutritionGoal` ist die selbst gewählte Richtung, unabhängig von den Trainingszielen (`null` =
  abgeleitet; neue Trainingsziele im Assistenten setzen sie zurück). `weightGoal` gilt für Gewicht, Eingabeprüfung und
  KI (`coachingProfile` entfernt dann widersprechende Ziele wie Fettabbau beim Zunehmen). `ImprovementTargets` bekommt
  `targetWeightDate` und `weightPace`; beide optional und einzeln tolerant gelesen, ältere Stände und Sicherungen der
  Swift-App bleiben lesbar.
- **Prognose** (`GoalForecast`): aus den Tageszielen der kommenden 7 Tage (Ø Ziel gegen Ø kalibrierten Bedarf), für
  alle Richtungen, mit Verlauf nach 4, 8 und 12 Wochen und Datum am Zielgewicht. Sie zählt Trainingstage ohne Defizit
  mit und kann deshalb dem Ziel nicht widersprechen. Sie ersetzt im Gewichtsverlauf `WeightForecast` (bleibt mit Tests
  in `coach_core`); der Vorschlag aus dem Gewichtstrend vergleicht mit ihrem Tempo. „Wenn du weiter so isst“ rechnet mit
  Bedarf plus Anpassung und sagt, wenn das Essen dem Ziel widerspricht (`GoalForecast.intakeHint`, z. B. „Dein Ziel ist
  Zunehmen, du isst aber im Schnitt 3.400 kcal – weniger als dein Bedarf … etwa 550 kcal mehr am Tag“).
- **Oberfläche:** neuer Bildschirm „Ernährungsziel“ (`NutritionGoalScreen`): Ziel, Zielgewicht, Tempo oder Zieldatum
  (8/12/16/24 Wochen), Prüfung mit „Realistisches Datum übernehmen“, Vorschau mit Bedarf, Ø Tagesziel, Bilanz, Makros
  und Verlauf, Alltagsfaktor mit Hinweis auf doppelt gezähltes Training (über 1,6), Anpassung zurücksetzen, Link zu
  Makrozielen und Körperwerten; erst „Sichern“ speichert. Erreichbar über die Fahne in der Kopfzeile des Reiters
  Ernährung, die erste Zeile der Tagesziel-Karte („Heute 300 kcal über deinem Bedarf“), Einstellungen › Ernährung und
  den Gewichtsverlauf. Im Saisonplan schreibt er Ziel und Tempo direkt in die Ernährung (bisher Auswahlliste).
- `NutritionGoal.gain` heißt in der Anzeige „Zunehmen“ wie im Profil (Rohwert `aufbauen` bleibt).

Nicht geändert: Doppelte Aktivitäten aus mehreren Quellen werden schon zusammengeführt (`ActivityMerge`,
`StrengthDuplicates`); der Alltagsfaktor bleibt zwischen 1,2 und 2,0.

## 2026-12-06 – Eigener Claude-Key (Bring Your Own Key)

Wunsch des Nutzers: Claude für die KI-Funktionen mit dem **eigenen** Anthropic-Key nutzen, ohne dass Key oder
Kontingent anderen zur Verfügung stehen; ohne Key bleibt für alle der bisherige Weg.

- **Weg über den Worker, nicht direkt aus der App.** Prompts, Belegprüfungen (`grounding.ts`) und Aufgaben liegen im
  Worker (`src/tasks.ts`). Ein direkter Aufruf aus der App hätte alle Prompts nach Dart kopieren müssen (zwei
  Stände, die auseinanderlaufen) und die Regel „KI-Aufrufe nur im Worker“ gebrochen. Stattdessen schickt die App den
  Key **pro Anfrage** im JSON-Körper (`ownKey: {provider, apiKey, model}`) an `POST /v1/ai/generate`; der Worker
  ruft damit nur für diese Anfrage die Anthropic Messages API auf (`worker/src/anthropic.ts`). Der Key wird nicht
  gespeichert, nicht protokolliert, nicht zurückgegeben und nie für eine andere Person verwendet. Im Körper statt im
  Header, weil die Cloudflare-Protokollierung (`observability`) Körper nicht erfasst. Weiter nur mit Anmeldung am
  Worker (kein offener Proxy).
- **App:** Key im sicheren Speicher (`SecretKey.anthropicApiKey`, je Benutzer, nicht in Sicherungen, nicht im
  Export), Einstellungen `coach.aiClaude` (`ClaudeSettings`: aktiv, Modell für einfache bzw. anspruchsvolle
  Aufgaben, ohne Key). Aktiv wirkt nur mit hinterlegtem Key. Wechselt die Worker-Adresse, schaltet sich der eigene Key
  aus (wie App-Token und Sitzung, die dann verworfen werden), damit er nicht unbemerkt an einen anderen Server geht.
  Ein älterer Worker übergeht `ownKey`; die App erkennt das am Anbieter der Antwort und meldet „Worker aktualisieren“.
- **Kein Ausweichen, kein Tageslimit:** Mit eigenem Key nur Claude – Fehler und Kosten bleiben nachvollziehbar.
  Diese Anfragen zählen nicht zum Gast-Tageslimit und nicht in der Kostenübersicht des Betreibers (bezahlt wird über
  das eigene Anthropic-Konto); das Nutzungsprotokoll der App zeigt sie mit Listenpreis.
- **Modelle:** Claude Haiku 5.5 (Standard für einfache Aufgaben: Tagesnotiz, Gym-Tipps, Etiketten, Korrekturen,
  „Was jetzt?“, Verbindungstest), Claude Opus 5.5 (Standard für Analysen, Chat, Mahlzeit-Fotos, Pläne, Rezepte),
  Claude Sonnet 5.5 wählbar. Zuordnung in `ClaudeRouting` (`coach_core`); unbekannte Aufgaben gelten als
  anspruchsvoll. Denktiefe `output_config.effort`: `low` für Haiku und große JSON-Antworten (`lowThinking`), sonst
  `medium`; `max_tokens` = Antwortlimit der Aufgabe + Platz fürs Denken, höchstens 20 000 (ohne Streaming, die App
  wartet 120 s). Keine `temperature` (API-Version `2026-10-21` lehnt Sampling-Parameter ab). Bei Opus und Sonnet
  `fallbacks: "default"` (Beta `server-side-fallback-2026-07-01`): Lehnt die Sicherheitsprüfung ab, antwortet
  serverseitig das empfohlene Ausweichmodell; die App zeigt dann dessen Namen.
- **Fehler:** Unterschieden nach HTTP-Status, `error.type` und `error.details.error_code`, nie nach dem
  Meldungstext: ungültiger Key (`claude_key_invalid`), Guthaben/Zahlung (`claude_billing`), Rechte
  (`claude_forbidden`), Modell nicht verfügbar, Rate-Limit (`claude_rate_limited`, 429, ohne Wiederholung),
  Ausgabenlimit (`claude_spend_limit`), abgelehnt (`claude_rejected` – auch ein selbst gesetztes Ausgabenlimit kommt
  als 400), Sicherheitsablehnung (`claude_refused`), abgeschnitten (`claude_truncated`), Überlastung
  (`claude_unavailable`, 502, bis zu zwei Wiederholungen solange die App wartet). Bleibende Fehler kommen als 422,
  nie als 401 – 401 bedeutet in der App „Worker-Token abgelehnt“. `AIErrorText` reicht Meldungen mit Code
  `claude_*` unverändert durch.
- **Einstieg:** *Ich › KI und Automatisierung › KI › Eigener Claude-Key* (Key einfügen › „Speichern und prüfen“,
  „Verbindung prüfen“ mit beiden gewählten Modellen, Schalter, Modelle, „Key löschen“ mit Rückfrage). Ist der Key
  aktiv, entfällt dort die Anbieterwahl. Worker-Version 0.7.0; `/v1/health` meldet `ownKeys.anthropic`.

## 2026-12-07 – Ernährungsziel: Die Vorschau bestimmt das Datum

Die Sichtprüfung des neuen Bildschirms (Prüfstand 57/58) zeigte einen Widerspruch: Bei zu knappem Zieldatum versprach
die Zeitplan-Prüfung „frühestens 14 Wochen“ mit 700 kcal Defizit, die Vorschau darunter kam mit Ø 490 kcal aber erst
nach etwa 20 Wochen an. Ursache: Die Untergrenze für die Energieverfügbarkeit (30 kcal/kg fettfreie Masse, Grundumsatz)
und Trainingstage („fuel for the work“) verkleinern das Defizit; `GoalTimeline` rechnet nur mit dem Korridor.

- Die Vorschau aus den echten Tageszielen (`GoalForecast`) ist die einzige Quelle für Termine. Der Hinweis „zu schnell“
  nennt den realistischen Zeitraum (moderates Tempo), aber kein „frühestens“ mehr und verweist für das Ankommen auf die
  Vorschau.
- `GoalForecastResult.reducedDays` zählt auch Tage, an denen eine Untergrenze das Defizit verkleinert;
  `GoalForecast.reducedNote` erklärt es in Vorschau und Gewichtsverlauf.
- „Passt“ beim Zieldatum, aber die Tagesziele kommen mehr als eine Woche später an: `GoalForecast.lateNote` sagt es in
  der Vorschau („… später als gewählt …“).
- Kleinigkeiten: Knopf und Kopfzeile heißen „Sichern“ (der Titel bleibt bei großer Schrift ganz), beim Halten steht
  „Bilanz – ausgeglichen“ ohne drei gleiche Verlaufszeilen, und der Hinweis zum Abnehmtempo nennt keine Studie mehr
  (keine Quellen in der UI).

## 2026-12-07 – KI kostenlos: Ausweichen, „Mit Claude auswerten“, Wochenanalyse

Wunsch des Nutzers: Claude bzw. KI-Auswertungen **kostenlos und ohne Nutzungslimit**. Geprüft wurden zwei Varianten:
ein Job, der wöchentlich alle Daten holt, extern auswertet und zurückspielt, und ein Export-Knopf mit Prompt, der direkt
in der Claude-App landet.

- **Kein Server-Job, der Daten abholt.** Die Daten liegen je Benutzer nur auf dem Gerät; ein Worker kann sie nicht
  holen, ohne dass die App sie hochlädt und der Server sie speichert. Claude automatisch zu nutzen geht nur über die
  (kostenpflichtige) API; die Claude-App bzw. ein Pro-/Free-Abo per Automatik zu steuern, erlauben die
  Nutzungsbedingungen nicht. Stattdessen **Wochenanalyse in der App** (`WeeklyAnalysis`, `WeeklyAnalysisService`):
  einmal je Kalenderwoche dieselbe Analyse wie „Analyse starten“ (`ai_insights`), beim ersten Öffnen ab Montag
  (`RootShell`) oder im Hintergrundabruf (`BackgroundRefresh`), über die kostenlosen Anbieter des Workers (Betreiber
  ohne Tageslimit) bzw. den eigenen Claude-Key. Ergebnisse landen als Empfehlungen im Eingang (`InsightInbox`), eine
  Mitteilung meldet neue; Regeln, Ziele und Pläne ändert sie nicht („Regeln entscheiden, KI formuliert“). Schalter
  unter KI, Standard aus, nur mit „KI nutzen: Vollständig“ (automatischer Auslöser, `AIPolicy`). Nach einem
  Fehlschlag frühestens nach 6 Stunden ein neuer Versuch.
- **„Mit Claude auswerten“** (`ExternalChat`, `ExternalChatSection`): In der Prompt-Bibliothek und nach dem Export legt
  „In Claude öffnen“ Prompt, Daten und Antwortformat (`PromptLibrary.compose(withImportFormat: true)`, mit der Bitte
  um den `ironludi`-Block) in die Zwischenablage und öffnet `https://claude.ai/new` – zuerst als App (Universal Link
  bzw. App Link), sonst im Browser. „Antwort übernehmen“ fügt die kopierte Antwort ein und prüft sie sofort mit
  `CoachImport` (Vorschau, Auswahl, Regelprüfung wie bisher); steht noch der eigene Prompt in der Zwischenablage, sagt
  die App, dass die Antwort fehlt. Bewusst **ohne** vorausgefüllten Link (`?q=`): Mit Daten ist der Text zu lang für
  eine Adresse, und ob die Apps den Parameter übernehmen, ist nicht zugesichert. Kosten: keine API-Kosten, es gelten
  nur die Grenzen des eigenen Claude-Plans; „An andere KI-App senden“ (Teilen-Menü mit Text) nimmt jede andere App.
- **Kostenlos weiter bei leerem Guthaben** (`ClaudeSettings.fallbackToFree`, Standard an): Scheitert eine Anfrage mit
  eigenem Key an Guthaben, Ausgaben- oder Ratenlimit, ungültigem oder gesperrtem Key, nicht verfügbarem Modell oder
  nicht erreichbarem Anthropic (`ClaudeRouting.fallbackCodes`), wiederholt der `AIClient` sie ohne Key über den
  Standardweg; der Claude-Versuch steht als Fehler im Nutzungsprotokoll. Nicht bei Ablehnung, abgeschnittener oder zu
  großer Anfrage, falschem Bildformat und Zeitüberschreitung (das läge an der Anfrage bzw. hieße doppelt warten), nie
  beim Verbindungstest. Das ersetzt für diesen Fall „kein Ausweichen“ aus „Eigener Claude-Key“; wer nur Claude will,
  schaltet es aus.

## 2026-12-07 – Geänderter Trainingsplan gilt auch beim Start aus dem Saisonplan

Rückmeldung des Nutzers: Unter „Trainingspläne“ war „Push“ geändert (Planks raus, Beinheben als letzte Übung), beim
Start kam aber immer wieder die alte Einheit mit Planks. Ursache: Im Saisonplan-Modus starteten „Einheit starten“
(Gym), „Andere Einheit starten“, die Schnellaktion „Training starten“, Widget und Link die eingebaute Vorlage aus
`GymPlan.standard`; die eigenen Trainingspläne (`gym.routines`) galten nur beim Start aus der Liste „Trainingspläne“
und im persönlichen Modus. Die Abweichung vom bisherigen (portierten) Verhalten ist gewollt.

- **Eigener Plan vor Vorlage** (`PlanRoutines.forWorkout`): Gibt es einen Trainingsplan mit dem Namen einer Einheit
  des Plans (Push, Pull, Lower, Pull & Push; Groß-/Kleinschreibung und frühere Namen wie „Push A“ egal), startet
  `GymController.startWorkout` diesen – mit seinen Übungen, Sätzen, Pausen und Supersätzen. Der erste passende Plan
  mit Übungen gilt; andere Namen (z. B. „Push (Brust, Schultern, Trizeps)“ aus den Vorschlägen) ersetzen nichts.
- **Schlüssel bleibt der des Plans** (`workoutKey` `push` usw. statt `routine-<id>`): So vergleicht der Abschluss
  weiter mit dem letzten Push, und der Wochenplan bleibt wie bisher.
- **Anzeige passt dazu:** Die Karte „Heute“ im Gym, die Wochenübersicht („Meine Woche“, Saisonplan, über
  `SeasonSchedule.units(routines:)` und `PlannedUnit.gymRoutine`) und das Detail einer Krafteinheit zeigen die Übungen
  des eigenen Plans (Detail mit dem Hinweis „Aus deinem Trainingsplan …“), sonst wie bisher die Vorlage.

## 2026-12-08 – Saisonplan: KI prüft Schwimmen, Laufintervalle und Rad; Zeitrahmen fürs Schwimmen; automatische Übertragung an Uhr und Zwift

Auftrag des Nutzers: Über Export und Import der KI sollen die Trainingspläne fürs Schwimmen, Laufen (Intervalle) und
Radfahren (Zwift) auf Basis aller Daten geprüft und bei Bedarf angepasst werden; geplante Rad- und Schwimmeinheiten
sollen passend zum Plan automatisch an Zwift bzw. die Garmin-Uhr gehen. Außerdem: Die Schwimmeinheiten sind relativ
lang – prüfen, ob das sinnvoll ist, und bei Bedarf anpassen. Neue Funktion, kein Swift-Vorbild.

**Prüfung der Schwimmdauer** (CSS 2:10 /100 m, Dauer mit Pausen nach `SwimEstimate`): Die Einheiten des Saisonplans
dauern 31–66 min, in Grundlage und Marathon-Aufbau meist 51–58 min (2000–2300 m), auch in Entlastungswochen und im
Marathon-Taper bis 51 min. Bei einer Schwimmeinheit je Woche, die dienstags mit einer Zwift-Einheit zusammenfällt,
und dem Marathon als Saisonhöhepunkt im Frühjahr ist das mehr Schwimmzeit, als die Priorität der Phase hergibt: Lange
Hauptserien bei CSS 2:10 bringen vor allem Ermüdung, die Technik leidet in der zweiten Hälfte, und die Zeit fehlt
Laufen und Erholung. Kürzer und regelmäßig ist für Technik und Wassergefühl wirksamer als selten und lang; Tests und
Technikteile bleiben unverändert. Deshalb **Zeitrahmen je Phase** (`SwimBudget`, Schalter „Zeitrahmen je Phase“,
Standard an):

| Phase | Rahmen | Wirkung (Beispiele) |
|---|---|---|
| Grundlage | 50 min | 2300 m ≈ 57 min → 1900 m ≈ 47 min |
| Marathon-Aufbau | 45 min | 2300 m ≈ 58 min → 1700 m ≈ 43 min |
| Marathon-Taper, Regeneration | 35 min | 2000 m ≈ 51 min → 1300 m ≈ 34 min |
| Almere-Aufbau, Almere-Peak | 60 min | 2700 m ≈ 66 min → 2300 m ≈ 57 min (Triathlon-Vorbereitung bleibt lang) |
| Almere-Taper | 40 min | kaum Änderung |

Entlastungswochen 80 % des Rahmens. Gekürzt wird schrittweise und nachvollziehbar (`SwimBudget.fit`): zuerst die
Hauptserie bis auf 75 %, dann Technik bis 6 Wiederholungen, dann Hauptserie bis 50 %, zuletzt Technik bis 4 – jeweils
eine Wiederholung weniger oder kürzere Strecken (z. B. „4×400 m → 3×300 m“), Einschwimmen und Ausschwimmen bleiben,
Tests (CSS-Test) nie. Die Einheit zeigt „Angepasst“ mit der alten Dauer und den Kürzungen.

**KI prüft und passt an** (`SeasonPlanExport`, `SeasonPlanImport`, `SeasonPlanRules`):

- Der Export enthält im Modus Saisonplan einen Abschnitt „Saisonplan“: die letzten 4 Wochen mit Erledigtem und die
  kommenden 8 Wochen mit Schwimmschritten (strukturiert, Tempi relativ zur CSS), Qualitätslauf, Longrun, Rad als
  Zwift-Workout (Kürzel, Dauer, Schritte in % FTP), dazu die Zwift-Bibliothek des Plans (Z01–Z15) und die Regeln. Alle
  übrigen Daten (Erholung, Belastung, Aktivitäten, Auswertungen) wie bisher.
- Der Import liest `saisonplan.aenderungen` (Woche, Einheit, Begründung; Schwimmen mit Schritten, Rad mit
  Zwift-Kürzel oder eigenen Schritten, Laufen mit Text und Platzhaltern, `zuruecksetzen`). **Regeln entscheiden:** nur
  kommende Wochen, keine Rennwochen und keine 🏁-Einheiten, keine neuen Einheiten, Laufumfang höchstens +25 %,
  Longrun höchstens +10 % (im Taper nicht länger, höchstens 35 km), Rad 20–180 min, höchstens +25 % gegenüber dem
  Plan, höchstens 40 min ab 95 % und 25 min ab 106 % FTP, in der Regeneration höchstens 75 % FTP, im Taper höchstens
  30 min ab 88 %; Schwimmen 300–4000 m und im Zeitrahmen der Phase (sonst gekürzt, mit Hinweis). Abgelehntes steht
  mit Grund in der Vorschau; übernommen wird nur, was die Person dort ankreuzt.
- Gespeichert werden nur die Änderungen (`coach.seasonPlan`, `SeasonPlanSettings`), nicht ein zweiter Plan: Der
  wirksame Plan entsteht bei jedem Start aus dem mitgelieferten Plan, den Änderungen und dem Zeitrahmen
  (`seasonScheduleProvider`). Jede Änderung zeigt in der Einheit „Angepasst von <Modell> am <Datum>: <Begründung>“;
  *Einstellungen › Saisonplan* listet alle und setzt sie zurück. Sicherungen enthalten den Schlüssel wie alle
  `coach.*`-Einstellungen.

**Automatische Übertragung** (`SeasonTransfer`, `syncTransfers`, `SeasonTransferService`): nach jedem Abruf, nach
einer übernommenen KI-Änderung und beim Verlassen der Saisonplan-Einstellungen; immer die nächsten 14 Tage.

- **Schwimmen → Garmin-Uhr** (Standard an): als strukturiertes Schwimm-Workout (Pool, Schritte mit Strecken, Pausen
  und Zieltempo als Notiz) über dieselbe inoffizielle Schnittstelle wie „An Uhr senden“, eingeplant dienstags
  (sonst donnerstags). Damit übernimmt die App, was bisher das Home-Assistant-Add-on wöchentlich angelegt hat; wer
  das Add-on weiter nutzt, schaltet den Schalter aus, sonst stehen zwei Einheiten im Kalender.
- **Qualitätsläufe → Garmin-Uhr** (Standard aus, wie bisher nur auf Wunsch): Mittwoch bis Freitag;
  Wettkampf-Einheiten (🏁) erst, wenn die Person über die Teilnahme entschieden hat.
- **Rad → Zwift über intervals.icu** (Standard an, wirksam erst mit API-Key): Zwift bietet keine offene
  Schnittstelle für geplante Workouts; intervals.icu überträgt geplante Rad-Workouts (`.zwo`) in Zwifts Kalender
  („Zwift-Workouts synchronisieren“ in intervals.icu). Die App legt sie als Ereignis an (`POST
  /api/v1/athlete/{id}/events`, Basic Auth mit `API_KEY`), Wochenende bzw. in den Almere-Phasen Dienstag bis
  Freitag. Der API-Key liegt nur im sicheren Speicher (`SecretKey.intervalsApiKey`, je Benutzer, nicht in
  Sicherungen), die Athleten-ID (Standard „0“ = eigenes Konto) in den Einstellungen. FTP-Test (RAMP) wird nicht
  übertragen (Zwift hat ihn selbst).
- **Gleich bleiben, nichts doppelt:** Jede übertragene Einheit merkt sich ID und Fingerabdruck (Inhalt und Tag). Bei
  Änderungen (KI, Zeitrahmen, FTP, CSS) wird sie ersetzt, entfällt sie, wird sie gelöscht; erledigte und vergangene
  Einheiten bleiben. Beim ersten Fehler bricht der Lauf ab und meldet, was passiert ist („Uhr: hat nicht geklappt: …“).

## 2026-12-08 – KI-Import Saisonplan: Tests geschützt, Antworten großzügiger gelesen

Prüfung nach der Frage des Nutzers, ob Export und Import „perfekt“ sind: Der echte Export vom 08.12.2026 und
Antworten, wie KI-Apps sie typischerweise schreiben, liefen durch den Import. Von 17 sinnvollen Varianten scheiterten
10 an zu strenger Lesart, und zwei hätten abgelehnt werden müssen (Lauftest und FTP-Test ersetzt):

- **Tests waren nicht geschützt:** Die KI konnte den FTP-Rampentest, den 30-min-Lauftest und den CSS-Test durch normale
  Einheiten ersetzen; danach stimmen Tempi und Watt der folgenden Wochen nicht mehr. Jetzt bleiben Test-Einheiten
  (`SeasonPlanImport.isTest`: CSS-Test im Plan, Zwift `RAMP`, „…test“/„…-Test“ im Text, auch die Lockerung vor dem
  HM-Test), der Export markiert sie mit „Test (nicht ändern)“.
- **Erledigtes der laufenden Woche:** Der Export zeigte nur für vergangene Wochen, was erledigt ist. Jetzt markiert er
  auch die laufende Woche („✓ erledigt (nicht ändern)“), und der Import lehnt Änderungen daran ab
  (`SeasonExchange.done`, aus Aktivitäten und Gym-Tagen wie die Planerfüllung).
- **Namen aus dem Export:** „Rad (Zwift)“ (wie im Export) wurde nicht erkannt, „Zone 2“ nie (Ziffern fielen weg).
  Die Art wird jetzt über Wortteile erkannt (auch „Laufintervalle“, „lockerer Lauf“, „Long Run“).
- **Zwift-Kürzel mit Namen** („Z07 Schwelle 3×10“, wie in der Liste) zählt als Z07.
- **Schritte großzügiger gelesen:** Schwimmen auch mit `type`/`typ`, `meter`/`distance`, `sekunden`, `sets`/`wdh`,
  verschachtelten `schritte` und Zahlen als Text („100 m“); Arten auf Deutsch und Englisch („Einschwimmen“, „Pause“,
  „Hauptserie“ mit Unterschritten = Wiederholung). Rad auch mit `type`, `minutes`, `power`/`power_high`, „88 %“ als
  Text; unbekannte Abschnittsarten gelten als Belastung. Die Grenzen prüfen danach unverändert.
- **Titel folgt dem Inhalt:** Ohne `titel` blieb der alte Titel über neuem Inhalt stehen („Schwelle 2×4 km“ über 5×1
  km). Jetzt wird er aus dem Inhalt gebildet („Intervall 5×1 km“, „CSS 6×100“).
- **Kleinigkeiten:** Laufeinheiten zusätzlich als `vorlage` mit Platzhaltern (damit geänderte Läufe nach einem neuen
  Test richtig bleiben), keine doppelte Raddauer, „zurücksetzen“ nur bei vorhandener Anpassung, das Beispiel im
  Antwortformat besteht die eigenen Regeln (Longrun 15 statt 16 km).

## 2026-12-09 – Abruffehler je Quelle, „Erneut versuchen“ auf Heute

- **Abweichung von Swift:** `AppModel.lastError` war ein einzelner Text, den nur ein erfolgreicher Garmin-Abruf
  löschte. Wer nur WHOOP (oder WHOOP und Health) nutzt, sah nach einem einzigen Fehlschlag (z. B. ohne Netz) die
  Meldung bis zum Neustart der App, auch wenn alle folgenden Abrufe klappten. Jetzt merkt sich die App den Fehler je
  Quelle (`syncErrors`); Erfolg derselben Quelle oder eine getrennte Quelle löscht ihn. `lastError` bleibt als
  zusammengesetzter Text (eine Zeile je Quelle, Quelle vorangestellt, wenn die Meldung sie nicht schon nennt).
- **Heute:** Der Fehler war reiner Text, der Hinweis auf fehlende Garmin-Endpunkte nannte einen Weg, den es seit den
  fünf Reitern nicht mehr gibt. Jetzt nach der UI-Regel „was ist passiert, was kann ich tun“: „Abruf hat nicht
  geklappt“ mit der Meldung und „Erneut versuchen“; fehlende Endpunkte öffnen die Garmin-Diagnose. Während eines
  Abrufs steht nur „Daten werden abgerufen …“.

## 2026-12-09 – Einstellungen nach dem Hintergrundabruf neu einlesen

- **Problem:** Der Hintergrundabruf (WorkManager bzw. BGAppRefresh) läuft in einem eigenen Isolate mit eigenem
  `SettingsStore`. Die App im Vordergrund liest Einstellungen nur beim Start; lebte sie im Hintergrund weiter, kannte
  sie nach der Rückkehr nicht, was der Hintergrund geschrieben hatte. Folge: Die Wochenanalyse galt als fällig, lief
  ein zweites Mal (zweite KI-Anfrage, zweite Mitteilung) und schrieb ihre Empfehlungen über die aus dem Hintergrund;
  ebenso Abrufzeiten und KI-Nutzung. In Swift gab es das Problem nicht (ein Prozess, `UserDefaults` gemeinsam).
- **Lösung:** Der Hintergrundlauf setzt am Ende die Marke `background.lastRun` (Gerätestand, nicht in der Sicherung).
  Beim Zurückkehren liest die App sie aus der Datenbank; weicht sie vom eigenen Stand ab, liest sie alle Einstellungen
  neu (`SettingsStore.reload`, `CoachSettings.reload`) – vor dem Abruf und der Wochenanalyse. `reload` wartet auf
  eigene laufende Schreibvorgänge und behält Schlüssel, die die App während des Lesens schreibt.
- **Verworfen:** Container bei der Rückkehr neu öffnen (wie beim Benutzerwechsel): würde Navigation und offene Sheets
  zurücksetzen. Immer neu einlesen: jede Rückkehr baute alle Ansichten neu auf, obwohl meist nichts geschehen ist.
- **Bleibt:** Schreibt die App einen Schlüssel, während der Hintergrund läuft, und der Hintergrund danach denselben,
  gilt der Wert des Hintergrunds (selten; betrifft nur ganze Schlüssel wie die Empfehlungsliste).

## 2026-12-09 – Fehlerprotokoll auf dem Gerät, abgesicherte Rückkehrkette

- **Warum neu:** Ohne Mac und Debugger am iPhone gingen Fehler aus Widgets und `unawaited`-Aufrufen in Release-Builds
  spurlos verloren; Fehlerberichte waren nur Beschreibungen. Swift hatte dafür die Xcode-Konsole.
- **Was aufgenommen wird:** Zeit, Ort (z. B. „Zurückkehren: Freunde“), Art, Meldung (höchstens 400 Zeichen), die
  ersten 12 Zeilen des Stacks, App-Version. Geschwärzt (`ErrorRedaction`): Bearer-Tokens, JWTs, JSON-Felder und
  Parameter mit Token/Schlüssel/Passwort/Code, Abfrageparameter von Adressen, die eigene Worker-Adresse
  (`….workers.dev`), E-Mail-Adressen, Zeichenketten ab 32 Zeichen ohne Leerzeichen. Stille Flutter-Fehler (Bilder,
  die nicht laden) bleiben draußen.
- **Grenzen:** je Benutzer eine Datei im App-Support-Ordner (Benutzerwechsel zeigt das eigene Protokoll), höchstens
  200 Einträge bzw. etwa 256 KB, gleiche Fehler direkt hintereinander zählen hoch. Nichts geht automatisch an den
  Worker; Teilen und Kopieren nur auf Wunsch.
- **Rückkehrkette:** Beim Öffnen, Zurückkehren und Verlassen läuft jeder Schritt (Widgets, Abruf, Erinnerungen,
  Ausdauerplan, Freunde, automatisches Teilen, Update-Prüfung, Wochenanalyse, Sicherung …) für sich; scheitert einer,
  laufen die übrigen weiter, der Fehler steht im Protokoll.

## 2026-12-09 – Bausteine für Laden, Leer und Fehler; „Heute“ mit Lade- und Fehlerzustand

- **Warum:** Die UI-Regel „Laden, Leer (ein Satz + ein Knopf), Fehler (was, was tun, ‚Erneut versuchen‘)“ war je Screen
  selbst gebaut; viele Fehler zeigten nur einen Text ohne Weg weiter. „Heute“ blieb ohne Hinweis leer, wenn die
  Datenbank nicht lesbar war, und zeigte bis zum Laden nur die Überschrift.
- **Lösung:** `LoadingNotice`, `EmptyNotice`, `ErrorNotice` als Zeilen eines `FormSection` (dieselbe Optik wie die
  übrigen Zeilen, Knopf als volle Zeile ≥ 44 pt). „Erneut versuchen“ wiederholt genau den fehlgeschlagenen Schritt
  (Rezeptideen: dieselbe Anfrage, Wecker: dieselbe Uhrzeit). Der Fehler des Wettkampfs steht jetzt oben statt am Ende
  der Liste.
- **„Heute“ lädt ohne Kreisel:** Der Platzhalter zeigt die drei Ringe ohne Wert an ihrem späteren Platz und bewegt sich
  nicht. Meist ist alles nach Sekundenbruchteilen da; ein Kreisel würde nur aufblitzen und das Layout springen lassen.
- **Unverändert:** Formularfehler (Anmelden, Import, Schlüssel) und Fehler mit eigenem Ablauf (Foto-Auswertung,
  Abruf auf „Heute“) behalten ihre Darstellung; Meldungen der Dienste bleiben im Wortlaut.

## 2026-12-09 – Barrierefreiheit mit Daten: Wochenstreifen und getönte Knöpfe

- **Befund:** Die Barrierefreiheitstests liefen nur auf leeren Reitern. Mit Demo-Daten fielen auf: Im Wochenstreifen
  der Ernährung teilten sich die Pfeile „Vorige/Nächste Woche“ die Zeile mit den sieben Tagen, je Tag blieben auf einem
  390-pt-iPhone 39,7 pt (Richtlinie 44 pt). Akzentblau auf den getönten Flächen (15 % Akzent) erreichte nur 4,1 : 1.
- **Lösung:** Wochenwechsel in eigener Zeile über den Tagen („Diese Woche“ bzw. „KW 50 · 7.–13.12.“), jeder Tag
  bekommt ein Siebtel der Breite (auf 375 pt gut 50 pt). Getönte Knöpfe (`OutlinedButton`, `ElevatedButton`) nutzen
  im hellen Modus `onPrimaryContainer` (#00509E) statt des Akzents, wie schon andere Texte auf getönten Flächen; dunkler
  Modus unverändert. Ebenso der gewählte Reiter beim Erfassen und die Textknöpfe in der Live-Einheit.
- **Verworfen:** Pfeile kleiner machen (reicht rechnerisch nicht für sieben Tage à 44 pt) oder nur Wischen zum
  Wochenwechsel (für VoiceOver schlecht auffindbar).

## 2026-12-09 – Suche unter „Ich“

- **Warum:** Unter „Ich“ liegen in sieben Bereichen rund 150 Einstellungszeilen; wer „Pausenton“ oder „Sperrbildschirm“
  sucht, musste raten, unter welchem Bereich es steht. Die Swift-App hat keine Suche – neue Funktion.
- **Lösung:** Suchfeld unter dem großen Titel. Während der Suche ersetzt die Trefferliste den übrigen Inhalt; jeder
  Treffer zeigt Titel und Weg und öffnet die Seite, auf der die Einstellung steht (bei Unterseiten wie „Gym“ direkt die
  Unterseite statt des Bereichs). Umlaute und Groß-/Kleinschreibung zählen nicht, alle Wörter müssen passen, Treffer im
  Titel stehen vorn. Seiten, die es für das Profil nicht gibt (Gym ohne Kraft, Saisonplan im persönlichen Profil),
  bleiben aus den Treffern.
- **Verzeichnis statt Durchsuchen der Widgets:** `settings_index.dart` listet Titel, Seite und Stichwörter von Hand. Die
  Zeilen entstehen erst beim Öffnen einer Seite und hängen von Zuständen ab (angemeldet, Anzahl Geräte); ein
  Verzeichnis ist berechenbar und kann Stichwörter tragen, die nicht im Titel stehen. Damit es nicht veraltet, öffnet
  ein Test jeden Eintrag über die Suche und prüft, dass der Titel auf der Zielseite steht.
- **Nicht aufgenommen:** Zeilen, die nur in bestimmten Zuständen erscheinen (z. B. „Demo ansehen“ nur mit Benutzer,
  „Primäres Gerät“ nur mit mehreren Geräten); stattdessen der stets sichtbare Abschnitt bzw. die Seite mit passenden
  Stichwörtern.

## 2026-12-10 – Ernährungsweise in der Einrichtung (Roast F-5)

- **Freigabe:** Der Nutzer hat Punkt 16 der Verbesserungsliste am 10.12.2026 freigegeben. Damit ist die Entscheidung
  vom 24.11.2026 („F-5 bewusst nicht umgesetzt“) für die Einrichtung überholt.
- **Lösung:** „Über dich“ fragt die Ernährungsweise als eigene Frage („Wie isst du?“, Alles/Pescetarisch/Vegetarisch/
  Vegan) statt als Auswahlliste „Ernährung“ zwischen Gewicht und Alter; die Zusammenfassung zeigt die Wahl. Neue
  Benutzer starten mit „Alles“, beim Bearbeiten und bei Bestandsnutzern steht ihr bisheriger Wert.
- **Unverändert:** Fehlt der Wert in gespeicherten Einstellungen oder Sicherungen, gilt weiter „Pescetarisch“
  (`NutritionSettings.fromJson`). Ein anderer Lese-Standard würde Bestandsnutzer ohne gespeicherten Wert still
  umstellen – der Grund von damals gilt weiter.
- **Nebenbei:** Jeder Schritt des Assistenten bekommt einen eigenen Schlüssel; vorher übernahm die Liste des nächsten
  Schritts die Scrollposition des vorigen.

## 2026-12-10 – Live-Puls per Bluetooth (Verbesserung 15)

- **Freigabe:** Der Nutzer hat Punkt 15 der Verbesserungsliste am 10.12.2026 freigegeben. Neue Funktion, nicht aus
  der Swift-App (die nutzte kein Bluetooth); löst den offenen Punkt aus „Live-Aktivität Krafteinheit“ für die
  Live-Einheit selbst.
- **Bibliothek:** `universal_ble` (Navideck, BSD-3, iOS über Swift Package Manager, Android ab API 21). Verworfen:
  `flutter_blue_plus` (keine Standard-Open-Source-Lizenz). Nur `lib/services/heart_rate/universal_ble_transport.dart`
  kennt die Bibliothek; alles andere spricht mit der
  Schnittstelle `HeartRateTransport`, damit Tests ohne Bluetooth laufen und ein Wechsel eine Datei betrifft.
- **Standard-Dienst statt Garmin-Protokoll:** Gesucht wird nur nach dem Bluetooth-Dienst „Heart Rate“ (0x180D,
  Messwert 0x2A37). Den senden Brustgurte, Armbänder und Garmin-Uhren mit „Herzfrequenz übertragen“. Der Messwert wird
  in `coach_core` gelesen (8/16 Bit, Hautkontakt, Energie, RR-Intervalle) und mit den Fällen der Spezifikation getestet.
- **Nur im Vordergrund:** Verbunden wird, solange die Live-Einheit oder die Seite „Pulssender“ offen ist (Zähler der
  Nutzer im `HeartRateMonitor`); danach wird getrennt. Kein Hintergrundmodus auf iOS, kein Dienst im Vordergrund auf
  Android – das schont Akku und kommt ohne weitere Berechtigungen aus. Abbrüche: drei neue Versuche nach 2, 5 und
  10 s, danach „Puls nicht verbunden“ mit „Verbinden“. Ein Wert ohne neue Messung gilt nach 5 s als veraltet.
- **Gekoppelter Sender nur auf diesem Gerät:** Schlüssel `bluetooth.heartRateSensor` (Kennung und Name) liegt in den
  Einstellungen des Benutzers, ist aber kein `coach.*`-Schlüssel und kommt daher nicht in die Sicherung – Kennungen von
  Bluetooth-Geräten gelten nur für das Telefon, mit dem gekoppelt wurde (iOS vergibt eigene).
- **Zonen:** fünf Zonen in Prozent der HFmax (50/60/70/80/90 %, wie Garmins Standard). HFmax in dieser Reihenfolge:
  eigener Wert (Training und Fitness › Laufen › Herzfrequenz), Wert der Uhr (Garmin-Herzfrequenzzonen), Schätzung
  208 − 0,7 × Alter (Tanaka). Die Seite „Pulssender“ nennt Wert und Herkunft; ohne Alter und ohne Wert zeigt die
  Live-Einheit den Puls ohne Zone.
- **Berechtigungen:** Android `BLUETOOTH_SCAN` (mit `neverForLocation`) und `BLUETOOTH_CONNECT`, Bluetooth LE als
  optionale Hardware. Für Android 8–11 bringt die Bibliothek die alten Bluetooth-Rechte mit und fragt den Standort ab,
  den Android dort zum Suchen verlangt (steht für den Routenplaner schon im Manifest). iOS
  `NSBluetoothAlwaysUsageDescription`. Gefragt wird erst beim ersten Suchen.
- **Noch nicht:** Puls auf dem Sperrbildschirm (Live-Aktivität bzw. Benachrichtigung) und Puls in der gespeicherten
  Einheit (`GymSession`, Health). Beides baut auf dem Monitor auf und ist als nächster Schritt vorgemerkt. Mit echten
  Sendern lässt sich das nur am Gerät prüfen (Label `device-test`; der Gerätetest koppelt keinen Sender).

## 2026-12-10 – Puls in der Gym-Einheit (Verbesserung 20)

- **Freigabe:** Der Nutzer hat am 10.12.2026 alle Punkte freigegeben, die der Agent für verbesserungswürdig hält.
  Neue Funktion, nicht aus der Swift-App.
- **Aufzeichnung solange die Einheit offen ist:** Abweichend von Verbesserung 15 („nur solange die Live-Einheit
  angezeigt wird“) hält `GymHeartRateRecording` die Verbindung, solange eine Einheit offen und ein Sender gekoppelt ist –
  sonst fehlte der Puls, sobald man zwischendurch in den Plan oder die Ernährung wechselt. Im Hintergrund trennt iOS
  ohne Hintergrundmodus weiterhin (das ist Punkt 21); die Lücke zählt dann nicht.
- **Zeitgewichtet, ohne Einzelwerte:** Ein Wert gilt bis zum nächsten, höchstens 5 s (Sender setzt aus); meldet der
  Monitor keinen gültigen Wert mehr (Verbindung weg, kein Hautkontakt), zählt der letzte noch 1 s. Gespeichert werden
  Zeit je Schlagzahl und Summen je Minute, nicht jede Sekunde: Durchschnitt und Zonen werden erst beim Beenden mit der
  dann gültigen HFmax berechnet, und der Zwischenstand bleibt auch bei zwei Stunden klein. Weniger als eine Minute
  Messung ergibt keinen Puls; Minuten mit weniger als 10 s Messung bleiben im Verlauf leer.
- **Datenformat:** neues optionales Feld `heartRate` in `GymSession` (`averageBpm`, `maximumBpm`, `seconds`,
  `maxHeartRate`, `zoneSeconds` mit Index 0 = unter Zone 1, `minutes`). Ältere Einheiten und die Swift-App (ignoriert
  unbekannte Schlüssel) bleiben kompatibel; ein unlesbares Feld macht die Einheit nicht unlesbar, sie gilt dann als
  ohne Puls. Der Zwischenstand `bluetooth.heartRateRecording` ist wie der Sender kein `coach.*`-Schlüssel und kommt
  nicht in die Sicherung.
- **Zonen in der Anzeige:** Der Balken zeigt die Anteile der Zonen 1–5 an der Zeit in Zonen (wie bei Aktivitäten der
  Uhr); die Zeit unter Zone 1 – im Gym vor allem Satzpausen – steht als eigener Satz darunter, sonst wäre der Balken von
  Pausen dominiert.
- **Health:** Nach dem Workout gehen die Minutenwerte als Herzfrequenz-Proben (Mitte der Minute) an Apple Health bzw.
  Health Connect. Eigene Berechtigung (Android `WRITE_HEART_RATE`, iOS fragt beim ersten Mal); fehlt sie oder klappt
  ein Wert nicht, bleibt das Workout ohne Puls – der Status meldet trotzdem „eingetragen“. Garmin bekommt den Puls
  nicht: Die Uhr zeichnet ihn selbst auf, wenn sie die Einheit mitschreibt.

## 2026-12-10 – Verlauf nur noch „Meine“ und „Freunde“

- **Wunsch des Nutzers vom 10.12.2026:** „Alle“ (eigene Aktivitäten und Beiträge der Freunde in einer Liste) war zu
  unübersichtlich – zwei Arten von Zeilen mit unterschiedlichem Aufbau, Schriftgrößen und Trennlinien wechselten sich
  ab, die Wochensummen zählten nur die eigenen. Abweichung von der Swift-App (`ActivitiesView` mit Alle/Meine/Freunde).
- **Standard ist „Meine“** (vollständiger eigener Verlauf mit Zeitraum, Suche und Filter). „Freunde“ zeigt wie bisher
  nur deren Beiträge mit Wochen-Zwischenüberschrift; dort stehen jetzt auch der Hinweis „Freunde sehen deine Trainings
  nicht“ und die Teilen-Einstellungen oben rechts.
- **Keine Funktion geht verloren:** Unter „Alle“ trug ein eigenes geteiltes Training die Reaktionen und Kommentare
  seines Beitrags. Diese dezente Zeile steht jetzt unter „Meine“ beim Training (`SocialTimeline.postFor`, gleiche
  Zuordnung wie `merge`); antippen öffnet den Beitrag. Ohne Konto oder ohne Reaktionen bleibt „Meine“ unverändert.
- Die Begrenzung auf 300 eigene Trainings unter „Alle“ (`ActivitiesScreen.ownLimit`) entfällt mit der Ansicht.
- Der leere Verlauf („Noch keine Aktivitäten“) steht jetzt unter „Meine“ weiter unten auf dem Hintergrundverlauf; der
  Text in gedämpfter Farbe kam dort nur auf 4,38 : 1 (`test/a11y`). Er steht jetzt in der Grundfarbe.

## 2026-12-10 – Pause nach Puls (Verbesserung 22)

- **Freigabe:** Teil der Freigabe vom 10.12.2026. Neue Funktion, nicht aus der Swift-App; aus, bis man sie einschaltet.
- **Erste von beiden Grenzen:** Die Pause endet, wenn der Puls gesunken ist oder die Zeit abgelaufen ist – was zuerst
  kommt. Länger als eingestellt wird sie nicht: Für Kraftaufbau sind längere Pausen eher besser, und eine Pause, die
  wegen eines hohen Pulses nie endet, wäre schlimmer als eine zu kurze. Wer länger pausieren will, stellt die Zeit
  höher.
- **Regeln:** frühestens nach 30 s (direkt nach dem Satz liegt der Puls oft noch niedrig, bevor er nachzieht); der Puls
  muss 3 s ununterbrochen auf oder unter der Schwelle liegen (ein einzelner Messwert genügt nicht); ohne gültigen Puls
  wird neu abgewartet.
- **Schwelle:** automatisch 60 % der HFmax (Untergrenze von Zone 2, gleiche HFmax wie die Live-Zone), auf 5 bpm
  gerundet; ohne HFmax 110 bpm. Eigener Wert 90–150 bpm in 5er-Schritten. Gespeichert in `GymSettings`
  (`restByHeartRate`, `restReadyHeartRate`), also mit der Sicherung; die Swift-App ignoriert die Felder.
- **Einstellungen direkt lesen:** `GymHeartRateRest` liest die Gym-Einstellungen aus `CoachSettings`, nicht die Kopie im
  `GymController` – die gilt erst, wenn der Gym-Reiter geladen hat, und eine Einheit kann auch über die Live-Aktivität
  weiterlaufen.

## 2026-12-10 – Puls auf dem Sperrbildschirm (Verbesserung 21)

- **Freigabe:** Teil der Freigabe vom 10.12.2026. Neue Funktion, nicht aus der Swift-App; nur mit gekoppeltem
  Pulssender und eingeschalteter Live-Aktivität (Gym-Einstellung).
- **Drosselung:** Live-Aktivitäten werden von iOS bei häufigen Aktualisierungen gebremst, und jede Aktualisierung kostet
  Akku. Der Puls wird deshalb höchstens alle 5 s neu geschickt und nur bei mindestens 2 bpm Änderung oder einer neuen
  Zone; fällt der Puls weg (Gurt ab, Verbindung weg), verschwindet er sofort, damit kein alter Wert stehen bleibt.
- **iOS im Hintergrund:** Ohne den Hintergrundmodus `bluetooth-central` schläft die App bei gesperrtem Bildschirm, und
  es kommen keine Messwerte mehr – weder für die Live-Aktivität noch für die Aufzeichnung (Verbesserung 20) oder
  „Pause nach Puls“ (Verbesserung 22). Mit ihm weckt iOS die App für jede Messung. Verbunden ist nur, solange eine
  Einheit offen ist; sonst ändert der Modus nichts. Die Wiederherstellung durch das System (universal_ble startet sonst
  beim App-Start einen `CBCentralManager` mit Wiederherstellungskennung) ist mit `UniversalBleCentralStateRestoration`
  = NO aus: Sie bräuchten wir nur, wenn iOS die beendete App für Bluetooth neu starten soll, und sie verändert den
  Start (offener Punkt 19).
- **Android im Hintergrund:** Ein Vordergrunddienst vom Typ `connectedDevice` (`WorkoutPulseService`) zeigt die
  Mitteilung der laufenden Einheit (gleiche Nummer), solange Dart `tracksHeartRate` meldet; ohne ihn friert Android
  die App ein. Er startet mit `startService` nur aus dem Vordergrund (Android verbietet den Start aus dem Hintergrund)
  und prüft vorher die Bluetooth-Erlaubnis (Voraussetzung ab Android 14). Scheitert `startForeground`, beendet er sich
  ohne Absturz – mit `startForegroundService` wäre das ein Absturz nach wenigen Sekunden. Der bisher deklarierte,
  ungenutzte Dienst von flutter_local_notifications bleibt unverändert.
- **Nur mit Live-Aktivität:** Der Dienst braucht eine Mitteilung; ist die Live-Aktivität in den Gym-Einstellungen aus,
  gibt es keine, und der Puls läuft bei gesperrtem Bildschirm unter Android nicht weiter. So bleibt der Schalter, was er
  war: keine dauerhafte Mitteilung.

## 2026-12-10 – HRV-Messung am Morgen (Verbesserung 23)

- **Freigabe:** Teil der Freigabe vom 10.12.2026. Neue Funktion, nicht aus der Swift-App. Die Zeile auf der Seite
  *Pulssender* steht immer da (auch für die Suche), ohne gekoppelten Sender gesperrt mit Hinweis; im Morgenbericht
  erscheint sie nur mit Sender.
- **Ablauf:** 1 Minute zur Ruhe kommen, 1 Minute messen. RMSSD aus 60 s stimmt für den Vergleich von Tag zu Tag gut
  mit längeren Messungen überein (Esco & Flatt 2014; Plews et al. 2017 mit Brustgurt als Referenz); die Minute davor
  lässt den Puls nach dem Hinlegen sinken. Länger würde die Messung im Alltag seltener gemacht.
- **Filter:** RR außerhalb 300–2000 ms oder mehr als 20 % vom letzten gültigen entfernt fallen weg (übliche
  Prozentregel gegen Extraschläge und verlorene Schläge); Differenzen nur zwischen direkt aufeinanderfolgenden gültigen
  Intervallen. Mindestens 40 gültige Intervalle, höchstens 20 % verworfen – sonst kein Ergebnis mit Grund („keine
  Schlagabstände“, „zu wenige“, „zu unruhig“). Fünf Abweichungen in Folge setzen den Bezug neu (echter Pulswechsel).
- **Vergleich:** üblicher Bereich wie beim HRV-Trend (ln RMSSD, Mittel ± 1 SD), aber über die letzten 30 Tage mit
  Messung und schon ab 5 Messungen, damit die Einordnung früh kommt. Unter dem Bereich in Warnfarbe, im Bereich gut,
  darüber neutral (eine hohe HRV ist nicht schlecht, aber auch kein Ziel).
- **Als HRV des Tages nur ohne Anbieter:** Garmin, WHOOP und Health messen die ganze Nacht; ihre Werte haben Vorrang,
  die Messung füllt nur Lücken (`MorningHrv.fill` nach `MetricsMerge`). Sie ist keine eigene `DataProvider`-Quelle:
  Ein neuer Anbieter hätte Quellen-Einstellungen, Einrichtung und Sicherungsformat berührt. Ein Morgenwert im Sitzen
  oder Liegen liegt anders als der Nachtschnitt; wer zwischen Quellen wechselt, mischt Werte – wie schon bei Apple
  Health (SDNN) und WHOOP (RMSSD).
- **Speicher:** `coach.hrvMeasurements` (eine Messung je Tag, die neueste gilt, höchstens 120 Tage) in den
  Einstellungen des Benutzers – damit in der Sicherung, ohne neue Tabelle. Eine neue Messung am selben Tag ersetzt
  die alte; so lässt sich eine misslungene korrigieren.
- **Bildschirm an:** Während der 2 Minuten bleibt der Bildschirm an (wie in der Live-Einheit), sonst sperrt er sich
  mitten in der Messung.

## 2026-12-10 – Abhängigkeiten: health 14 und Updates (Verbesserung 24)

- **Freigabe:** Teil der Freigabe vom 10.12.2026.
- **health 14:** Lesefehler kommen jetzt als `HealthPlatformException` statt als leere Liste. Der Import zählt sie je
  Datenart als Problem (wie andere Fehler). Zwei Fälle bleiben still wie mit 13.x, weil der nächste Abruf im
  Vordergrund die Daten holt: `deviceLocked` (iPhone gesperrt, Hintergrundabruf) und `permissionDenied` (Health
  Connect liest im Hintergrund nur mit eigener Erlaubnis, die die App nicht anfordert). Sonst stünde nach jedem
  Hintergrundabruf ein Abruffehler auf „Heute“. Puls zu den Workouts ist optional: Scheitert er, kommen die
  Workouts ohne Puls. Weitere Brüche treffen die App nicht (keine Intervall-, Schritt- oder Kalorien-Gesamtabfragen;
  AGP 9.1 und compileSdk 37 waren schon gesetzt).
- **Ordnerwahl der Sicherung:** `FilePicker.getDirectoryPath` ist veraltet; `pickDirectory` liefert unter Android eine
  content://-Adresse, in die die Sicherung (schreibt mit Dateipfaden) so nicht schreiben kann. Bis zu einer Umstellung
  auf Uri bleibt der Pfad (mit Hinweis im Code).
- **geolocator 14.2** lässt sich mit den übrigen Paketen noch nicht auflösen; bleibt auf 14.0.

## 2026-12-10 – Kontrast Rot und Nebentexte (Verbesserung 25)

- **Anlass:** Der neue Barrierefreiheitstest der Puls-Funktionen misst mit der Prüfstand-Schrift Inter statt der
  Testschrift. Dabei fielen Werte auf, die die bisherigen Tests nicht sahen.
- **Rot im hellen Modus `#D70015` statt `#FF3B30`:** Systemrot erreicht als Text auf Weiß nur ~3,5 : 1; das betrifft
  rund 20 Zeilen wie „Löschen“, „Vergessen“ und Fehlermeldungen. `#D70015` ist Apples Systemrot bei „Kontrast
  erhöhen“ (~5,4 : 1) und gilt wie beim Akzentblau (2026-11-24) für Text und Flächen gemeinsam – ein Rot in der App.
  Weißer Text auf roten Flächen gewinnt ebenso (3,5 → 5,4 : 1). Dunkel bleibt `#FF453A` unverändert – wie am
  2026-11-24 prüfen die Tests nur den hellen Modus. Die Ampel bleibt erkennbar rot.
- **Nebentexte 78 % statt 74 % Deckkraft:** Direkt auf den getönten Lichtflecken des Hintergrunds (nicht auf Glas)
  lagen 74 % knapp unter 4,5 : 1 (gemessen 4,46). 78 % ergeben dort ~5 : 1 und bleiben sichtbar zweitrangig.
- **„Fokus/Liste“ ohne eigene Dichte:** Die Theme-Dichte ergibt mit dem Polster 44 pt; „kompakt“ zog 8 pt ab.

## 2026-12-10 – Eine Regel für die maximale Herzfrequenz (Inkonsistenz I-1)

- **Freigabe:** Prüfung auf Inkonsistenzen (Auftrag vom 10.12.2026), `docs/inkonsistenzen.md`.
- **Vorher:** Drei Regeln. Herzfrequenz-Seite (Swift): eigener Wert, größerer von bestätigtem Messwert und
  Uhr-Einstellung, unbestätigter Höchstwert. Belastung: eigener Wert, Messwert, Alter – ohne Uhr. Live-Puls: eigener
  Wert, Uhr, Alter – ohne Messwerte. Dieselbe Person sah je Stelle eine andere HFmax.
- **Jetzt:** `MaxHeartRate.resolve`/`.of` in `coach_core` für alle drei: die Swift-Regel der Herzfrequenz-Seite, mit
  dem Alter (Tanaka, 208 − 0,7 × Alter) als letztem Rückfall. `maxHeartRateProvider` (vorher
  `liveMaxHeartRateProvider`) liest dafür die Aktivitäten der letzten 12 Monate; Heute, Training und das Widget geben
  die Zonen der Uhr an die Belastung.
- **Abweichung von Swift:** Die Herzfrequenz-Seite zeigt ohne andere Angabe die Altersschätzung („geschätzt aus dem
  Alter“) statt „unbekannt“ – sie nennt damit die Zahl, mit der Belastung und Live-Puls rechnen. Coach-Zonen,
  Hinweise und der Pace-Check nutzen die Schätzung weiterhin nicht (`measuredMaxHeartRate`), wie in Swift begründet
  (Altersformeln ±11 Schläge). Werte der Uhr außerhalb 100–230 zählen nicht (Garmin schickt teils 0); in Swift wurde
  der Wert ungeprüft übernommen.
- **Alter:** überall „Körperdaten“ (Ernährung) vor dem Garmin-Profil (`NutritionSettings.knownAge`), wie zuvor nur
  beim Live-Puls und beim Energiebedarf.

## 2026-12-10 – Einheitliche Namen und Wegangaben (Inkonsistenzen I-2, I-3, I-4, I-6)

- **Freigabe:** Prüfung auf Inkonsistenzen (Auftrag vom 10.12.2026), `docs/inkonsistenzen.md`.
- **Wegangaben:** Hinweise nennen Seiten unter „Ich“ immer als „Ich › Bereich › Seite oder Zeile“ mit den Namen, die
  dort stehen; „Einstellungen ›“ gibt es nur noch für fremde Apps (Garmin Connect, intervals.icu) und als
  „Einstellungen des Geräts ›“. `test/features/settings_path_hints_test.dart` prüft jede Angabe gegen
  `settings_index.dart` – wer eine Seite umbenennt, sieht veraltete Hinweise sofort.
- **Abweichungen von Swift-Texten:** Titel „Woche“ statt „Plan“ (wie die Kachel unter Training), Zeilen „Schlaf-Coach“,
  „KI-Anbieter und Nutzung“, „Daten für KI exportieren“ und „KI-Antwort importieren“ wie die Seitentitel, „Rezeptideen
  für die Woche“, „Erholungszeit“ statt „Regenerationszeit“ (Glossar: Erholung), Widgets „Nächste Einheit“ statt
  „Nächstes Training“ (Glossar: geplant = Einheit). Gespeicherte Werte und Schlüssel bleiben unverändert.

## 2026-12-10 – Kalorien mit Tausenderpunkt (Inkonsistenz I-5)

- **Freigabe:** Prüfung auf Inkonsistenzen (Auftrag vom 10.12.2026), `docs/inkonsistenzen.md`.
- **Vorher:** Training-Seiten (`de_DE`), Widgets und Zielplanung schrieben „2.400 kcal“, Ernährung und die übrigen
  Seiten „2400 kcal“ – auch in Swift.
- **Jetzt:** Kalorien überall mit `GermanFormat.grouped` (kaufmännisch gerundet; vorher teils abgeschnitten mit
  `toInt`). Texte für die KI (`chat_context`, Export) und das Teilen-Format von Mahlzeiten bleiben ohne Punkt, damit
  ältere Versionen und die KI sie unverändert lesen.

## 2026-12-10 – Fehlende Health-Berechtigung erkennen und erklären

- **Anlass:** Rückmeldung vom 10.12.2026: AIronLudi steht nicht unter *Einstellungen › Apps › Health › Datenzugriff
  & Geräte*. iOS trägt eine App dort erst ein, wenn HealthKit eine Anfrage von ihr angenommen hat. Bei einer
  Installation über SideStore mit kostenloser Apple-ID fehlt das HealthKit-Entitlement (siehe
  `HealthAccessDiagnosis`), HealthKit weist jede Anfrage ab, und die App erscheint dort nie – in der App lässt sich
  das nicht ändern.
- **Vorher:** Das Paket `health` gibt auf iOS bei abgewiesener Anfrage nur `false` zurück und verschluckt den Fehler;
  die App ging darüber hinweg. Folge: „nicht lesbar: Schritte, …“ bei jedem Abruf, und beim Speichern einer
  Krafteinheit der Hinweis, die Freigabe unter Health zu prüfen – wo die App gar nicht steht.
- **Jetzt:** Nach `false` fragt die App auf iOS den Anfragestatus ab (`getRequestStatusForAuthorization`, ohne
  Fenster); nennt der Fehler das Entitlement, gilt die Installation als ohne Health-Berechtigung
  (`HealthNotEntitled`). Der Import schaltet sich dann ab und erklärt den Grund unter *Ich › Health und Erholung*,
  statt bei jedem Abruf einen Fehler zu melden (so verlangt es schon `HealthAccessDiagnosis`); das Speichern einer
  Krafteinheit meldet „Dieser Installation fehlt die Berechtigung dafür …“. Andere Gründe für `false` (etwa eine
  Anfrage im Hintergrund) ändern nichts am bisherigen Verhalten.
- **Wegangaben** zur Health-Freigabe nennen den Weg aus iOS 18: *Einstellungen des Geräts › Apps › Health ›
  Datenzugriff & Geräte › AIronLudi*.

## 2026-12-10 – Kontrast im Dunkelmodus

- **Anlass:** offener Punkt aus der Rückfrage „Sonst noch was?“: Die Tests in `test/a11y/` liefen bisher nur hell.
  Dunkel scheiterten fünf Stellen, alle mit den iOS-Systemfarben, die Swift übernommen hatte.
- **Gewählter Reiter und Text auf getönten Flächen** (`onPrimaryContainer`, `onSecondaryContainer`): dunkel #409CFF
  (Apples Blau für „Kontrast erhöhen“) statt #0A84FF – 3,7 : 1 → rund 5 : 1.
- **Gefüllte Knöpfe** (weiße Schrift): dunkel mit dem Blau des hellen Modus (#0066D6, 5,4 : 1) statt #0A84FF
  (3,65 : 1). Als Text- und Symbolfarbe bleibt #0A84FF, auf dunklem Grund liest es sich besser. Tonale Knöpfe erben
  die Fläche des Themes und tragen ihre Farben deshalb ausdrücklich (`tonalButtonStyle`, Wächter
  `test/ui/tonal_button_test.dart`).
- **Knöpfe auf Ampelfarbe** („Satz erledigt“, „Stoppuhr starten“, „Stopp – Zeit übernehmen“, „Löschen“, KI-Zähler):
  `AppColors.goodFill` (#1E7B34, 5,3 : 1) und `alertFill` (#D70015, 5,4 : 1) statt Ampelgrün (2,0–2,2 : 1) bzw. dem
  dunklen Ampelrot (3,4 : 1). Die Ampelfarben selbst bleiben für Bewertungen unverändert.
- **Abweichung von Swift:** SwiftUI nutzt die Systemfarben ohne diese Anpassungen; iOS selbst unterschreitet 4,5 : 1
  bei gefüllten Knöpfen im Dunkelmodus. Die Regel der App (≥ 4,5 : 1, große Schrift ≥ 3 : 1) gilt aber für beide
  Erscheinungsbilder; `accessibility_test.dart` und `accessibility_data_test.dart` laufen jetzt hell und dunkel,
  `accessibility_pulse_test.dart` zusätzlich auf dem iPhone dunkel.
- **Nebenbei:** Der Hinweis „Gesundheitsdaten … nicht verfügbar (siehe Diagnose)“ unter *Ich › Health und Erholung*
  verwies auf eine Seite, die so nicht heißt; die Zeile führt jetzt direkt zur Prüfung.

## 2026-12-11 – Angebote der Woche: automatisch und aus dem Prospekt

- **Anlass:** Wunsch vom 11.12.2026: Gerichte und Wochenplan sollen auf die Angebote des Lieblingssupermarkts
  aufbauen – Prospekt hochladen oder, noch besser, die Prospekte von Lidl, Edeka & Co. selbst abrufen.
- **Neue Funktion, kein Swift-Vorbild.** *Ernährung › Rezeptideen › Angebote der Woche*: Prospekt als Fotos bzw.
  Screenshots (bis 12 Seiten auf einmal, je vier eine Anfrage), Kamera, PDF (bis 5 MB) oder eingefügter Text. Die
  KI liest die Lebensmittel-Angebote ab (Worker-Aufgabe `offer_scan`), die Regeln in `coach_core`
  (`GroceryOffers`) prüfen Preise (0–500 €, Streichpreis nur, wenn höher), Gültigkeit (ohne lesbares oder
  glaubhaftes Datum eine Woche ab heute, höchstens 31 Tage) und doppelte Angebote. Gleicher Markt mit
  überschneidender Gültigkeit wird zusammengeführt, damit sich lange Prospekte in mehreren Schritten einlesen lassen.
- **Regeln entscheiden, KI formuliert:** Welche Angebote in die Rezeptanfrage gehen, entscheidet die App – nur
  gültige, nur passend zu Ernährungsweise und Allergenen (dieselben Prüfungen wie bei den Rezepten), ohne Süßes,
  Getränke und Alkohol, Eiweißquellen und Gemüse zuerst, dann nach Ersparnis, höchstens 40. Die KI soll sie
  bevorzugt verwenden; Tagesziele und Regeln gehen vor („kein Gericht nur wegen eines Angebots“). Die Zuordnung in
  der Einkaufsliste ist deterministisch (`GroceryOffers.matches`: Wortende wie „Rispentomaten“ → „Tomaten“,
  Teilstücke wie „Lachs“ → „Lachsfilet“, Plural; bewusst vorsichtig, „Hafermilch“ ist keine „Milch“) und zeigt
  immer den Namen des Angebots. Die Summe in der Einkaufsliste rechnet je passender Zutat eine Packung („ca.“).
- **Automatisch, ohne Zutun** (Nachtrag vom selben Tag, Wunsch: „Ich will nichts tun müssen“): Die Person trägt
  einmal ihre Märkte ein (bis zu drei, „Lidl, Edeka“; mit Region, z. B. „Edeka Südwest“). Danach sucht die KI die
  Angebote selbst: Worker-Aufgabe `offer_search`, Gemini mit der Google-Suche (Grounding). Gesucht wird beim Öffnen der
  Rezeptideen und spätestens beim Erstellen der Rezepte, nach jedem Angebotswechsel neu (montags und donnerstags,
  `GroceryOffers.needsSearch`, Tag der Suche in Ortszeit); nach einem Fehlschlag wartet die App sechs Stunden je
  Markt, nach dem Entfernen der gefundenen Angebote bis zum nächsten Angebotswechsel. Eine neue Suche ersetzt
  die alte desselben Markts, selbst eingelesene Prospekte bleiben daneben bestehen und werden nicht mit ihr
  zusammengeführt. Schalter „Angebote automatisch suchen“ (Standard an) und „Jetzt suchen“ im Bildschirm *Angebote der
  Woche*.
- **Warum über die Google-Suche und nicht direkt bei den Märkten:** Lidl, Edeka, Rewe, Aldi & Co. bieten keine
  öffentliche Schnittstelle für ihre Angebote. Die internen Endpunkte ihrer Websites und Apps sind gegen automatische
  Zugriffe gesperrt (beim Test 403/401), sie zu umgehen widerspräche den Nutzungsbedingungen, und Prospekt-Portale
  (kaufDA, marktguru …) geben ihre Daten nur per Vertrag ab. Die Daten einer anderen App (z. B. der App des Markts)
  kann eine App weder auf iOS noch auf Android lesen. Die Google-Suche der Gemini-API ist ein offizieller Dienst; der
  Worker ruft selbst keine Seiten oder Schnittstellen der Märkte ab. Ein lizenzierter Datenanbieter ließe sich später
  als weitere Quelle (`OfferSource`) ergänzen, ohne Prüfung und Rezepte zu ändern.
- **Prüfung der Suche:** Eine Antwort ohne gestellte Suchanfrage oder ohne gefundene Webseite (das Modell hätte aus
  dem Gedächtnis geantwortet) verwirft der Worker als unbrauchbar. `offer_search` setzt keine Temperatur: Gemini 3
  soll laut Google beim Standardwert bleiben, niedrigere Werte können bei langen Listen zu Wiederholungsschleifen
  führen. Danach gelten dieselben Regeln wie beim Prospekt (Preise, Gültigkeit,
  Ernährungsweise, Allergene), höchstens 80 Angebote. Suchergebnisse zeigen selten den ganzen Prospekt; für die
  Rezepte reicht eine Auswahl. Preise können abweichen (Hinweis in der App), Falsches lässt sich entfernen.
- **Suchvorschläge:** Die Bedingungen der Google-Suche verlangen, zu Ergebnissen aus der Suche die Suchvorschläge
  anzuzeigen. Die App zeigt die Suchanfragen unter den automatisch gefundenen Angeboten als Zeilen, die die
  Google-Suche öffnen („Gefunden mit der Google-Suche“; Zeilen statt Chips, damit lange Anfragen bei großer Schrift
  umbrechen). Das ist keine Quellenangabe im Sinne der UI-Regel „Keine Quellen“ (Wunsch
  vom 25.11.2026), sondern eine Bedingung des Dienstes. Das von Google gelieferte HTML (`searchEntryPoint`) stellt die
  App nicht 1:1 dar (keine WebView); verlangt Google das ausdrücklich, ist hier nachzubessern.
- **Anbieter und Kosten:** Nur Gemini hat eine Suche (`ProviderDefinition.search`). Bei „Datenschutz zuerst“ oder ohne
  Gemini-Key gibt es keine automatische Suche (verständlicher Hinweis), der Prospekt geht weiter von Hand. Mit eigenem
  Claude-Key läuft `offer_search` über die Anbieter des Workers (Claude sucht dort nicht). Im kostenlosen
  Gemini-Kontingent gibt es die Google-Suche nur für Gemini 2.5 (laut Preisliste bis 500 Anfragen am Tag, Stand
  12/2026); für Gemini 3 nur mit Abrechnung (5.000 im Monat frei, danach je Suchanfrage). Deshalb sucht der Worker
  zuerst mit `GEMINI_SEARCH_MODEL` (Standard `gemini-2.5-flash`, in `wrangler.jsonc`) und erst danach mit dem
  Hauptmodell (`GEMINI_MODEL`); mit Abrechnung lässt sich das Suchmodell dort umstellen. Zwei Suchen je Woche und Markt
  fallen kaum ins Gewicht.
- **Datenschutz:** An die KI gehen nur Prospektseiten (verkleinert, ohne Metadaten) bzw. bei der Suche nur Marktname
  und Datum; in die Rezeptanfrage nur die ausgewählten Angebotszeilen. Prospekttext und Marktname gelten als Inhalt,
  nicht als Auftrag (`<nutzertext>`). Gespeichert wird je Benutzer in `offers.json` (kurzlebig, nicht in `AppBackup`);
  abgelaufene Prospekte fallen beim Laden weg. Einstellungen: `recipes.offerStore` (Märkte), `recipes.offersIgnored`
  („Bei Rezeptideen berücksichtigen“), `recipes.offersAutoOff` („Angebote automatisch suchen“) und
  `recipes.offerSearchPaused` (Pause der Suche je Markt).
- **KI-Einstellung:** `offer_scan` zählt als Erfassen (`AIPolicy`), läuft also auch bei „Keine KI-Empfehlungen“ – die
  KI liest nur ab, was im Prospekt steht. `offer_search` ist Planung wie die Rezepte: beim Öffnen nur bei
  „Vollständig“, beim Erstellen der Rezepte (angetippt) auch bei „Nur auf Anfrage“.
- **Worker 0.8.0:** Aufgaben können ein PDF annehmen (`allowPdf`); PDFs gehen nur an Anbieter, die sie lesen (Gemini,
  mit eigenem Claude-Key als Dokument). Aufgaben mit `search` gehen nur an Anbieter mit Suche; Gemini schaltet dann
  `google_search` ein (JSON-Modus zusammen mit der Suche erst ab Gemini 3, Gemini 2.5 liefert das JSON als Text), die
  Antwort enthält die Suchanfragen (`suchanfragen`). Neue Variable `GEMINI_SEARCH_MODEL` (kein Secret).

## 2026-12-11 – Wochenrezepte: erst das Menü, dann die Rezepte

Wunsch vom 11.12.2026: „Was koche ich diese Woche?“ soll richtig gut funktionieren. Gefunden und geändert (Erweiterung
ohne Swift-Gegenstück):

- **Menü zuerst** (Worker-Aufgabe `weekly_menu`, `WeeklyMenu` in `coach_core`): Die Rezepte entstehen weiter in Teilen
  zu je zwei Tagen nebeneinander (eine Antwort über sieben Tage sprengt das Antwortlimit). Bisher wusste kein Teil,
  was die anderen vorschlagen: gleiche Gerichte an mehreren Tagen, jede Zutat nur einmal verwendet (lange
  Einkaufsliste, Reste), Meal-Prep über die Grenze zweier Teile unmöglich. Jetzt plant eine kleine Anfrage zuerst den
  ganzen Zeitraum (je Mahlzeit nur Titel und Hauptzutaten: Abwechslung, Grundstock von 15–25 frischen Zutaten,
  Angebrochenes in drei Tagen aufbrauchen, Angebote verteilt, Vorrat zuerst, Gerichte des bisherigen Plans meiden).
  Jeder Teil bekommt das Menü seiner Tage (`menue`) und alle Hauptzutaten der Woche (`wochenzutaten`, gleiche
  Schreibweise für die Einkaufsliste). Schlägt das Menü fehl (alter Worker, unbrauchbare Antwort), entstehen die
  Rezepte wie bisher – das Menü ist eine Verbesserung, keine Voraussetzung. Kosten: eine kurze Anfrage mehr je Plan.
- **Meal-Prep-Reste** (`RecipeLeftovers`): Ein Mittagessen mit dem Titel des Abendessens vom Vortag übernimmt dessen
  Rezept (auf die eigene Energie skaliert, „Rest vom Vorabend aufwärmen“). Vorher konnten beide Teile verschiedene
  Zutaten liefern; die Einkaufsliste stimmte dann nicht.
- **Gericht tauschen** (`RecipeSwap`, Rezept › „Anderes Gericht vorschlagen“): drei Vorschläge für dieselbe Mahlzeit
  mit derselben Energie über `meal_now` (neu: `vermeiden`, `einkauf`, `angebote`), ohne Gerichte, die schon im Plan
  stehen, bevorzugt mit Zutaten, die ohnehin gekauft werden. Ein getauschtes Abendessen nimmt seinen Rest am Folgetag
  mit. Vorher ging nur „Neu erstellen“ für den ganzen Zeitraum.
- **Einkaufsliste nach Abteilungen:** `weekly_recipes` fragte die Lebensmittelgruppe nicht ab, deshalb landete fast
  alles unter „Sonstiges“. Jetzt mit `gruppe` (wie bei „Was jetzt?“) und `menge_text` (Menge wie beim Kochen).
- **Vorrat:** „Habe ich da“ nimmt eine Zutat von der Kaufliste (unten unter „Schon zu Hause“ mit der Menge, die die
  Rezepte brauchen); Menü und Rezepte verbrauchen den Vorrat zuerst (`pantry`). Vorher blieb die Zutat in der Liste.
- **Mengen wie beim Kochen** (`RecipeAmounts`): „2½ Ei (120 g)“, „1 EL (10 g)“ aus der Portion der KI, auf halbe
  Einheiten gerundet. Beim Anpassen ans Tagesziel bleiben kleine Mengen (unter 10 g) auf 1 g genau; vorher wurde jede
  Zutat auf mindestens 5 g gerundet (aus einer Prise Salz wurde ein Teelöffel). Abweichung von Swift, betrifft nur
  Gewürze, Öl und Kräuter.
- **Fortschritt und Haken:** Beim Erstellen steht da, was gerade passiert („Angebote werden geladen …“, „Wochenmenü
  wird geplant …“, „Rezepte werden ausgearbeitet …“). Als Mahlzeit eingetragene Rezepte bekommen in der Tagesliste
  einen Haken (`recipes.logged`, je Benutzer, beim nächsten Plan geleert).
- **KI-Einstellung:** `weekly_menu` ist Planung wie die Rezepte. Worker-Version bleibt 0.8.0 (noch nicht
  bereitgestellt); ein älterer Worker kennt `weekly_menu` nicht, dann gilt der Weg ohne Menü.

Nachtrag vom 12.12.2026 (weitere Schwächen):

- **Eiweiß-Hinweis** (`RecipeChecks`): Die App passt die Mengen nur an die Energie an. Liefern die Rezepte eines Tages
  weniger als 85 % des Proteinziels, steht im Plan „Montag: ca. 85 statt 135 g Protein – Proteinquelle vergrößern …“.
  Nach dem Tauschen werden die Hinweise neu berechnet. Die Ziele selbst bleiben wie in Swift an jedem Tag gleich.
- **Energie je Mahlzeit:** Der Prompt gibt eine grobe Verteilung vor (Frühstück 20–25 %, Mittag und Abend je 30–35 %,
  Snack 10–15 %), damit nicht ein Gericht fast den ganzen Tag ausmacht.
- **Einkauf in Stück:** Was man in Stück kauft (Eier, Paprika, Dosen), steht in der Einkaufsliste als „3 × Ei (120 g)“,
  aufgerundet; Löffel, Prisen und Handvoll bleiben in Gramm. Die Einkaufsliste beginnt ohne Auswahl bei heute statt beim
  ersten Plantag (Vergangenes kauft niemand mehr).
- **Heute oben, Rückfrage:** Die Gerichte von heute stehen ganz oben in „Rezeptideen“. „Neu erstellen“ fragt vorher
  nach, weil es getauschte Gerichte, Haken und die abgehakte Einkaufsliste verwirft. Bei mehreren Personen sagt das
  Rezept, dass die Mengen für eine Person gelten.

## 2026-12-12 – Widgets morgens ohne Antippen aktualisieren

- **Anlass:** Wunsch vom 12.12.2026: Morgens zeigten die Widgets noch den Stand vom Vorabend, bis die App geöffnet oder
  ein Widget angetippt wurde.
- **Ursache:** Den Hintergrundabruf (`BGAppRefreshTask`) startet iOS nach eigenem Ermessen – nach der App-Nutzung,
  nicht nach der Uhrzeit. Er war außerdem starr auf „frühestens in 2 Stunden“ geplant: Wer abends um 22 Uhr die App
  verließ, bekam bestenfalls einen Abruf gegen Mitternacht und dann wieder einen in der Nacht – beide ohne die Nacht,
  die die Uhr erst nach dem Aufwachen überträgt. Push-Mitteilungen zum Aufwecken (stiller Push) scheiden aus: Mit
  SideStore und kostenloser Apple-ID gibt es kein `aps-environment`.
- **Lösung iOS:** Kurzbefehl „Daten aktualisieren“ (App Intent `RefreshDataIntent`, `openAppWhenRun = false`, per
  `AppShortcutsProvider` ohne Einrichtung in der Kurzbefehle-App und für Siri). Eine persönliche Automation („Tageszeit“,
  „Sofort ausführen“) startet ihn zur gewählten Zeit ohne Rückfrage. iOS startet die App dafür im Hintergrund
  (Health liefert bei gesperrtem iPhone nichts; das holt der nächste Abruf nach dem Entsperren). `ShortcutRefresh`
  (im `AppDelegate`, damit das Xcode-Projekt unverändert bleibt) startet eine eigene Flutter-Engine ohne Oberfläche
  mit dem Einstieg `shortcutRefresh` – wie workmanager für den Hintergrundabruf. Dart ruft ab wie „Jetzt abrufen“ (ohne Wartezeit nach Fehlern, höchstens alle 5 Minuten), versorgt
  die Widgets, plant Erinnerungen samt Morgenbericht neu und meldet sich über `aironludi/refresh`; dann endet die Engine.
- **Zeitrahmen:** Für Aktionen in Kurzbefehlen nennt Apple keine feste Grenze; Berichte sprechen von Abbrüchen nach
  einigen zehn Sekunden. Die Aktion wartet deshalb höchstens 15 Sekunden; danach läuft der Abruf als Hintergrundaufgabe
  (`beginBackgroundTask`) weiter, solange iOS lässt. Fotos und Wochenanalyse bleiben dem regelmäßigen Abruf und dem
  Öffnen der App. Ist die App gerade offen, tut der Kurzbefehl nichts – sie ruft im Vordergrund selbst ab.
- **Hintergrundabruf gezielter:** `BackgroundRefreshPlan` (`coach_core`) legt den frühesten Zeitpunkt fest: tagsüber
  2 Stunden wie bisher, nachts (nächster Morgen höchstens 10 Stunden entfernt) Aufstehzeit des Schlaf-Coaches plus
  20 Minuten, mit freien Tagen und gestelltem Wecker. Nach jedem Hintergrundlauf plant Dart neu und ersetzt den starren
  Folgetermin von workmanager. Android behält den regelmäßigen Abruf und stellt zusätzlich eine einmalige
  Morgenaufgabe (`io.github.hkrb7p794w.coach.morning`); aus ihr selbst heraus wird sie nicht ersetzt, sonst bräche
  WorkManager sie ab.
- **Anzeige:** Abschnitt „Im Hintergrund“ unter *Ich › Health und Erholung › Datenquellen*: letzter Hintergrundlauf (die
  vorhandene Marke `background.lastRun`) und die Anleitung „Morgens aktualisieren“ mit vorgeschlagener Uhrzeit
  (Aufstehzeit plus 30 Minuten, für freie Tage eine zweite) und weiteren Auslösern (Wecker gestoppt, Ladegerät
  getrennt).
- **Verworfen:** Abruf beim Stoppen des eigenen Weckers (AlarmKit `stopIntent`): Ein eigener Stopp-Intent muss den
  Wecker selbst beenden; ohne Test auf dem Gerät wäre das Risiko eines Weckers, der nicht verstummt, zu groß. Widgets,
  die selbst abrufen: Die ganze Rechnung liegt in Dart, die Widget-Erweiterung kann sie nicht ausführen. Knopf
  „Aktualisieren“ im Widget: wieder ein Antippen.
- **Abweichung von Swift:** Die Swift-App hatte nur den Hintergrundabruf mit festen 2 Stunden.

## 2026-12-13 – Rolle ohne Zwift-Abo

- **Anlass:** Wunsch vom 12./13.12.2026: Auf dem Van Rysel D100 mit Zwift Cog und Zwift Click v2 fahren wie in Zwift,
  ohne das Abo (etwa 20 € im Monat): schalten, Einheiten aus dem eigenen Plan, FTP-Test, Puls, Watt, Trittfrequenz,
  Gang; später echte Strecken (Ironman, Challenge Almere). Konzept und Teilphasen: `docs/aironquads-konzept.md`.
- **Eigener Bereich statt fremder App:** Incyclist (frei, quelloffen) kann vieles, war dem Nutzer aber zu umständlich
  und hat keinen FTP-Test; MyWhoosh braucht für den Click Zusatz-Apps, TrainingPeaks Virtual und Rouvy ein Abo. Die
  Rolle wird deshalb ein Bereich in AIronLudi (*Training › Rolle*), der Plan und FTP ohnehin kennt.
- **Übernommen aus Incyclist (MIT):** Zwift-Protokoll (Gruß „RideOn“, Tastenmeldungen, Schaltbefehle an den Trainer)
  und die 24 Übersetzungen, nach Dart übertragen in `coach_core/src/trainer/` mit Hinweis in
  `THIRD_PARTY_NOTICES.md`. Nicht kopiert: das ganze Repository (Desktop-App ohne Lizenz, iOS-Build an den Server von
  Incyclist gebunden, anderer Stack).
- **Schalten:** Drei Arten (`ShiftingMode`): im Trainer (eingebaute Zwift-Schaltung bekommt Übersetzung und
  Steigung, wie Zwift), berechnet (App rechnet die Leistung aus Gang, Trittfrequenz und Steigung, ERG) und über die
  Steigung (0,5 % je Gang). Ohne Wahl schaltet der Trainer, sobald seine Schaltung antwortet, sonst rechnet die App.
- **Click v2 nur rechts:** „+“ schaltet schwerer, „B“ leichter (Belegung wie BikeControl „nur rechts“). Die rechte
  Hälfte meldet ohne Freischaltung; die linke braucht etwa täglich die Zwift-App und ist deshalb nur Zugabe.
- **FTP-Test:** Rampentest (5 min Einfahren, dann jede Minute 20 W mehr ab halber FTP, 80–200 W), FTP = 75 % der
  besten Minute; endet, wenn die Trittfrequenz 10 s unter 50 U/min fällt (abgelöst am 27.12.2026, siehe „FTP-Rampentest
  endet erst bei eingebrochener Leistung“). „FTP übernehmen“ schreibt im Saisonplan den
  Testwert (`TestKind.ftp`, mit Verlauf), sonst die Schwelle des Ausdauerplans.
- **Einheiten:** Im Saisonplan die Zwift-Einheit der Woche (die Ramp-Woche startet den eigenen Test), sonst die
  offenen Rad-Einheiten der nächsten 7 Tage aus dem Ausdauerplan; Watt aus der FTP (ohne FTP 200 W).
- **Gekoppelte Geräte** unter `bluetooth.trainer` und `bluetooth.controller` (nur dieses Telefon, nicht in der
  Sicherung), gewählte Schaltung unter `trainer.shifting`.
- **Rennstrecken:** GPX-Dateien von Veranstaltern kommen nicht ins öffentliche Repo; die App verweist auf die
  offiziellen Seiten (Ironman-Streckenseiten mit GPX, Challenge Roth als ZIP, Challenge Almere über afstandmeten.nl).
- **Karten:** Google Photorealistic 3D Tiles sind für Konten im EWR seit 08.07.2025 gesperrt; Street View nur mit
  eigenem Schlüssel (5 000 Panoramen im Monat frei, kein Zwischenspeichern). 3D später auf OpenStreetMap mit Gelände.
- **Abweichung von Swift:** neue Funktion, keine Vorlage in Coach-App.

## 2026-12-13 – Rolle: Strecken (Teilphase 2)

- **Anlass:** Wunsch vom 13.12.2026: echte Strecken auf der Rolle, ausdrücklich Ironman-Strecken und Challenge Almere.
  Konzept: `docs/aironquads-konzept.md`, Abschnitte „Rennstrecken“ und „Strecken fahren“.
- **Übernommen aus Incyclist (`incyclist/services`, MIT):** GPX-Leser, Rundkurs-Erkennung, Schließen der Höhe auf
  Rundkursen, Steigung je Abschnitt und die Glättung (Stufen 1–5 mit festen Werten, Verzugsausgleich) – nach Dart
  übertragen mit den Testfällen aus `smoothing.unit.test.ts` (`coach_core/test/indoor_route_test.dart`).
- **Abweichungen von Incyclist:** Abstände mit dem mittleren Erdradius (`Geo.distance`) statt 6378,1 km; Kennung der
  Strecke FNV-1a statt MD5 (kein Krypto-Paket in `coach_core`); ein Rundkurs muss mindestens 500 m lang sein; GPX-Routen
  (`rte`) werden auch gelesen; Glättung voreingestellt auf Stufe 3 statt aus, weil GPX-Dateien der Veranstalter oft
  unruhige GPS-Höhen haben; Steigung für die Rolle auf ±25 % begrenzt.
- **Rennstrecken ohne Dateien im Repo:** Challenge Roth lädt die App direkt beim Veranstalter (offizielles ZIP),
  Challenge Almere öffnet afstandmeten.nl (Datei erst am Renntag, vorher die Trainingsrunde). ironman.com sperrt
  automatische Abrufe, die Links ließen sich nicht prüfen; deshalb öffnet die App für Ironman-Rennen die Suche nach der
  offiziellen Streckenseite. Die geladene Datei wird importiert (GPX oder ZIP mit GPX).
- **Fahren:** `RideKind.route`; die Steigung kommt jede Sekunde aus der Strecke (0,1 % genau), geschaltet wird wie in der
  freien Fahrt. Das Tempo rechnet mit der echten Steigung, auch wenn der Trainer weniger kann (D100 etwa 6 %). Am Ziel
  endet die Fahrt, auf Rundkursen geht es in die nächste Runde.
- **Speicher:** GPX-Dateien unter `indoor_routes/` im Ordner des Benutzers, nicht in der Sicherung (lassen sich neu
  laden); Glättung unter `trainer.smoothing`.
- **Incyclist-Desktop:** keine LICENSE-Datei, `package.json` nennt MIT; laut Nutzer hat der Entwickler die Übernahme
  erlaubt. Für diese Teilphase war daraus nichts nötig.
- **Nebenbei behoben:** doppelte Trennlinien auf der Startseite der Rolle und bei den Geräten (`FormSection` setzt sie
  selbst).

## 2026-12-13 – Rolle: Steigung spürbar machen (Höhen, Wind, Steigungsgefühl)

- **Anlass:** Wunsch vom 13.12.2026: zuerst Kona, Frankfurt, 70.3 Duisburg, Challenge Roth und Almere (Mitteldistanz);
  die Steigung soll aus den GPX-Dateien „oder anderweitig“ simuliert werden und es soll schwerer werden.
- **Katalog:** Diese fünf Rennen stehen oben unter „Deine Rennen“ (`RaceCourses.featured`), die übrigen unter „Weitere
  Rennen“.
- **Höhen aus dem Geländemodell** (`RouteTerrain`): Hat eine Datei für weniger als die Hälfte der Punkte eine Höhe
  (Karten-Apps, manche Veranstalter), holt die App die Höhen gleich beim Laden über den Höhendienst des Routenplaners
  (Valhalla, `RoutingBackend.elevations`, je Anfrage höchstens 400 Punkte): Stützpunkte alle 50 m (höchstens 4 000, eine
  Langdistanz braucht neun Anfragen), dazwischen linear nach der Distanz, Lücken (Wasser) überbrückt. Die Strecke wird
  dann als GPX mit Höhen neu gespeichert (`GpxWriter`); die Herkunft steht im Verzeichnis (`heights`: Datei,
  Geländemodell, keine). Springende GPS-Höhen lassen sich in der Vorschau ebenfalls ersetzen. Ohne Netz bleibt die
  Strecke flach und lässt sich später nachladen. Eigene Ergänzung, nicht aus Incyclist.
- **Wind:** Gegenwind macht flache Strecken (Almere, Kona) schwer. Quelle: aus, Wetter am Start (Open-Meteo über
  `WeatherSource`, die Stunde von heute um diese Uhrzeit in Ortszeit der Strecke) oder selbst eingestellt (Stärke und
  Richtung wie im Wetterbericht), gemerkt unter `trainer.wind`. In Fahrerhöhe zählt die Hälfte des Winds in 10 m Höhe
  (wie „gemischt“ im Garmin-Datenfeld AIronLudi-Watt), höchstens 80 km/h. Der Gegenwindanteil ergibt sich jede Sekunde
  aus der Fahrtrichtung (`RoutePosition.heading`). Die Fahrphysik rechnet den Luftwiderstand mit der Anströmung
  (Tempo plus Gegenwind); der Trainer bekommt den Wind im SIM-Befehl (FTMS und Zwift-Schaltung, auf 0,5 m/s gerundet).
  Ob der D100 den Wind aus FTMS umsetzt, ist offen; mit der Schaltung „Berechnet“ rechnet die App ihn selbst in die
  Watt ein. Nur auf Strecken, nicht in der freien Fahrt.
- **Steigungsgefühl** (`GradeFeel`, 50–150 %, `trainer.gradeFeel`): verstärkt oder mildert nur Anstiege, bergab bleibt
  wie es ist – so wird die Strecke nur schwerer oder leichter, nicht zugleich bergab schneller. Wie die
  Trainer-Schwierigkeit in Zwift wirkt es nur auf den Widerstand; Tempo und Strecke rechnen mit der echten Steigung.
- **Routenplaner → Rolle:** Rad-Routen haben „Auf der Rolle fahren“; die Route wird mit ihren Höhen zur Strecke der
  Rolle (`IndoorRouteStore.importPoints`), fehlen Höhen, kommen sie aus dem Geländemodell. So lässt sich auch Almere
  vor dem Renntag nachzeichnen.
- **Nebenbei:** „Strecke löschen“ liegt jetzt in einem eigenen Abschnitt (Rot auf hellem Grund erreichte direkt auf dem
  Seitenhintergrund nur 4,3 : 1). Die Wetterkarte im Detail einer Route bleibt beim Scrollen erhalten
  (`AutomaticKeepAliveClientMixin`): Die Vorhersage wird nicht bei jedem Zurückscrollen neu geladen, die gewählte
  Startzeit bleibt.

## 2026-12-13 – Rolle: Navigationsansicht statt 3D

- **Anlass:** Auf die Frage nach einer 3D-Ansicht wie Zwift, Street View oder Google Earth folgten Entwürfe (MapLibre
  mit Gelände, Satellit bzw. OpenStreetMap). Danach der Wunsch: „Vielleicht ist auch die 2D-Ansicht in Ordnung, solange
  alles andere funktioniert … sowas wie bei Google Maps“.
- **Entscheidung:** Keine WebView und keine neue Abhängigkeit. Die vorhandene Karte (flutter_map) wird während der
  Fahrt zur Navigationsansicht: Fahrtrichtung oben, Fahrer als Pfeil 22 % unter der Mitte (mehr Strecke voraus im
  Bild), Zoom 16, Pinch-Zoom bleibt. Die Richtung zeigt auf die Stelle 80 m voraus (`RideCamera` in
  `coach_core/src/trainer/ride_camera.dart`), damit die Karte in Kurven ruhig bleibt und nicht jedem GPS-Knick folgt;
  am Ende einer Strecke die letzte Richtung, auf Rundkursen über den Start hinaus. Zwischen den Sekundenwerten gleitet
  sie 950 ms (Position linear, Drehung auf dem kürzeren Weg über 0°/360°).
- **Darstellung:** Gefahrenes in halber Deckkraft, der Rest kräftig mit weißem Rand; bei zwei Runden auf denselben
  Straßen (Roth) liegt die zweite Runde darüber. Auf einer Strecke steht die Karte (300 pt) oben über den Messwerten,
  darunter Steigung, Bergauf, Rest und Höhenprofil. Die Vorschau einer Strecke bleibt nach Norden ausgerichtet.
- **3D** bleibt als Phase 5 zurückgestellt (`docs/aironquads-konzept.md`); der Entwurf ist nicht im Repo.

## 2026-12-13 – Rolle: Aufzeichnung der Fahrten (Teilphase 3)

- **Anlass:** Teilphase 3 aus `docs/aironquads-konzept.md` („danach die Aufzeichnungen“, Wunsch vom 13.12.2026).
- **Messwerte:** Jede Sekunde ein `RideSample` mit Uhrzeit; die Uhrzeit läuft ab dem Start bzw. dem Ende einer Pause
  gleichmäßig weiter (Start + n Sekunden), damit ein schwankender Takt keine Lücken oder doppelten Zeitstempel erzeugt;
  nie vor dem letzten Messwert. Lücken über 1,5 s sind Pausen. Auf Strecken zusätzlich Position und Höhe der Strecke.
- **FIT-Datei** (`RideRecording` in `coach_core/src/trainer/ride_recording.dart`, Felder laut FIT-SDK-Profil 21.x):
  Datei-Kennung, Zeitnehmer-Ereignisse (Start, Stopp je Pause), ein `record` je Sekunde (Leistung, Trittfrequenz,
  Puls, Tempo, Strecke, auf Strecken Position und Höhe), Runden (bei Einheiten je Abschnitt mit FIT-Intensität
  Aufwärmen/aktiv/Erholung/Ausklang, sonst eine), Sitzung (Rad; Unterart Indoor-Radfahren bzw. virtuelle Aktivität,
  NP, IF, TSS, FTP, Arbeit) und Aktivität. Hersteller „development“ wie beim Krafttraining.
- **Verlauf:** Ab einer Minute speichert die App die Fahrt von selbst (wie Zwift; unter einer Minute nicht, damit
  Ausprobieren den Verlauf nicht füllt); „Löschen“ und „Speichern“ machen das rückgängig. Kennung im Bereich
  nachgetragener Aktivitäten (`ManualActivity`, eigener Unterbereich 1536–2047), Typ `indoor_cycling` bzw.
  `virtual_ride`. Belastung = TSS (gleiche Größenordnung wie Garmins Belastung, bei unbekannter FTP leer); Kalorien ≈
  Arbeit in kJ. Die FIT-Datei und der Bericht daraus liegen bei den Berichten der Aktivitäten, sodass die Detailseite
  Verlauf, Runden und Abschnitte zeigt. Eine Kopie aus Garmin Connect (nach dem Hochladen) führt die bestehende
  Zusammenführung über Sportart und Startzeit zusammen.
- **Übertragen** (Knöpfe in der Auswertung, nicht automatisch – sonst entstünden bei verbundenem intervals.icu oder
  Strava doppelte Einträge): Garmin Connect (gleicher Upload wie beim Krafttraining), Apple Health als Radfahren
  „drinnen“ bzw. Health Connect als Ergometer, mit Kennung aus der Startzeit gegen Kopien; intervals.icu per
  Datei-Upload (`POST athlete/{id}/activities`, `multipart/form-data`, Teil `file`, Name und Gerät als Parameter;
  201 = neu, 200 = schon vorhanden); „FIT-Datei teilen“ für alle anderen Dienste.

## 2026-12-13 – Rolle: Rennkatalog mit allen Ironman- und Challenge-Rennen

- **Anlass:** Wunsch vom 13.12.2026: „Hinterlege alle Ironman und Ironman 70.3 Strecken und danach alle Challenge
  Strecken (Mittel- und Langdistanz)“; es bleibt bei 2D, Street View (Phase 4) ist damit wie 3D zurückgestellt.
- **Liste:** zusammengestellt aus öffentlichen Rennkalendern (Wikipedia, 26weeks.ai, triatlonnoticias.com,
  Saisonübersichten 2026) und challengefamily.com, Stand 13.12.2026: 44 Ironman, 123 Ironman 70.3 und 32
  Challenge-Einträge (3 davon mit Datei bzw. Seite des Veranstalters). ironman.com sperrt automatische Abrufe; Rennen,
  die nur eine Quelle als eingestellt oder unklar führte, fehlen. Die 70.3-Weltmeisterschaft wechselt jedes Jahr den Ort
  und steht deshalb nicht einzeln im Katalog. Kalender ändern sich jedes Jahr – „Rennen nicht dabei?“ sucht im Web.
- **Challenge:** Langdistanz nur noch in Roth, Almere, Eilat (Israman), Sir Bani Yas und Taitung; Mitteldistanz in
  Almere, Eilat, Sir Bani Yas, Taitung, Québec, Montréal, Turku, Sanremo, Canberra und Florianópolis. Die meisten
  früheren Mitteldistanzen (Walchsee, Šamorín, Gdańsk, Gran Canaria …) richtet Challenge ab 2027 als „100er-Distanz“
  aus (2 km, 80 km, 18 km); sie stehen mit dieser Distanz im Katalog, weil der Nutzer sie als Mitteldistanzen kennt.
- **Quelle der Datei:** keine fremden GPX im Repo. Außer Roth (ZIP des Veranstalters) und Almere (afstandmeten.nl)
  bieten die Seiten keine prüfbare Datei (challengefamily.com: nur Text oder Bild), deshalb öffnet die App die Suche nach
  der Radstrecke. Das Rennen bleibt gemerkt, bis eine Datei geladen oder die Zuordnung aufgehoben ist; die Datei
  bekommt dann den Namen des Rennens (`courseId` wie beim direkten Download).
- **Kennungen:** `ironman-<ort>`, `ironman-703-<ort>`, `challenge-<ort>` (Langdistanz) bzw. mit `-middle`/`-hundred`;
  die bisherigen Kennungen (u. a. `ironman-austria`, `challenge-almere-middle`) bleiben, gespeicherte Strecken behalten
  ihre Zuordnung.
- **Darstellung:** *Strecken* zeigt weiter „Deine Rennen“ oben; der ganze Katalog liegt auf einer eigenen Seite *Alle
  Rennen* (Suche, Filter, Gruppen nach Region, sortiert nach dem Namen ohne Serie), damit die Strecken-Seite kurz bleibt.

## 2026-12-13 – Rolle: Widerstand an Steigungen, nächster Anstieg, Teilstück

- **Anlass:** Wunsch vom 13.12.2026: „Wichtig ist, dass bei Steigungen der Widerstand entsprechend angepasst wird, und
  alles, was noch wichtig ist.“
- **Grenze des Trainers:** Viele Trainer bilden im SIM-Modus nur eine begrenzte Steigung nach (D100 etwa 6 %); FTMS
  meldet diese Grenze nicht. Deshalb eine Einstellung „Steigung des Trainers“ mit Vorschlag nach dem Gerätenamen
  (D100/T110: 6 %, sonst keine Grenze). Darüber gibt die App die Leistung im ERG vor: Physik mit dem Gewicht aus dem
  Profil, der Steigung (mit Steigungsgefühl), dem Wind und dem Tempo des Trainers (ohne Messwert das des mittleren
  Gangs). Unter 30 U/min bleibt es bei der Steigung (kein ERG ohne Treten).
- **Keine Mischung der Protokolle:** Bei der eingebauten Zwift-Schaltung rechnet der Trainer selbst; ein Wechsel zwischen
  Zwift-Befehlen und FTMS-ERG mitten in der Fahrt ist ohne Gerät nicht prüfbar. Stattdessen wählt die automatische
  Schaltung auf Strecken, die steiler als die Grenze sind, von vornherein „Berechnet“ (Gänge rechnet dann die App, der
  Click schaltet weiter). Wer „Im Trainer“ ausdrücklich wählt, behält es und sieht den Hinweis „am Limit des Trainers“.
- **Nächster Anstieg:** eigene Erkennung (`RouteClimbs`) auf den geglätteten Höhen: mindestens 20 hm, 300 m und Ø 2,5 %;
  Senken bis 10 m und Flaches bis 200 m beenden einen Anstieg nicht, flacher Anlauf und flaches Ende (< 1 %) zählen
  nicht. Auf Rundkursen kommt nach dem letzten Anstieg der erste der nächsten Runde.
- **Teilstück:** `IndoorRoute.part` baut aus den gelesenen Punkten eine eigene Strecke (gleiche Glättung, kein Rundkurs
  ohne geschlossene Runde); so gelten Ziel, Aufzeichnung und Anstiege ohne Sonderfälle im Controller. Mindestens 500 m.

## 2026-12-13 – AIronSquads statt Rolle

- **Anlass:** Auftrag vom 13.12.2026: Der Bereich „Rolle“ heißt durchgängig **AIronSquads** und bekommt Fahrten mit
  Freunden, Teilstrecken nach Kilometern oder Zeit, eigene Workouts auf Strecken, den Fuel Planner und Bestzeiten.
  Reihenfolge der PRs: Umbenennung, Teilstrecken, Workouts, Fuel Planner, Historie und Bestzeiten, zuletzt die Squads
  (sie brauchen neue Endpunkte im Worker).
- **Was umbenannt ist:** alle Texte, die den Bereich meinen (Kachel in *Training*, Titel, Geräte-Seite, Namen der
  gespeicherten Fahrten „Freie Fahrt (AIronSquads)“ usw., Routenplaner „In AIronSquads fahren“, Bluetooth-Text in
  `Info.plist`, Gerätename bei intervals.icu), Schlüssel der Bausteine (`squads:` statt `rolle:`), Kommentare, das
  Konzept (`docs/aironquads-konzept.md`).
- **Was bleibt:** „Rolle“ als allgemeines Wort für den Heimtrainer, wo nicht der Bereich gemeint ist (Hinweise aus dem
  Swift-Port wie „auf der Rolle schwitzt man stark“, Garmin-Aktivitäten „Laufband, Rolle ohne Sensor?“), sowie die
  englischen Bezeichner im Code (`indoor`, `IndoorRideController`, `trainer.*`-Schlüssel der Einstellungen) – sie
  umzubenennen würde gespeicherte Einstellungen und Dateien (`indoor_routes/`) brechen. Frühere Einträge in dieser Datei
  und im Migrationsplan behalten das Wort „Rolle“ als Stand ihrer Zeit.
- **Bisher gespeicherte Fahrten** behalten ihren Namen („Freie Fahrt auf der Rolle“); nur neue heißen anders.

## 2026-12-13 – AIronSquads: nach Kilometern oder Zeit fahren

- **Anlass:** Auftrag vom 13.12.2026 (Punkt 3): nicht immer die ganze Strecke fahren müssen, sondern eine
  Wunschdistanz ab einem Startpunkt oder eine Wunschdauer; nach Ablauf der Zeit endet die Fahrt sauber und wird
  gewertet.
- **Ersetzt das Teilstück von–bis:** Der Bereich „Teilstück“ (Schieberegler von–bis) wird zu „Wie weit?“ mit „Ganz“,
  „Kilometer“ und „Zeit“; von–bis entspricht Startpunkt plus Distanz. Die Anstiegsliste bleibt als eigener Bereich und
  setzt „Kilometer“.
- **Rundkurse:** Eine Distanz über die Runde hinaus beginnt am Startpunkt und läuft über das Ziel weiter; die Grenze
  (`RideLimit`) beendet die Fahrt. Dafür wird die Runde am Startpunkt neu begonnen (`IndoorRoute.startingAt`, gleiche
  Glättung), damit Runden, Anstiege und die Karte ohne Sonderfälle weiter stimmen. Bis 300 km.
- **Strecken ohne Runde und Zeit:** Ist die Strecke vor Ablauf der Zeit zu Ende, endet die Fahrt am Ziel (kein
  Umkehren); die Vorschau sagt das.
- **Wertung:** Ende nach Zeit oder Distanz ist ein normales Ende (Auswertung, FIT, Verlauf) und zeigt „Ziel erreicht“;
  wer selbst beendet, sieht das nicht. Der Titel nennt die Wahl, damit Fahrten im Verlauf unterscheidbar sind (Grundlage
  für die Bestzeiten in Phase S5).

## 2026-12-13 – AIronSquads: eigene Workouts auf Strecken

- **Anlass:** Auftrag vom 13.12.2026 (Punkt 4): strukturierte Workouts selbst bauen (Aufwärmen, Intervalle nach Watt,
  % FTP oder Pulszone, Erholung, Ausklang), sichern und auf einer AIronSquads-Strecke fahren, wahlweise im ERG oder in
  der Simulation.
- **Eigenes Format statt Garmin-Workout:** `CustomWorkout` (Blöcke mit Durchgängen, Abschnitte mit Ziel) wird beim
  Start zu `TrainerWorkout`, das der Fahrt-Controller schon für Plan-Workouts kennt. So laufen Anzeige, ERG und
  Aufzeichnung ohne zweiten Weg; Garmin-Workouts aus dem Plan bleiben unverändert.
- **ERG oder Simulation auf der Strecke:** Im ERG hält der Trainer die Watt, die Steigung bewegt nur das Tempo
  (Physik mit Steigung). In der Simulation steuert die Steigung den Widerstand wie bisher, das Workout ist reine
  Vorgabe. Ohne Trainer, der Watt halten kann, gilt Simulation, statt die Wahl zu verweigern.
- **Pulszone im ERG:** Ein Trainer kann keinen Puls halten. Die App startet mit dem typischen Anteil der FTP der Zone
  und führt die Watt in 5-W-Schritten nach (erst nach 60 s im Abschnitt, dann alle 15 s, höchstens ±150 W), weil der
  Puls verzögert reagiert. Ohne Pulsgurt bleibt der Startwert.
- **Ende:** Die Fahrt endet mit dem Workout, vorher am Ende einer Strecke ohne Runde oder an der Grenze aus
  „Wie weit?“ – je nachdem, was zuerst kommt; das gilt als „Ziel erreicht“.
- **Speicher:** Einstellung `coach.trainerWorkouts` statt eigener Tabelle: wenige kleine Einträge, je Benutzer, und
  über `coach.*` automatisch in `AppBackup` (kein neues Sicherungsformat).
- **Speichern-Knopf tonal:** Reine Akzentschrift in der Navigationsleiste erreicht auf dem Verlauf oben rechts nur
  4,27 : 1; der Editor nutzt deshalb `tonalButtonStyle`.

## 2026-12-13 – AIronSquads: Verpflegung zur Fahrt

- **Anlass:** Auftrag vom 13.12.2026 (Punkt 5): Verpflegung mit einem Klick bei der Planung einer Fahrt, Hinweise
  alle 20–30 min während der Fahrt, abhaken und ins Ernährungstagebuch übernehmen.
- **Fuel Planner statt eigener Rechnung:** Der Plan entsteht mit `FuelPlanner.plan` aus einem Szenario „Rad,
  drinnen“ mit dem Profil des Benutzers (Verträglichkeit, Schweißrate, Takt 15/20/30 min, Produkte, Vorrat). So
  gelten dieselben Regeln, Produkte und Warnungen wie im Fuel Planner; neu sind nur die Zuordnung von Workout zu
  Intensität und die Schätzung der Dauer (`RideFuel`, Zahlen in `FUEL_PLANNER_SCIENCE.md`).
- **Dauer geschätzt:** Ohne Zeitgrenze und ohne Workout kennt die App die Fahrzeit nicht. Sie rechnet mit 65 % FTP
  (Grundlage) über die Steigungen der Strecke; mit Workout dessen mittlere Watt. Kurz unter 30 min gibt es keinen
  Plan, weil der Fuel Planner dort nur Wasser nach Durst empfiehlt.
- **Einzeln abhaken statt Plan übernehmen:** Unterwegs zählt, was wirklich gegessen wurde. Jede Einnahme wird beim
  Abhaken zur Uhrzeit eingetragen; ausgelassene nicht. Vorher und danach bleiben im Fuel Planner („Plan ansehen“),
  damit nichts doppelt im Tagebuch steht.
- **Fällige Einnahme oben:** Die Karte füllt auf dem Telefon den ersten Bildschirm; eine Erinnerung darunter wäre
  unsichtbar. Solange eine Einnahme dran ist, steht sie deshalb über der Karte, mit kurzer Vibration und als
  Live-Bereich für Screenreader. Keine Mitteilung: Die App ist während der Fahrt offen.
- **Kein Vorratsabzug beim Abhaken:** Der Vorrat wird wie bisher nur beim Übernehmen gespeicherter Pläne verbraucht;
  das Abhaken auf der Rolle fasst ihn nicht an (sonst zöge „Rückgängig“ eine zweite Buchung nach sich).
- **SnackBar-Aktionen hell:** Die Leiste ist in beiden Modi dunkel; die Akzentfarbe erreichte dort nur 2,65 : 1. Das
  Theme setzt deshalb für alle SnackBar-Aktionen ein helles Blau (`actionTextColor`).

## 2026-12-13 – AIronSquads: Bestzeiten und Ghost

- **Anlass:** Auftrag vom 13.12.2026 (Punkt 6): jede Fahrt dem Benutzer zuordnen, Bestzeiten je Strecke und
  Abschnitt (schnellste Zeit, meiste Watt), Vergleich mit früheren Fahrten als Ghost, Export als FIT, Health und
  Uhren.
- **Historie und Export vorhanden:** Fahrten stehen seit Phase 3 im Verlauf des Benutzers (eigene Datenbank) und gehen
  als FIT an Garmin, Health und intervals.icu. Neu sind nur die Bestwerte.
- **Schlüssel Strecke und Ziel:** Bestwerte gelten je Strecke (Prüfsumme der Punkte, `IndoorRoute.hash`) und Wahl
  unter „Wie weit?“. Ein Teilstück ab km 20 ist eine andere Aufgabe als die ganze Strecke; nach Zeit gewinnt die
  weiteste Strecke statt der kürzesten Zeit. Eine neu geladene, gleiche Datei behält ihre Bestzeiten.
- **Nur bis zum Ziel:** Eine abgebrochene Fahrt wäre sonst die „weiteste“ oder setzte keinen vergleichbaren Wert. Ein
  Workout, das vor dem Ziel endet, zählt deshalb nicht für die Strecke.
- **Anstiege nach Lage:** Abschnitte im Sinne von Zwift sind hier die Anstiege aus der Anstiegsliste (gleiche Regeln
  wie „Nächster Anstieg“). Ihr Schlüssel ist die Lage von Anfang und Ende auf etwa 10 m, damit dieselbe Rampe auf
  einer anderen Strecke oder im Teilstück gleich zählt; sie zählen auch bei abgebrochenen Fahrten, wenn sie ganz
  gefahren wurden.
- **Ghost aus einer Spur:** Gespeichert wird von der besten Fahrt nur die Zeit je 100 m (bei 180 km 1 800 Zahlen),
  nicht die ganze Aufzeichnung; die Lage ergibt sich aus der Strecke. Der Ghost ist eine Marke auf Karte und Profil
  und eine Zeile mit dem Abstand, keine zweite Figur: Die Navigationsansicht bleibt ruhig.
- **Speicher:** Einstellung `coach.trainerRecords` statt eigener Tabelle: je Benutzer und über `coach.*` in
  `AppBackup` (kein neues Sicherungsformat).

## 2026-12-13 – AIronSquads: Squads mit Freunden

- **Anlass:** Auftrag vom 13.12.2026 (Punkt 2): Squad-Sessions mit Freunden, Live-Positionen auf Karte und
  Höhenprofil mit Name und Bild, Abstand in Metern und Sekunden, Watt, W/kg und Tempo; Beitritt über Einladungslink,
  Squad-Code oder Freundesliste; Daten strikt je Benutzer.
- **Worker statt Peer-to-Peer:** Die Fahrenden sitzen an verschiedenen Orten, oft hinter Mobilfunk-NAT. Der Worker
  hat bereits Konten, Freunde und Blockieren; Squads hängen daran (`worker/src/squads.ts`, Tabellen `squads` und
  `squad_members` in D1). Ohne Konto keine Squads.
- **Abfragen alle zwei Sekunden statt WebSocket/Durable Objects:** Bei höchstens zehn Fahrenden reicht ein `PUT` mit
  dem eigenen Stand, die Antwort bringt alle anderen mit. Durable Objects bräuchten eine eigene Bindung und
  Bereitstellung; D1 ist schon da. Bei 2 s Takt und etwa 10 m/s liegt der Abstand auf der Karte um höchstens etwa
  20 m daneben, für eine Gruppenfahrt genügend. Eine Verbindung, die 15 s nichts meldet, gilt als weg.
- **Strecke im Squad:** Die Strecke geht als Polyline (Genauigkeit 1e-5) mit Höhen in Dezimetern an den Worker,
  vorher vereinfacht auf höchstens 4 000 Punkte (`SquadRoute`). So fahren alle exakt dieselbe Strecke, auch ohne
  dieselbe Datei; Höhen aus dem Geländemodell sind schon eingerechnet. Dazu die Wahl unter „Wie weit?“.
- **Gemeinsamer Start mit Server-Uhr:** Der Worker nennt „Start in N Sekunden“ statt einer Uhrzeit, damit falsch
  gehende Telefonuhren nichts verschieben. Ein zweites „Starten“ verschiebt den Start nicht.
- **Code, Link, Freundesliste:** Sechs Zeichen ohne verwechselbare Zeichen (0/O, 1/I), etwa eine Milliarde
  Möglichkeiten; der Squad verfällt nach zehn Stunden. Der Link zeigt eine Seite am Worker, die die App öffnet
  (`coach://squad`, `ironludi://squad`, wie Liga-Einladungen), und enthält die Worker-Adresse: Ein Link eines anderen
  Workers wird abgewiesen statt still am falschen Server zu suchen. Einladen geht nur an Freunde.
- **Daten sparsam:** Geteilt werden nur Meter auf der Strecke, Watt, km/h, Zeit und „im Ziel“. W/kg verrät das
  Gewicht und ist daher ein Schalter, standardmäßig aus (`coach.squadShareWkg`, je Benutzer, in `AppBackup` über
  `coach.*`). Puls und GPS-Position gehen nie hinaus. Blockieren gilt in beide Richtungen; Konto löschen löscht
  Squads und Mitgliedschaften.
- **Bild der Freunde:** Statt Profilfotos (die der Worker nicht speichert) Anfangsbuchstabe in der Farbe aus
  „Freunde & Liga“ (`Avatar.colorFor`), damit dieselbe Person überall gleich aussieht.
- **Benutzerwechsel:** `squadProvider` lebt im Container des Benutzers und verschwindet mit ihm; der Takt endet mit
  dem Container.
- **Verlassen im Inhalt statt in der Titelleiste:** Ein Textknopf in der Titelleiste hatte auf dem hellen Verlauf
  nur 4,3 : 1 Kontrast. „Squad verlassen“ bzw. „Squad beenden“ steht deshalb wie „Strecke löschen“ als rote Zeile am
  Ende.

## 2026-12-14 – AIronSquads: GPX-Dateien direkt öffnen

- **Anlass:** Wunsch vom 14.12.2026: Nach dem Download der Radstrecke soll ein Tipp auf die Datei (oder „Teilen ›
  AIronLudi“) reichen, statt sie in der App unter „Datei laden“ zu suchen. Die Dateien der Veranstalter bleiben
  weiter außerhalb des Repos.
- **Android mit eigener, durchsichtiger Activity:** `MainActivity` ist `singleTop` mit eigener Task. Teilen startet
  das Ziel sonst in der Task der teilenden App, mit einer zweiten Flutter-Engine. `ReceiveFileActivity` kopiert die
  Datei (Hintergrund-Thread, höchstens 30 MB wie beim Import), legt sie für Dart bereit und startet die App über den
  normalen Start-Intent; sie selbst endet sofort. Ohne `screenOrientation`, weil durchsichtige Activities mit fester
  Ausrichtung unter Android 8.0 abstürzen.
- **Welche Typen:** „Öffnen mit“ (`VIEW`) nur für GPX-Typen, damit die App nicht bei jeder XML- oder ZIP-Datei
  angeboten wird. Beim Teilen (`SEND`) melden Browser und Dateimanager GPX oft als `application/octet-stream` oder
  `text/xml`, deshalb dort auch XML, ZIP und Octet-Stream; was keine Strecke ist, lehnt der Import mit Hinweis ab.
- **iOS über den Scene-Delegate:** Die App läuft mit Szenen; Dateien kommen über `scene(_:openURLContexts:)` bzw. beim
  Kaltstart `scene(_:willConnectTo:options:)`. Weil ein anderes Plugin (Deep Links) den Kaltstart schon für sich
  beanspruchen kann, sieht `take` zusätzlich in `Documents/Inbox` nach (`LSSupportsOpeningDocumentsInPlace` = nein:
  iOS legt dort eine Kopie ab). GPX bekommt eine eigene Typdeklaration (`com.topografix.gpx`, wie andere Apps), Rang
  *Alternate*, damit Apps wie Komoot Standard bleiben.
- **Ein Kanal, abholen statt schieben:** Native Seite sammelt, Dart holt mit `take` ab – beim Start, beim Zurückkehren
  in die App und nach dem Hinweis `arrived`. So geht keine Datei verloren, wenn Dart beim Eintreffen noch nicht läuft.
- **Name des Rennens:** Das zuletzt im Katalog gewählte Rennen lebt jetzt in `pendingRaceCourseProvider` statt im
  Zustand der Strecken-Seite, damit auch eine Datei von außen seinen Namen bekommt. Es bleibt im Speicher des
  Benutzers (eigener Container) und verschwindet beim Benutzerwechsel; gilt für genau eine Datei.
- **Nicht während einer Fahrt:** Kommt eine Datei während einer Fahrt, wird sie gespeichert, aber nicht geöffnet –
  nur ein Hinweis, damit die Fahrt nicht verdeckt wird. Die Kopie wird nach dem Import immer gelöscht.

## 2026-12-14 – AIronQuads statt AIronSquads

- **Anlass:** Wunsch vom 14.12.2026: Der Bereich für den Smart-Trainer heißt **AIronQuads**, nicht AIronSquads.
- **Umfang wie bei der Umbenennung vom 13.12.2026:** Kachel und Titel, Geräte-Seite, Namen neuer Fahrten,
  Routenplaner („In AIronQuads fahren“), Teilen-Text eines Squads, Bluetooth-Text (iOS), Gerätename bei
  intervals.icu, Seite des Einladungslinks am Worker, Schlüssel der Bausteine (`quads:` statt `squads:`),
  Kommentare und das Konzept (jetzt `docs/aironquads-konzept.md`).
- **Squads bleiben Squads:** Die Gruppenfahrten mit Freunden hießen schon im Auftrag „Squad-Session“ und
  „Squad-Code“; „Squad beitreten“, „Squad verlassen“ usw. bleiben, ebenso Dateinamen, Worker-Pfade (`/squads`, `/q/`)
  und der Einstellungsschlüssel `coach.squadShareWkg`.
- **Bleibt unverändert:** Englische Bezeichner, Einstellungsschlüssel und Datenformate; bereits gespeicherte Fahrten
  behalten ihren Namen („Freie Fahrt (AIronSquads)“). Ältere Abschnitte in diesem Dokument und im Migrationsplan
  behalten den damaligen Namen, nur der Pfad des Konzepts ist angepasst.

## 2026-12-14 – AIronQuads: beide Hälften des Click v2

- **Anlass:** Rückmeldung vom 14.12.2026: Die App koppelte nur die rechte oder nur die linke Hälfte des Zwift Click
  v2, die zweite ersetzte die erste.
- **Zwei Plätze für Controller:** Neben `bluetooth.controller` gibt es `bluetooth.controller2` (wie der Trainer nur
  auf diesem Telefon, nicht in der Sicherung). Bestehende Kopplungen bleiben gültig. Ein weiterer Controller kommt auf
  den freien Platz; sind beide belegt, ersetzt er den der gleichen Art (z. B. eine neue rechte Hälfte die alte),
  sonst den derselben Seite. Mehr als zwei braucht kein Zwift-Controller (Click v2, Ride und Play haben je zwei
  Hälften).
- **Tastenstand je Controller:** Jede Hälfte meldet nur ihre eigenen Tasten. Ein gemeinsamer Stand hätte das Melden
  der linken Hälfte („nichts gedrückt“) als Loslassen rechts gelesen und eine gehaltene Taste doppelt geschaltet.
- **Anzeige:** Geräte-Seite und AIronQuads zeigen jeden Controller mit eigenem Stand; „Vergessen“ nennt bei zwei
  Controllern den Namen. Verbinden und Trennen gelten wie bisher für alle Geräte.

## 2026-12-14 – AIronQuads: Durchsicht mit automatischer Pause

- **Anlass:** Auftrag vom 14.12.2026: AIronQuads durchgehen, Fehler beheben, sinnvolle Funktionen ergänzen.
- **Fehler – Squad ersetzte eine laufende Fahrt:** Kam ein Squad-Link während der Fahrt und lief der Squad schon,
  startete der Wartebereich von selbst die Strecke des Squads; die laufende Fahrt war ohne Auswertung weg. Jetzt
  startet er von selbst nur ohne Fahrt und ohne offene Auswertung, „Losfahren“ ist während einer Fahrt gesperrt (mit
  Hinweis).
- **Fehler – „Im Trainer“ ohne Zwift-Schaltung:** Ausdrücklich gewählt, ging der Gang ohne antwortende Schaltung nur
  als Steigung über FTMS hinaus – Schalten blieb wirkungslos. Dann rechnet jetzt die App („Berechnet“) und sagt es.
  Außerdem fehlte in der Auswahl der Weg zurück zu „Automatisch“.
- **Fehler – Widerstand nach dem Wiederverbinden:** Der Befehl ging erst nach bis zu 10 s erneut hinaus (nur bei
  Änderung oder zur Sicherheit). Der Trainer bekommt den letzten Befehl jetzt sofort nach dem Verbinden; meldet sich
  die Zwift-Schaltung später, bekommt sie den Gang dann.
- **Fehler – Steuerung verloren:** Übernahm eine andere App den Trainer oder startete er neu, lehnte er jeden Befehl
  ab („Control not permitted“), und die Fahrt lief ohne Widerstand weiter. Die App hört jetzt auf den FTMS-Status
  (`0x2ADA`: Reset, Steuerung verloren) und auf abgelehnte Befehle, fordert die Steuerung neu an und wiederholt den
  letzten Befehl – höchstens alle 5 s, damit zwei Apps nicht endlos tauschen; eine abgelehnte Anforderung selbst löst
  nichts aus.
- **Fehler – Wiederverbinden gab auf:** Nach drei Versuchen (2, 5, 10 s) blieb ein Gerät getrennt. Der Click v2 schläft
  aber nach einer Weile ein und meldet sich erst mit dem nächsten Tastendruck; danach schaltete er nicht mehr. Jetzt
  geht es alle 10 s weiter, solange AIronQuads offen ist (nur dann; die Verbindung gibt es ohnehin nur dort). Den
  Hinweis „Gerät nicht erreichbar“ gibt es nur für den Trainer, er bleibt bis zur Verbindung stehen.
- **Neu – automatische Pause (an, abschaltbar):** Wie bei Radcomputern und Trainings-Apps. Die Zeit läuft ab dem ersten
  Tritt; bis dahin tritt es sich leicht an (gerade im ERG wichtig, sonst hält der Trainer schon im Stand die
  Zielleistung). Pause nach 3 s ohne Treten im Stand des virtuellen Rads – nicht schon beim Ausrollen, sonst hielte
  jede Abfahrt an. In einer Einheit ohne Strecke zählt die Uhr der Einheit; dort hält sie nach 3 s ohne Treten an,
  damit kein Intervall ungetreten verstreicht. Die Grenzen (10 W bzw. 10 U/min) haben Abstand zu null, weil manche
  Trainer beim Auslaufen des Schwungrads kleine Werte melden. Nicht im FTP-Test: Er endet am Einbruch der
  Trittfrequenz. Einstellung `trainer.autoPause` wie die übrigen `trainer.*` nur auf diesem Telefon.
- **Klein:** Kommentar zu `setGradeFeel` stand über `setMaxGrade`; „W/kg zeigen“ als plattformgerechter Schalter;
  Auswertung der Fahrt in eigener Datei (`indoor_summary_view.dart`, Grenze von 800 Zeilen).

## 2026-12-14 – Schulterübungen aus der GymBook-Liste

- **Anlass:** Wunsch vom 14.12.2026: die Schulterübungen aus Bildschirmfotos der GymBook-Übungsliste in die
  Gym-Bibliothek, damit KI-Trainingspläne (`GymCoach.planInput`) und eigene Pläne sie nutzen können.
- **Eigene Übung je Gerät, Haltung und Griff:** 34 neue Übungen (Frontheben, Rotatoren, Schulter- und Nackendrücken
  mit Kurzhantel, Kettlebell, Landmine, Gerät, Multipresse und Langhantel, Seitheben, hintere Schulter). Getrennte
  Kennungen halten Verlauf und Progression je Variante auseinander, weil die Gewichte nicht vergleichbar sind – wie
  bei den GymBook-Varianten vom November. „Abwechselnd“ gilt wie beidarmig (wie „Abwechselnde Curls in
  Hammerhaltung“ → Hammer Curl); was es schon gab, bekommt keine Doppelung: „Vorwärtsheben mit Kurzhanteln“ →
  Frontheben, „Seitwärtsheben mit Kurzhanteln“ → Seitheben, „Seitwärtsheben … gebeugt“ → Reverse Fly, „Hochstemmen
  der Langhantel vorn stehend“ → Schulterdrücken, „Hochstemmen der Kurzhanteln“ (sitzend und stehend) →
  Kurzhantel-Schulterdrücken.
- **Namen mit den Begriffen der App** (eine Schreibweise je Sache): Frontheben statt Vorwärtsheben, Seitheben statt
  Seitwärtsheben, Schulterdrücken statt Hochstemmen, Nackendrücken für „Hochstemmen … hinten“, Arnold Press für
  „Hochstemmen … mit Drehung“, Kettlebell statt Kugelhantel. Gebeugtes und liegendes Seitwärtsheben trainiert die
  hintere Schulter und heißt deshalb Reverse Flyings. Die GymBook-Namen stehen in `GymBookImport.mapping`: Ein
  GymBook-Import ordnet sie den Übungen zu, und die Bibliothekssuche findet die Übungen auch unter diesen Namen
  (`ExerciseLibrary.otherNames`).
- **Geräte:** Landmine zählt als Langhantel, Multipresse als Maschine; Bänke sind nicht Pflicht (eine Übung ist
  verfügbar, wenn eines ihrer Geräte vorhanden ist).
- **Muskeln wie bei gleichen Bewegungen:** Die neuen Übungen zählen wie die vorhandenen (Frontheben vordere Schulter,
  Drücken zusätzlich seitliche Schulter und Trizeps halb, Landmine Brust statt seitlicher Schulter halb,
  Innenrotation vordere Schulter und Brust halb, Außenrotation hintere Schulter). Die
  Nebenmuskeln aus GymBook (z. B. Brustmuskeln beim Frontheben) zählen nicht, damit dieselbe Bewegung an einem
  anderen Gerät nicht anders zählt.
- **Garmin:** Codes und Namen aus dem FIT-Profil (Garmin FIT SDK 21.223), neu die Kategorie `SHOULDER_STABILITY` für
  Innen- und Außenrotation; ohne passenden Namen im Profil (Landmine, Gerät, Kettlebell) nur die Kategorie.
- **Nicht übernommen:** „Schwimmen“ (Kardio, läuft als Ausdaueraktivität) und die drei Dehnübungen
  („Ellbogenziehen-Dehnung vorn“, „Armstrecken-Dehnung hinten mit Handflächen innen“, „Oberkörperdrehen-Dehnung an
  der Wand mit gestrecktem Arm“): Sie sind keine Kraftübungen und würden Sätze je Muskel verfälschen; in der
  Mobility-Bibliothek brauchen sie eine eigene Animation und folgen bei Bedarf dort. Die oberste, verdeckte Zeile des
  ersten Bildes war nicht lesbar.
- **Grenze für den KI-Plan:** Der Worker nimmt bis zu 200 Bibliothekszeilen an (`worker/src/gym.ts`); mit 93
  Übungen plus eigenen ist noch Luft. Kommen weitere Muskelgruppen aus GymBook dazu, muss die Grenze mitwachsen.

## 2026-12-14 – Beinübungen aus der GymBook-Liste

- **Anlass:** Fortsetzung des Wunsches vom 14.12.2026 mit der Beinliste von GymBook (Quadrizeps, Adduktoren,
  Oberschenkelbeuger, Waden). Es gelten dieselben Regeln wie bei den Schulterübungen (Abschnitt davor): eigene Übung
  je Gerät, Haltung und einbeinig/beidbeinig, Begriffe der App, GymBook-Namen in `GymBookImport.mapping` und in der
  Suche.
- **34 neue Übungen:** Beinstrecken einbeinig (Gerät, Kabel), Beinpresse 45° (beid- und einbeinig), einbeinige
  Beinpresse sitzend, Sissy-Kniebeuge (stehend, kniend, mit Scheibe), Kniebeuge mit breitem Stand, Sumo-Kniebeuge mit
  Gürtel am Gerät, Halbe Burpees, Sternsprünge, Adduktoren (Gerät, Kabel), Good Mornings (Langhantel, sitzend,
  Multipresse), Beinbeugen (liegend, stehend, am Kabel, einbeinig liegend und sitzend), Nordisches Beinbeugen,
  zehn Varianten Wadenheben und Wadenpresse.
- **Zuordnung zu Vorhandenem:** „Beinstrecken“, „Beinpressen Sitzend“, „Beinbeugen Sitzend“ und „Fersenheben am
  Gerät Stehend“ waren schon zugeordnet. „Beinpressen“ ohne Zusatz ist bei GymBook die schräge Beinpresse und wird
  deshalb „Beinpresse 45°“; die vorhandene „Beinpresse“ bleibt die sitzende, damit bisherige Verläufe stimmen.
- **Begriffe:** Wadenheben statt Fersenheben, Sissy-Kniebeuge statt Sissy-Kniebeugen, Nordisches Beinbeugen.
- **Körpergewicht zählt Wiederholungen:** Sissy-Kniebeuge (stehend, kniend), Nordisches Beinbeugen, einbeiniges
  Wadenheben stehend, Wadenheben stehend, Halbe Burpees und Sternsprünge werden ohne Gewicht erfasst (wie Liegestütze).
  Halbe Burpees und Sternsprünge stehen in der App unter Beine, weil GymBook sie dort führt.
- **Muskeln und Garmin** wie bei gleichen Bewegungen; neu die Garmin-Kategorien `PLYO` (Sternsprünge) und
  `TOTAL_BODY` (Halbe Burpees). Einbeinige Übungen zählen Wiederholungen je Seite.
- **Nicht übernommen:** die Kardio-Einträge (Seilspringen, Doppelschlag-Seilspringen, Gehen, Jogging, Kniehebelauf,
  Laufband, Treppensteigen) – sie sind Ausdauer und laufen als Aktivität – und die Dehnübungen (Hocke,
  Ausfallschritt-Dehnung kniend und an der Wand, Fußziehen-Dehnung liegend und stehend, Beinziehen-Dehnung liegend,
  Beinstrecken-Dehnung einbeinig stehend, Auf Schienbeinen sitzen). Für mehrere gibt es in der Mobility-Bibliothek
  schon Gegenstücke (tiefe Hocke, Hüftbeuger im Halbknien, Wadendehnung an der Wand); weitere brauchen eine eigene
  Animation und folgen bei Bedarf dort.
- **Grenze für den KI-Plan:** siehe den folgenden Abschnitt (Grenze im Worker auf 400 Zeilen erhöht).

## 2026-12-14 – Gesäß und Kniebeugen aus der GymBook-Liste

- **Anlass:** dritte Serie Bildschirmfotos vom 14.12.2026 (Gesäß, Ausfallschritte, Kniebeugen). Regeln wie bei den
  Schulter- und Beinübungen: eigene Übung je Gerät, Haltung und einbeinig/beidbeinig, Begriffe der App, GymBook-Namen
  im Import und in der Suche. Gesäßübungen stehen unter Beine (die App kennt keine eigene Gruppe Gesäß) und zählen
  in der Muskeltabelle für das Gesäß.
- **48 neue Übungen:** Abduktoren (liegend, am Gerät sitzend und stehend, am Kabel); Hüftstoß mit Körpergewicht, auf
  dem Gymnastikball, am Gerät, an der Multipresse und mit Kurzhantel; Beckenheben (mit Körpergewicht, Füße auf der
  Bank, mit Kurzhantel, mit Langhantel, mit Langhantel und Füßen auf der Bank); Hüftstrecken (Vierfüßlerstand, am
  Gerät, am Kabel, an der Bank, mit gebeugtem Knie); Reverse Flutter Kicks; seitliche Ausfallschritte, Step-ups,
  Ausfallschritte mit Körpergewicht, Kettlebells und Langhantel; Kniebeugen mit einer Kurzhantel, mit Kurzhanteln
  (seitlich, vorn, auf die Bank), mit Körpergewicht, an der Multipresse, mit Langhantel auf die Bank; Frontkniebeuge;
  Goblet Squat mit Kettlebell; Zercher-Kniebeuge (Kabel, Multipresse, Langhantel); Pistolenkniebeuge (auch mit
  Kettlebell); Bulgarische Kniebeuge mit Körpergewicht, mit Gürtel am Gerät, mit Langhantel und als Zercher;
  Hackenschmidt-Kniebeuge (Gerät, Landmine); Kniebeuge mit Gürtel und Pendel-Kniebeuge am Gerät; Wandsitz.
- **Zuordnung zu Vorhandenem:** „Hüftheben mit Langhantel“ → Hüftstoß, „Ausfallschritte mit Kurzhanteln“ →
  Ausfallschritte, „Goblet-Kniebeugen mit Kurzhantel“ → Goblet Squat, „Kniebeugen mit Langhantel“ → Kniebeuge. Die
  vorhandenen Übungen behalten ihre Geräteliste, damit sich bestehende Pläne und Verläufe nicht ändern.
- **Begriffe:** Hüftstoß für GymBooks „Hüftheben“ (oberer Rücken an der Bank), Beckenheben für die Variante am Boden,
  Abduktoren statt „Abduktion des Beins“ (wie Adduktoren), Kettlebell statt Kugelhantel, Kniebeuge statt Kniebeugen.
  Gymnastikball zählt als Körpergewicht (kein eigenes Gerät in der App).
- **Erfassung:** Körpergewichtsübungen zählen Wiederholungen, der Wandsitz Sekunden; einbeinige und seitenweise
  Übungen (Abduktoren außer am sitzenden Gerät, Hüftstrecken, Ausfallschritte, Step-ups, Pistolen- und Bulgarische
  Kniebeugen) Wiederholungen je Seite.
- **Sternsprünge berichtigt:** GymBook führt den Hampelmann getrennt (als Kardio). Sternsprünge sind deshalb jetzt der
  Sprung aus der halben Hocke mit Armen und Beinen zum X, mit Garmin-Code `PLYO`/`STAR_JUMP_SQUATS` statt
  `CARDIO`/`JUMPING_JACKS`; sie zählen für Oberschenkel vorn, Gesäß und Waden.
- **Nicht übernommen:** Kardio (Radfahren, stationäres Radfahren, Hampelmann, Ellipsentrainer) und die Dehnübungen
  („Hüftdrehen-Dehnung liegend“, „Beinziehen-Dehnung liegend mit gebeugtem Knie“), aus denselben Gründen wie bei den
  Beinübungen. Zeilen, die zwischen zwei Bildern lagen oder verdeckt waren, fehlen.
- **Grenze für den KI-Plan:** Mit 175 Übungen hätte die alte Grenze von 200 Bibliothekszeilen im Worker eigene
  Übungen abgeschnitten (die App schickt sie nach der Bibliothek). Der Worker nimmt jetzt bis zu 400 Zeilen an
  (`MAX_LIBRARY_LINES` in `worker/src/gym.ts`); das reicht auch für die übrigen GymBook-Gruppen.

## 2026-12-14 – Bauch, Unterarme, Arme, Rücken und Brust aus der GymBook-Liste

- **Anlass:** vierte und fünfte Serie Bildschirmfotos vom 14.12.2026 (Bauch, Unterarme, Armbeuger, Armstrecker,
  Rücken, Kapuzenmuskel, Brust, dazu einzelne Gesäß- und Schulterübungen). Regeln wie bei den ersten drei Teilen:
  eigene Übung je Gerät, Griff und Haltung, Begriffe der App, eigene Anleitungen, GymBook-Namen im Import und in der
  Suche. „Abwechselnde …“ zeigt wie bei den Schultern auf die beidarmige Übung (gleiches Gewicht je Hantel).
- **197 neue Übungen** (Bibliothek 175 → 372): Bauch 28 (Rumpfdrehung am Gerät, mit Landmine, mit Langhantel, am Kabel
  sitzend; Russische Drehungen mit Körpergewicht, Kettlebell und Kurzhantel; Seitbeugen; Pallof Press liegend und
  kniend; Bergsteiger; Rollouts mit Ab-Roller, Kurzhanteln, Langhantel, SZ-Stange; Crunches mit Drehung, Fahrrad-,
  Kabel- und Ball-Crunches; Sit-ups, auch mit Drehung und auf der Schrägbank; Flutter Kicks; Beinheben liegend und auf
  der Schrägbank; Dead Bug mit Ball), Unterarme 15 (Handgelenk-Curls und Handgelenkstrecken je Gerät, Reverse Curls,
  Reverse Preacher- und Spider-Curls, Farmer's Walk mit Hex-Stange, Kettlebells, Kurzhanteln), Armbeuger 31 (Zottman,
  Curls mit Drehung, sitzend, auf der Schrägbank, am Gerät, am hohen und tiefen Kabel, mit breitem Griff, Preacher-,
  Spider- und Konzentrations-Curls je Gerät), Armstrecker 36 (Armstrecken am Gerät, am hohen und tiefen Kabel, in
  Hammerhaltung, mit Untergriff, liegend, sitzend, auf der Schrägbank, einarmig; Kickbacks; Dips an der Bank, mit Ball,
  am Gerät; enges Bankdrücken, enge Liegestütze), Brust 26 (Negativ- und Schrägliegestütze, Liegestütze mit Drehung,
  Pull-over, Bank-, Schrägbank- und Negativ-Bankdrücken je Gerät, Flyings je Gerät), Rücken 37 (Latziehen je Griff und
  Gerät, Klimmzüge mit Untergriff und engem Griff, Pull-over am Gerät, Rudern je Gerät und Griff, Liegestütz-Rudern,
  Rückenstrecker am Gerät und am Ball, Superman, Jefferson Curls), Beine/Gesäß 15 (Kreuzheben mit Hex-Stange, an der
  Multipresse, mit Kurzhanteln, Zercher, mit gestreckten Beinen, Sumo; Rumänisches Kreuzheben mit Kettlebells und
  Kurzhanteln; Swings; Reißen; Burpees), Schultern 9 (Shrugs je Gerät, aufrechtes Rudern je Gerät).
- **Zuordnung zu Vorhandenem (25 GymBook-Namen):** z. B. „Curls mit Kurzhanteln“ → Kurzhantel-Curl, „Curls mit
  Langhantel“ → Bizeps-Curl, „Lat-Ziehen mit Gestreckten Armen“ → Kabel-Pullover, „Bankdrücken am Gerät Sitzend“ →
  Brustpresse, „Hochziehen mit Langhantel“ → Aufrechtes Rudern, „Schulterheben mit Langhantel“ → Shrugs, „Rumpfdrehung
  am Kabel“ → Rumpfrotation, „Beinheben im Hang“ → Beinheben, „Seitliche Planks“ → Seitstütz.
- **Gruppen:** Kreuzheben-Varianten stehen wie das vorhandene Kreuzheben unter Beine, Shrugs und aufrechtes Rudern wie
  bisher unter Schultern (GymBook: Rücken). Reverse Curls und Handgelenkstrecken zählen zu den Unterarmen, Pull-over mit
  Kurz- oder Langhantel wie in GymBook zur Brust, Bankdrücken und Liegestütze mit engem Griff zu den Armstreckern.
- **Begriffe:** Handgelenkstrecken (GymBook „Handgelenk-Curls … mit Obergriff“), Reverse Curls („Curls … mit
  Obergriff“), Aufrechtes Rudern („Hochziehen“), Shrugs („Schulterheben“), Rückenstrecker („Oberkörperheben“), Rollouts
  („Rollen mit …“), Seitbeugen („Seitliches Oberkörperbeugen“), Schräg- und Negativ-Liegestütze, Reißen (GymBook
  „Reissen“), Kettlebell statt Kugelhantel. Ab-Roller und Gymnastikball zählen als Körpergewicht.
- **Erfassung:** Körpergewichtsübungen zählen Wiederholungen (Klimmzüge mit Zusatz- oder Hilfsgewicht), Farmer's Walk
  Sekunden mit Gewicht (bei Kurzhanteln und Kettlebells je Hand). Einarmige Übungen, Russische Drehungen, Seitbeugen,
  Fahrrad-Crunches, Bergsteiger und Liegestütz-Rudern zählen Wiederholungen je Seite.
- **Garmin:** neue Kategorien `CARRY`, `HIP_SWING`, `OLYMPIC_LIFT` und `SIT_UP`; ein Test prüft, dass FIT- und
  Connect-Kategorie jeder Bibliotheksübung zusammenpassen.
- **Import:** Der GymBook-Name wird ohne Rücksicht auf Groß- und Kleinschreibung zugeordnet (`GymBookImport.libraryID`),
  weil die Liste „Sitzend“ schreibt und Backups das nicht immer tun. Schon übernommene Einheiten bleiben, wie sie sind
  (der Import überspringt sie); nur neue Einheiten landen bei den Bibliotheksübungen statt bei eigenen.
- **Nicht übernommen:** Kardio (Rudern am Ergometer, Ski-Ergometer, Boxen, Wellen mit dem Schwungseil) und alle
  Dehnübungen, wie in den ersten Teilen. Zeilen, die zwischen zwei Bildern lagen, fehlen.
- **Grenze für den KI-Plan:** Mit 372 Übungen reicht die Grenze von 400 Bibliothekszeilen nicht mehr für eigene
  Übungen; der Worker nimmt jetzt bis zu 600 an (`MAX_LIBRARY_LINES`). Die Bibliothekszeilen machen rund 34 KB aus,
  weit unter der Größengrenze des Workers.

## 2026-12-14 – AIronQuads: Rennplan

- **Anlass:** Auftrag vom 14.12.2026 (Punkt 1 der Vorschläge): für ein Rennen aus dem Katalog eine Zielintensität
  vorgeben, daraus Watt je Abschnitt, Radzeit und Verpflegung.
- **Normalisierte Leistung als Ziel:** Gleiche NP heißt ungefähr gleiche Anstrengung; der Plan sucht die Grundleistung,
  bei der die NP der ganzen Fahrt der gewählten Intensität entspricht. So bleibt die Vorgabe vergleichbar mit den
  üblichen Richtwerten (Langdistanz etwa 68–78 % FTP, Mitteldistanz 75–85 %) und mit dem TSS.
- **Faktoren statt Optimierung:** Am Berg mehr und bergab weniger macht schneller, aber nicht beliebig: Über etwa 15 %
  mehr am Anstieg zahlt man in einer Langdistanz mit dem Laufen. Deshalb feste, nachvollziehbare Faktoren (bis +15 %
  bergauf, ab −6 % nur 30 %) statt einer Optimierung, die in steilen Abschnitten weit über die Schwelle ginge. Die
  Faktoren sind Regeln in `coach_core` und getestet; die KI ist nicht beteiligt.
- **TSS statt „Belastung“:** In der Vorschau steht TSS, weil „Belastung“ in der App die Skala 0–21 meint.
- **Ziel ohne ERG als Standard:** Draußen im Rennen hält auch niemand die Watt fest; im SIM-Modus spürt man die
  Steigung. Wer stur nach Plan fahren will, schaltet „Trainer hält die Plan-Watt“ ein (nur, wenn der Trainer Watt
  vorgeben kann).
- **Verpflegung:** Gleichmäßige Fahrt nach NP: ab 90 % FTP wie Schwelle, ab 76 % wie Tempo, sonst locker (bei Workouts
  zählen Spitzen über 105 % als Schwelle, das gibt es im Rennplan nicht).
- **Rundkurs ohne Grenze:** Der Plan gilt für eine Runde und wiederholt sich; vor oder hinter dem Plan zählt über alle
  Runden.

## 2026-12-14 – AIronQuads: Zwift-Workouts importieren

- **Anlass:** Auftrag vom 14.12.2026 (Punkt 2 der Vorschläge): fertige Workouts aus Zwift und Workout-Editoren als
  `.zwo` übernehmen, statt sie abzutippen.
- **Als eigenes Workout in % FTP:** Zwift gibt Ziele als Anteil der FTP an; so passen sie zu jeder FTP und lassen sich
  danach wie jedes eigene Workout bearbeiten, auf Strecken fahren und sichern (`coach.trainerWorkouts`). Kein eigenes
  Format, nichts Neues in der Sicherung.
- **Abweichungen von Zwift, offen gesagt:** Freies Fahren (ohne Ziel) wird locker 50 % FTP und Vollgas 150 % FTP,
  weil ein eigenes Workout immer ein Ziel hat; Abschnitte unter 10 s werden 10 s (Grenze der eigenen Workouts),
  höchstens 30 Wiederholungen. Texte während der Einheit fallen weg. Die App sagt nach dem Import, was davon
  zutraf, und öffnet das Workout zum Ansehen.
- **Lesen ohne XML-Paket:** wie beim GPX-Leser ein kleiner Leser für Elemente und Attribute (Groß- und
  Kleinschreibung egal, beide Arten von Anführungszeichen); unbekannte Abschnitte werden übersprungen und gezählt,
  Lauf-Workouts abgelehnt.
- **Datei von außen:** iOS bekommt einen Dokumenttyp `com.zwift.zwo` (importierte Typ-Deklaration, Endung `zwo`),
  der Weg über `FileBridge` und `aironludi/files` bleibt derselbe wie für GPX. Android hat für `.zwo` keinen
  MIME-Typ; dort geht „Teilen › AIronLudi“ (der Filter nimmt schon `application/octet-stream` und XML an) oder der
  Knopf. `ZwoReader` statt `ZwiftWorkout`, weil es diesen Namen in der Saisonplanung schon gibt.

## 2026-12-14 – AIronQuads: Kalibrieren (Spin-Down)

- **Anlass:** Auftrag vom 14.12.2026 (Punkt 8 der Vorschläge): prüfen, ob eine Kalibrierung per Spin-Down geht und
  sinnvoll ist.
- **Sinnvoll, ja:** Ein Rollentrainer schätzt die Watt aus Tempo und Widerstand. Wie leicht sich das Schwungrad
  dreht, ändert sich mit Temperatur, Riemen und Lagern; die Kalibrierung misst die Auslaufzeit und gleicht das aus.
  Decathlon schreibt zum Van Rysel D100 (gebaut von Magene, T110), er müsse regelmäßig kalibriert werden: vor der
  ersten Fahrt und dann etwa alle zwei Wochen, Magene rät zusätzlich nach einem Transport. Im Test lagen die Watt
  danach eng an einem Leistungsmesser.
- **Geht es aus AIronLudi?** FTMS (Version 1.0.1, Abschnitt 4.16.2.20 und Anhang 3) hat dafür einen eigenen
  Befehl („Spin Down Control“, `0x13`): Der Trainer nennt einen Tempobereich, man tritt bis dahin, hört auf seine
  Meldung „Stop Pedaling“ hin auf und lässt auslaufen; am Ende meldet er Erfolg (mit Auslaufzeit) oder Fehler. Ob
  ein Trainer das kann, steht in seinen Fähigkeiten (Bit 15 der Zielwerte). Für den D100 nennt Decathlon dafür nur
  die App OneLap FIT; dass er den Befehl über FTMS annimmt, belegt keine Quelle.
- **Daher beides:** Meldet der Trainer die Fähigkeit, gibt es unter „Geräte“ den Punkt „Kalibrieren (Spin-Down)“ mit
  Tempo gegen den Zielbereich, „Aufhören zu treten“ erst auf die Meldung des Trainers (nicht schon beim Erreichen
  des Tempos, wie die Spezifikation vorgibt), Ergebnis und Abbrechen. Sonst steht dort, dass es in der App des
  Herstellers geht – beim D100 OneLap FIT – und dass AIronQuads dafür verlassen werden muss, damit AIronLudi den
  Trainer freigibt. Nicht während einer Fahrt; nach zwei Minuten ohne Ausgang gilt der Versuch als gescheitert.
  Abbrechen sendet „Start or Resume“, das laut Spezifikation einen laufenden Ablauf beendet.
- **Bittet der Trainer selbst** um eine Kalibrierung (Status „Spin Down Requested“, für Trainer freiwillig), sagt die
  Zeile das; die App startet sie nie von sich aus.

## 2026-12-14 – AIronQuads: Tasten frei belegen

- **Anlass:** Auftrag vom 14.12.2026 (Punkt 4 der Vorschläge): mehr aus den Tasten des Click v2 machen.
- **Belegen durch Drücken:** Unter „Geräte › Tasten belegen“ drückt man die Taste am Controller; sie erscheint mit
  ihrer Belegung und lässt sich für kurzes Drücken und langes Halten (ab 0,6 s) einzeln belegen: Schwerer, Leichter,
  Pause / Weiter, Verpflegung abhaken oder nichts. So muss die App nicht wissen, welche Taste am Gerät wie heißt –
  die Namen folgen nur der Stelle im Bitfeld, das Drücken zeigt die Taste. Das gilt auch für Zwift Ride und Play.
- **Vorgabe bleibt:** Ohne eigene Belegung schaltet „+“ schwerer, „B“ und links „−“ leichter wie bisher.
  Gespeichert werden nur Abweichungen (`trainer.buttons`, nur auf diesem Telefon wie die anderen
  `trainer.*`-Einstellungen); „Vorgabe wiederherstellen“ löscht sie.
- **Kurz und lang:** Eine Taste ohne Belegung für langes Halten löst wie bisher beim Drücken aus, damit das Schalten
  sofort greift. Mit ihr wirkt kurzes Drücken erst beim Loslassen; nach der Haltezeit kommt der lange Befehl einmal,
  beim Loslassen danach nichts mehr. Jeder Druck hat einen eigenen Zeitgeber, damit Controller, die beim Halten
  wiederholt melden, den langen Befehl nicht verzögern.
- **Verpflegung per Taste** geht denselben Weg wie der Knopf auf der Karte (abhaken und ins Ernährungstagebuch, mit
  „Rückgängig“); ohne fällige Einnahme bewirkt die Taste nichts. „Nächster Abschnitt“ gibt es bewusst nicht: Ein
  übersprungener Abschnitt brächte Runden und Zeit der Aufzeichnung durcheinander.

## 2026-12-14 – AIronQuads: Ansagen und Töne

- **Anlass:** Auftrag vom 14.12.2026 (Punkt 3 der Vorschläge): auf der Rolle nicht ständig aufs Telefon schauen
  müssen, wie bei den Sprachansagen anderer Trainings-Apps.
- **Was angesagt wird:** jeder Abschnitt einer Einheit mit Dauer, Watt (mit der Verschiebung durch die Tasten; bei
  Rampen „von … auf …“, bei Pulszonen der Pulsbereich) und Trittfrequenz; „Noch eine Minute“ nur in Abschnitten ab
  drei Minuten; je ein Piepton in den letzten drei Sekunden vor einem Wechsel (nicht vor dem Ende der Einheit); das
  Ende der Einheit oder das Ziel der Strecke; fällige Verpflegung einmal, sobald sie dran ist; ein Anstieg einmal
  500 m vor dem Fuß mit Länge und Steigung. Gesprochen wird in ganzen Wörtern („Watt“, „mal“, „Prozent“), Klammern
  aus Namen fallen weg. Die Regeln liegen getestet in `coach_core`.
- **Drei Stufen:** „Ansagen“ (Vorgabe), „Töne“ (nur Signale, keine Sprache) und „Aus“; gemerkt unter
  `trainer.cues` (nur Abweichungen), auf der Startseite und während der Fahrt über den Knopf oben umschaltbar. Eine
  Controller-Taste kann den Stand ansagen („Ansage wiederholen“), auch wenn die Ansagen aus sind – das ist ein
  ausdrücklicher Wunsch.
- **Ausgabe:** Sprachausgabe des Systems über `flutter_tts` (MIT; iOS AVSpeechSynthesizer, Android TextToSpeech,
  dafür die Abfrage `TTS_SERVICE` im Manifest), Stimme Deutsch. Wie die Pausentöne im Gym „ambient“: folgt
  Stummschalter und Lautstärke und mischt sich unter laufende Musik, statt sie anzuhalten (unter iOS seit
  „Fahrt bei gesperrtem Bildschirm“ als Wiedergabe, siehe dort). Töne kommen sofort (der
  Countdown muss pünktlich sein), Sprache nacheinander mit kurzer Pause nach dem Ton. Wer die Seite der Fahrt
  verlässt, bricht eine laufende Ansage ab. Fehler (keine deutsche Stimme, kein Lautsprecher) bleiben folgenlos.

## 2026-12-14 – AIronQuads: Squads mit Workout

- **Anlass:** Auftrag vom 14.12.2026 (Punkt 5 der Vorschläge): gemeinsam mit Freunden eine strukturierte Einheit im
  ERG fahren, wie Gruppen-Workouts in anderen Trainings-Apps, ohne Abo.
- **Relativ statt in Watt:** Das Workout geht als Promille der FTP der Person, die es teilt, und als Pulszone an den
  Worker (`SquadWorkout`). Jede Person rechnet es mit ihrer eigenen FTP (ohne FTP 200 W wie sonst in AIronQuads) und
  ihrem Maximalpuls zurück in Watt bzw. Pulsbereiche. So fahren alle dieselbe Einheit gleich hart, nicht dieselben
  Watt. Promille statt Prozent, damit Rampen und Vorlagen ohne Rundung ankommen.
- **Ohne Strecke im ERG:** Ein Workout-Squad hat keine Strecke (`hasRoute: false`) und fährt immer im ERG. Platz,
  Abstand und km/h ergeben dort keinen Sinn; die Liste zeigt stattdessen das Ziel der Person und wie nah sie dran ist
  („Ziel 200 W · 105 %“), die eigene Zeile zuerst. Dafür geht das eigene Ziel (`target`) mit dem Stand an den Worker.
  Das Ziel verrät die FTP ungefähr; sie ist eine Leistungszahl wie die Watt, die ohnehin geteilt werden (das Gewicht
  bleibt wie bisher nur mit dem Schalter „W/kg zeigen“ sichtbar).
- **Auf Strecken:** Wer einen Squad auf einer Strecke mit einem eigenen Workout erstellt, gibt dieses Workout und die
  Wahl „ERG“ an alle weiter; die Person selbst fährt ihre Wahl aus der Vorschau.
- **Worker:** `POST /v1/squads` nimmt neben `route` ein `workout` an; eines von beiden muss da sein. Geprüft werden
  höchstens 500 Abschnitte, zwölf Stunden, bekannte Abschnittsarten und Werte bis 3000 ‰. Gespeichert wird das
  Workout mit der Strecke in derselben Spalte, das Schema bleibt.

## 2026-12-14 – AIronQuads: Fahrt auf dem Sperrbildschirm

- **Anlass:** Auftrag vom 14.12.2026 (Punkt 6 der Vorschläge): Während der Fahrt das Wichtigste sehen, auch wenn das
  Telefon gesperrt ist oder eine andere App (Video, Musik) im Vordergrund läuft.
- **Wie die Gym-Einheit:** Eine eigene Live-Aktivität (`RideActivityAttributes`) neben der der Gym-Einheit, gleicher
  Aufbau und gleiche Farben; unter Android eine eigene laufende Mitteilung. Die Swift-Teile stehen in den bestehenden
  Dateien (`ios/Shared/WorkoutActivity.swift`, `ios/CoachWidgets/WorkoutLiveActivity.swift`), damit das Xcode-Projekt
  ohne Mac unverändert bleibt. Wie die Einheit hat die Fahrt Vorrang vor „Mahlzeiten heute“.
- **Inhalt:** Abschnitt mit Ziel, was danach kommt, Restzeit des Abschnitts (ohne Workout die Fahrzeit), Fortschritt,
  Watt, Trittfrequenz und Puls; auf Strecken ohne Workout Steigung und Kilometer. Die Uhren laufen auf dem Gerät
  (Zeitpunkte statt Sekunden), sonst müsste die App jede Sekunde schicken.
- **Drosselung:** Pause, Ziel, Verpflegung und ein neuer Abschnitt (seine Uhr springt) gehen sofort; Watt, Puls,
  Steigung und Kilometer höchstens alle 5 s wie der Puls der Gym-Einheit. iOS drosselt häufigere Aktualisierungen
  ohnehin, und auf GPX-Strecken ändert sich die Steigung fast jede Sekunde.
- **Knöpfe:** Pause bzw. weiter und fällige Verpflegung abhaken – dieselben Befehle wie die Tasten am Controller
  (`IndoorRideController.perform`). Schalten und Ziel ändern bleiben auf dem Controller, damit niemand versehentlich
  auf dem Sperrbildschirm schaltet.
- **Android hält die Verbindung:** Der Vordergrunddienst der Gym-Einheit (`connectedDevice`) läuft auch während der
  Fahrt; ohne ihn friert Android die App bei gesperrtem Bildschirm ein und die Verbindung zum Trainer bricht ab.
- **Schalter:** „Fahrt in AIronQuads“ unter Ich › Sperrbildschirm, an, solange ihn niemand ausschaltet
  (`trainer.liveActivity`, nur auf diesem Telefon wie die anderen `trainer.*`-Einstellungen). Eine Fahrt, die ein
  beendeter Start der App zurückgelassen hat, räumt die App beim nächsten Start ab.

## 2026-12-14 – AIronQuads: Fahrt bei gesperrtem Bildschirm

- **Anlass:** Prüfung nach der Fahrt auf dem Sperrbildschirm, Umsetzung freigegeben am 14.12.2026: Ansagen und
  Sperrbildschirm sollen zusammenpassen.
- **Ansagen auch gesperrt (iOS):** Ansagen und Töne der Fahrt liefen wie die Pausentöne im Gym als „ambient“. Diese
  Audio-Kategorie schaltet iOS mit dem gesperrten Bildschirm und dem Stummschalter stumm – gerade dann, wenn das
  Telefon gesperrt neben dem Lenker liegt und die Fahrt auf dem Sperrbildschirm zeigt, kam also keine Ansage. Jetzt
  „playback“ mit `mixWithOthers` und dem Hintergrundmodus `audio`: Laufende Musik spielt weiter; während einer Ansage
  wird sie leiser (`duckOthers`), Podcasts halten kurz an (`interruptSpokenAudioAndMixWithOthers`), Modus
  `voicePrompt` wie Navigations-Ansagen. Töne machen Musik nicht leiser, sonst pumpt sie im Countdown. Weil sich Töne
  und Sprache eine Sitzung teilen, setzt die Sprache ihre Einstellung vor jeder Ansage neu.
- **Stummschalter:** Er dämpft die Ansagen der Fahrt nicht mehr. Leiser bzw. aus geht es über die Lautstärke oder
  „Ansagen / Töne / Aus“ in AIronQuads. Die Pausentöne im Gym bleiben „ambient“ und folgen weiter dem Stummschalter.
- **Android ohne Anzeige:** Der Vordergrunddienst, der die Verbindung zum Trainer bei gesperrtem Bildschirm hält, hing
  an der Mitteilung der Fahrt. Wer „Fahrt in AIronQuads“ ausschaltet, fuhr ohne ihn, und Android konnte die App
  einfrieren (keine neuen Watt, Lücken in der Aufzeichnung). Jetzt läuft der Dienst während jeder Fahrt; ohne Anzeige
  mit einer schlichten Mitteilung „Fahrt läuft“, die Android für den Dienst verlangt (`updateRide` mit `running`).
  iOS braucht dafür nichts: Dort hält `bluetooth-central` die Verbindung.
- **Bildschirm an:** Den hält die Seite der Fahrt schon, solange die Fahrt läuft oder pausiert; ein Test sichert das
  jetzt ab. Ein zusätzlicher Schalter ist nicht nötig.

## 2026-12-14 – AIronQuads: Rennkatalog: Strecken bei Ride with GPS

- **Anlass:** Wunsch vom 14.12.2026: „Ich brauche die Rennen als GPX-Datei. Ich habe keinen Bock, alles manuell zu
  suchen.“ Gewählt: ein Link je Rennen. Ergänzt am selben Tag: Ist die Datei gespeichert, soll statt des Links das
  Rennen mit seiner Strecke dastehen.
- **Warum keine Dateien:** Eine frei ladbare Quelle für alle Radstrecken gibt es nicht. ironman.com sperrt
  automatische Abrufe (wird nicht umgangen), ROUVY bietet keine GPX an, Ride with GPS, Bikemap und Strava geben GPX nur
  mit Konto heraus. Den Export von Ride with GPS bauen wir nicht nach (etwa aus den Punkten der öffentlichen Seite), und
  GPX-Dateien Dritter kommen weiter nicht ins öffentliche Repo.
- **Link je Rennen:** `RaceCourseLinks` (`coach_core/src/trainer/race_course_links.dart`) enthält nur die Kennungen
  öffentlicher Strecken bei Ride with GPS; `RaceCourse.page` zeigt darauf, `onRideWithGps` passt die Hinweise an. Der
  bisherige Weg bleibt: Das Rennen merkt sich die App, die exportierte Datei kommt mit „Teilen › AIronLudi“ (oder
  „Datei laden“) zurück und bekommt den Namen des Rennens. Ein kostenloses Konto bei Ride with GPS ist nötig.
- **Auswahl (14.12.2026):** über die öffentliche Suche von Ride with GPS. Name bzw. Ort und Land müssen passen,
  70.3-Rennen brauchen „70.3“ bzw. „half“ im Namen, Langdistanzen dürfen es nicht haben, die Länge darf höchstens
  10 % von der Distanz abweichen. Reihenfolge: offizielle Strecke der Saison 2025/26 („… – ZOOT Bike Course“, als
  Kopien der IRONMAN-Strecke bei vielen Konten), sonst TriCourseInfo (2024/25), sonst die jüngste passende Strecke.
  Alle Seiten waren erreichbar. Ergebnis: 155 von 199 Rennen.
- **Ausnahmen:** Challenge Roth lädt weiter das ZIP des Veranstalters, Challenge Almere öffnet weiter afstandmeten.nl.
  Ohne sicher passende Strecke (44 Rennen, u. a. Ironman Argentina, Chile, South Africa, Japan, mehrere 70.3 und die
  meisten 100er-Distanzen der Challenge; Challenge Taiwan führte zu einem anderen Rennen) öffnet die App wie bisher
  die Suche.
- **Grenzen:** Es sind Kopien bzw. Strecken anderer Nutzerinnen und Nutzer. Sie können vom aktuellen Jahr abweichen
  oder gelöscht werden; dann führt der Link ins Leere, und die Suche bleibt der Weg. Die Liste wird nicht automatisch
  nachgeführt.
- **Gespeicherte Strecke statt Link:** Ist eine Datei zu einem Rennen gespeichert (`SavedIndoorRoute.courseId`), steht
  das Rennen in *Deine Rennen* und im Katalog mit Länge und Höhenmetern da und öffnet die Strecke zum Fahren; Link,
  Download, Trainingsrunde und Hinweis des Veranstalters entfallen (`IndoorRouteStore.byCourse`). Eine neue Datei zum
  selben Rennen ersetzt die alte samt Datei (`IndoorRouteStore.supersedes`), damit je Rennen genau eine Strecke gilt.
  Wird die Strecke gelöscht, öffnet das Rennen wieder seine Seite.

## 2026-12-15 – AIronQuads: Am Ziel weiterfahren

- **Anlass:** Wunsch vom 15.12.2026: „dass man optional weiterfahren kann, wenn die Zeit oder Kilometer um sind“.
- **Schalter vor der Fahrt statt Rückfrage am Ziel:** Unter „Wie weit?“ steht bei „Kilometer“ und „Zeit“ der Schalter
  „Am Ziel weiterfahren“ (aus wie bisher; die letzte Wahl merkt sich die App unter `trainer.onward`). Eine Frage am
  Ziel müsste man auf der Rolle am Telefon beantworten, und bis zur Antwort liefe die Fahrt in der Schwebe weiter
  (Aufzeichnung, Widerstand). Mit dem Schalter ist vorher klar, was am Ziel passiert; beenden geht jederzeit wie
  bisher.
- **Am Ziel:** Ansage „Ziel erreicht. Du fährst weiter, bis du beendest.“ Strecke und Ziel werden genau dort
  gewertet, als hätte die Fahrt dort geendet: Die Bestzeit bzw. die weiteste Strecke gilt für die Wahl, nicht für die
  ganze Fahrt. Danach fährt die App ohne Grenze auf `RideGoal.onward` weiter: ab dem Startpunkt bis zum Ende der
  Strecke bzw. auf Rundkursen ohne Ende. Bei Kilometern war die Strecke auf das Teilstück zugeschnitten; die
  Weiterfahrt beginnt am selben Punkt, deshalb gelten die gefahrenen Meter unverändert weiter.
- **Was am Ziel endet:** Ghost und Rennplan gelten nur bis zum Ziel (dahinter gibt es keinen Vergleich bzw. Plan).
  Eine Einheit auf der Strecke läuft bis zu ihrem Ende und beendet die Fahrt dann wie bisher.
- **Eine Fahrt:** Aufzeichnung, Auswertung und Verlauf umfassen alles bis zum Beenden; der Titel nennt die Strecke
  (ggf. „ab km …“), weil die Wahl nicht mehr die ganze Fahrt beschreibt. Anstiege, die erst nach dem Ziel oben waren,
  zählen beim Beenden (`RideRecords.climbResults(after:)`); die davor sind am Ziel schon gewertet und zählen nicht
  doppelt.
- **Squads:** Wer den Squad erstellt, fährt mit der eigenen Wahl aus der Vorschau. Wer beitritt, folgt dem eigenen
  Schalter, wenn der Squad nach Zeit bzw. über Runden fährt. Ein zugeschnittenes Teilstück endet für sie an seinem
  Ende, weil der Squad nur das Teilstück kennt.

## 2026-12-15 – AIronQuads: Geteilte Strecken

- **Anlass:** Wunsch vom 15.12.2026: „Stelle sicher, dass wenn ich oder wer anders die Strecken oder andere GPX-Dateien
  hinterlegt, alle darauf zugreifen können.“ Auf Rückfrage gewählt: sichtbar für **alle mit Konto** (nicht nur
  Freunde) und **jede Strecke automatisch geteilt, je Strecke abschaltbar** („Nur für mich“).
- **Wo:** im AIronLudi-Worker (D1, Tabelle `shared_routes`, `worker/src/shared-routes.ts`) wie Konten, Freunde und
  Squads – kein weiterer Dienst, keine Dateien im Repo. Nur mit Sitzung eines Kontos; ohne Konto bleibt alles auf dem
  Telefon und wird nach dem Anmelden nachgeholt.
- **Auch alle schon gespeicherten Dateien** (Nachtrag vom 15.12.2026: „Das soll auch für alle bereits hinterlegten
  GPX-Dateien so gemacht werden“): Die App teilt beim Start und bei jeder Rückkehr in die App (Schritt
  „Zurückkehren: Strecken teilen“ in `root_shell.dart`), beim Öffnen der Strecken und nach jedem Import alle eigenen
  Strecken, die noch nicht geteilt und nicht „Nur für mich“ sind – ältere Einträge ohne die neuen Schlüssel zählen
  dazu. Ohne Netz geht es beim nächsten Mal weiter, ein Worker vor Version 0.9.0 wird still übersprungen (die Liste
  sagt, dass er aktualisiert werden muss). Dateien, die nur auf dem Telefon einer anderen Person liegen, kommen dazu,
  sobald diese die neue Version mit Konto öffnet; der Server kann sie nicht von sich aus holen.
- **Was:** die Strecke gepackt wie im Squad (Polyline mit Genauigkeit 5, Höhen in Dezimetern, höchstens 4000 Punkte,
  höchstens 200 000 Zeichen), Titel, Rennen, Länge, Höhenmeter, Runde. Die Höhen gehen ungeglättet hoch, wer lädt,
  glättet selbst. Strecken ohne Höhen gehen gleich mit (sonst blieben ältere Dateien ohne Höhen außen vor): Wer sie
  lädt, bekommt die Höhen wie bei jeder Datei ohne Höhen aus dem Geländemodell. Kommen die Höhen auf dem eigenen
  Telefon dazu, wird die Strecke neu geteilt (`SavedIndoorRoute.withNewHeights`).
- **Eine Strecke, ein Eintrag:** Kennung ist `IndoorRoute.hash` der ersten geteilten Datei. Teilt jemand dieselbe
  Datei noch einmal, bleibt der Eintrag bei der Person, die zuerst geteilt hat (die App zeigt dann „von …“). Je Person
  und Rennen gilt eine Strecke; eine neue Datei zum Rennen ersetzt die alte, wie auf dem Telefon. Höchstens 300
  Strecken je Person, die Liste zeigt höchstens die neuesten 1000.
- **Rennen:** Hat ein Rennen keine eigene Datei, aber eine geteilte, zeigt es „Strecke von Anna“ und lädt diese direkt
  statt der Seite bei Ride with GPS. Damit genügt es, wenn eine Person die GPX-Datei je Rennen exportiert (der Export
  bei Ride with GPS braucht ein Konto, das die App nicht umgeht).
- **Löschen und „Nur für mich“:** Eine eigene geteilte Strecke verschwindet beim Löschen bzw. mit „Nur für mich“ auch
  vom Server; dafür braucht es Netz und Konto, sonst bleibt sie mit Fehlermeldung stehen, damit nichts unbemerkt
  geteilt bleibt. Geladene Strecken anderer löscht man nur vom Telefon. Mit dem Konto gehen alle geteilten Strecken.
- **Datenschutz:** Eigene Strecken beginnen oft vor der Haustür. Der Hinweis unter *Geteilte Strecken* sagt deshalb
  ausdrücklich, dass alle mit Konto Start und Ziel sehen, und „Nur für mich“ steht in jeder Vorschau. Sperren unter
  Freunde verbergen die Strecken in beide Richtungen. Gespeichert werden nur Strecke und Name, keine Fahrten.
- **Nicht in der Sicherung:** Wie die Dateien selbst gehören Teilen und „Nur für mich“ zum Verzeichnis der Strecken
  (`index.json`, Schlüssel `shared`, `by`, `private`), nicht zu `AppBackup`; ältere Einträge ohne diese Schlüssel
  gelten als eigene, noch nicht geteilte Strecken.

## 2026-12-15 – AIronQuads: Offene Events

- **Anlass:** Wunsch vom 15.12.2026: „Mache auch, dass man sich gegenseitig auf der Karte sieht, wenn man zusammen
  fährt. Dass man dem Event quasi joinen kann.“ Die Rückfrage (offen für alle, nur Freunde, oder Squads reichen) blieb
  unbeantwortet; umgesetzt ist die empfohlene Wahl: **offene Events für alle mit Konto**, je Event abschaltbar (dann
  nur mit Code, Link oder Einladung) – wie bei den geteilten Strecken.
- **Auf der Karte sehen** gab es schon in Squads (Karte und Höhenprofil zeigen alle, die mitfahren, Liste mit Abstand).
  Neu ist nur das Event: ein Squad mit **fester Startzeit** (5 Minuten bis 14 Tage voraus), der unter *AIronQuads ›
  Events* für alle mit Konto steht. Beitreten geht dort mit einem Tipp, ohne Code; zur Startzeit fahren alle im
  Wartebereich mit verbundenem Trainer von selbst los (wie beim gemeinsamen Start), wer später kommt, fährt mit
  „Losfahren“ hinterher. „Gemeinsam starten“ entfällt bei Events: Der Start steht fest.
- **Worker (Version 0.10.0):** neue Tabelle `squad_events` (Squad, offen ja/nein, Startzeit) statt einer neuen Spalte
  – das Schema legt der Worker mit `CREATE TABLE IF NOT EXISTS` an, eine Spalte bräuchte eine Migration.
  `POST /v1/squads` nimmt `startsIn` (Sekunden, 60 s bis 14 Tage) und `public`; `GET /v1/squads` liefert zusätzlich
  `events` (offen, nicht beendet, bis 2 Stunden nach dem Start, höchstens 30, Sperren in beide Richtungen). Ein Event
  verfällt 10 Stunden nach dem Start (sonst nach dem Erstellen). Geplante Events zählen getrennt von sofortigen
  Squads: höchstens 5 je Person. Mitglieder wie im Squad höchstens 10 – jede fahrende Person schreibt alle 2 s ihren
  Stand in D1, der Gratis-Plan erlaubt 100 000 geschriebene Zeilen am Tag. Ein älterer Worker übergeht die Startzeit;
  die App beendet den dabei entstandenen Squad wieder und meldet, dass der Worker aktualisiert werden muss.
- **Erinnerung:** Wer dabei ist (auch wer plant), bekommt 10 Minuten vor dem Start eine lokale Mitteilung
  (`coach.squadEvent.<Code>`); Antippen öffnet den Wartebereich. Die App gleicht die Erinnerungen bei jedem Laden der
  Liste ab (verlassen, abgesagt), beim Benutzerwechsel gehen sie wie alle Mitteilungen weg.
- **Planen:** in der Vorschau einer Strecke mit „Als Event planen“ (die Wahl aus der Vorschau – Wind, Workout,
  Rennplan, Verpflegung – gilt für die Person, die plant, solange der Wartebereich offen bleibt; öffnet sie ihn später
  aus der Liste, fährt sie wie alle anderen) oder unter *Events › Event planen* mit einem Workout im ERG.
- **Datenschutz:** Ein offenes Event zeigt allen mit Konto Titel, Strecke, wer es plant und wer dabei ist; der
  Hinweis unter *Events* und im Wartebereich sagt das. Puls und Gewicht gehen wie im Squad nie an den Worker.

## 2026-12-15 – AIronQuads: Wiederverbinden nach einem Zeitlimit

- **Anlass:** Bericht vom 15.12.2026 mit Bildschirmfoto: Trainer (Van Rysel D100) und beide Hälften des Zwift Click
  standen dauerhaft auf „Verbindung unterbrochen, verbindet erneut …“.
- **Ursache (aus dem Code von `universal_ble` 3.4.2):** Unter iOS wartet ein Verbindungsaufbau ohne eigenes
  Zeitlimit, bis das Gerät wieder sendet; das Zeitlimit von 15 s gilt nur in Dart. Lief es ab (Gerät schlief), blieb
  der Aufbau im System offen. Wachte das Gerät zwischen zwei Versuchen auf, verband iOS still, ohne dass jemand die
  Meldung abnahm. Jeder weitere Versuch wartete dann vergeblich auf eine neue Meldung – ein schon verbundenes Gerät
  meldet sich nicht noch einmal –, und weil das Gerät verbunden war, sendete es auch nicht mehr. Abhilfe war bisher
  nur, die App ganz zu schließen.
- **Lösung:** `UniversalBleTrainerTransport.connect` fragt zuerst den Zustand ab und sucht bei einem schon verbundenen
  Gerät gleich die Dienste; scheitert ein Aufbau (Zeitlimit oder Fehler), bricht er ihn mit `disconnect` ab, damit
  nichts still im Hintergrund weiterläuft. Android meldet „verbunden“ auch, wenn nur eine andere App (z. B. Zwift)
  verbunden ist; dann scheitert die Suche nach den Diensten, und die App verbindet normal.

## 2026-12-15 – AIronQuads: Dienst des Zwift Click v2

- **Anlass:** Zweiter Bericht vom 15.12.2026 mit Bildschirmfoto: Der Trainer war verbunden, beide Hälften des Click v2
  blieben bei „Verbindung unterbrochen, verbindet erneut …“.
- **Ursache:** Der Click v2 (wie der Zwift Ride) führt Tasten, Befehle und Antworten (`00000002`/`3`/`4-19ca-…`) unter
  dem Dienst `FC82`, nicht unter dem langen Zwift-Dienst `00000001-19ca-…`. Die App abonnierte nur unter dem langen
  Dienst; das schlug fehl, die Verbindung galt als abgebrochen, und die Versuche begannen von vorn. Die Testattrappe
  prüfte den Dienst nicht und hatte den Fehler deshalb verdeckt.
- **Abgleich:** BikeControl (quelloffen, Dart) sucht bei allen Zwift-Geräten zuerst `FC82`, dann den langen Dienst.
  Übernommen wurde nur diese Reihenfolge, kein Code.
- **Lösung:** `ZwiftProtocol.serviceOf`: Controller nehmen zuerst `FC82`, Trainer zuerst den langen Dienst (beim D100
  mit Zwift Cog funktioniert er), jeweils mit dem anderen als Rückfall. Der gewählte Dienst gilt für alle Abos und
  Befehle des Geräts. `FakeTrainerLink` lehnt jetzt wie ein echtes Gerät Kennlinien unter fehlenden Diensten ab.
- **Unverändert:** Gruß „RideOn“ mit `02 03` an den Click v2. Die rechte Hälfte meldet ohne Freischaltung. Die linke
  verstummt ohne Freischaltung durch die Zwift-App (etwa alle 24 Stunden) nach rund einer Minute. Die Firmware des
  Click nicht aktualisieren.

## 2026-12-15 – Trainingsplan: Startgewicht vor Verlauf, mehrere Übungen auf einmal

- **Anlass:** Rückmeldung vom 15.12.2026 mit Bildschirmfoto: Ein neuer Trainingsplan „Jana“ mit Bankdrücken und
  Startgewicht 15 kg startete mit 52,5 kg (aus dem eigenen Verlauf), und mehrere Übungen ließen sich nur mühsam
  anlegen – je Übung einmal in die Auswahl und zurück, unter iOS dazu die Zahlentastatur ohne Eingabetaste, die sich
  nicht schließen ließ.
- **Startgewicht:** Bisher (wie in Swift) galt es nur, solange die Übung keinen Verlauf hat. Neu merkt sich der Plan,
  wann das Startgewicht im Editor eingetragen wurde (`RoutineItem.weightSetAt`, JSON-Schlüssel `weightSetAt` als
  ISO-8601 wie `GymSession.start`, fehlt bei älteren Daten). Solange die Übung seitdem in keiner Einheit trainiert
  wurde (Beginn der Einheit, erledigte Arbeitssätze), geht das Startgewicht beim Start des Plans vor Verlauf und
  Progression (`RoutineItem.pendingStartWeight`, `GymController.startRoutine`); danach rechnet die Progression wie
  bisher mit dem Verlauf. Gilt auch, wenn der Plan eine Einheit des Saisonplans ersetzt.
- **Unverändert:** Vorlagen, KI-Pläne, GymBook-Pläne und geteilte Pläne (`RoutineLink` trägt keinen Zeitpunkt)
  setzen Gewichte ohne Zeitpunkt – dort bleibt der Verlauf vorn, wie im Hinweis beim Übernehmen geteilter Pläne
  beschrieben. „Gewichte automatisch anpassen“ aus wirkt wie bisher.
- **Grenze:** Die Progression rechnet je Übung über alle Einheiten. Trainiert eine zweite Person mit demselben
  Benutzer, fließen ihre Gewichte danach in den eigenen Verlauf ein; dafür gibt es eigene Benutzer.
- **Mehrere Übungen:** Im Editor heißt der Eintrag „Übungen hinzufügen“; die Auswahl nimmt dort mehrere Übungen
  (antippen hakt ab, Zeile „2 gewählt: …“, „Hinzufügen“ übernimmt in der Reihenfolge des Antippens; eine neu
  angelegte eigene Übung wird mit abgehakt). Im laufenden Training bleibt es bei einer Übung je Auswahl.
- **Tastatur:** Im Editor und in der Auswahl schließt Wischen die Tastatur, Antippen daneben schließt sie bei Name
  und Startgewicht.

## 2026-12-15 – AIronQuads: Linke Click-Hälfte ohne Zwift-App betreiben

- **Anlass:** Wunsch vom 15.12.2026: sich nicht immer wieder mit der Zwift-App anmelden müssen, damit die linke Hälfte
  des Zwift Click v2 Tasten meldet.
- **Warum es die Sperre gibt:** Zwift verlangt für die linke Hälfte (auch Ride v2) eine Freischaltung; ohne sie
  verstummt die Hälfte rund eine Minute nach dem Verbinden. Die Freischaltung über ein (kostenloses) Zwift-Konto gilt
  etwa 24 Stunden. Die App umgeht die Freischaltung **nicht**.
- **Lösung (abschaltbar, Standard aus):** Einstellung „Ohne Zwift-App betreiben“ (`bluetooth.leftKeepAlive`, nur auf
  dem Gerät, nicht in der Sicherung). Ist sie an, verbindet AIronQuads eine gekoppelte linke Hälfte knapp vor Ablauf
  der Minute kurz neu (`TrainerDevices.leftKeepAliveInterval`, Vorgabe 50 s) und wiederholt dabei den Handschlag; so
  beginnt die Minute von vorn und die Hälfte meldet weiter. Der Neustart (`_open(..., planned: true)`) hält die
  Kachel sichtbar auf „verbunden“; der Aussetzer dauert ein bis zwei Sekunden je Minute. Nur linke Hälften
  (`ZwiftDeviceKind.isLeftHalf`); die rechte wird nicht gesperrt und bleibt unberührt.
- **Grenzen:** Der kurze Aussetzer je Minute ist der Preis ohne Zwift-App. Wer die Hälfte in Zwift freischaltet,
  lässt die Option besser aus. Kein Fremdcode übernommen (BikeControls aktueller Code steht unter einer
  Nicht-kommerziell-Lizenz); nur das allgemeine Vorgehen „rechtzeitig neu verbinden“.
- **Abweichung von Swift:** neue Funktion, keine Vorlage in Coach-App.

## 2026-12-15 – AIronQuads: linke Hälfte des Click v2 ohne Freischaltung

- **Anlass:** Wunsch vom 15.12.2026: „Der linke Zwift-Steuerungscontroller soll genauso funktionieren wie der rechte.“
  Bisher verstummte die linke Hälfte ohne Freischaltung durch die Zwift-App (etwa alle 24 Stunden) nach rund einer
  Minute und galt deshalb nur als Zugabe (Entscheidung „Rolle ohne Zwift-Abo“). Parallel war die Option „Ohne
  Zwift-App betreiben“ entstanden (vorige Entscheidung: Standard aus, alle 50 s neu verbinden).
- **Abgleich:** Mehrere quelloffene Projekte beschreiben übereinstimmend dasselbe Verhalten. Die gesperrte Hälfte
  meldet auf `00000002` den Status `ff 05 00 ea 05` (bzw. `fa`), dann ein Byte und Protobuf mit Art 1 in Feld 2
  (OpenRadlr, clickbridge, BikeControl). Ein Neustart (ein Byte `0x18` auf `00000003`) gibt ihr wieder rund eine
  Minute (zwiftboard, OpenRadlr, clickbridge); BikeControl bietet das seit 7.5 als „startet etwa einmal pro Minute neu“
  an. Ein wiederholter Gruß allein schaltet sie nicht frei. Die Freischaltung selbst signiert Zwift auf dem Server, sie
  lässt sich nicht nachbauen. Übernommen sind nur diese Beobachtungen, kein Code (die Lizenzen reichen von MIT über
  GPL/AGPL bis zu einer Lizenz ohne kommerzielle Nutzung).
- **Zusammengeführt mit der Option:** Der Schalter „Ohne Zwift-App betreiben“ bleibt (`bluetooth.leftKeepAlive`, nur
  auf diesem Telefon) und steuert jetzt Neustart und Rückfall. Er steht standardmäßig an (fehlt der Wert, gilt an),
  damit die linke Hälfte wie gewünscht ohne weiteres Zutun wie die rechte arbeitet; ein gespeicherter Wert bleibt
  gültig. Wer die Hälfte in der Zwift-App freischaltet, kann ihn ausschalten. Der feste 50-s-Takt entfällt: Neu
  verbinden mit neuem Gruß allein gibt der Hälfte laut OpenRadlr keine neue Minute, erst der Neustart. Außerdem
  schnitte der Takt auch eine freigeschaltete Hälfte jede Minute ab, während der Neustart nur auf die Meldung
  „gesperrt“ folgt.
- **Neustart:** Meldet ein Controller „gesperrt“, sendet die App den Neustart, einmal je Verbindung. Der folgende
  Abbruch ist gewollt: Nach 0,5 s verbindet die App wieder, mit Gruß, und der Stand bleibt dabei „Verbunden“, statt
  jede Minute „Verbindung unterbrochen“ zu zeigen. Scheitert das Verbinden, geht es wie bei jedem Abbruch weiter.
  Bricht die Verbindung binnen 15 s nicht ab und kommt nichts mehr, baut die App sie selbst neu auf. Meldet die Hälfte
  dagegen weiter, blieb der Neustart aus, und es ändert sich nichts.
- **Rückfall ohne Meldung:** Bleibt die linke Hälfte des Click v2 75 s ganz still, startet die App sie ebenfalls neu
  (wie zwiftboard nach 55 s). Die Meldung „gesperrt“ kommt nach etwa einer Minute und hat damit Vorrang. Eine
  freigeschaltete, nur unbenutzte Hälfte startet dadurch ebenfalls neu, das schadet nicht.
- **Grenze:** Während des Neustarts (ein, zwei Sekunden etwa einmal pro Minute) kommen Tasten der linken Hälfte nicht
  an. Ist sie in der Zwift-App freigeschaltet, meldet sie sich nicht als gesperrt, und es gibt keinen Neustart.
- **Weitergereichte Tasten:** Die linke Hälfte reicht die Tasten der rechten weiter (zwiftboard, OpenRadlr). Bisher fiel
  das kaum auf, weil die linke nach einer Minute verstummte; nun hätte jeder Druck rechts doppelt geschaltet. Ist die
  andere Hälfte selbst verbunden, zählen Tasten ihrer Seite (`ZwiftButton.side`: Steuerkreuz und linke Schalttasten
  links, A, B, Y, Z und die rechten Schalttasten rechts) nur dort (`ZwiftDeviceKind.withoutOtherHalf`). Schläft die
  rechte Hälfte, schaltet ihr Druck über die linke.
- **Klein:** Der Controller-Teil von `TrainerDevices` steht in `trainer_controllers.dart` (`part`, Grenze von 800
  Zeilen).
- **Abweichung von Swift:** neue Funktion, keine Vorlage in Coach-App.

## 2026-12-15 – AIronQuads: Zone-2-Modus

- **Anlass:** Wunsch vom 15.12.2026: einfach eine bestimmte Zeit, Distanz oder Strecke locker in Zone 2 fahren – der
  Zone-2-Wert aus Puls und FTP, den aktuellen Daten entsprechend.
- **Modus:** Neuer Fahrmodus „Zone 2“ (`RideKind.zone2`) im AIronQuads-Screen. Der Trainer hält im ERG die
  Grundlagen-Watt aus der FTP; ist ein Pulssender gekoppelt, führt die App die Watt im Pulsbereich der Zone 2 nach
  (bestehende `HeartRateErg`-Nachführung wie bei Pulszonen-Workouts). So bleibt die Einheit auch bei Ermüdung und
  Herz-Kreislauf-Drift aerob.
- **Werte (`coach_core/src/trainer/zone2.dart`):** Watt-Spanne 56–75 % FTP (`EnduranceZones.bikePower`), Startwert
  65 % FTP (Mitte, wie eine Pulszonen-2-Vorgabe in `CustomWorkout`), Pulsbereich Zone 2 = 60–70 % HFmax
  (`LiveHeartRateZone.range`). Ohne eigene FTP wird mit 200 W gerechnet, ohne Pulssender nur die Watt gehalten.
- **Ziel:** nach Zeit (feste Dauer), nach Kilometern (Distanzgrenze ohne Strecke – dafür gilt `_limit` jetzt auch ohne
  Strecke) oder auf einer Strecke (bestehender `routeErg`-Weg mit Zone-2-Watt; Rennplan, Ghost und ein anderes Workout
  entfallen dann). Umgesetzt als Ein-Segment-`TrainerWorkout`; bei offenem Ziel ein langes Segment, das die Grenze der
  Fahrt beendet.
- **Abweichung von Swift:** neue Funktion, keine Vorlage in Coach-App.

## 2026-12-16 – AIronQuads: Erinnerung an den FTP-Test

- **Anlass:** Wunsch vom 15.12.2026: einen qualifizierten FTP-Test machen können und regelmäßig daran erinnert werden,
  ihn zu aktualisieren.
- **Test vorhanden:** Der FTP-Rampentest gibt es schon (jederzeit über „FTP-Test (Rampe)“ im AIronQuads-Screen, auch
  aus dem Plan). FTP = 75 % der besten Minute; „FTP übernehmen“ hält den Wert mit Datum fest (`TestKind.ftp`,
  `TestHistory`). Hier nur die Erinnerung neu.
- **Erinnerung (`coach_core/src/trainer/ftp_retest.dart`):** `FtpRetest` rechnet den nächsten fälligen Tag aus dem
  letzten Test plus Abstand (Standard 6 Wochen, 3–26). Ohne Test ist er sofort fällig; ein überfälliger Termin wird auf
  morgen gelegt. Als lokale Mitteilung (`coach.reminder.ftp-retest`, 18 Uhr) über den bestehenden `ReminderService` –
  ohne Server, also auch mit SideStore. Antippen öffnet AIronQuads (`pendingFtpTest`), wo der Test startet.
- **Einstellung:** `ReminderSettings.ftpRetest` (Standard an) und `ftpRetestWeeks` unter *Ich › Erinnerungen*
  („An den FTP-Test erinnern“, Abstand wählbar). In der Sicherung (`coach.*`). Greift beim nächsten Neuplanen der
  Erinnerungen (App-Start bzw. Fortsetzen).
- **Abweichung von Swift:** neue Funktion, keine Vorlage in Coach-App.

## 2026-12-16 – AIronQuads: Schwerste Gänge und Karte im Vollbild

- **Anlass:** Rückmeldung vom 16.12.2026 nach der ersten Fahrt (Challenge Almere): Schalten geht über Handy und
  Controller, aber Gang 24 ist „nicht wirklich so krass Endgegner anstrengend“; außerdem soll die Karte im Vollbild
  gehen.
- **Warum Gang 24 leicht wirkt:** Die 24 Übersetzungen entsprechen Zwift (0,75 bis 5,49). Im obersten Gang tritt man
  meist langsamer; bei 60–70 U/min verlangt Übersetzung 5,49 in der Ebene nur etwa 300–450 W – für eine
  Triathletin bzw. einen Triathleten kein Endgegner. Dazu kommt die Grenze der Bremse im Trainer: Was darüber liegt,
  schafft der D100 nicht, egal welche Übersetzung ankommt.
- **Lösung „Schwerste Gänge“ (`GearHardness`):** 100 % (wie Zwift), 120, 140 oder 160 %. Oberhalb des Startgangs
  (12) wachsen die Übersetzungen gleichmäßig bis zum gewählten Faktor im obersten Gang; die unteren Gänge bleiben
  unverändert. Gilt für alle drei Schaltungen: Im Trainer bekommt die Zwift-Schaltung die höhere Übersetzung,
  „Berechnet“ rechnet mit dem schnelleren Tempo, „Über die Steigung“ legt oben je Gang entsprechend mehr Steigung
  drauf. Einstellung in der Gangkarte der Fahrt („Schwerste Gänge“), gespeichert unter `trainer.gearHardness` (nur
  auf diesem Telefon; fehlt = wie Zwift).
- **Grenze:** Fühlen sich Gang 22 bis 24 trotzdem gleich an, ist die Bremse des Trainers am Anschlag – dann hilft
  keine Einstellung. Auf echter Hardware nicht geprüft; ob die Zwift-Schaltung des D100 Übersetzungen über 5,49
  begrenzt, ist nicht dokumentiert.
- **Anzeige:** „Trainer: Gang 3 bei 0 %“ zeigte die Übersetzung, nicht den Gang, und verwirrte neben der Gangkarte.
  Jetzt „Trainer: Übersetzung 3 bei 0 %“.
- **Karte im Vollbild (`IndoorMapFullscreen`):** Knopf oben rechts auf der Karte der Fahrt. Die Navigationskarte
  füllt den Bildschirm, unten Leistung, Zeit, Steigung und Rest (auf Runden die Runde); geschaltet wird weiter mit dem
  Controller. Endet die Fahrt, geht es von selbst zurück zur Auswertung. Der Bildschirm bleibt an wie auf der Seite
  der Fahrt.
- **Abweichung von Swift:** neue Funktion, keine Vorlage in Coach-App.

## 2026-12-19 – Pulssender: weiter suchen statt aufgeben

- **Anlass:** Rückmeldung vom 19.12.2026: Forerunner als Pulssender gekoppelt (das klappte), in der Fahrt in
  AIronQuads kam aber kein Puls an.
- **Ursache 1 – Aufgeben nach 17 s:** `HeartRateMonitor` versuchte nach einem Abbruch nur dreimal (2, 5, 10 s) und
  blieb dann „nicht verbunden“. Eine Garmin-Uhr sendet den Puls aber erst, wenn „Herzfrequenz übertragen“ an ist
  (bzw. während einer Aktivität mit Übertragung) – oft erst nach dem Start der Fahrt. Danach versuchte die App es
  während der ganzen Fahrt nicht mehr.
- **Ursache 2 – hängender Aufbau unter iOS:** Wie beim Trainer (Entscheidung vom 15.12.2026) blieb ein abgelaufener
  Verbindungsversuch im System offen und verband später still; weitere Versuche warteten vergeblich.
- **Lösung:** Solange eine Ansicht den Puls braucht (Fahrt, Live-Einheit, HRV-Messung, Seite des Senders), versucht die
  App es nach den schnellen Versuchen alle 10 s weiter; nach den schnellen Versuchen steht „nicht erreichbar“ da (in
  der Live-Einheit „Puls nicht erreichbar – sucht weiter …“), bis die Verbindung steht.
  `UniversalBleHeartRateTransport.connect` übernimmt ein schon verbundenes Gerät und bricht einen gescheiterten Aufbau
  ab. Ohne Ansicht (nur Koppeln) bleibt es beim einmaligen Versuch.

## 2026-12-21 – AIronQuads: FTP-Test über 20 Minuten

- **Anlass:** Frage vom 21.12.2026, ob der FTP-Test gut funktioniert, und Zustimmung zum Vorschlag eines zweiten Tests.
- **Warum:** Der Rampentest rechnet mit 75 % der besten Minute – ein Durchschnittswert. Für Ausdauertypen (Langdistanz)
  liegt er oft zu niedrig, für Fahrerinnen und Fahrer mit viel anaerober Kraft zu hoch; außerdem muss der Trainer in
  den oberen Stufen hohe Watt halten, was der D100 womöglich nicht schafft (dann endet der Test zu früh).
- **Ablauf (`TwentyMinuteTest`):** 10 min Einfahren (50→75 % FTP), 3 min Öffner an der FTP, 5 min locker (55 %),
  20 min „so hart wie möglich“, 5 min Ausfahren (60→40 %), zusammen 43 min. Im Testblock hält der Trainer im ERG die
  bisherige FTP (ohne FTP 200 W); mit dem Controller geht es in 5-W-Schritten hoch oder runter. FTP = 95 % des besten
  20-Minuten-Schnitts. Wie die Rampe ohne automatische Pause; „FTP übernehmen“ wie gehabt.
- **Umsetzung:** `RideKind.ftpTest20`, `IndoorRideController.isFtpTest`, `testFtp` (vorher `rampFtp`); Titel und
  Auswertung in `indoor_ride_goal.dart` (Grenze von 800 Zeilen). Die Rampe bleibt, im Saisonplan steht weiter sie.
- **Abweichung von Swift:** neue Funktion, keine Vorlage in Coach-App.

## 2026-12-20 – Trainings aller Geräte behalten (Garmin und WHOOP)

- **Anlass:** Wunsch vom 20.12.2026: Zeichnen Garmin und WHOOP dieselbe Einheit auf, blieb nur die Aufzeichnung der
  bevorzugten Quelle (meist das primäre Gerät); die andere wurde gelöscht, als ersetzt markiert und nie wieder angelegt.
  Sie fehlte damit im Verlauf und im Export, obwohl beide Geräte eigene Werte liefern (z. B. WHOOP-Strain neben der
  Garmin-Belastung). Abweichung vom Swift-Verhalten (`ActivityMerge`).
- **Lösung:** `ActivityMerge.plan` unterscheidet Kopien von Zweitaufzeichnungen. Apple Health / Health Connect gibt nur
  weiter, was ein Gerät geschrieben hat: Solche Kopien werden wie bisher ersetzt. Zwei echte Geräte zeichnen dagegen
  unabhängig auf: Beide bleiben gespeichert, die nicht bevorzugte trägt `GarminActivity.parallelOf` (ID der
  Hauptaufzeichnung). Das primäre Gerät bzw. die bevorzugte Quelle für Aktivitäten entscheidet nur noch, welche
  Aufzeichnung zählt, nicht mehr, welche bleibt.
- **Zählen:** `ActivityRepository.all`/`range` liefern standardmäßig nur, was zählt (Belastung, Wochensummen, Kalorien,
  Planerfüllung bleiben einfach); mit `includeParallel: true` lesen Verlauf, Export und die Abrufe beide. Fehlt die
  Hauptaufzeichnung (gelöscht), zählt die Zweitaufzeichnung sofort wieder. Im Verlauf trägt sie das Abzeichen
  „Zweitaufzeichnung“ und die Herkunft (neu: WHOOP, Polar, Fitbit statt „Apple Health“), die Wochensumme zählt sie nicht.
- **Export:** Markdown und CSV mit Spalte „Quelle“ (z. B. „WHOOP (Zweitaufzeichnung)“), JSON mit `quelle` und
  `zweitaufzeichnung`; die Wochensummen zählen jede Einheit einmal, ein Hinweis sagt der KI dasselbe.
- **Altbestand:** `SourceStore.restoreParallelActivitiesIfNeeded` (einmalig beim Start, Schlüssel
  `sources.parallelRestored`) setzt früher ersetzte Trainings von Garmin, WHOOP, Polar und Fitbit auf „gelöscht“ und
  lässt Garmin bzw. WHOOP ihre Trainings einmal vollständig nachladen (13 Wochen bzw. Erstabruf), damit sie zurückkommen.
  Ersetzte Health-Kopien bleiben ersetzt.

## 2026-12-21 – Diagramme: glatte Achsen und geglättete Linien

- **Problem:** Achsen mit krummen Randwerten (33,3 / 7,2), überlappenden Beschriftungen und stark verrauschten Linien
  (Rückmeldung mit Screenshot einer Aktivität).
- **Lösung:** `ChartScale.nice` legt Grenzen und Rasterweite auf 1/2/2,5/5 × 10ⁿ, Pace in 5 s … 10 min; die x-Achse
  zeigt nur Werte auf dem Raster. `SeriesSmoothing.forChart` glättet mit einem gleitenden Mittelwert (Fenster nach
  Auflösung) und dünnt auf höchstens 240 Punkte aus. Kopfzeile mit Ø und Maximum statt Werten an jeder Linie.
  Höhenprofile nutzen dieselbe Skala. Weitere Diagramme folgen schrittweise mit `SeriesChart`.

## 2026-12-21 – AIronQuads: Feste Watt und Radtyp

- **Feste Watt** (wie der ERG-Modus bei Zwift): eine Zielleistung, die der Trainer hält, egal wie schnell man tritt.
  Hoch- und Runterschalten ändert sie um 5, 10 oder 25 W (gewählt beim Start, Standard 10 W). Grenzen 50–1500 W.
  Vorschläge nach FTP (Locker 55 %, Grundlage 65 %, Tempo 82 %, Sweet Spot 90 %, Schwelle 100 %). Läuft offen
  (intern ein Abschnitt von 24 h ohne Restzeit) oder nach Zeit, km oder Strecke.
- **Radtyp:** Die Simulation rechnete fest mit einem Rennrad. `BikeType` setzt CdA, Rollwiderstand und Radgewicht
  (Werte aus üblichen Messungen: z. B. Rennrad 0,32 m² / 0,0040, Gravel auf Schotter 0,36 / 0,0055, im Gelände
  0,0090, MTB 0,45 / 0,0080). Damit kommt die Geschwindigkeit bei gleichen Watt der Fahrt draußen näher. Gespeichert
  in `trainer.bike`, Standard Rennrad (bisheriges Verhalten).

## 2026-12-21 – Ernährung: Anteil der Portion und Reste-Foto

- Beim Foto-Eintrag und bei gespeicherten Mahlzeiten fragt der Editor „Wie viel isst du davon?“ (Anteil der ganzen
  Portion). Nach dem Essen lässt ein Foto der Reste die KI (Worker-Task `meal_leftovers`) je Lebensmittel schätzen,
  was übrig blieb; die App zieht das ab. Der Worker begrenzt die Reste auf 0 bis zur servierten Menge und verwirft
  unbekannte Nummern, damit eine falsche Antwort nie mehr abzieht als gegessen wurde.

## 2026-12-21 – VO2max von Garmin und WHOOP

- **Garmin:** `maxMetrics` liefert Werte für Laufen (`generic`) und Rad (`cycling`). Bisher überschrieb der Radwert den
  Laufwert. Jetzt getrennt (`vo2MaxCycling`), die Trends nutzen Tageswerte vor dem Profil.
- **WHOOP:** Die WHOOP-API (v2) bietet keinen VO2max-Wert (nur Körpermaße mit maximaler Herzfrequenz). Schreibt WHOOP
  VO2max in Apple Health bzw. Health Connect, liest die App ihn von dort (bestehender Health-Import). Ein eigener
  Abruf ist erst möglich, wenn WHOOP den Wert in der API anbietet.

## 2026-12-21 – Siri: Plan vorlesen und Mahlzeit eintragen

- **Umsetzung:** App-Kurzbefehle (AppIntents, keine Siri-Berechtigung nötig, funktioniert auch mit SideStore):
  „Was steht heute an in AIronLudi“ liest Einheiten, Tagesampel und Kalorien vor; „Mahlzeit in AIronLudi eintragen“
  fragt „Was hast du gegessen?“ und trägt die Antwort per KI ein (Uhrzeit jetzt, Mahlzeit nach KI bzw. Uhrzeit).
  Läuft wie „Daten aktualisieren“ in einer eigenen Engine ohne Oberfläche (`SiriRequest`, Kanal `aironludi/siri`).
- **Grenze:** App-Kurzbefehle erlauben keinen freien Text in der Phrase selbst; „Ich habe X gegessen“ in einem Satz
  geht deshalb nicht, Siri fragt nach. Scheitert die Auswertung (offline, KI überlastet) oder dauert sie über 25 s,
  bleibt der Text als automatischer Eintrag in der Warteschlange und wird später nachgetragen.
- **Android:** Kein Siri. Google Assistant (App Actions) ist vorerst nicht umgesetzt.
- **Erweiterung (21.12.2026, Wunsch „Möglichkeiten über Siri erweitern“):** neun App-Kurzbefehle (iOS erlaubt
  höchstens zehn). Vorlesen: Plan, Erholung (Erholung, Schlaf, HRV, Ruhepuls, Body Battery, Belastung, Tagesampel),
  Ernährung (Kalorien und Rest, Eiweiß, Wasser), Woche (Einheiten, Minuten, Krafteinheiten, Serie). Eintragen:
  Mahlzeit, Wasser (Glas 250 ml, kleine Flasche 330 ml, Flasche 500 ml, Liter; fest, damit die Menge in der Phrase
  stehen kann: „Ein Glas Wasser in AIronLudi eintragen“), Gewicht (Siri fragt nach; 30–300 kg, sonst nichts
  eingetragen; Vergleich mit der letzten Wägung). Öffnen: ein Kurzbefehl mit Auswahl (Mahlzeit erfassen, Training
  starten, Morgenbericht, Schlaf, Woche, Trainingsplan, KI-Analyse) über die Links `coach://open/<route>` der Widgets.
  Einheiten wie „ms“, „bpm“, „h“ schreibt `VoiceAnswers` für die Sprachausgabe aus. Im Demo-Modus wird nichts
  eingetragen.
## 2026-12-21 – Designs zur Auswahl und Kopfbild zum Training des Tages

- **Anlass:** Wunsch vom 21.12.2026 (Anfrage eines Kollegen mit zwei Entwürfen in Schwarz und Rot): ein
  trainingsbezogenes Design, oben auf „Heute“ ein Bild, das sich nach dem Training des Tages richtet. Der Nutzer selbst
  mag es schlicht – deshalb eine Auswahl durchgängiger Designs statt eines Umbaus. Neue Funktion, kein Swift-Vorbild.
- **Designs (`AppDesign`, Ich › Allgemein › Design):** „Schlicht“ ist das bisherige Clean Liquid Design und bleibt
  Standard. „Athletisch“ (Schwarz/Rot) und „Ausdauer“ (Schwarz/Orange) sind immer dunkel (die Darstellung Hell/Dunkel
  ist dann gesperrt), färben Akzent, Knöpfe, Tab-Leiste und Hintergrund-Leuchten ein und setzen die großen Titel
  schwer, kursiv und in Versalien mit einem Akzentstrich. Farben in `DesignTheme` (`lib/ui/design_theme.dart`), alle
  ≥ 4,5 : 1 (geprüft in `test/features/app_design_test.dart`). Gespeichert unter `appDesign` wie `appAppearance`
  (gerätebezogen, nicht in der Sicherung).
- **Akzent und Ampel:** Im Design „Athletisch“ ist der Akzent rot, in „Ausdauer“ orange – also ähnlich wie „handeln“
  bzw. „eingeschränkt“. Bewusst so gewünscht; Bewertungen bleiben an Ringen, Abzeichen und Text erkennbar, die
  Ampelfarben selbst ändern sich nicht. Wer das stört, bleibt bei „Schlicht“.
- **Kopfbild (`TrainingHeroHeader`):** je Motiv ein Foto in Schwarz-Weiß (`assets/hero/<motiv>.jpg`, 1200 × 800,
  zusammen rund 630 KB), mit KI erzeugt (Figma, Auftrag vom 21.12.2026, keine Bildrechte Dritter). Die Entwürfe des
  Kollegen trugen das IRONMAN-Logo auf der Badekappe; auf Wunsch des Nutzers steht dort „IRONDAWG“, sonst zeigen die
  Bilder keine Marken. Darüber links Abdunklung für den Titel, ein Schimmer der Akzentfarbe und schräge Streifen.
  Fehlt ein Bild, springt eine gezeichnete Fassung ein (Linienmotiv und großes Sportsymbol). Motiv nach
  `TrainingHero.forItems` aus „Jetzt dran“: die nächste offene Einheit, sonst die erste des Tages, ohne Einheit
  „Ruhetag“; dazu eine Zeile („Zug um Zug.“, „Erholung ist Training.“). Wechselt die Einheit, blendet das Bild über
  (bei „Bewegung reduzieren“ sofort).

## 2026-12-21 – Trainingsplan aus Claude über „Teilen › AIronLudi“

- **Anlass:** Wunsch vom 21.12.2026: Ein Trainingsplan aus Claude (Textdatei, z. B. „Trainingsplan-ab-2026-12-21“)
  soll im Teilen-Menü AIronLudi anbieten und die Daten sicher übernehmen.
- **iOS:** Neuer Dokumenttyp „Trainingsplan von der KI“ (Rolle Viewer, Rang Alternate) für `public.plain-text`,
  `net.daringfireball.markdown` und `public.json`. Damit steht AIronLudi in der App-Reihe des Teilen-Menüs; die Datei
  kommt wie GPX und `.zwo` über `aironludi/files` (FileBridge filtert nicht nach Typ).
- **Android:** `ReceiveFileActivity` nimmt zusätzlich SEND/VIEW mit `text/plain`, `text/markdown` und
  `application/json` an. Geteilter Text ohne Datei (`EXTRA_TEXT`) wird als `ki-antwort.txt` im Cache abgelegt.
- **App:** `PlanFile` (Endungen txt, md, json oder keine; höchstens 2 MB; UTF-8 tolerant, ohne BOM) erkennt die
  Datei. Sie öffnet den KI-Import mit dem Text und prüft sofort. Übernommen wird wie bisher erst nach der Vorschau.
  Andere Endungen (z. B. `.xml`) bleiben ein Fehler mit Hinweis.

## 2026-12-21 – Gemini 3.8 Flash als Standard, weitere kostenlose Modelle

- **Anlass:** Frage vom 21.12.2026 nach neuen kostenlosen Gemini-Versionen und weiteren freien Modellen.
- **Stand laut Preisliste von Google (12/2026):** Kostenlos nutzbar sind `gemini-3.8-flash`, `gemini-3.6-flash`,
  `gemini-4-hydrogen` und `gemini-helium` (dazu Flash-Lite-Varianten); `gemini-4-carbon` und `gemini-4-neon` nur mit
  Abrechnung. Im kostenlosen Kontingent darf Google Eingaben zur Verbesserung nutzen – deshalb bleibt der
  Datenschutzmodus „reduziert“ Standard.
- **Änderung:** Standard im Worker und in `wrangler.jsonc` ist `gemini-3.8-flash` (vorher 3.6). `gemini-4-hydrogen`
  lässt sich über die Variable `GEMINI_MODEL` setzen. JSON-Modus und Denkbudget gelten für alle Modelle ab Gemini 3
  (`isModernGemini`, auch für künftige Namen wie Gemini 4). Worker 0.12.0.
- **Suche (Angebote der Woche):** Die Google-Suche gibt es im kostenlosen Kontingent laut Preisliste nicht für
  Gemini 3/4. `GEMINI_SEARCH_MODEL` bleibt deshalb `gemini-2.5-flash`. Google führt 2.5 als veraltet. Fällt die Suche
  dort weg, greift wie bisher der Prospekt von Hand.
- **Weitere freie Anbieter** unterstützt der Worker schon (Keys als Worker-Secrets, nie in der App): Groq, Cerebras,
  Mistral, Cloudflare Workers AI, GitHub Models und jeder OpenAI-kompatible Dienst (z. B. OpenRouter mit freien
  Modellen) über `openai_compat`.

## 2026-12-21 – Rad-Workouts aus Claude direkt in AIronQuads

- **Anlass:** Frage vom 21.12.2026: Enthalten die Planexporte aus Claude auch Schwimm- und Radworkouts, die direkt in
  AIronQuads abrufbar sind? Ziel: so wenig Handarbeit wie möglich.
- **Bisher:** Im Modus Saisonplan konnte Claude unter `saisonplan.aenderungen` Schwimmeinheiten (Strecken und Zeiten
  relativ zur CSS) und Radeinheiten (Zwift-Kürzel oder eigene Schritte) einzelner Wochen ändern. Sie gehen
  automatisch an Uhr und Zwift; in AIronQuads stehen sie unter den Einheiten der nächsten 7 Tage. Eine Bibliothek gab
  es dafür nicht.
- **Neu:** Block `rad_workouts` (Titel, Begründung, `schritte` im Rad-Format des Saisonplans) in beiden Modi.
  `BikeWorkoutImport` prüft Grenzen (1–30 Wiederholungen, Abschnitte 30 s bis 120 min, 30–200 % FTP, höchstens 5 h,
  höchstens 12 Workouts). Es macht daraus eigene Workouts in % FTP: Aufwärmen und Ausklang mit Bereich als Rampe,
  andere Bereiche mit der Mitte. Eigene Rad-Schritte aus `saisonplan` kommen zusätzlich in die Bibliothek.
  Gespeichert wird nach der Vorschau unter „Eigene Workouts“ (`coach.trainerWorkouts`, Teil der Sicherung); ein
  Workout mit gleichem Titel wird ersetzt und behält seine Kennung. Die Anleitung im Export beschreibt den Block.
- **Schwimmen** bleibt wie bisher im Saisonplan (Uhr). Für den persönlichen Plan gibt es keine Schwimm-Bibliothek in
  der App; dort erzeugt der Ausdauerplan die Einheiten selbst.

## 2026-12-21 – Weitere Wettkämpfe

- **Anlass:** Wunsch vom 21.12.2026: neue Wettkämpfe in der App anlegen, die bei Analysen und neuen Plänen zählen.
- **Daten:** `RaceEntry` (Name, Tag, Art als `EnduranceEvent`, Priorität A/B/C, Zielzeit, Notiz) als Liste
  `UserProfile.races`. Gespeichert im Profil (`coach.profile`, Schlüssel `races` nur, wenn es welche gibt). Damit ist
  sie Teil der Sicherung, und ältere Profile bleiben lesbar. Kaputte Einträge fallen einzeln weg.
- **Wirkung:** Der Ausdauerplan bietet die Wettkämpfe als Ziel an (`EnduranceGoals.known`; Hauptwettkampf und
  Saisonrennen gehen bei gleichem Tag vor). Der KI-Chat und die Auswertungen der KI bekommen die kommenden acht
  (`Races.contextLines` in `ChatContext.lines`). Der Export für Claude listet alle im Profil und bittet darum, sie bei
  Belastung und Plan zu berücksichtigen. Die Rennwochen des festen Saisonplans ändern sich dadurch nicht.
- **Import:** Claude kann im Block `wettkaempfe` neue vorschlagen (Art und Priorität großzügig gelesen, Zielzeit
  h:mm). Nur kommende werden übernommen; gleicher Name und Tag aktualisiert einen vorhandenen.
- **Oberfläche:** Ich › Wettkämpfe (Liste kommend/vergangen, anlegen, bearbeiten, löschen), auch über die Suche.
- **Nachtrag (Rückmeldung vom 21.12.2026):** Die Art „10 km“ als Vorgabe ließ Triathlons übersehen. Die Art folgt
  jetzt dem Namen, bis sie selbst gewählt ist („Challenge …“ → Triathlon Mitteldistanz, „Ironman …“ → Langdistanz).
  Hauptrennen und Marathon des Saisonplans bzw. der Hauptwettkampf aus dem Profil stehen unter „Schon hinterlegt“
  (`EnduranceGoals.fixed`). Sie werden durch die Liste weder überschrieben noch gelöscht. Wer eins davon noch einmal
  einträgt (gleicher Name oder Tag, `EnduranceGoals.duplicateOf`), bekommt einen Hinweis; im Ausdauerplan zählt ein
  Rennen je Tag nur einmal.
- **Im Reiter Training:** Die nächsten vier eigenen Wettkämpfe stehen als Kacheln unter „Saison“ neben Almere und
  Marathon (im persönlichen Profil unter „Wettkämpfe“), mit Tagen bis zum Start, Datum und Priorität.

## 2026-12-21 – Benchmarks: Antippen zeigt den Test

- **Anlass:** Wunsch vom 21.12.2026: Bei „kein Test“ unter Almere › Aktualität der Benchmarks soll das Antippen
  zeigen, was zu tun ist.
- **Umsetzung:** Jede Zeile öffnet `BenchmarkTestScreen` mit dem Ablauf in Schritten (CSS-Test; FTP-Test in
  AIronQuads oder Zwift bzw. Rad-Schnitt; 30-min-Lauftest bzw. Koppellauf) und gleich darunter dem Eintragen. Die
  Eingaben sind dieselben wie auf den Disziplinseiten (`BenchmarkTests`, dorthin herausgezogen), die Werte zählen also
  überall gleich. Ein Test gilt wie bisher 56 Tage.

## 2026-12-21 – Ich › Profil: Saisonplan klarer, Hauptrennen in der Wettkampfliste

- **Anlass:** Rückmeldung vom 21.12.2026: „Du nutzt den Saisonplan (Challenge Almere)“ ergab wenig Sinn, und unter
  „Wettkämpfe · 2 geplant“ fehlten Almere und der Marathon.
- **Umsetzung:** Die Zeile heißt jetzt „Saisonplan“ mit „Training auf <Hauptrennen> (Datum) und Marathon (Datum)“ und
  öffnet Saison & Rennen. Die Wettkampfliste beginnt mit „Hauptrennen“ (aus dem Saisonplan bzw. dem Profil, mit Tagen
  bis zum Start, antippen öffnet Saison & Rennen). Der Zähler unter Ich zählt alle kommenden Rennen, ein Rennen je Tag
  (`EnduranceGoals.known`). Gespeichert wird weiter getrennt: Saisonrennen in `SeasonConfig`, weitere in
  `UserProfile.races`.
- **Kachel Ausdauerplan (Reiter Training):** Ohne Plan stand „Erstellen“ als Kernwert und las sich wie ein leerer
  Bereich. Jetzt steht dort „Ausdauerplan“ mit Erklärung (im Saisonplan: „Optional: eigener Plan, z. B. für weitere
  Wettkämpfe“; sonst „Noch keiner – auf ein Rennen hin erstellen“).

## 2026-12-21 – Mobility passend zur Einheit und zum Wettkampf

- **Anlass:** Wunsch vom 21.12.2026: Mobility-Übungen sollen zu den Einheiten passen und auf die Wettkämpfe hin
  sinnvoll sein, nicht zufällig. Bisher zählten nur Absolviertes (Gym 48 h, Ausdauer seit gestern), Tests und
  Beschwerden; ohne diese galt die feste Reihenfolge der Regionen (Sprunggelenke, Hüfte …).
- **Umsetzung (`MobilityPlanner`, Regeln, keine KI):**
  - Heute noch offene Einheiten (Saisonplan bzw. eigener Wochenplan) setzen die Regionen ihrer Sportart nach vorn
    (Laufen: Sprunggelenke, Hüftbeuger, Beinrückseite, Hüfte; Rad: Hüftbeuger, Brustwirbelsäule, Beinrückseite;
    Schwimmen: Schultern, Brustwirbelsäule), Gewicht 0,75–1,5, etwas weniger als schon Absolviertes (bis 2).
  - Der nächste Wettkampf mit Art in höchstens 26 Wochen (`MobilityRace.next` aus `EnduranceGoals.known`) gibt eine
    Grundlinie von 0,75 je Region seiner Disziplinen; beim Triathlon zählen Regionen mehrerer Disziplinen mehrfach.
  - Der Grund steht wie bisher unter der Einheit („Heute geplant: Schwimmen 45 min“, „Wettkampf „Marathon“ in
    9 Wochen“). Der Saisonplan nennt keine Dauer je Einheit; sie zählt wie 45 Minuten.

## 2026-12-22 – Training: kein zweiter Plan neben dem Saisonplan, Almere mit Tagen

- **Anlass:** Rückmeldung vom 22.12.2026: Wozu die Kachel Ausdauerplan, wenn es den Saisonplan gibt? Und alle Rennen
  zeigen die Tage bis zum Start, nur Almere die Zielzeit.
- **Umsetzung:** Im Saisonplan erscheint die Kachel Ausdauerplan nur noch, wenn schon ein Ausdauerplan besteht; der
  Saisonplan steuert die Ausdauereinheiten, ein zweiter Plan daneben widerspräche ihm. Im persönlichen Profil bleibt
  sie. Die Kachel Almere zeigt groß die Tage bis zum Start und darunter „Almere · ca. <Zielzeit> h“. Weitere
  Wettkämpfe ändern den festen Saisonplan nicht; sie zählen für KI, Export und Mobility.

## 2026-12-22 – Routenplaner: Untergrund und Schwierigkeit (komoot-Funktionen, Teil 1)

- **Anlass:** Wunsch vom 22.12.2026: Funktionen von komoot in die App übernehmen, zuerst Untergrund &
  Schwierigkeit, danach Sprachnavigation und Offline-Karten (je eigene PR). Neue Funktion, keine Swift-Vorlage.
- **Vorbild komoot (Rückmeldung vom 22.12.2026: „orientiere dich an komoot“):** Aufbau, Begriffe und Bedienung
  folgen komoot – Schwierigkeit Leicht/Mittelschwer/Schwer mit Kondition und Technik samt Kurzbeschreibung,
  getrennte Listen „Wegtypen“ (Radweg, Nebenstraße, Straße, Hauptstraße, Feldweg, Fußweg, Pfad, Alpiner Pfad,
  Treppe, Fähre) und „Untergrund“ (Asphalt, Pflaster, Befestigt, Schotter, Naturbelag), Antippen einer Kategorie
  hebt ihre Stücke auf der Karte hervor. Texte, Farben und Gestaltung sind eigene (Designsystem der App). Fußwege
  ohne festen Belag oder mit SAC 1–2 zählen als Pfad, ab SAC 3 als Alpiner Pfad; `tertiary` ist Straße, kleinere
  Straßen sind Nebenstraßen.
- **Kein Reverse Engineering von komoot:** Die Daten und Schnittstellen von komoot werden nicht genutzt oder
  nachgebaut (Nutzungsbedingungen, inoffizielle Schnittstellen können jederzeit wegfallen, das Repo ist öffentlich).
  Grundlage ist wie im übrigen Routenplaner OpenStreetMap über die freien Dienste der FOSSGIS.
- **Wegdaten:** Valhalla `trace_attributes` mit `map_snap` für jede Linie (auch BRouter, gezeichnet oder vereinfacht
  gespeichert). Die Linie wird auf 30 m Punktabstand verdichtet, sonst findet `map_snap` auf geraden Stücken keinen
  Weg (Echttest am 22.12.2026: Fehler 444 bei 2 km Abstand); lange Routen gehen in Stücken bis 100 km (Grenze des
  Servers 200 km). Die Längen der Wegstücke werden auf die Länge der eigenen Linie gestreckt, damit die Anteile zu
  Distanz und Höhenprofil passen. Ein Radweg neben der Straße zählt als Radweg nur bei `cycle_lane=separated`.
  Keine automatische Wiederholung bei Fehlern (öffentlicher Server), stattdessen „Erneut versuchen“. Nicht
  gespeichert (keine Schemaänderung), im Speicher je Benutzer zwischengespeichert.
- **Schwierigkeit (Regeln, keine KI):** Stufe = schwerere von Kondition und Technik.
  - Kondition: Leistungskilometer = km + hm/100 zu Fuß (Faustregel im Wanderwesen) bzw. km + hm/40 mit dem Rad
    (1000 hm ≈ 25 km Ebene). Leicht bis / schwer über: Spazieren 6/15, Laufen 12/25, Gravel 40/90, Rennrad 50/110.
  - Technik: steilstes Stück über 100 m (geglättete Höhen) ab 10 % mittel und ab 15 % schwer mit dem Rad, zu Fuß
    15/25 %. Rennrad: über 5 % unbefestigt mittel, über 20 % schwer, über 15 % Pflaster mittel. Gravel: über 40 %
    Naturbelag oder über 3 km naturbelassene Pfade mittel. Zu Fuß: SAC 2 mittel, ab SAC 3 schwer (je mindestens
    100 m). Ohne Wegdaten gilt die Stufe aus Länge und Höhen.

## 2026-12-22 – Routenplaner: Sprachnavigation (komoot-Funktionen, Teil 2)

- **Anlass:** Wunsch vom 22.12.2026, komoot-Funktionen zu übernehmen und sich an komoot zu orientieren. Neue
  Funktion, keine Swift-Vorlage.
- **Hinweise:** Valhalla `trace_route` (FOSSGIS) mit `map_snap` und `language: de-DE` für jede Linie, wie bei
  Untergrund und Wegtypen verdichtet und in Stücken bis 100 km; Lage der Hinweise aus den Längen der Manöver, auf die
  eigene Linie gestreckt. Die Sätze bildet die App selbst aus Typ, Straßenname und Ausfahrt (einheitlich für Anzeige
  und Sprache, statt der Texte von Valhalla). Namenswechsel ohne Abbiegen entfallen. Leichte Knicke ohne Straßenname
  entfallen ebenfalls (zu Fuß sonst an jedem Gehwegübergang, im Echttest 81 Hinweise auf 10 km), ebenso gleiche
  Hinweise unter 15 m Abstand. Ohne Netz oder bei Störung: Knicke der Linie ab 35° (gemessen 25 m davor und danach,
  näher als 30 m zusammengefasst; ab 60° abbiegen, ab 120° scharf, ab 160° wenden). Die App startet sofort mit den
  geschätzten Hinweisen und wechselt auf die aus dem Straßennetz, sobald sie da sind.
- **Ansagen (Regeln, keine KI):** Rad bei 400, 120 und 25 m („Jetzt …“), zu Fuß bei 150 und 15 m; jede Stufe je
  Hinweis höchstens einmal, übersprungene Stufen nicht nachgeholt. Folgt ein Hinweis höchstens 60 m später, wird er
  mit „danach …“ angehängt. Abseits der Route keine Hinweise, dafür „Du hast die Route verlassen“ und „Zurück auf der
  Route“; dazu „Navigation gestartet“ und „Du hast dein Ziel erreicht“. Entfernungen gesprochen auf 50 m gerundet
  (unter 100 m auf 10 m), ab 950 m in Kilometern. Ausgabe über `RideVoice` von AIronQuads (Ansage wie Navigation,
  Musik leiser, auch bei gesperrtem Bildschirm), abschaltbar mit dem Lautsprecher-Knopf.

## 2026-12-22 – Routenplaner: Offline-Karten (komoot-Funktionen, Teil 3)

- **Anlass:** Wunsch vom 22.12.2026 („Kartenbereich und Route offline speichern“). Neue Funktion, keine
  Swift-Vorlage.
- **Nur über den Worker:** Die Nutzungsregeln der OSM-Kachelserver verbieten das Vorab-Laden von Gebieten. MapTiler
  (Kacheln über den Worker) erlaubt Ergebnisse in einem vorübergehenden App-Zwischenspeicher für eine Person. Daher
  speichert die App Kacheln nur, wenn der Worker Kacheln anbietet, legt sie je Benutzer ab und räumt sie nach 30 Tagen
  auf (vorher „Aktualisieren“). Ohne Worker erklärt die Karte das und bietet „Erneut versuchen“.
- **Was gespeichert wird:** Ein Korridor statt einer Fläche, wie in Navigationsapps: 400 m links und rechts der Route,
  Zoom 10–16. Das sind bei 10 km einige Hundert Kacheln (wenige MB). Höchstens 3000 Kacheln je Route; darüber fallen
  die feinsten Stufen weg, mindestens bis Zoom 12 bleibt alles. Kacheln teilen sich Routen; Entfernen löscht nur, was
  keine andere Route braucht. Geladen wird mit vier Anfragen gleichzeitig; fehlende Kacheln ergeben „Teilweise offline
  verfügbar“, ein neuer Versuch lädt nur die fehlenden. Gespeichert wird der Stil der aktuellen Darstellung (hell oder
  dunkel); fehlt er, nimmt die Karte den anderen.
- **Anzeige:** Alle Karten der App (Planer, Routenansicht, „Route folgen“) lesen zuerst gespeicherte Kacheln, dann
  das Netz. Ist der Worker offline nicht erreichbar, gehen fehlende Kacheln an OSM wie bisher. Abbiegehinweise
  kommen ohne Netz aus der Linie (siehe Sprachnavigation), Untergrund und Wetter brauchen Netz.

## 2026-12-22 – Routenplaner: Natur-Routing über BRouter (von komoot gelernt)

- **Anlass:** Wunsch vom 22.12.2026, die Routenerstellung von komoot zu übernehmen („funktioniert bisher nur so
  semi“): Straßen würden bevorzugt, Kanäle und Wälder gemieden, auch wenn „Wald & Natur“ oder „Am Wasser“ gewählt ist.
  An Hauptstraßen vorbei sei in Ordnung. Den Algorithmus von komoot gibt es nicht offen; übernommen ist das Prinzip:
  Wegstücke nach Sportart und Umgebung bewerten (Wald, Wasser, Verkehr), nicht nur nach Wegart.
- **Ursache:** Valhalla bewertet nur Wegarten und Belag. Die Wegpunkte lagen zwar auf passenden Wegen (Overpass),
  dazwischen wählte Valhalla aber den kürzesten guten Weg, oft die Straße neben dem Wald oder Kanal.
- **Lösung:** BRouter (brouter.de) kennt für jedes Wegstück, wie viel davon im Wald, am Wasser und in Verkehr oder
  Lärm liegt (Pseudo-Merkmale `estimated_forest_class`, `estimated_river_class`, `estimated_noise_class`,
  `estimated_traffic_class`, für ganz Europa). Seine Profile `hiking-mountain` (Laufen, Spazieren),
  `fastbike-lowtraffic` (Rennrad, Fähren aus) und `trekking-noferries` (Gravel) schalten die Bewertung mit
  `profile:consider_forest|river|noise|traffic=1` in der Anfrage ein. Bei „Wald & Natur“, „Am Wasser“ oder der
  Variante „Im Grünen“ (ohne Asphalt-Wunsch) plant deshalb BRouter zuerst, Valhalla nur als Ausweich (auch wenn BRouter
  keinen Weg findet). Ohne diese Wünsche bleibt Valhalla die erste Wahl.
- **Messung (22.12.2026, Wegdaten über Valhalla `trace_attributes`):**

  | Fall | Valhalla | BRouter mit Bewertung |
  |---|---|---|
  | Berlin-Treptow, Lauf 10 km, Wasser und Wald | Straße 25 %, Wege 48 % | Straße 0 %, Wege 82–93 % |
  | München, Lauf 10 km, Wasser | Hauptstraße 10–20 %, Wege 63–69 % | Hauptstraße 0 %, Wege 93–99 % |
  | Hamburg, Rennrad 40 km, Wasser | Hauptstraße 22 % | Hauptstraße 4 % |
  | Potsdam, Gravel 30 km, Wald | Hauptstraße 1–6 % | Hauptstraße 1–2 % (Wege ähnlich) |

  Direkt zwischen zwei Punkten sank der Hauptstraßen-Anteil mit BRouter von 52–59 % auf 2–18 %, dafür lagen 58–95 % der
  Strecke am Wasser oder im Grünen.
- **Robustheit:** brouter.de ist ein freier Einzelserver. Bei vielen Anfragen kommt 403 (Anfragebremse) oder
  „operation killed by thread-priority-watchdog“ (Überlast). Beides gilt jetzt als Störung: einmal 3 s warten, dann
  Valhalla, BRouter wird 20 s übersprungen. Abstand zwischen BRouter-Anfragen 2 s statt 1,5 s. Kommt bei Natur-Wunsch
  eine Antwort von Valhalla, zählt sie wie 5 % Distanzfehler und beendet die Suche erst ab dem dritten Versuch, damit
  eine BRouter-Route noch gewinnen kann.
- **Grenzen:** Bei Überlast von brouter.de bleibt es bei Valhalla, mit Straßen wie bisher. Die Variante „Ausgewogen“
  ohne Wunsch plant weiter mit Valhalla.

## 2026-12-22 – AIronQuads: Strecken in 3D

- **Anlass:** Wunsch vom 22.12.2026: „Ich will die Strecken doch gerne in 3D/Street-View-Optik haben“ (am 13.12.2026
  war 3D zugunsten der 2D-Navigationskarte zurückgestellt).
- **Lösung:** Während der Fahrt zeigt die Karte (auch im Vollbild) die Sicht von hinten auf den Fahrer: Gelände, Straßen
  in echter Breite, Wasser, Häuser mit Höhe, Wald mit Bäumen, davor die Strecke. Freunde im Squad und Ghost fahren mit.
  Mit einem Knopf zurück zu 2D (`trainer.map3d`, nur auf diesem Telefon, fehlt = 3D). Die Vorschau bleibt 2D.
- **Technik:** MapLibre GL JS 5.24.2 (BSD-3) in einer WebView, Seite in `assets/map3d`. Die native MapLibre-Bibliothek
  kann kein 3D-Gelände. Version 6 liefert nur noch ES-Module mit eigener Worker-Datei, deshalb 5. Die Bibliothek liegt
  in der App (rund 1 MB), wird also nicht nachgeladen. Bibliothek nur zusammen mit `ride.js` aktualisieren: Für die
  Streckenlinie leert `ride.js` einen internen Zwischenspeicher (`terrain.tileManager.freeRtt`).
- **Daten:** Vektorkacheln von OpenFreeMap (OpenStreetMap, ohne Schlüssel und Konto) und Höhen aus den Terrain Tiles
  bei AWS. Beide Dienste sehen damit wie jeder Kartendienst den gefahrenen Ausschnitt und die IP-Adresse.
- **Bäume** stehen nur, wo OpenStreetMap Wald zeigt; ihre Plätze darin sind geschätzt. Bäume und Häuser zwischen
  Kamera und Fahrer entfallen, damit sie ihn nicht verdecken. Häuser haben keine echten Fassaden;
  Farben kommen aus OpenStreetMap, soweit eingetragen.
- **Kein echtes Street View:** Google verlangt einen eigenen Schlüssel mit hinterlegter Zahlung, frei sind 5 000 Bilder
  im Monat, und zwischen den Bildern springt die Ansicht. Googles fotorealistische 3D-Kacheln sind im EWR gesperrt.
- **Gezeichnete Welt statt Luftbilder** (Nachtrag): Auf den Wunsch „noch etwas realistischer“ lagen zuerst amtliche
  Luftbilder auf dem Gelände. Die reine Animation gefiel besser, deshalb sind die Bilder wieder weg und die Zeichnung
  selbst ist realistischer: `world.js` zeichnet mit three.js 0.188 (MIT, 0,6 MB) Laub- und Nadelbäume, Gras,
  Leitpfosten, Häuser mit Fenstern und Dach sowie einen Radfahrer, dessen Beine mit der gemessenen Trittfrequenz
  treten; Freunde und Ghost fahren als weitere Radfahrer mit. Sonne, Schatten und Wolken gehören dazu.
- **Geschätzt** sind Plätze und Arten der Bäume, Gras, Leitpfosten, Fenster, Dachformen und die Fahrbahn: Straße und
  Mittellinie entlang der Strecke zeichnet die App selbst mit 5,6 m Breite.
- **Flüssig bleiben:** Die Umgebung entsteht alle 120 m neu, in kleinen Schritten neben der Fahrt. Die Geländestufen
  folgen nur der Entfernung, weil steile Hänge sonst an Kachelgrenzen aufreißen.
- **Rückfall:** Lädt die 3D-Karte 25 s lang nicht oder verliert sie die Grafik, erscheint die 2D-Karte mit Hinweis.
- **Akku:** 3D rechnet mehr als 2D. Liegt das Vollbild über der Seite, ruht die Karte darunter.
- **Grenze:** Mit Bildern im Browser geprüft (Almere, Roth, Alpen, Nizza, Heilbronn), nicht auf einem
  iPhone. Bildrate und Akku dort sind offen.

## 2026-12-22 – Prüfung der ganzen App: Verbindungen und Wecker

- **Anlass:** Auftrag vom 22.12.2026, die ganze App zu prüfen. Funde und Stand: `docs/pruefung.md`.
- **WHOOP und Garmin:** Hintergrundabruf und Siri-Kurzbefehle haben eigenen Speicher und erneuern den Zugang selbst.
  Die App liest vor dem Erneuern und vor dem Abmelden den sicheren Speicher neu und übernimmt ein dort schon
  erneuertes Token. Garmin erneuert nie zweimal gleichzeitig; Abruflimit und Serverfehler melden nicht mehr ab.
- **Datenbank:** Eigener Warte-Handler (bis fünf Sekunden) statt `PRAGMA busy_timeout`, weil die mitgelieferte
  SQLite-Bibliothek damit nach wenigen Millisekunden aufgab.
- **Wecker:** Ohne Erlaubnis für Mitteilungen gilt der Wecker unter Android als nicht erlaubt, weil er sonst stumm
  bliebe. Der bisherige Wecker wird erst gelöscht, wenn der neue steht (Swift löschte zuerst).

## 2026-12-22 – Prüfung der ganzen App: Fahrten, Belastung, Health

- **Fahrt aus AIronQuads:** gilt beim Zusammenführen als eigenes Gerät, nicht als Kopie aus Apple Health, und ist die
  Hauptaufzeichnung vor Uhr und WHOOP (sie hat Leistung und Strecke). Beide bleiben im Verlauf. Nur die zu Garmin
  hochgeladene Datei derselben Fahrt (Start, Dauer und Leistung gleich) ersetzt sie wie bisher. Früher gespeicherte
  Fahrten erkennt die App an ihrer Kennung.
- **Belastung im Saisonplan:** rechnet ohne Ausdauerplan mit den eigenen Testwerten und zählt offene Einheiten des
  Tages als geplant. „Sa oder So“ zählt erst am Sonntag, Läufe ohne festen Tag gar nicht.
- **Wochenbericht:** Eine Gym-Einheit zählt auch an einem Tag mit Lauf oder Rad (Swift ließ sie weg).
- **Health:** Die erste, angeschnittene Nacht des Zeitraums wird verworfen. War das iPhone gesperrt, bleiben Gewichte
  und Zeitpunkt des letzten Abrufs, der nächste Abruf holt nach.

## 2026-12-22 – AIronQuads: Zwischenstand, Speichern, FTP

- **Zwischenstand:** Während der Fahrt schreibt die App alle 15 s die neuen Messwerte in eine Datei je Benutzer
  (`laufende-fahrten/`, Format `RideLogFormat`). Endet die App unerwartet, steht die Fahrt beim nächsten Öffnen im
  Verlauf (ab einer Minute); gelöscht wird die Datei erst nach dem Speichern.
- **Speichern:** Der Dienst `RideHistory` speichert beim Ende der Fahrt, nicht mehr die Karte auf dem Bildschirm. Die
  Kennung folgt aus dem Beginn der Fahrt, erneutes Speichern ersetzt also den Eintrag.
- **FTP ohne Saisonplan:** „FTP übernehmen“ hält den Test mit Datum fest (`coach.tests`, ohne Saisonwerte zu ändern).
  Ohne Ausdauerplan gilt der letzte eigene Test für AIronQuads, Belastung und als Vorschlag im Ausdauerplan.
- **FTP-Tests:** Rampe erst ab einer ganzen Stufe nach dem Einfahren, 20-Minuten-Test nur mit vollständigem Testblock.
- **Erinnerung an den FTP-Test:** fester Tag statt „ab heute gerechnet“: ohne Test samstags (nur wer Radfahren angegeben
  hat), überfällig jede Woche am Wochentag des Termins. Vorher schob jedes Öffnen der App den Termin hinaus.

## 2026-12-22 – Prüfung der App: Ernährung

- **„Nur Kalorien“ ist kein Lebensmittel.** Die Schätzung steht als 100 g für die ganze Portion. Bisher merkte sich die
  App das als „je 100 g“ und rechnete damit spätere KI-Mahlzeiten gleichen Namens. Solche alten Einträge bleiben in der
  Datenbank, werden aber übergangen und beim nächsten echten Eintrag gleichen Namens ersetzt.
- **Kalorien-Anpassung nur alle zwei Wochen** (`NutritionSettings.energyAdjustedDay`): Der Text versprach das schon, die
  App bot den nächsten Schritt aber sofort wieder an.
- **Verpflegungsplan für einen neuen Tag:** Einträge und Vorrat vergangener anderer Tage bleiben, denn das ist gegessen.
  Am selben Tag und bei verschobenen künftigen Einheiten wird weiter ersetzt.
- **Berichtigte Nährwerte** (`MealItem.corrected`, nur während der Bearbeitung) gelten auch für das gemerkte Lebensmittel.
- **Freigabe zurückziehen** meldet Fehler, anders als in Swift: Die Mahlzeit ist sonst noch abrufbar, ohne dass man es
  weiß.

## 2026-12-22 – Prüfung der App: Datensicherung

- **Eigene Aktivitäten kommen mit.** Was nur in der App steht (nachgetragen, in AIronQuads gefahren), fehlte in der
  Sicherung und war nach einer Neuinstallation weg. Neues Feld `activities`, nur wenn es welche gibt; das Format bleibt
  Version 1, ältere Dateien und die Swift-App lesen weiter. Bewusst nicht enthalten: Sekundenverlauf (FIT) der Fahrten,
  Indoor-Strecken als Datei, Einstellungen von AIronQuads (`trainer.*`, Entscheidung vom 14.12.2026), aktuelle
  Rezeptideen und Angebote – das steht jetzt auch auf der Seite.
- **Neu aufbauen statt App schließen.** iOS erlaubt keiner App, sich zu beenden; der Knopf tat nichts, und der alte Stand
  im Arbeitsspeicher konnte das Eingespielte überschreiben. Jetzt liest die App die Einstellungen sofort neu und baut
  sich danach auf wie bei einem Benutzerwechsel.
- **Sicherungsordner auf dem iPhone** über ein Lesezeichen, das die App speichert und vor jedem Schreiben auflöst. Ein
  Pfad allein erlaubt iOS nicht für fremde Ordner. Wer schon einen Ordner gewählt hatte, wählt ihn einmal neu; bis dahin
  steht der Fehler auf der Seite „Datensicherung“.

## 2026-12-22 – Prüfung der App: Gym und Plan

- **Ende einer vergessenen Einheit:** Liegt der letzte abgehakte Satz mehr als eine Stunde zurück, endet die Einheit dort
  (`GymSession.lastSetAt`, `finishedAt`). Laufende Einheiten aus der Vorversion ohne diesen Zeitpunkt zählen nach fünf
  Stunden mit drei Minuten je Satz. Schon gespeicherte Einheiten bleiben unverändert.
- **Workouts bei Garmin und intervals.icu:** Nur „nicht gefunden“ gilt als gelöscht. Bei jedem anderen Fehler bleibt das
  Workout gemerkt und das neue wird erst angelegt, wenn das alte weg ist. Scheitert das Einplanen, wird das gerade
  angelegte Workout wieder gelöscht (`GarminCalendar`).
- **Plantext an die Uhr:** Jeder Teil mit Dauer, Strecke oder Wiederholung wird ein Schritt; der Koppellauf nach dem Rad
  gehört nicht zur Rad-Einheit. Was nicht eindeutig ist, läuft bis zur Runden-Taste mit dem Text als Notiz. Rad-Einheiten
  mit genauen Abschnitten kommen mit diesen statt aus dem Text.
- **Körpergewicht:** Ohne nächstes Gewicht bleiben die letzten Wiederholungen vorbelegt (Swift begann unten neu).
- **„Rückgängig“ im Gym** gilt bis zum nächsten abgehakten Satz, weil es den ganzen Stand davor wiederherstellt.
- **Nachholen** verschiebt nur die verpasste Einheit. Hat der Tag mehrere, entsteht dafür ein eigener Plan der Woche.

## 2026-12-22 – Prüfung der App: Routen, Offline-Karten, Uhr-Karte

- **Route folgen:** `RouteFollower` führt mehrere mögliche Lagen auf der Linie mit und wählt die, deren Fortschritt zur
  zurückgelegten Strecke passt. Ein einzelner Ausreißer ändert nichts, eine Abkürzung gilt nach wenigen Messungen. Der
  angezeigte Fortschritt geht nur zurück, wenn drei Messungen in Folge mehr als 60 m dahinter liegen.
- **Uhr-Karte:** Rücksprünge kosten wie Vorwärtssprünge, Abschnitte gegen die Laufrichtung (letzte 15 m) zählen
  schlechter. Nachgerechnet mit GPS-Rauschen: Hin und zurück 0 statt 20 von 20 Läufen falsch.
- **Höhen beim Speichern:** Vereinfacht wird auch nach der Höhe (höchstens 1,5 m Abweichung). Schon gespeicherte Routen
  bleiben, wie sie sind.
- **Offline-Karten:** „Aktualisieren“ lädt jede Kachel neu. Klappt das nicht ganz, bleibt die alte Karte mit ihrem
  bisherigen Ablauf. Aufgeräumt wird erst, wenn kein Download mehr läuft. Mit der Route verschwindet auch ihre Karte.
- **Garmin-Kurs:** erst anlegen, dann den alten löschen.

## 2026-12-22 – Worker: Secrets und Code in einem Schritt bereitstellen

- **Anlass:** Am 15.12.2026 brach eine Bereitstellung bei Cloudflare ab (Code 10013). Die neue Version war hochgeladen,
  aber nicht aktiv. Der Workflow übertrug die Secrets immer vor dem Code; das lehnt Wrangler in diesem Zustand ab.
  Dadurch schlug jede weitere Bereitstellung fehl, der Worker blieb auf dem Stand vom 15.12.
- **Änderung:** `wrangler deploy --secrets-file` überträgt beides in einer Version. Ein einmaliger Abbruch heilt mit dem
  nächsten Lauf. Bereitstellungen laufen nacheinander (`concurrency`).
- **Unverändert:** welche Secrets übertragen werden; nicht gesetzte bleiben im Worker, wie sie sind.

## 2026-12-22 – AIronQuads: Mallorca 312 und Tour de France 2027

- **Anlass:** Wunsch vom 22.12.2026: „Füge bei den Strecken noch Mallorca 312 hinzu sowie die Etappen der Tour de France
  2027 inkl. GPX.“
- **Lösung:** `CyclingCourses` ergänzt den Rennkatalog um beide, mit eigenen Filtern und Gruppen; die Etappen stehen in
  ihrer Reihenfolge. Unter „Strecken“ führt ein Eintrag direkt zu den Etappen, Mallorca 312 steht bei „Deine Rennen“.
- **GPX:** Tippen lädt die Datei wie bei Challenge Roth direkt aufs Gerät: Mallorca 312 beim Veranstalter, die Etappen
  bei cyclingstage.com, das sie zum freien Download anbietet. Im Repo liegen nur die Adressen, keine fremden Dateien.
- **Geprüft am 22.12.2026:** alle 22 Dateien geladen und mit `GpxReader` gelesen; Höhen vorhanden, Länge höchstens 2 km
  neben der Angabe.
- **Grenzen:** Die Datei von Mallorca 312 ist die von 2025, eine neuere bietet der Veranstalter noch nicht an. Die
  Dateien der Etappen stammen von cyclingstage.com, nicht vom Veranstalter der Tour. Ändert ein Anbieter die Adresse,
  meldet die App den Fehler; die Datei lässt sich dann über „Datei laden“ öffnen.

## 2026-12-22 – Kalorienziel: Gewichtstrend und offene Einheiten

Antworten des Nutzers auf die offenen Punkte aus `docs/pruefung.md`.

- **Gewicht nach Trend:** Ob das Zielgewicht erreicht ist, entscheidet der Trend (sonst das 7-Tage-Mittel), nicht die
  letzte Wägung. Ist das Ziel einmal erreicht, gilt es erst bei mehr als 1 kg Abstand wieder als offen
  (`GoalRules.targetToleranceKilograms`). Eine selbst eingetragene Gewichtsangabe gilt weiter sofort.
- **Die Anpassung aus dem Gewichtsverlauf** bleibt beim Wechsel zwischen Abnehmen und Halten erhalten.
- **Geplante Einheiten zählen, bis sie erledigt sind** (`NutritionPlanner.openItems`): Das Ziel addiert Aufgezeichnetes
  und noch Offenes. Ein Spaziergang streicht die Haupteinheit nicht mehr. Der adaptive Ausdauerplan zählt mit und geht
  dem Saisonplan vor. An vergangenen Tagen zählt nur Aufgezeichnetes, außer es gibt gar keine Aktivität.

## 2026-12-22 – AIronQuads: Radtyp am Trainer, Einheit während der Fahrt ändern, fehlende Fahrten

- **Radtyp am Trainer:** Rollwiderstand und Luftwiderstand des gewählten Rads gehen an den Trainer, das Rad fühlt sich
  also verschieden schwer an. Abschaltbar („Radtyp am Trainer spüren“, `trainer.bikeFeel`, Standard an); aus gelten die
  bisherigen festen Werte.
- **Einheit ändern:** Watt in Schritten von 5 % (50 bis 150 % der Vorgabe) und „Abschnitt überspringen“. Beides wirkt ab
  jetzt; Gefahrenes bleibt in Runden und Auswertung, wie es war.
- **Fehlende Fahrten zurückholen:** Durch frühere Fehler verschwanden Fahrten aus dem Verlauf, ihre FIT-Datei blieb im
  Zwischenspeicher. AIronQuads bietet sie zur Auswahl an, statt sie still einzutragen, denn auch absichtlich gelöschte
  können dabei sein. Steht schon eine Radfahrt derselben Zeit im Verlauf, wird nichts angeboten. Der frühere Name fehlt
  in der Datei. Wer eine Fahrt löscht, löscht ab jetzt auch ihre Datei.

## 2026-12-22 – Höhenmeter früher gespeicherter Routen

Ersetzt den Satz „Schon gespeicherte Routen bleiben, wie sie sind“ aus der Prüfung der Routen.

- Unter „Routen“ gibt es „Höhenmeter neu berechnen“ für alle bis zum 22.12.2026 gespeicherten Routen (`RouteHeightRefresh`).
  Auf Knopfdruck statt von selbst, weil die Punkte der Routen dafür an den Höhendienst gehen.
- Verlauf, Name und Zuordnung bleiben. Punkte alle 50 m kommen dazu, die geschätzte Dauer ändert sich mit den
  Höhenmetern. Fehlen mehr als 10 % der Höhen, bleibt die Route unverändert.
- Gekürzte Schlafnächte werden nicht neu eingelesen (Entscheidung des Nutzers).

## 2026-12-22 – Hinweis auf alte Sicherung, GPX im Routenplaner

- **Sicherung:** „Heute“ zeigt einen Hinweis, wenn die tägliche Sicherung seit 7 Tagen ausbleibt, die letzte von Hand 30
  Tage her ist oder es nach 14 Tagen noch keine gibt (`BackupReminder`). „In zwei Wochen erinnern“ blendet ihn so lange
  aus. Von Hand zählt eine Sicherung erst, wenn das Teilen nicht abgebrochen wurde.
- **GPX:** „GPX-Datei laden“ unter „Routen“ übernimmt GPX oder ZIP als frei geplante Route; die Sportart wählt man dabei.
  Fehlende Höhen kommen aus dem Geländemodell, ohne Netz bleibt die Route ohne Höhenmeter. Dateien über „Öffnen in“
  gehen weiter an AIronQuads.

## 2026-12-22 – Kontrast der Textknöpfe in der Navigationsleiste

- **Anlass:** Aufgabe vom 22.12.2026. „Sichern“, „Fertig“ und „Abbrechen“ stehen ohne Glas auf den Lichtflecken des
  Hintergrunds. Der Akzent erreichte dort im ungünstigsten Fall nur 4,1 : 1 (hell) bzw. 3,7 : 1 (dunkel) statt 4,5 : 1.
- **Lösung:** eine Stelle im Theme. Textknöpfe, Symbolknöpfe und die Navigationsleiste nutzen in „Schlicht“ den Ton für
  Text auf getönten Flächen (`onPrimaryContainer`: hell #00509E, dunkel #409CFF, mindestens 4,7 : 1). Der Akzent selbst
  bleibt; „Athletisch“ und „Ausdauer“ genügen schon (5,2 : 1 und 6,1 : 1).
- **Folge:** Der Workout-Editor von AIronQuads braucht seinen getönten „Sichern“-Knopf nicht mehr und nutzt wieder den
  einfachen Textknopf (ersetzt „Speichern-Knopf tonal“ vom 14.12.2026).
- **Test:** `test/a11y/app_bar_contrast_test.dart`.

## 2026-12-22 – Nachträglich ändern: Gym-Einheit, Notiz, eigene Lebensmittel

- **Gym-Einheit berichtigen** (Stift in der gespeicherten Einheit): Beginn, Dauer, Gewicht, Wiederholungen, Sätze und
  Übungen (`GymSessionEdit`). Bestleistungen und Progression rechnen danach mit den neuen Werten. Health und Garmin
  behalten den früheren Stand; für Garmin gibt es dort „Sätze erneut übertragen“.
- **Notiz je Aktivität** in den Einstellungen des Benutzers (`coach.activityNotes`), also in der Sicherung. Sie geht weder
  an Freunde noch an die KI.
- **Eigene Lebensmittel** (Ich › Ernährung): ändern, umbenennen, löschen. Eingetragene Mahlzeiten bleiben unverändert.
  Gibt es den neuen Namen schon, gilt der neue Stand und die Nutzung zählt zusammen.

## 2026-12-22 – Kilometer für Schuhe und Radteile, Rad-Leistungskurve

- **Schuhe & Räder** (Verlauf): je Schuh, Rad und Teil Kilometer seit dem Einsatz plus die vorher gefahrenen, mit eigener
  Wechselgrenze (`GearLibrary`, Einstellung `coach.gear`). Aktivitäten zählen für das Standard-Material ihrer Sportart,
  eine andere Zuordnung geht in der Aktivität. Kilometer werden aus den Aktivitäten gerechnet und nicht gespeichert:
  Löschen oder Nachtragen stimmt dadurch immer. Grenzen sind Vorschläge und änderbar. Reifen und Bremsbeläge zählen auf
  dem Trainer nicht mit. „Heute“ weist erst hin, wenn der Wechsel fällig ist.
- **Leistungskurve** (Verlauf): beste Watt über 5 s bis 60 min, sechs Wochen gegen ein halbes Jahr (`PowerCurve`). Die
  Bestwerte stehen im Aktivitätsbericht (`powerBests`). Ältere Berichte werden aus geladenen Dateien nachgerechnet,
  fehlende Dateien nur auf Knopfdruck von Garmin geholt (höchstens 15 je Durchgang). Pausen zählen als 0 W.

## 2026-12-22 – Gewohnheiten, Monats- und Jahresrückblick

- **Gewohnheiten** (Verlauf): Vorschläge und eigene, je Tag Ja oder Nein, bis 13 Tage zurück (`HabitLog`, Einstellung
  `coach.habits`). Offene Fragen zählen nicht als Nein. „Heute“ erinnert nur, solange Fragen von gestern offen sind.
  Verglichen wird die Nacht danach (Erholung, HRV, Ruhepuls, Schlaf) im letzten halben Jahr, ab je 7 Tagen mit und ohne.
  Als klar gilt ein Unterschied ab Welch-t 2,6; strenger als üblich, weil je Gewohnheit vier Werte verglichen werden. Die
  App nennt es einen Zusammenhang, keinen Beweis. Die Antworten gehen weder an die KI noch an Freunde.
- **Rückblick** (Verlauf): Monat oder Jahr mit den Summen des Wochenberichts, bewegtem Gewicht, aktiven Tagen, längster
  Serie und weitester Einheit (`PeriodReview`). Ein laufender Zeitraum wird mit demselben Abschnitt davor verglichen.
- **Wochenbericht:** Bei sehr großer Schrift fehlten Zeilen, weil der Wert keinen Platz hatte; er rutscht jetzt darunter
  (`ComparedRow`).

## 2026-12-23 – AIronQuads: Mehr Wahl beim Fahren

- **Strecke weiterfahren:** AIronQuads merkt sich je Strecke, wo die letzte Fahrt aufgehört hat (`RouteProgress`, höchstens
  fünf, `trainer.routeProgress`). Erst ab 500 m gefahren und mit mindestens 500 m Rest, damit kurzes Ausprobieren den Stand
  nicht überschreibt. Beim Rundkurs zählt eine volle Runde. Gespeichert schon während der Fahrt, nur auf dem Telefon wie
  die Strecken selbst.
- **ERG oder Simulation:** während der Fahrt umschaltbar, außer im FTP-Test. Hat die Fahrt kein eigenes Ziel, hält ERG die
  mittleren Watt der letzten 10 Sekunden (auf 5 W gerundet, unter 50 W: 120 W).
- **Leistungsband:** fünf Minuten in 5-Sekunden-Balken, sieben Zonen nach Anteil der FTP. Die Farben unterscheiden Zonen,
  sie bewerten nicht. Es steht unter den Bedienknöpfen, damit Schalten und Pause ohne Scrollen erreichbar bleiben, und im
  Vollbild über den Werten.
- **Nach dem Workout:** Auf einer Strecke geht es jetzt von selbst in der Simulation weiter bis zum Ziel. Bisher endete die
  Fahrt mit dem Workout; das bleibt als Schalter „Nach dem Workout weiterfahren“ (`trainer.afterWorkout`, Standard an).
- **Geschätzte Zeit:** bei 75 % der FTP mit der Fahrphysik der Fahrt, ohne FTP mit 200 W. In Listen aus Länge und
  Höhenmetern (Anstiege mit 5 % angenommen), in der Vorschau aus dem Höhenprofil; gerundet auf 5 Minuten.
- **FTP nur für diese Fahrt:** bleibt im Speicher und endet mit der Fahrt oder beim Verlassen von AIronQuads. Aufzeichnung
  und Belastung rechnen weiter mit der FTP aus dem Profil, sonst wären Fahrten nicht vergleichbar.

## 2026-12-23 – AIronQuads: Workout-Bibliothek, Vorschlag, Teilen

- **Bibliothek:** 22 selbst zusammengestellte Workouts in % der FTP, je leicht, mittel oder hart. Sie stehen im Code, nicht
  im Speicher; erst „Speichern“ legt eines unter „Eigene Workouts“ ab.
- **Vorschlag für heute:** Regeln, keine KI (`WorkoutAdvisor`). Erholung nötig → höchstens 45 min locker; eingeschränkt, heute
  schon trainiert oder gestern hart → leicht; vorgestern hart oder keine Werte zur Erholung → mittel; sonst hart. Steht eine
  Rad-Einheit im Plan, gilt der Plan, außer die Ampel ist nicht grün. Im Saisonplan zählt die Einheit der Woche, bis in
  der Woche gefahren wurde. Krafttraining zählt nicht als harte Einheit (wie im Wochenbericht). Wer krank gemeldet ist,
  bekommt keinen Vorschlag.
- **`.erg` und `.mrc`:** Nennt eine `.erg`-Datei die FTP, werden die Watt zu Prozent, sonst bleiben feste Watt. Gleiche
  Folgen von Abschnitten werden zu Wiederholungen, damit sich das Workout bearbeiten lässt.
- **Teilen nur mit Freunden,** nicht wie Strecken mit allen, und nur, was ausdrücklich geteilt wird. Der Worker bekommt
  Name und Abschnitte, keine FTP. Änderungen gehen beim Sichern mit. Klappt das Beenden beim Löschen nicht, steht das
  Workout unter „Von Freunden“ als „von dir“; dort lässt es sich speichern und das Teilen erneut beenden.

## 2026-12-23 – AIronQuads: eigener Wattmesser und Trittfrequenzsensor

- **Vorrang:** Watt vom eigenen Wattmesser, sonst vom Trainer. Trittfrequenz vom eigenen Sensor, sonst vom Wattmesser, sonst
  vom Trainer. Kommt 3 s nichts oder bricht die Verbindung ab, gelten sofort wieder die Werte des Trainers; die Fahrt
  läuft ohne Lücke weiter, und die App verbindet den Sensor im Hintergrund neu.
- **ERG regelt weiter der Trainer** nach seiner eigenen Messung. Ein Angleichen an den Wattmesser gibt es nicht; die
  angezeigten Watt können deshalb vom Ziel abweichen. Das steht unter „Eigene Sensoren“.
- **Trainer bleibt Trainer,** auch wenn er seine Watt zusätzlich wie ein Wattmesser sendet.
- Ein fehlender Sensor zeigt keinen Fehler (er schläft, bis sich die Kurbel dreht), nur seinen Stand unter „Geräte“.
- Am echten Sensor noch nicht geprüft; die Tests bilden die Meldungen nach dem Bluetooth-Standard nach.

## 2026-12-23 – AIronQuads: Workouts als Text und aus `.fit`, Zeit im Rennkatalog

- **Als Text schreiben** (`WorkoutText`): eine Zeile je Abschnitt, Wiederholungen mit „3x“, sofort mit Vorschau. Fester
  Parser, keine KI. Was er nicht versteht, meldet er mit der Zeile, und „Weiter“ bleibt gesperrt; nichts wird geraten.
  „Zone 2“ ist wie überall in AIronQuads die Pulszone. Enge Spannen („88-93 %“) meinen die Mitte, weite eine Rampe;
  Aufwärmen steigt, Ausklang fällt.
- **`.fit`** (`FitWorkoutReader`): Workouts aus Garmin Connect, TrainingPeaks oder intervals.icu, mit Wiederholungen,
  Watt, % der FTP, Leistungs- und Pulszonen und Trittfrequenz. Was im ERG nicht geht (Rundentaste, Strecke statt Zeit,
  Abschnitt ohne Ziel), bekommt einen festen Ersatz mit Hinweis. `.fit` geht nur über „Workout-Datei importieren“: Die App
  meldet sich bei iOS und Android nicht für `.fit` an, weil das meist aufgezeichnete Aktivitäten sind.
- **Fahrzeit im Rennkatalog:** wie in „Strecken“ bei gespeicherten und geteilten Rennen.
- **Doppelte Arbeit:** Weiterfahren, Fahrzeit, FTP je Fahrt und Leistungsverlauf entstanden am selben Tag zweimal. Es gilt
  die Fassung aus #278; die zweite steht nur noch im Git-Verlauf.

## 2026-12-23 – Gym: Vorschau vor dem Start, Übungen ordnen

Rückmeldung des Nutzers; weicht von der Swift-App ab.

- **Vorschau:** Ein Trainingsplan (Liste, Leiste unter „Nächste Einheit“, „Andere Einheit wählen“) startet beim Antippen nicht
  mehr, sondern zeigt Übungen, Sätze und Startwerte. Verschieben, Verbinden und Entfernen gelten dort nur für heute. Die
  Uhr läuft ab „Training starten“. Ausdrückliche Startknöpfe, „Freies Training“, Schnellaktion, Widget und Link starten
  weiter direkt.
- **Laufende Einheit:** Ein Start aus den Trainingsplänen ersetzte sie bisher stillschweigend; mit erledigten Sätzen kommt
  jetzt eine Rückfrage.
- **„Mehr › Übungen ordnen …“** gilt für die ganze Einheit: Reihenfolge, Supersätze, Übung entfernen (mit „Rückgängig“).
- **Menü der Übung** enthält nur noch, was diese Übung betrifft. Doppeltes entfällt: „Satz hinzufügen“ in der Liste und
  „Überspringen“ auf der Fokus-Karte stehen schon daneben. „Auf der Fokus-Karte zeigen“ ist jetzt Tippen auf den Namen.

## 2026-12-23 – AIronQuads: Querformat auf Tablets, zu Freunden springen

- **Anlass:** Wunsch vom 23.12.2026 nach dem Vergleich mit tunacycling.
- **iPad:** Die App läuft dort jetzt als iPad-App (`TARGETED_DEVICE_FAMILY` 1,2) statt als vergrößerte iPhone-App und dreht
  sich in alle Richtungen. Telefone bleiben im Hochformat. Android-Tablets (kürzere Seite ab 600 dp) dürfen sich ebenso
  drehen; das Manifest bleibt hochkant, die App gibt die Drehung beim Start frei.
- **Anordnung:** Alle Seiten sind für Telefonbreite gebaut und stehen auf breiten Fenstern als Spalte von 840 Punkten in der
  Mitte (`WideLayout`). Nur die Fahrt nutzt die ganze Breite: links Karte bzw. Workout, rechts Werte und Bedienung; im
  Vollbild links alle Werte, unten Leistungsband und Höhenprofil.
- **Teilen auf dem iPad:** Das Menü braucht dort eine Ausgangsstelle, sonst öffnet es sich nicht (`shareOrigin`).
- **Zum Freund springen:** im Squad auf einer Strecke, ab 100 m Abstand, vor oder zurück, mit Nachfrage. Nicht zu Freunden im
  Ziel und nicht ans eigene Ziel, denn das würde die Fahrt beenden.
- **Was zählt:** Kilometer und Höhenmeter nur selbst gefahren. Bestzeiten, Anstiege, Ghost und der Abstand zum Rennplan
  entfallen nach einem Sprung. Die Rangliste im Squad ordnet weiter nach der Stelle auf der Strecke; andere sehen nicht, dass
  jemand gesprungen ist (dafür müsste der Worker es weitergeben).

## 2026-12-23 – 3D-Animation zu jeder Gym-Übung

- **Eigener Zeichner statt WebView oder fertiger Videos:** Die Figur entsteht aus Gelenkwinkeln, einem Netz und Dreiecken
  auf der Flutter-Leinwand. Das läuft ohne Netz und ohne Ladezeit, braucht keine Modelldateien oder Lizenzen, passt zu hell
  und dunkel, ergibt auch die Vorschaubilder in Listen und lässt sich testen. three.js bleibt den Karten vorbehalten.
- **Ein Ablauf je Übung** (`ExerciseMotions.table`). Tests prüfen, dass keine Übung der Bibliothek fehlt, Hände und Füße ihr
  Ziel erreichen, nichts im Boden steckt und die Bewegung nicht springt.
- **Eigene Übungen** zeigen die ähnlichste Bewegung (erst nach dem Namen, dann nach Muskel und Gerät) mit dem Hinweis
  „Ähnliche Bewegung: …“. Ohne Muskelgruppe („Andere“) gibt es keine Animation, statt eine falsche zu zeigen.
- **Akku:** Im Detail laufen zehn, in der laufenden Einheit drei Wiederholungen, danach bleibt ein Standbild mit Abspielknopf.
  Bei „Bewegung reduzieren“ startet die Animation nur auf Knopfdruck.
- **Laufende Einheit:** Die Animation steht über der Eingabe, auf kleinen Geräten und bei großer Schrift darunter.
- Maschinen sind vereinfacht: Hebelarme fahren aus, statt einer echten Mechanik zu folgen. Einarmige und einbeinige Übungen
  zeigen die rechte Seite.

## 2026-12-23 – Mobility-Übungen in 3D statt als Strichfigur

- Alle 20 Übungen laufen mit derselben 3D-Figur wie die Gym-Übungen (`MobilityMotions`, `ExerciseFigure`): drehbar,
  anhaltbar, mit Wand, Matte, Türrahmen oder Bank. Sie ersetzt die Strichfigur vom 29.11.2026 (`DrillMotion`,
  `DrillFigure`); Hinweise wie „Ansicht von oben“ entfallen, weil sich die Figur drehen lässt.
- **Grün statt Rot:** Bei Mobility zeigt die Farbe, wo es dehnt oder beweglich wird, nicht die Kraftarbeit.
- Dehnungen gehen langsam in die Endstellung und halten sie. Einseitige Übungen zeigen die rechte Seite.

## 2026-12-23 – Aus der Woche direkt in die Einheit

- **Startknopf in der Zeile** bei offenen Kraft- und Rad-Einheiten der laufenden Woche; Tippen auf die Zeile zeigt weiter die
  Einheit im Detail. Dort steht der Knopf in jeder Woche und auch bei erledigten Einheiten.
- **Kraft** öffnet die Vorschau vor dem Start (läuft die Einheit schon, wird sie fortgesetzt), **Rad** die Workout-Vorschau
  in AIronQuads. Nichts startet ohne eigenen Knopfdruck. Beim FTP-Test öffnet sich nur AIronQuads.
- **Zweite Rad-Einheit:** Das Workout steht nur im Text („optional: Z04 locker“) und wird über sein Kürzel gefunden. Ausfahrten
  im Freien haben keinen Knopf.
- **Laufen und Schwimmen** begleitet die App nicht selbst; dort bleibt „An Uhr senden“.
- **Eigener Wochenplan** (ohne Saison): Er nennt keine Workouts, darum führt der Knopf auf der Seite der Einheit nur zu Gym bzw.
  AIronQuads.

## 2026-12-23 – Fokus-Karte ohne Scrollen, Puls in der Einheit nur auf Wunsch

- **Rückmeldung vom Gerät:** Die 3D-Animation schob Gewicht und Wiederholungen aus dem Bild. Jetzt passt das Wesentliche
  (Übung, Satz, Gewicht, Wiederholungen, „Satz erledigt“, Pause) immer in den sichtbaren Bereich; die Animation bekommt
  nur den übrigen Platz. Reicht er nicht, steht sie darunter, in der Pause auch die Übungsleiste. „Zuletzt“, Notizen,
  Aufwärmen und „Danach“ folgen beim Scrollen.
- Auf kurzen Bildschirmen (unter 740 pt) beginnt das Pausenfeld klein, bis man es selbst umstellt.
- Hohe Geräte (Kabelturm) enden am Rand der Animation, statt in den Text darüber zu ragen.
- **Puls (`GymSettings.usesHeartRate`) ist standardmäßig aus**, auch wenn ein Sender gekoppelt ist: keine Verbindung,
  keine Leiste, keine Aufzeichnung. Einschalten und Sender verbinden unter Gym › „Puls in der Einheit“. Wer „Pause endet,
  wenn der Puls gesunken ist“ schon nutzt, behält den Puls. AIronQuads und die HRV-Messung sind davon unabhängig.

## 2026-12-23 – Pulssender: Garmin-Uhren in der Suche finden

- **Anlass:** Rückmeldung vom 23.12.2026: Trotz „Herzfrequenz übertragen“ an den Uhren findet die Suche sie nicht.
- **Lücken im Code (am Gerät noch nicht nachgestellt):** Gesucht wurde nur nach neuen Meldungen, die den Dienst „Heart
  Rate“ nennen. Eine Uhr, die schon mit dem Telefon verbunden ist (Garmin Connect), kann darin fehlen; eine Uhr, deren
  Meldung den Dienst nicht nennt, wurde ohne Hinweis weggefiltert.
- **Lösung:** Die Suche fragt zusätzlich das System nach verbundenen Geräten (`connectedSensors`) und nimmt Meldungen
  mit Garmins Herstellerkennung an, wenn der Name zu einer Uhr passt. Uhren ohne Pulsdienst stehen mit Hinweis in der
  Liste. Verbindet die App, ohne dass das Gerät Puls anbietet, steht sofort „Das Gerät sendet keinen Puls“ da; solange
  eine Ansicht den Puls braucht, versucht sie es weiter und übernimmt ihn, sobald die Übertragung läuft.
- **Geräte des Nutzers:** Forerunner 265 und Garmin Cirqa. Das Cirqa meldet beim Übertragen laut einem Nutzerbericht
  (Kommentar bei dcrainmaker.com, von Garmin nicht bestätigt) nur Garmins Dienst FE1F statt „Heart Rate“. Darum nimmt
  die Suche auch FE1F an und schließt bekannte andere Garmin-Geräte (Edge, Index …) am Namen aus. Ob Puls kommt, zeigt
  sich erst beim Verbinden.
- **Android:** verbundene Geräte ohne Dienstfilter, weil die Bibliothek dafür den Hauptthread blockieren würde.
- **Grenze:** Uhren, die nur über ANT+ übertragen, kann kein Telefon ohne ANT+ empfangen; der Hinweis sagt das.
- **Abweichung von Swift:** keine Vorlage in Coach-App.

## 2026-12-23 – Workouts auf der Uhr schalten von selbst weiter

- **Anlass:** Wunsch vom 23.12.2026: Beim Aufwärmen musste oft eine Taste gedrückt werden, damit das Workout weitergeht.
- **Ursache:** Nennt der Plantext keine Dauer („4×2 km @ 4:55, 90 s Trab“), endeten Einlaufen und Auslaufen, teils auch
  die Pausen, mit der Runden-Taste – so auch in der Swift-App.
- **Lösung:** Ohne Angabe gelten feste Zeiten: Einlaufen 15 min und Auslaufen 10 min (wie in der Anleitung zur
  Einheit), Rad 10 und 5 min (wie in den Zwift-Workouts), Pausen so lang wie die Belastung (1–3 min), nach Strecken bis
  400 m 1 min, sonst 2 min. Erholung im CSS-Test 10 min. Früher weiter geht es jederzeit mit der Runden-Taste.
- **Lauftest:** Die letzten 20 min sind ein eigener Schritt; bisher riet die Anleitung zur Runden-Taste, die im Workout
  den Test beendet hätte.
- **Schwimmen im adaptiven Plan:** Pausen am Rand als `fixed.rest` wie im Saisonplan.
- **Bleibt offen:** Einheiten ohne lesbare Dauer oder Strecke (Wettkampf, „nach Gefühl“) sind ein einziger Schritt.
- **Schon Übertragenes:** Der Abgleich erkennt den geänderten Inhalt und ersetzt die Workouts der nächsten Tage; von
  Hand gesendete Workouts sendet man bei Bedarf neu.
- **Abweichung von Swift:** dort Runden-Taste.

## 2026-12-23 – Ernährung: Menge am Eintrag, Tagebuch als eine Karte

- **Anlass:** Wunsch vom 23.12.2026: bei einer Mahlzeit wählen, wie viel gegessen wurde (½, ¾, 1½ bei Nachschlag);
  dazu die Rückmeldung, dass der Ernährungsteil insgesamt noch nicht gut funktioniert.
- **Gegessene Menge:** ¼, ½, ¾, 1, 1½, 2 und ein Regler (5–200 %) – am Eintrag im Tagebuch (Knopf „1 ×“) und oben im
  Editor, für jede Mahlzeit. Gerechnet wird immer von der ganzen Portion aus. „Menge für alle“ entfällt: Es rechnete bei
  jedem Tippen auf die schon geänderte Menge.
- **Tagebuch:** eine Karte mit allen Mahlzeiten und je einem „+“, das die Mahlzeit gleich vorwählt; sie steht im
  Standard direkt unter dem Wasser (eigene Reihenfolgen bleiben). Ernährungsziel, Tagesziel und Makroziele liegen hinter
  einer Zeile „Ziel“. Wochenstreifen mit Punkt an Tagen mit Einträgen und „Heute“.
- **Behobene Fehler:**
  - Löschen, Verschieben und Mengenänderung hatten kein „Rückgängig“.
  - Ein falsch eingetragenes Wasser ließ sich nach fünf Sekunden nicht mehr löschen.
  - Gewählte Lebensmittel gingen beim Wechsel zu „Scannen“ oder „KI“ verloren; sie werden jetzt vorher eingetragen.
    Schließen und „Abbrechen“ fragen nach, wenn etwas verloren ginge.
  - Nach einer halben Portion schlug die App künftig die Hälfte vor und schleppte den alten Anteil mit.
  - Antippen in der Suche zeigte eine andere Menge als die Zeile; ein leeres Mengenfeld trug die alte Menge ein.
  - Mengen im Editor änderten auch das Rezept im Wochenplan (`MealDraft` arbeitet jetzt mit Kopien).
  - Ein Rezept aus einer halb gegessenen Mahlzeit übernahm nur die halben Zutaten.
  - „+“ beim Abendessen galt nicht für „Schnell wieder eintragen“ und eigene Rezepte.
  - „Wie gestern“ blieb nach dem Eintragen stehen; „Woche“ hieß auch bei älteren Wochen „Diese Woche“.
- **Abweichung von Swift:** Aufbau des Tagebuchs, Mengenauswahl und „Rückgängig“ gibt es dort so nicht. Datenformate
  sind unverändert (`plannedGrams` gab es schon).

## 2026-12-23 – Erfassen: ein Korb für Suche, Scan und ganze Mahlzeiten

- **Anlass:** Wunsch vom 23.12.2026, den Ernährungsteil mit den führenden Apps zu vergleichen. Schnelle Apps zeigen
  Treffer schon beim Tippen, haben den Verlauf griffbereit und bieten Portionen statt nur Gramm. Das gab es bereits;
  es blieben drei Lücken.
- **Scannen:** Der Barcode führt nicht mehr aus der Suche heraus in einen eigenen Eintrag. Das Produkt landet im
  selben Korb, „Hinzufügen und weiter scannen“ nimmt gleich das nächste. Unbekannte Codes gehen wie bisher zum Anlegen.
- **Ganze Mahlzeiten:** Favoriten, eigene Rezepte und frühere Mahlzeiten stehen in der Suche (bisher nur unter „KI“).
  „+“ legt alle Lebensmittel daraus in den Korb, dort einzeln änderbar; der Name der Mahlzeit bleibt. Rezepte
  verringern auch auf diesem Weg ihren Vorrat, „Rückgängig“ stellt ihn wieder her.
- **Tippfehler:** Ohne Treffer sucht die App nach dem ähnlichsten bekannten Wort und sagt das dazu.
- **Reihenfolge:** Beginnt der Name einer Mahlzeit mit der Eingabe, steht sie oben; sonst zuerst vier Lebensmittel.
- **Bewusst offen:** Fotos (KI) werden weiter ein eigener Eintrag, und einen ganzen Tag kopieren geht noch nicht.
- **Abweichung von Swift:** dort gibt es keinen Korb.

## 2026-12-23 – Alle Mitteilungen an einem Ort, jede einzeln schaltbar

- **Anlass:** Wunsch vom 23.12.2026. Die Schalter standen auf fünf Seiten; „Pause vorbei“, Event in AIronQuads,
  „Abseits der Route“, „Ziel erreicht“, „Mahlzeit nachgetragen“ und „Wochenanalyse ist da“ hatten keinen eigenen.
- **Lösung:** Seite *Ich › Mitteilungen* (`NotificationSettingsScreen`) mit einem Schalter je Mitteilung, den Uhrzeiten,
  den Live-Aktivitäten und einem Hinweis, wenn Mitteilungen im System aus sind. Der Abschnitt „Erinnerungen“ unter
  „Allgemein“ entfällt. Schalter beim Thema (Ernährung, Schwimmen, Schlaf-Coach, Sperrbildschirm) bleiben; es ist
  dieselbe Einstellung.
- **Speicher:** sechs neue Felder in `ReminderSettings`, Standard an. Wer nichts ändert, bekommt dieselben Mitteilungen
  wie bisher; ältere Sicherungen bleiben lesbar.
- **Sofort wirksam:** Bisher plante die App erst beim nächsten Öffnen neu, eine abgeschaltete Mitteilung konnte also noch
  kommen. Jetzt plant `RootShell` nach jeder Änderung neu, gleich auf welcher Seite.
- **Schlafenszeit:** wird mit den übrigen Erinnerungen aus den letzten Nächten berechnet (`BedtimeReminder` in
  `services/reminders`), nicht mehr nur beim Öffnen des Schlaf-Coaches.
- **Nicht abschaltbar:** die laufende Android-Mitteilung, solange die App im Hintergrund Puls oder Standort liest
  (Vorgabe des Systems). Der Wecker ist keine Mitteilung und bleibt im Morgenbericht.
- **Abweichung von Swift:** dort verteilt und ohne die sechs neuen Schalter.

## 2026-12-23 – Gym: 105 neue Übungen, bessere Suche, Bestwerte und „Zuletzt“ je Satz

- **Anlass:** Rückmeldung vom 23.12.2026: Der Gym-Teil hat Verbesserungspotenzial, auch in der Bedienung; Vergleich mit
  anderen Apps, Übungen auf Lücken prüfen.
- **Vergleich (Angaben der Anbieter):** Üblich sind der Wert vom letzten Mal an jedem Satz, ein Hinweis auf Bestwerte
  schon beim Abhaken, Suche mit Filter nach Muskel und Gerät und Pläne aus einer beendeten Einheit. Das fehlte.
- **Übungen:** 372 → 477, jede mit Anleitung, beanspruchten Muskeln, 3D-Animation und Garmin-Kategorie. Ergänzt sind vor
  allem Beine, Rumpf, Schultern sowie Varianten mit Band, Kabelzug, Maschine und eigenem Körpergewicht.
- **Suche:** findet englische Namen und Abkürzungen („bench press“, „RDL“), Wörter in beliebiger Reihenfolge und
  Umlaute auch ausgeschrieben; beste Treffer zuerst, eigene Übungen bei Gleichstand vorn. „Rücken“ meint die
  Muskelgruppe und trifft „Bankdrücken“ nicht mehr. Die weiteren Namen stehen in `exercise_synonyms.dart`.
- **Auswahl und Bibliothek:** gleiche Liste (`ExerciseBrowser`) mit Filtern, „Zuletzt trainiert“ und eigenen Übungen; in
  der Einheit lassen sich mehrere Übungen auf einmal hinzufügen. Findet der Gerätefilter nichts, zeigt ein Tipp die
  Treffer ohne Filter.
- **Einheit:** Die Liste hat Spalten „Satz, Zuletzt, kg, Wdh.“; Tippen auf „Zuletzt“ übernimmt die Werte. Verglichen wird
  der n-te Arbeitssatz mit dem n-ten, Aufwärmsätze nie. Die Fokus-Karte nennt den Wert über der Eingabe.
- **Bestwert:** Höchstgewicht, geschätztes 1RM, Wiederholungen oder Zeit, sofort beim Abhaken. Beim ersten Training einer
  Übung gibt es keinen Hinweis, sonst wäre jeder Satz ein Rekord.
- **Folgende Sätze:** Der Ziffernblock übernimmt Werte auf Wunsch für alle folgenden offenen Sätze. Vorgabe bleibt „nur
  dieser Satz“; weitergegeben werden nur geänderte Werte.
- **Einheit wiederverwenden:** „Erneut trainieren“ und „Als Trainingsplan speichern“ in der gespeicherten Einheit, nach
  einem freien Training auch im Abschluss.
- **Eigene Übungen:** ändern und löschen. Die Kennung bleibt beim Umbenennen, damit der Verlauf erhalten bleibt; Löschen
  entfernt die Übung auch aus Trainingsplänen, gespeicherte Einheiten bleiben.
- **Abweichung von Swift:** dort nichts davon.

## 2026-12-23 – Garmin-Kalender: vier Wochen im Voraus, Verpasstes bis Sonntag abrufbar

- **Anlass:** Wunsch vom 23.12.2026: Trainings sollen automatisch ein paar Wochen im Voraus an die Uhr gehen, am
  geplanten Tag im Kalender stehen und die ganze Kalenderwoche abrufbar bleiben.
- **Zeitraum:** laufende und nächste drei Kalenderwochen, immer bis Sonntag (`SeasonTransfer.garminWeeks`), statt 14
  Tagen. Gilt für den Saisonplan und den automatischen Abgleich des Ausdauerplans. Zwift bleibt bei 14 Tagen.
- **Ganze Woche:** Eine offene Schwimm- oder Qualitätseinheit fiel nach ihrem letzten passenden Tag (Do bzw. Fr) weg.
  Jetzt rückt sie mit jedem Abruf auf heute, bis Sonntag (`SeasonTransfer.garminDay`). Vorher lässt sie sich aus dem
  Kalender der Uhr öffnen. In einer Woche mit Marathon oder Hauptrennen rückt nichts auf den Wettkampftag oder dahinter.
- **Grenze:** Verschoben wird beim Abruf (App geöffnet oder Hintergrundabruf), auf die Uhr kommt es mit deren
  Synchronisierung. Im Ausdauerplan entscheidet weiter die Anpassung des Plans über Verpasstes.

## 2026-12-23 – Ernährung: Tag kopieren, Foto im Korb, eine Suche, Haushaltsmaße

- **Anlass:** Auftrag vom 23.12.2026, das zu übernehmen, was andere Ernährungs-Apps besser können. Erledigt den Punkt
  „Bewusst offen“ aus der Entscheidung davor.
- **Ganzen Tag kopieren:** in der Karte „Mahlzeiten“, vom gewählten Tag aus in beide Richtungen („Anderen Tag hierher“,
  „Diesen Tag nach heute“). Uhrzeit, Mahlzeit und gegessene Menge bleiben; vorhandene Einträge bleiben stehen, ein
  „Rückgängig“ nimmt alles zurück. Wasser und Verpflegung im Training sind zunächst abgewählt, weil sie zu jenem Tag
  gehören; Platzhalter des Fuel Planners werden nicht kopiert.
- **Foto und Text im selben Korb:** Das Ergebnis der KI kommt zu Suche und Scan dazu (`NutritionController.collect`),
  Schätzungen sind markiert. „Prüfen“ öffnet den ganzen Korb im Editor, mit Foto, Ergänzungen und Zeitpunkt. Schlägt
  die Auswertung fehl, bleibt das Foto wie bisher gesichert; „Erneut versuchen“ landet ebenfalls im Korb. Wird
  „Erfassen“ vorher geschlossen, öffnet das Ergebnis den Editor.
- **Eine Suche:** Die Lupe öffnet „Erfassen“ mit Tastatur. Die zweite Suche auf der Seite und die Schnellliste unter
  „KI“ entfallen; frühere Mahlzeiten stehen in „Erfassen“ schon ohne Eingabe.
- **Haushaltsmaße:** EL, TL, Scheibe, Stück, Tasse, Glas usw. nach Art des Lebensmittels (`HouseholdMeasures`), auch
  ohne Angabe beim Produkt. Es sind übliche Richtwerte. Das letzte bekannte Wort zählt („Butterkeks“ ist ein Keks);
  Gerichte und Teige bekommen keine Maße. BLS-Einträge beginnen mit dem üblichen Maß statt mit 100 g.
- **Abweichung von Swift:** dort gibt es das alles nicht. Datenformate sind unverändert.

## 2026-12-23 – Knöpfe für Sperrbildschirm, Kontrollzentrum und Aktionstaste

- **Anlass:** Wunsch vom 23.12.2026: Kurzbefehle für den Sperrbildschirm des iPhones, vor allem direkt eine Mahlzeit
  erfassen (statt Taschenlampe und Kamera unten).
- **Sieben Steuerelemente** (`ControlWidget`, iOS 18, `ios/CoachWidgets/Controls.swift`): Mahlzeit erfassen, Mahlzeit
  fotografieren, Barcode scannen, 250 ml Wasser, Training starten, AIronQuads und „Bereich öffnen“ (frei wählbar). Dazu
  das runde Widget „Kurzbefehl“ unter der Uhr.
- **Neue Ziele:** `photoMeal` und `scanFood` öffnen „Erfassen“ gleich mit Kamera bzw. Scanner (`FoodLogStart`), `indoor`
  öffnet AIronQuads. Siri („Bereich öffnen“) kennt sie auch.
- **Öffnen der App:** `OpenIntent` in App und Erweiterung (`ios/Shared/AppSection.swift`), wie Apple es für Steuerelemente
  verlangt. Der Link geht in der App direkt an `app_links` statt über `OpenURLIntent`, das für Universal Links gedacht
  ist. Quelle:
  <https://developer.apple.com/documentation/widgetkit/creating-controls-to-perform-actions-across-the-system>.
- **Wasser** wird ohne Öffnen der App vorgemerkt (Warteschlange wie beim Widget) und beim nächsten Öffnen übernommen. Ohne
  App Group meldet der Knopf einen Fehler, statt den Eintrag still zu verlieren.
- **Grenzen:** Belegen kann die Knöpfe nur die Person selbst in iOS (Anleitung unter Ich › Sperrbildschirm). Gesperrt
  verlangt iOS vor dem Öffnen Face ID.
- **Abweichung von Swift:** dort gibt es keine Steuerelemente.

## 2026-12-23 – Widgets: Plan nach Mitternacht, Wettkampf, Wochenplan, Kohlenhydrate und Fett

**Anlass:** Durchsicht aller Widgets (Wunsch vom 23.12.2026). Es fehlten der Countdown zum Wettkampf, ein Wochenplan
sowie Kohlenhydrate und Fett; nach Mitternacht stand dort nur „Neuer Tag – App öffnen“, obwohl der Plan bekannt ist.

- **Neuer Tag:** Der Stand enthält die nächsten sieben Tage (`WidgetSnapshot.upcoming`, `WidgetDay`): Einheiten samt
  Ausdauerplan, Tagesziele und Krafteinheit, gerechnet mit denselben Regeln wie am Tag selbst (`TodayFocus`,
  `DayTargets`). „Heute“, Ernährung, Mahlzeiten und Gym zeigen damit ab Mitternacht den neuen Tag. Die Tagesampel bleibt
  grau: Ohne die letzte Nacht gibt es keine Empfehlung. Erst hinter dem letzten bekannten Tag bitten die Widgets ums
  Öffnen. Unter iOS liegen sieben Mitternächte in der Zeitleiste, neu gelesen wird ab der ersten.
- **Wettkampf:** Kachel `race` und eigenes Widget (iOS klein, mittel und Sperrbildschirm; Android). Dieselbe Liste wie
  im Ausdauerplan und unter *Ich › Wettkämpfe* (`EnduranceGoals.known`), Saisonrennen also nur im Saisonplan. Das Widget
  zählt die Tage selbst; wählbar sind der nächste Wettkampf und der Hauptwettkampf.
- **Wochenplan:** eigenes Widget mit heute und den nächsten Tagen (iOS mittel vier, groß sieben Tage; Android sieben).
- **Kohlenhydrate und Fett** als Kacheln und als Anzeige im Ernährungs-Widget.
- **Bezeichnung:** Die Kachel der Aktivkalorien heißt kurz „Aktiv“ statt „Kalorien“ wie die der übrigen Kalorien.
- **Format:** Alle Felder sind optional, ältere Stände bleiben lesbar. Der Kachel-Katalog muss auf beiden Plattformen
  gleich sein; das prüft jetzt ein Test (`widget_publisher_test.dart`).
- **Heute im Widget** enthält jetzt auch die Einheiten des Ausdauerplans, wie der Reiter „Heute“.

## 2026-12-23 – Laufen und Radfahren mit dem Telefon aufzeichnen

**Anlass:** Auftrag vom 23.12.2026: Aktivitäten beim Joggen und Radfahren am Gerät selbst aufzeichnen wie in Strava oder
adidas Running, frei oder entlang einer geplanten Route, mit allen wichtigen Werten, Live-Aktivität und Ansage je Runde.
Löst die Entscheidung vom 01.12.2026 ab, keine eigene GPS-Aufzeichnung zu bauen („doppelt zur Uhr“).

- **Rechenkern** `TrackRecorder` (`coach_core/src/record`), ohne Plattform und damit prüfbar: Rauschen und Sprünge der
  Ortung zählen nicht als Strecke, Tunnel werden überbrückt, Stehen löst die automatische Pause aus (abschaltbar),
  Höhenmeter zählen erst ab 4 m am Stück. Je Sekunde entsteht ein `RideSample` wie in AIronQuads; dadurch gelten Verlauf,
  FIT-Datei, Garmin, Health, intervals.icu und die Wiederherstellung nach einem Abbruch unverändert auch hier.
- **Runden:** Laufen und Gehen je 1 km, Rad je 5 km (wählbar oder aus), dazu Runden von Hand. Die vollen Kilometer
  bleiben auch nach einer Runde von Hand volle Kilometer.
- **Ansagen** je Runde (Strecke, dazu wählbar Pace bzw. Tempo, Gesamtzeit, Durchschnitt, Puls), auf Wunsch alle
  5–30 Minuten, zur Hälfte und am Ziel, bei Pause und bei verlorenem GPS. Ein Schalter gilt auch für die Navigation.
- **Route:** dieselbe Navigation wie „Route folgen“ samt Warnung abseits der Route (Schalter unter Mitteilungen). „Route
  folgen“ ohne Aufzeichnung bleibt. Erledigt wird die Route auf Knopfdruck, verknüpft mit der Aktivität.
- **Beenden erst in der Pause**, damit ein Tippen in der Tasche nichts kostet. Die Seite lässt sich verlassen, die
  Aufzeichnung läuft weiter (Leiste über den Reitern).
- **Sperrbildschirm:** Die Live-Aktivität der Fahrt (`RideLiveState`) bekommt die optionalen Felder `symbol`, `badge` und
  `metrics`, statt einer vierten Art. Pause und Weiter per Knopf. Neues Steuerelement „Aufzeichnen“.
- **Mehrere Quellen:** Läuft die Uhr von Garmin mit, zählt sie (Puls, Belastung) und das Telefon steht daneben; vor
  WHOOP und Health zählt das Telefon. Die eigene, zu Garmin hochgeladene Datei wird nur bei fast gleichen Zahlen als
  Kopie erkannt. Neue Herkunft `recorded` („AIronLudi“), auch für Fahrten aus AIronQuads.
- **Standort** nur, solange die Seite offen ist oder die Aufzeichnung läuft; die Strecke bleibt auf dem Gerät und geht nur
  auf Knopfdruck an Garmin, Health oder intervals.icu. Hintergrundortung mit „Beim Verwenden der App“.
- **Vergleich mit Strava, adidas Running, Nike Run Club, Garmin und Apple** (Auftrag vom 23.12.2026, soweit aus deren
  Seiten und Berichten bekannt). Ergänzt:
  - **Geführte Intervalle** (`TrackWorkout`): selbst eingestellt oder aus Saison- und Ausdauerplan, mit denselben
    Schritten wie für die Uhr. Jeder Schritt ist eine Runde; die automatische Pause ist dabei aus, damit die Erholung im
    Stehen weiterzählt.
  - **Zielpace** ±10 s/km (Bereiche ±8 s) mit Ansage: frühestens nach 25 s, wenn es 12 s lang nicht passt, höchstens jede
    Minute. Aus dem Plantext nur, wenn genau eine Pace für den ganzen Schritt dasteht.
  - **Countdown** (abschaltbar), Ansicht mit großen Werten statt Karte, voraussichtliche Restzeit zu Ziel oder Routenende.
  - **Fortsetzen:** nach versehentlichem Beenden, und bis zwei Stunden nach einem Abbruch durch das System. Der Eintrag im
    Verlauf behält seine Kennung.
  - **Danach:** Name und Sportart berichtigen, Anstrengung, Notiz und Schuh; schnellste Abschnitte dieser Aktivität (mit
    Pausen gerechnet, kein Vergleich mit früheren) und bei Hügeln der Schnitt umgerechnet auf flache Strecke (Minetti
    2002).
  - **Bewusst nicht dabei:** Standort live mit anderen teilen (Eingriff in den Datenschutz und den Worker, eigene
    Entscheidung) und das Laufband (ohne GPS nicht messbar; dafür gibt es „Nachtragen“).
- **Grenzen:** Kalorien sind aus Gewicht und Tempo geschätzt. GPS, Ansagen bei gesperrtem Bildschirm und Akkuverbrauch
  lassen sich nur auf einem echten Gerät beurteilen.
- **Abweichung von Swift:** dort gibt es keine Aufzeichnung.

## 2026-12-24 – Routenplaner: Runden im Wald und am Kanal, keine Stichwege

- **Anlass:** Rückmeldung vom 24.12.2026: „Wald & Natur“ und „Am Wasser“ führten vor allem durch Straßen, einmal kurz
  am Waldrand oder an einem Teich vorbei; dazu Stichwege, 150 m hinein und denselben Weg zurück. Gewünscht: Laufen
  **im** Wald, „den Kanal hoch und runter“, nachlaufbare Strecken.
- **Ursachen (nachgestellt, Gelsenkirchen am Rhein-Herne-Kanal, 10 km):**
  1. „Wald & Natur“ zog die Punkte eines Kreises um den Start auf irgendeinen Pfad oder Park; Waldflächen kannte der
     Planer nicht. Die Anzeige zählte alles im Umkreis von 150 m um einen Pfad (50 % angezeigt, 5 % wirklich im Wald).
  2. „Am Wasser“ lief nur in eine Richtung am Ufer und quer durch die Stadt zurück. Teiche zählten mit, weil sie in OSM
     meist nicht als Teich gekennzeichnet sind.
  3. Im Laufprofil von BRouter kosten Straßen nur 10 % mehr als Wege.
  4. Wegpunkte abseits der Runde ergaben Stiche; die Bewertung zog sie nur ab.
- **Wald** (`ForestCourse`, `ForestLoop`): Overpass liefert Waldflächen (`landuse=forest`, `natural=wood`). Als Raster
  (50 m) mit Waldtiefe (Anteil Wald in 200 m Umkreis), damit Baumstreifen an Autobahnen nicht als Wald gelten. Gesucht
  wird die Schleife (Kreis oder Ellipse) mit dem größten Waldanteil einschließlich Hin- und Rückweg; hinein und hinaus
  an verschiedenen Stellen.
- **Wasser** (`WaterLoop`): am Ufer hin und am anderen Ufer zurück; ohne Weg oder Brücke dort am selben Ufer. Einen See
  passender Größe umrundet die Strecke. Seen zählen ab 1200 m Uferlänge. Ersetzt die Runde vom 4.12.2026.
- **Vorschläge:** Die drei Varianten und „Neu würfeln“ nehmen verschiedene Wälder, Ufer oder Richtungen. Sind beide
  Wünsche gewählt, wechseln sich Wasser und Wald ab.
- **Straßen:** `path_preference=2` für Laufen und Spazieren bei Natur-Wunsch (ohne „Asphalt“).
- **Stichwege** (`RouteSpurs`): werden aus jeder erzeugten Strecke herausgeschnitten, auch mit gegenüberliegendem Gehweg
  oder kleiner Schleife am Ende. Ausnahmen: Hundewiese als Ziel; am Ufer nur Arme bis 400 m. Frei geplante Strecken
  bleiben unverändert.
- **Anzeige:** „ca. X %“ ist jetzt der Anteil im Wald (höchstens eine Rasterzelle daneben) bzw. höchstens 100 m am Wasser.
- **Distanz:** Ziel bleibt ±2,5 %. Weil Wegpunkte auf Waldwege einrasten, genügt bei Wald- und Uferrunden nach drei
  Versuchen ±4 % (brouter.de brauchte am 24.12.2026 rund 10 s je Anfrage).
- **Messung (24.12.2026, BRouter mit aktuellen Kartendaten, Anteile unabhängig aus OSM-Flächen berechnet):**

  | Fall | vorher | jetzt |
  |---|---|---|
  | Gelsenkirchen, Wald, 10 km (nur kleine Wälder) | 5–25 % im Wald, Stiche bis 2 km | 29–33 %, keine Stiche |
  | Gelsenkirchen, Wasser, 10 km | 31–32 % am Wasser, Stiche bis 1,5 km | beste Variante 72 %, übrige 26–35 % (Hafenbecken und Flussflächen aus Relationen nicht mitgezählt; die App misst dort 37–74 %) |
  | Gelsenkirchen, Wasser, 15 km | – | 58–65 % |
  | Gelsenkirchen-Buer, Wald, 6 und 10 km | – | 52–59 % im Wald |
  | Gelsenkirchen-Buer, Gravel, 30 km, Wald | – | 40–49 % |

- **Grenzen:** Ohne Overpass gibt es weder Wald- noch Uferrunden (Hinweis wie bisher). Vereinzelt bleiben kurze Haken
  oder am Kanal längere doppelte Stücke; Distanzen wichen in den Messungen bis zu 5 %, einmal 11 % ab.
- **Werkzeug:** `packages/coach_core/tool/loop_check.dart` plant wie die App gegen echte Dienste (auch gegen einen
  eigenen BRouter) und schreibt die Strecken als JSON.

## 2026-12-24 – Routenplaner: Runden, Hin & zurück und helle Straßenkarte

- **Anlass:** Wunsch vom 24.12.2026: Für z. B. 15 km neben dem Rundweg auch mehrere Runden im Wald laufen, sofern es dort
  einen Rundweg gibt, oder zum Kanal, eine Richtung entlang und denselben Weg zurück. Beim freien Planen eine helle
  Standardkarte, auf der Straßen und Wege besser zu erkennen sind.
- **Form „Runden“** (`RouteShape.laps`, `RouteRepeater.laps`): Weg zur Schleife, zwei oder mehr gleiche Runden und
  zurück; Rundengröße und Anzahl werden zusammen gewählt, der Weg dorthin zählt mit. Schleifen kommen aus dem Wald
  (`ForestLaps`) oder um einen See (`WaterLaps`), mindestens 1,2 km (bei kurzen Strecken 30 % der Distanz), nach
  Möglichkeit höchstens sieben Runden. Gibt es keine passende Schleife, beginnen die Runden am Start, mit Hinweis.
- **Form „Hin & zurück“** (`RouteShape.outAndBack`, `RouteRepeater.outAndBack`): Der Router plant nur den Hinweg; an der
  halben Distanz wird gewendet, der Rückweg ist derselbe Weg. Die Distanz stimmt dadurch genau. Doppelte Wege sind hier
  gewollt; Stiche im Hinweg werden weiterhin entfernt.
- **Bedienung:** Fünf Formen passen nicht mehr in eine Leiste und stehen als Auswahlchips. Beide neuen Formen haben eine
  Frage „Wohin?“ (Egal oder Himmelsrichtung). Ohne gewählte Umgebung wird „Wald & Natur“ bzw. „Am Wasser“ vorbelegt.
  „Höhenmeter vorgeben“ entfällt dort. Statt „Ausgewogen“ steht „4 Runden à 3,2 km“ oder „Wende nach 7,5 km im Westen“.
- **Messung (24.12.2026, eigener BRouter, Gelsenkirchen und Buer):** Hin & zurück am Wasser 15 km: dreimal 15,0 km, 70 bis
  75 % am Wasser. Runden im Wald 10 km (Buer): 9,9 bis 10,2 km, 92 % im Wald oder Grünen. Runden 15 km (Gelsenkirchen, nur
  kleine Wälder, 3 km entfernt): 14,5 km, 56 %.
- **Grenzen:** Runden treffen die Distanz meist auf 5 %, weil eine Runde nicht beliebig groß sein kann. In kleinen Wäldern
  kann ein Stück der Runde doppelt sein.
- **Straßenkarte** (`StreetMapPainter`, `StreetTileSource`, `VectorTile`): Die App zeichnet Vektorkacheln von OpenFreeMap
  selbst, in Dart und ohne neues Paket: heller Grund, Straßen blaugrau, Wald grün, Wasser blau, Fuß- und Waldwege als
  dunkelgrüne Linien, Straßennamen. Scharf in jeder Stufe, weil über Stufe 14 dieselbe Kachel neu gezeichnet wird. Auch im
  dunklen Design hell. Gilt für Planer, „Frei planen“, Vollbild und Routendetails.
- **Verworfen:** Google-Kacheln (Schlüssel und Kosten), `vector_map_tiles` (eingestellt; der Nachfolger und die
  MapLibre-Pakete bringen nativen Code mit, ohne Mac schwer zu prüfen), basemap.de (nur Deutschland, langsam).
- **Ausweichen:** Antwortet der Dienst nicht, erscheint die bisherige Karte. Der Ebenen-Knopf wechselt jederzeit
  (`RoutePlannerSettings.classicMap`, je Benutzer). „Route folgen“, Aufzeichnen und AIronQuads behalten die bisherige
  Karte, weil Offline-Karten deren Kacheln speichern.
- **Datenschutz:** Wie bisher bei den Kartenkacheln sieht der Kartendienst den betrachteten Ausschnitt, sonst nichts.

## 2026-12-24 – Software Factory: von der Idee über Tickets zur PR

- **Anlass:** Auftrag vom 24.12.2026: ein Skill, der eine Idee ausfragt und Tickets in eine Spec schreibt, und eine
  Factory, die sie mit bis zu vier Subagenten baut, Code und UI prüfen lässt und nachbessert.
- **Feste Regeln im Skript, Urteil beim Agenten:** `factory.mjs` prüft die Spec, bestimmt die Reihenfolge, legt
  Arbeitskopien an und führt zusammen. Was als Nächstes startet, hängt damit nicht vom Sprachmodell ab.
- **Reihenfolge:** Startbar ist ein Ticket, wenn seine Abhängigkeiten erledigt sind und kein laufendes Ticket dieselben
  Dateien ändert. Die längste Kette kommt zuerst; ein freier Platz wird sofort belegt statt auf eine Welle zu warten.
- **Höchstens vier Subagenten insgesamt**, Reviewer mitgezählt: Mehr Flutter-Läufe gleichzeitig überlasten den Container.
- **Eigene Git-Worktrees** statt `isolation: worktree`: Coder und Reviewer brauchen dieselbe Arbeitskopie, und sie muss vom
  Feature-Branch abzweigen, nicht von `main`.
- **Modell:** Sonnet für alle Rollen; ein Ticket kann Opus verlangen.
- **Keine neuen Code-Kommentare** aus der Factory, abweichend von „Kommentare auf Deutsch“.
- **Gemeinsame Dokumente** (`migrationsplan.md`, `decisions.md`, `AGENTS.md`) schreibt die Factory am Ende in einem Zug,
  sonst gäbe es bei jedem Merge Konflikte.
- **Grenze:** Nach drei Runden ohne Freigabe wird ein Ticket blockiert; unabhängige Tickets laufen weiter.

## 2026-12-24 – Software Factory: Prüfung, Gegenprobe, Bilder, Kosten, Start per Issue

- **Anlass:** Der Probelauf zeigte zwei teure Fehler erst im Review: eine Rechnung, die es schon gab, und einen Test, der
  nichts prüfte. Der Nutzer hat alle sieben Verbesserungsvorschläge beauftragt.
- **Spec-Prüfung:** Ein Agent sucht vor dem Bau nach Dopplungen und Lücken. Der Vermerk im Kopf enthält einen Fingerabdruck
  des Inhalts und verfällt bei jeder Änderung; Status und Verbrauch zählen nicht dazu.
- **Gegenprobe:** `prove` lässt die neuen Tests gegen den alten Code laufen. Das findet wirkungslose Tests, aber nicht jede
  wirkungslose Prüfung innerhalb eines Tests; dafür hat der Reviewer eine Wegwerf-Kopie (`sandbox`).
- **Bilder:** Vorher und nachher entstehen im selben Container, sonst unterscheiden sich Schrift und Rundung. Sie ersetzen
  die Bilder in `docs/roast/screenshots`; die PR verweist auf die beiden Commits, es kommt kein zweiter Ablageort dazu.
- **Kosten:** Verbrauch je Ticket steht in der Spec, damit er einen Abbruch übersteht. Ein Token-Budget verhindert neue
  Tickets, bricht laufende aber nicht ab.
- **Lehren:** Regeln entstehen erst beim zweiten gleichen Fund und sind auf 15 begrenzt, damit der Auftrag kurz bleibt.
- **Start per Issue:** Cloud-Routine statt GitHub Action. So braucht das öffentliche Repo keinen KI-Schlüssel. Weil jeder
  Issues anlegen kann, zählen nur Issues und Kommentare des Eigentümers.

## 2026-12-24 – Ausgabe „store“ neben der privaten App

- **Anlass:** Der Nutzer möchte die App verkaufen und hat sich für eine getrennte Store-Fassung entschieden. Die private App
  behält alle Funktionen.
- **Lösung:** Ein Code, zwei Ausgaben über `--dart-define=EDITION=store`. Eine eigene Kopie des Codes müsste doppelt gepflegt
  werden. Ein unbekannter Wert bricht den Start ab, damit ein Tippfehler nicht die private Fassung veröffentlicht.
- **Im Store ausgeschaltet:** Garmin-Konto und Personal API, Neustart gesperrter Controller, Rennkatalog, öffentliche
  OSM-Kacheln, Angebote der Woche, eingebauter Saisonplan, mehrere Benutzer, Diagnose der Datenquellen,
  Prompt-Bibliothek, eigener Claude-Key, Update-Hinweis.
- **Sperre im Dienst, nicht nur am Knopf:** Gespeicherte Garmin- und Claude-Zugänge gelten im Store nicht, auch nicht nach
  dem Einspielen einer Sicherung. Ein Saison-Profil wird zum persönlichen und führt in den Einrichtungsassistenten.
- **Karten:** Ohne Kacheln des Workers zeigt der Store die Straßenkarte aus OpenFreeMap, ohne Netz gespeicherte Kacheln.
- **Noch nicht verkaufsfertig:** Name, Marken in Texten, neue App-IDs, Konten, Abo, Einwilligungen und bezahlte Dienste
  fehlen. Ausgeschaltete Daten wie `season-plan.json` liegen noch im Paket. Kein Workflow baut die Store-Ausgabe.

## 2026-12-24 – iPhone-Builds nur noch auf Abruf

- **Anlass:** Das Repo soll privat werden. macOS-Runner sind dann nicht mehr kostenlos. Bisher liefen nach fast jedem Merge
  ein iPhone-Build und ein Gerätetest im Simulator, zusammen etwa 26 Minuten.
- **Lösung:** Der iPhone-Build läuft nur mit Label `ios-build` und per „Run workflow“, der iOS-Gerätetest nur beim Setzen
  von `device-test` und per „Run workflow“. Android bleibt automatisch, weil Linux-Runner deutlich billiger sind.
- **Folgen:** SideStore bekommt neue Versionen erst nach „Run workflow“. Fehler, die nur iOS betreffen, fallen ohne Label
  später auf; das Label bleibt deshalb Pflicht vor Änderungen an `ios/`, Brücken, Start, Speicher und Benutzerwechsel.

## 2026-12-24 – Eigene Begriffe und Belastung 0–100 in der Store-Ausgabe

- **Anlass:** Namen wie „Body Battery“, „TSS“ oder „wie bei WHOOP“ und die Skala 0–21 gehören zu anderen Anbietern und
  sollen nicht in einer verkauften App stehen (`docs/commercialization/01`, Abschnitte 2.1 und 2.2).
- **Lösung:** `AppTerms` in `coach_core` liefert je Ausgabe den Text. Die private App behält alle Begriffe. Im Store heißt es
  Energiereserve, Punkte und Belastung 0–100. Umgerechnet wird nur bei der Anzeige; Speicher, Sicherung und Regeln bleiben
  bei 0–21, damit Daten zwischen beiden Ausgaben passen.
- **Absicherung:** `test/app/store_terms_test.dart` durchsucht alle Texte im Dart-Code nach solchen Namen.
- **Noch offen:** Texte in den nativen Widgets (Swift, Kotlin) und Kommentare im Code, Prompts im Worker, der App-Name selbst
  und die drei Ringe auf „Heute“. „Zwift Click“ bleibt als Name des Geräts.

## 2026-12-24 – Anmelden mit Apple und Google im eigenen Worker

- **Auftrag:** Store-Kunden brauchen Konten ohne Einladung, die Anmeldung soll nichts kosten. Entschieden vom Nutzer am
  24.12.2026: Der vorhandene Worker prüft die Anmeldung selbst, statt Supabase (Empfehlung in
  `commercialization/03`) einzuführen. Supabase Free pausiert nach einer Woche ohne Nutzung, Pro kostet ab 25 $ im Monat.
  Preis dafür: D1 trennt Daten nicht selbst, jede Route muss es tun und braucht Tests.
- **Ablauf:** Die App holt beim Anbieter ein ID-Token und schickt es an `POST /v1/account/sso`. Der Worker prüft
  Signatur (RS256, Schlüssel von festen Adressen), Aussteller, App-Kennung, Ablauf und Zufallszahl (`sso.ts`). Beim
  ersten Mal antwortet er `sso_new`, die App fragt nach dem Benutzernamen und schickt dasselbe Token noch einmal.
- **Gespeichert** wird nur die Kennung des Anbieters (`identities`). E-Mail und Name aus dem Token bleiben ungenutzt.
- **Standardmäßig aus:** Ohne `SSO_APPLE_AUDIENCES` bzw. `SSO_GOOGLE_AUDIENCES` gibt es weiter nur Konten mit Einladung.
  In der App zeigt nur die Store-Ausgabe die Knöpfe (`AppEdition.hasOpenSignIn`), und nur mit den Angaben des Builds
  (`SsoConfig`: `SSO_SERVER`, `SSO_APPLE`, `SSO_GOOGLE_SERVER_CLIENT_ID`, `SSO_GOOGLE_IOS_CLIENT_ID`).
- **Konten ohne Passwort:** Löschen bestätigt eine höchstens zehn Minuten alte Anmeldung beim Anbieter. Fehler dabei sind
  403, denn 401 heißt für die App „Sitzung ungültig“.
- **Kein automatisches Verknüpfen** mit bestehenden Konten, auch nicht über die E-Mail: So kann niemand ein fremdes Konto
  übernehmen.
- **Offen bis zu den neuen IDs:** Berechtigung „Sign in with Apple“ und Link-Schema für Google im Store-Build und
  Apple-Anmeldung auf Android. Der Widerruf ist gebaut, siehe „Apple-Anmeldung beim Löschen widerrufen“.

## 2026-12-25 – Harte KI-Grenzen für offene Konten

- **Grund:** Wo sich jeder anmelden kann, bezahlt sonst der Betreiber beliebig viel KI. Die weiche Grenze für Eingeladene
  (`usage.ts`: nicht atomar, bei Ausfall ohne Zählung) bleibt für sie unverändert.
- **Regeln (`quota.ts`):** je Person 20 Anfragen am Tag und 10 in der Minute, alle offenen Konten zusammen 500 am Tag
  (`AI_OPEN_DAILY_LIMIT`, `AI_OPEN_MINUTE_LIMIT`, `AI_OPEN_TOTAL_DAILY_LIMIT`; 0 = KI aus). Die Zahlen sind
  Startwerte ohne Messung und werden mit dem Abo je Tarif festgelegt.
- **Erst abbuchen, dann fragen**, mit einer SQL-Anweisung je Zähler. Ohne Datenbank läuft für offene Konten keine KI.
- Scheitert die KI, bekommt die Person die Anfrage zurück; der Gesamtdeckel zählt sie, weil auch sie kosten kann.
- **Gezählt wird nach der Kennung bei Apple oder Google** (nur als Hash, zwei Tage), nicht nach dem Konto. Offene Konten
  können keine Einladungen ausstellen, sonst ließe sich die Grenze über eingeladene Konten umgehen.
- Bezahlte Websuche und Prospekte (`offer_search`, `offer_scan`) sind für offene Konten gesperrt.

## 2026-12-25 – Abo der Store-Ausgabe: was kostenlos bleibt

- **Ein einziges Abo** (Vorschlag 7,99 € im Monat, 49,99 € im Jahr, sieben Tage Test beim Jahresabo; vom Nutzer
  bestätigt). Der Preis steht nur im Store, nie im Code.
- **Mitschreiben ist kostenlos, besser werden kostet.** Alle Grenzen stehen in `AppAccess` (`coach_core/src/app`):
  rund 130 von 477 Übungen, Animationen zu 20 Grundübungen, drei Pläne, drei eigene Übungen, drei Monate Verlauf, ein
  Steigerungsvorschlag je Einheit, ein KI-Trainingsplan zum Ausprobieren (im Abo zwei je Monat).
- Freie Übungen decken jeden Muskel an Langhantel, Kurzhantel, Maschine und Kabel ab, dazu alle fertigen
  Trainingspläne. Tests prüfen das, damit niemandem im Studio eine normale Übung fehlt.
- Im laufenden Training steht statt eines Kaufhinweises eine freie Alternative (`freeAlternative`).
- Endet das Abo, wird nichts gelöscht. Die private App hat immer alles.

## 2026-12-25 – Kaufbildschirm und Sperren im Gym der Store-Ausgabe

- **Bezahlen mit dem offiziellen Paket `in_app_purchase`** statt RevenueCat: kostenlos, kein weiterer Anbieter mit Kundendaten.
  Alles liegt hinter der Schnittstelle `AppStore`; die private App legt sie nie an (`appAccessProvider`).
- **Preise, Währung und Anspruch auf die Testphase kommen vom Store.** Wer keinen Anspruch hat, liest nichts von
  „kostenlos“. Produktkennungen: `plus_yearly`, `plus_monthly`.
- **Der Kaufbildschirm erscheint** einmal nach der Einrichtung, sonst nur beim Antippen von etwas Gesperrtem und unter
  „Ich › Abo“. Schließen geht immer. Nach dem Kauf geht es dort weiter, wo man war.
- **Ohne Netz gilt der letzte bekannte Stand.** Erst ein klares Nein des Stores beendet das Abo in der App.
- **Auf dem Gerät** entscheidet der Store, was die App freischaltet; für die KI prüft der Worker den Kauf selbst (nächster
  Abschnitt).
- **Großzügig ausgelegt:** Der fertige Startplan zählt nicht zur Grenze von drei Plänen, ein KI-Plan darf ganz übernommen
  werden, und schon trainierte Übungen bleiben samt Verlauf offen. Ältere Einheiten werden gezählt, nicht gelöscht.
- **Nicht gesperrt, aber schon als Vorteil genannt** sind bis zur nächsten Teilphase der angepasste Trainingsplan, die
  KI-Anfragen und das Indoor-Rad. Vor der Einreichung müssen Text und Sperren übereinstimmen.

## 2026-12-25 – Kollegen bekommen die private App

- **Wunsch:** Garmin und alles andere für Kollegen, dauerhaft kostenlos und per Code. Entschieden vom Nutzer am 25.12.2026:
  Sie bekommen die private App mit einer Einladung, nicht eine Freischaltung in der Store-Ausgabe.
- **Grund:** Apple verbietet versteckte Funktionen (App Review Guidelines 2.3.1) und eigene Codes, die Bezahltes
  freischalten (3.1.1). In der privaten App gibt es beides schon.
- **Später:** Mit dem Apple-Entwicklerkonto interne Tester über TestFlight statt SideStore. Für die Store-Ausgabe gibt es
  bei Bedarf die Angebotscodes der Stores.

## 2026-12-25 – Der Worker prüft Käufe selbst, KI je Tarif

- **Grund:** KI kostet Geld. Gäbe die App selbst an, ob ein Abo läuft, ließe sich das fälschen.
- **Ablauf:** Die App schickt nur die Kaufkennung (`POST /v1/account/purchase`). Der Worker fragt damit bei Apple (App Store
  Server API, danach die Testumgebung für Apples Prüfer) bzw. Google (Play Developer API) nach (`purchases.ts`).
- **Ein Abo gehört zu einem Konto.** Verlängerung und Rückerstattung merkt der Worker selbst: nach dem Ablauf stündlich,
  sonst einmal am Tag. Fällt der Store aus, gilt der letzte Stand bis zum bezahlten Ende.
- **Kostenlos:** drei KI-Mahlzeiten je Woche (dazu sechs Berichtigungen) und ein Trainingsplan. **Im Abo:** alles, bis 20 Anfragen
  am Tag, zwei Trainingspläne je Monat. Gezählt wird wie bisher nach der Kennung bei Apple oder Google.
- **Aus, solange kein Store eingerichtet ist.** Dann gelten die bisherigen Grenzen. Eingeladene und die private App
  betrifft das nie.
- **Bewusst einfach:** Abfrage statt Server-Mitteilungen der Stores; eine Rückerstattung wirkt deshalb bis zu einem Tag
  später.

## 2026-12-25 – Kurze Wege: Einheit und Essen in höchstens drei Tipps

- **Anlass:** Prüfung der ganzen App mit dem Nutzer (`/grill-me`), Spec `docs/specs/kurze-wege.md`, gebaut mit der Software
  Factory.
- **Heute startet direkt:** Jede offene Kraft-, Rad- oder Laufeinheit hat einen großen Knopf in ihre Vorschau (`TodayStart`).
  Nichts startet ohne eigenen Knopfdruck. Rad bietet drinnen und draußen an, der zuletzt gewählte Ort steht oben.
- **Bei „Pause“** heißt der Knopf „Trotzdem starten“ und tritt zurück: Die Ampel rät, sie verbietet nicht. Eine laufende
  Gym-Einheit bleibt immer hervorgehoben.
- **Laufen** startet jetzt „Aufzeichnen“ mit den Schritten der Einheit, statt nur „An Uhr senden“ anzubieten. Damit gilt „Aus
  der Woche direkt in die Einheit“ (23.12.2026) dort nicht mehr.
- **Verschieben, Auslassen, Rückgängig** liegen im Menü „…“ der Karte: Man braucht sie selten, sie standen vor dem Starten.
- **Reiter Training** zeigt zuerst Starten, dann Planen, dann Mehr. Startflächen gehen über die ganze Breite, der Rest sind
  Listen. „Kacheln statt Listenzeilen“ und „Plan-Kacheln gleich groß“ gelten hier nicht mehr.
- **AIronQuads** zeigt zuerst die geplante Einheit; Einstellungen zur Fahrt haben eine eigene Seite.
- **Häufige Mahlzeiten:** bis zu drei Vorschläge auf „Heute“, erst die von gestern, dann häufige, ein Tipp trägt ein. Platzhalter
  aus dem Plan werden nicht vorgeschlagen.
- **Meldungen unten** sind abgerundete Rechtecke statt Kapseln, damit lange Texte bei großer Schrift nicht aus der Form laufen.
- **Trainingszeit im Gym-Fokus** ist halbfett: Die dünnen Ziffern erreichten den geforderten Kontrast nicht immer.

## 2026-12-25 – Sperren außerhalb des Gyms in der Store-Ausgabe

- **Auftrag vom 25.12.2026:** Die Aufteilung kostenlos/Abo gilt jetzt überall, nicht nur im Gym. Alle Grenzen stehen weiter
  in `AppAccess`; die private App hat immer alles.
- **KI:** Ohne Abo gehen nur Mahlzeiten erfassen und der eine Trainingsplan. `AIClient` fragt den Worker bei allem anderen
  gar nicht erst, automatische Abläufe (Notiz, Wochenanalyse) bleiben still. Wie viele Mahlzeiten noch frei sind, zählt nur
  der Worker.
- **Ausdauerplan:** Erstellen und tägliches Anpassen gehören zum Abo. Nach dem Ende bleibt der Plan sichtbar und hakt
  Erledigtes ab (`TrainingPlanEngine.adapt(adjusts: false)`), sonst stünden absolvierte Einheiten als offen da.
- **Tagesziele:** Ohne Abo gilt jeden Tag dasselbe Ziel aus Grundbedarf, Alltag und Ernährungsziel, mit denselben
  Schutzgrenzen. Statt „Ruhetag“ steht dort „Tagesziel“ mit dem Hinweis, dass Training nicht mitzählt. Der gemessene
  Verbrauch gleicht das im Schnitt aus. Die Regel sitzt in `DayTargets`, damit Heute, Ernährung, Widgets und Export gleich
  rechnen.
- **AIronQuads:** Die Seite öffnet sich und sagt, was sie kann, mit einem Knopf zum Abo. Eine offene Seite schließt sich
  nie, auch wenn das Abo während der Fahrt endet. Einladungen in Squads öffnen ohne Abo dieselbe Seite.
- **Hintergrund:** Abruf, Widgets und Siri nehmen den zuletzt bekannten Stand vom Gerät und sprechen nicht mit dem Store.

## 2026-12-25 – Einwilligungen in der Store-Ausgabe

- **Grund:** Gesundheitsdaten brauchen eine ausdrückliche Einwilligung (Art. 9 DSGVO), und Apple verlangt eine Zustimmung,
  bevor Angaben an eine fremde KI gehen (Richtlinie 5.1.2). Die private App fragt nicht.
- **Erster Bildschirm:** Einwilligung in die Gesundheitsdaten und Alter ab 18, nichts vorausgewählt. Er kommt vor der
  Einrichtung und vor dem Einspielen einer Sicherung; eine Sicherung überträgt keine Einwilligung.
- **KI getrennt, erst beim ersten Mal:** `AIClient.run` fragt selbst, darum kann keine Funktion die Frage vergessen. Der Text
  nennt alle Anbieter, an die der Worker weitergibt. Automatische Abläufe fragen nie und bleiben ohne Ja still.
- **Widerruf** unter Ich › Allgemein. Ohne KI läuft alles andere weiter, ohne Gesundheitsdaten kommt der erste Bildschirm
  zurück, und Abruf, Widgets, Siri und Erinnerungen pausieren; schon geplante Erinnerungen entfallen sofort. Daten werden
  dabei nicht gelöscht.
- **Nachweis:** Zeitpunkt und Textstand liegen auf dem Gerät (`Consents`). Ändert sich der Zweck, steigt der Stand, und die App
  fragt neu.
- **Kein Training mit Daten offener Konten:** Der Worker schickt sie nie an Anbieter, die Eingaben zum Training nutzen dürfen
  (kostenloses Gemini, Mistral). Mit bezahltem Zugang gibt die Variable `AI_PAID_PROVIDERS` sie frei. Eingeladene und die
  private App betrifft das nicht.
- **Offen vor dem Verkauf:** Texte anwaltlich prüfen, Anbieter für den Store festlegen und die Liste im Text danach kürzen.

## 2026-12-25 – Strecken in der Store-Ausgabe privat

- **Grund:** Start und Ziel einer Strecke verraten oft den Wohnort. Datenschutzfreundliche Voreinstellung ist Pflicht
  (Art. 25 DSGVO).
- **Store:** Neue eigene Strecken stehen auf „Nur für mich“ (`AppEdition.sharesRoutesByDefault`), geteilt wird mit dem Schalter
  in der Vorschau. **Private App:** unverändert geteilt, dort kennen sich alle.
- Dieselbe Datei noch einmal geladen ändert am Teilen nichts.
- Was die App wohin schickt, steht in `docs/commercialization/06_datenschutz_entwurf.md`; neue Empfänger dort nachtragen.

## 2026-12-25 – Inhalte melden

- **Grund:** Apple (1.2) und Google verlangen bei Inhalten anderer einen Weg zum Melden; Sperren gab es schon.
- **Was:** Beitrag, Kommentar, geladene geteilte Strecke, offenes Event und Person. Nur was man selbst sehen kann, lässt sich
  melden. Gemeldetes ist für die meldende Person sofort weg, für andere erst nach der Entscheidung. So kann niemand mit
  Meldungen fremde Inhalte löschen.
- **Entscheiden:** nur das Konto mit `is_admin` (Ich › Konto › Meldungen). Wer gemeldet hat, steht nicht in der Liste. Bei
  einer Person wird der Anzeigename auf den Benutzernamen zurückgesetzt, das Konto bleibt.
- **Beide Ausgaben:** auch die private App, weil Server und Inhalte dieselben sind. Braucht den Worker ab 0.17.0.

## 2026-12-25 – Store ohne Garmin-Hinweise, KI ohne Diagnosen

- **Garmin:** Im Store gibt es keinen Garmin-Zugang. Knöpfe und Hinweise, die dorthin führen, fehlen deshalb: „Einheit an Uhr
  senden“, Garmin-Konto bei den Werten von heute, Garmin als primäres Gerät. Der Weg über FIT- und .zwo-Dateien bleibt. Tipps
  zum Koppeln einer Garmin-Uhr als Pulsgurt bleiben auch, die Funktion gibt es im Store.
- **KI:** Die App ist kein Medizinprodukt. Der Chat und der Trainingsplan haben dieselbe Regel wie die Auswertungen: keine
  Diagnosen, bei Beschwerden zu ärztlicher Abklärung raten. Gilt für beide Ausgaben (Worker 0.17.1).

## 2026-12-25 – Apple-Anmeldung beim Löschen widerrufen

- **Grund:** Wer sein Konto löscht, dessen Anmeldung mit Apple muss laut Apple auch dort enden.
- **Ablauf:** Das Löschen bestätigt ohnehin eine frische Anmeldung. Die App schickt deren Einmal-Code mit, der Worker tauscht
  ihn bei Apple gegen ein Token und widerruft es sofort (`appleRevoker` in `sso.ts`). So muss er kein Token speichern.
- **Reihenfolge:** Erst löschen, dann widerrufen. Ein Fehler bei Apple steht im Protokoll und hält das Löschen nicht auf.
- **Offen:** Der Schlüssel (`docs/einrichtung.md`, Abschnitt 10) und ein Versuch mit echter Apple-Anmeldung. Worker 0.18.0.

## 2026-12-25 – Zweisprachig: Deutsch und Englisch

- **Auftrag:** Die ganze App auch auf Englisch (25.12.2026). Umfang: rund 12.000 verschiedene Texte in App, Logik und Worker.
- **Der deutsche Text ist der Schlüssel** (`tr('…')` in `coach_core/src/l10n`), statt 12.000 Kennungen zu erfinden. So bleibt die
  deutsche App Zeichen für Zeichen gleich, und alle bisherigen Tests prüfen das mit. Fehlt eine Übersetzung, steht dort Deutsch.
- **Nur die Anzeige wird übersetzt.** Gespeicherte Daten, Sicherungen und Vergleiche behalten die deutschen Texte, damit ein
  Wechsel der Sprache nichts verändert.
- **Britisches Englisch:** 24 Stunden, Kilometer, Kilogramm; Datum „25 Dec 2026“, weil reine Zahlen Tag und Monat offen ließen.
- **Auswahl** unter Ich › Allgemein: wie das Gerät, Deutsch oder Englisch. Seit dem 26.12.2026 in beiden Ausgaben frei (Auftrag:
  Neues für den Store bekommt bis auf weiteres auch die SideStore-Version); `--dart-define=ENGLISH=false` schaltet es ab. Tests
  laufen auf Deutsch (`test/flutter_test_config.dart`), weil das Testgerät Englisch meldet.
- **Reihenfolge:** Einstieg und Einwilligungen, Heute, Gym, Aufzeichnen, Ernährung, Verlauf, Training und AIronQuads,
  Einstellungen, danach KI-Antworten und Fehlermeldungen des Workers, Widgets, Siri und Systemtexte.
- **Rechenlogik:** Gespeichert, verglichen und an die KI geschickt wird der deutsche Text (`L10n.inGerman`). Texte, die beim
  Erzeugen gespeichert werden (Ausdauerplan, Namen von Aufzeichnungen und Routen), behalten die Sprache, in der sie
  entstanden sind.
- **Inhalte der eigenen Saison bleiben deutsch** (`SeasonPlan`, `season_schedule`, `disciplines`): Den Saisonplan nutzt nur
  die private App des Betreibers.
- **Datenschutz „reduziert“:** Der HRV-Schnitt steht in der Begründung für die KI jetzt ohne Zahl, wie die übrigen Werte.
- **Antworten der KI:** Die Prompts bleiben in einer deutschen Fassung; die App schickt `language: "en"`, der Worker hängt eine
  Sprachregel an (`worker/src/language.ts`) und prüft Zahlen, Einheiten und die Tagesampel auch in englischen Antworten.
  Prospekte und Etiketten werden weiter deutsch abgelesen, weil die Namen zum Markt passen müssen.
- **Allergene und Ernährungsweise** prüft die App jetzt auch an englischen Zutaten (`english_ingredients.dart`); zusätzlich
  liefert die KI je Zutat den deutschen Namen (`suchbegriff`), beide Namen müssen passen. Im Zweifel wird ein Rezept verworfen.
- **Meldungen des Workers** kommen deutsch an und werden in der App übersetzt (`WorkerErrors`); ein Test liest `worker/src` und
  verlangt zu jeder festen Meldung eine englische Fassung.
- **Export und Prompts** für fremde KIs: Daten und Antwortformat bleiben deutsch, davor steht die Bitte um englische Antworten.
- **Widgets, Siri und Systemtexte:** Swift und Kotlin nutzen `tr("…")` wie Dart, mit demselben Katalog (`en/native.dart`).
  `dart run tool/native_texts.dart` erzeugt daraus `en.lproj`/`de.lproj` und `res/raw/native_en.json`; `test/native_texts_test.dart`
  verlangt Vollständigkeit und aktuelle Dateien. Inhalte folgen der Sprache der App (`widget-language.json` neben dem Stand der
  Widgets), dagegen folgen Namen in der Widget-Auswahl, Einstellungen der Widgets, Siri-Sätze und Systemabfragen dem Gerät, weil
  iOS und Android sie selbst übersetzen. Sie erscheinen auf einem englischen Gerät deshalb auch bei deutscher App auf Englisch.
- **Lebensmittel:** Die englischen Namen stammen aus dem offiziellen Datensatz des BLS 4.0 (Max Rubner-Institut, CC BY 4.0, auch
  gewerblich nutzbar) und liegen als `assets/bls_en.tsv` neben der Tabelle, unverändert samt Schreibfehlern. Die Suche ordnet
  schlichte Lebensmittel vor Zusammengesetztes und kennt Alltagsnamen („porridge“, „ground beef“); deutsche Namen findet sie
  weiter. KI-Abgleich und Haushaltsmaße nutzen den deutschen Namen. Einträge behalten den Namen, mit dem sie gespeichert wurden.
- **Karten und Adressen** fragen in der Sprache der App nach Ortsnamen.
- **Prüfung am Bild:** Der Prüfstand erzeugt mit `--dart-define=ENGLISH=true` englische Bilder und listet in `deutsch.md` jeden Text
  mit Wörtern, die nur im deutschen Katalog vorkommen. So fielen kurze Beschriftungen ohne Umlaut auf (`en/short.dart`).
- **Ernährungslücken** gehen weiter deutsch an die KI; `RecipePlanner.gapText` übersetzt sie für die Anzeige.
- **Deutsch bleiben** der fest eingebaute Saisonplan (nur private App) und die Quellen für die KI.

## 2026-12-26 – Trophäen je Disziplin

- **Auftrag:** für jede Disziplin Trophäen für erreichte Meilensteine, unter Freunden sichtbar wie auf einer Spielkonsole.
- **Ein System statt zwei:** Die 18 Abzeichen der Swift-App sind jetzt Trophäen in „Beständigkeit“, „Ernährung“ und „Freunde“
  mit denselben Kennungen und Zielen. `Badge`, `BadgeRules` und `GameStats` entfallen.
- **Abweichung vom bisherigen Grundsatz** „Abzeichen nie für Menge“: Meilensteine zählen Gesamtwerte (Kilometer, Einheiten,
  Tonnen) und die längste Einheit. Es bleibt dabei, dass nichts je Woche, für Tempo, Kaloriendefizit oder Gewicht belohnt wird.
- **Stufen:** Bronze 10, Silber 25, Gold 50, Platin 100 Punkte. Platin folgt aus allen übrigen Trophäen eines Bereichs. Die
  Punkte sind von Stufe und Wochenpunkten der Rangliste getrennt, die weiter am eigenen Plan hängen.
- **Datum:** Der Tag, an dem der Verlauf den Wert erstmals erreicht. Für Serie, Stufe, Planwochen und Freunde gibt es keinen
  Verlauf, dort gilt der Tag der Auswertung.
- **Bleibt erhalten:** Erreichtes steht unter `coach.trophies` (in der Sicherung) und verschwindet nicht, wenn Aktivitäten
  gelöscht werden. Auf einem neuen Gerät kommt der Stand vom Worker zurück.
- **Freunde:** Sichtbar sind Kennung und Tag, von Anfang an eingeschaltet, weil der Vergleich der Zweck ist; unter „Trophäen“
  abschaltbar, dann löscht der Worker den Stand. Der Worker prüft Form und Datum, nicht die Wahrheit (wie bei Challenges).
- **Hinweis** auf Neues als Karte auf „Heute“, bis sie angesehen oder geschlossen ist. Eine Einblendung über allen Seiten
  verdeckte Knöpfe mitten in der Bedienung (Gym-Einheit, Squad), aufgefallen in den Durchlauf-Tests.
- **Beide Ausgaben, kostenlos:** Trophäen sind nicht Teil des Abos.
- **Akzent im dunklen Design** „Schlicht“ minimal heller (`#1A8CFF` statt `#0A84FF`): Je nach Lage der Zeile auf dem
  Hintergrund lag blaue Schrift knapp unter 4,5 : 1 (gemessen 4,48).

## 2026-12-26 – Server härten: Grenzen, Kopfzeilen, vollständiges Löschen

- **Auftrag:** „Denke an alle möglichen Sicherheitsvorkehrungen, mandantentrennung, datenintegrität“.
- **Mengengrenzen** (`guard.ts`) über die Rate-Limit-Bindings von Cloudflare: 1.200 Anfragen je Anschluss, 15 Anmeldungen je
  Anschluss und 120 Schreibzugriffe je Sitzung in der Minute. Kartenkacheln und der Live-Stand im Squad sind ausgenommen. Die
  Zähler gelten je Cloudflare-Standort und sind ungefähr; fällt einer aus, geht die Anfrage durch, denn die harten Grenzen
  (Sperre nach Fehlversuchen, KI-Kontingent) hängen nicht daran.
- **Bleibt:** Fünf falsche Passwörter sperren die Anmeldung eines Kontos 15 Minuten, auch wenn ein Fremder sie eingibt.
  Bestehende Sitzungen laufen weiter. Eine Sperre nur je Anschluss würde Raten über viele Anschlüsse erlauben.
- **Löschen ist vollständig:** Geteilte Mahlzeiten, Koch-Freigaben und die gekoppelte Uhr liegen in KV und blieben bisher
  bis zum Ablauf liegen. `owned_keys` merkt sich, wem sie gehören. Freigaben von vor diesem Stand laufen von selbst ab. Jede Nacht
  verschwinden abgelaufene und verwaiste Zeilen. Ein Test vergleicht alle Tabellen mit den Löschlisten.
- **Namen und Titel** verlieren unsichtbare und richtungsändernde Zeichen; Namen wie „support“ oder „ironludi1“ lassen sich nicht mehr
  neu anlegen. Bestehende Konten bleiben.
- **Seiten hinter Links** sind zweisprachig und nennen keinen App-Namen, weil beide Ausgaben denselben Worker nutzen.

## 2026-12-26 – Store: Name an einer Stelle, eigene Begriffe, eigenes Symbol, Wetter ohne Lizenzproblem

- **Auftrag:** „Bereite alles vor sodass nur noch der Name ausgesucht werden muss“ und „Prüfe alle
  funktionen/darstellungen/widgets nach möglichen markenrechtsverletzungen“.
- **Ein Ort:** `store/store.json`. Die App liest den Namen per `--dart-define-from-file`; `tr` setzt ihn in jeden Text ein, der
  „AIronLudi“ enthält (`AppTerms.brand`). `tool/store_build.dart` trägt ihn in die nativen Teile ein, wo es keine Variable gibt
  (Siri, Widget-Galerie, Systemabfragen), dazu Kennungen und Symbol. Es ändert nur die Arbeitskopie des Store-Laufs. Die private App
  bleibt Zeile für Zeile dieselbe.
- **AIronQuads heißt im Store „Indoor Ride“**, in beiden Sprachen, weil „Iron“ zusammen mit Triathlon an eine geschützte
  Marke erinnert. „Body Battery“ heißt jetzt auch in den Widgets und bei Siri „Energiereserve“, die Belastung 0–100.
- **Symbol:** Hantel im Gleichgewicht statt „AL“. Vorläufig, bis der Name feststeht.
- **Bleiben darf** die Beschreibung, womit etwas zusammenarbeitet (Zwift Click, `.zwo`, Uhrenhersteller, Komoot als GPX-Quelle):
  ohne Logo und nie als eigener Name. Interne Bezeichner (Kotlin-Paket, Kanäle) sind unsichtbar und bleiben.
- **Wetter:** Open-Meteo ist kostenlos nur für nicht kommerzielle Nutzung. Der Store fragt MET Norway (CC BY 4.0) über den Worker,
  weil der Dienst für Apps einen eigenen Server mit Zwischenspeicher und eine Kontaktadresse verlangt. Die Vorhersage reicht dort
  8 statt 15 Tage; die späten Tage kommen in Sechs-Stunden-Schritten und werden dazwischen gerade verbunden.
- **Öffentliche Seiten** (Datenschutz, Impressum, Hilfe, Konto löschen) liefert der Worker (`legal.ts`), aber erst mit den Angaben des
  Betreibers als Secrets. Der Datenschutztext folgt dem Code und ist ungeprüft von Juristen.
- **Offen:** Die amtliche Markenrecherche ersetzt das nicht. Valhalla, BRouter, Photon, Nominatim und Overpass sind Server der
  OSM-Gemeinschaft mit Grenzen: für wenige Nutzer in Ordnung, bei Wachstum braucht es einen bezahlten Dienst.

## 2026-12-26 – Store: Weg bis zur Veröffentlichung

- **Auftrag:** „erstelle eine roadmap für den release einer app, gehe diesen durch und prüfe auf vollständigkeit, führe alles durch
  was ggf fehlen könnte“. Ergebnis: `docs/release-roadmap.md` mit Stand je Punkt; Lücken, die ohne Konten und Verträge gehen, sind gebaut.
- **Zweckbestimmung:** Die App ist ein Tagebuch für Training und Ernährung mit Empfehlungen für gesunde Erwachsene. Sie erkennt,
  überwacht oder behandelt keine Krankheit und ist damit nach unserer Einschätzung kein Medizinprodukt (EU 2017/745). Das begrenzt neue
  Funktionen: keine Warnung vor Krankheiten, keine Auswertung für Therapie, keine Zielgruppe mit Erkrankung. Steht in der App unter
  „Rechtliches“; ein Anwalt bestätigt es.
- **Nichts lädt sich selbst hoch:** Der Store-Lauf lädt nur mit gesetztem Haken und nur von `main` hoch, bei Google als Entwurf im
  internen Test. Veröffentlichen bleibt Handarbeit.
- **Google Play erlaubt `USE_EXACT_ALARM` und Vollbild-Mitteilungen nur Weckern und Kalendern.** Die Store-Ausgabe lässt beide weg; ohne
  Erlaubnis kommen Erinnerungen einige Minuten ungenau.
- **Update nötig statt gesperrt:** Passt eine Version nicht mehr zum Server (`STORE_MIN_BUILD`), bittet ein Hinweis um das Update. Tagebuch
  und Training auf dem Gerät gehen weiter.
- **Bewertung:** zuerst nach fünf beendeten Einheiten; seit Runde 3 nach Erfolgen (siehe „App bewerten“).
- **Konto sperren** kann nur der Betreiber, aus einer Meldung heraus. Eine eigene Tabelle statt einer Spalte, weil fast kein Konto
  gesperrt ist. Die Antwort nennt die Sperre erst nach richtigem Passwort.
- **Demo mit Rückweg:** Sie war im Store eine Sackgasse, weil es dort keine Benutzerauswahl gibt. „Demo beenden“ löscht den Demo-Benutzer.
  Sie braucht keine Einwilligung zu Gesundheitsdaten, denn die Daten sind erfunden.
- **Kein Absturzdienst:** App Store Connect und Play Console zeigen Abstürze ohne zusätzlichen Empfänger von Daten.
- **Quellen in der App:** Unter „Rechtliches“ stehen Datenbanken und Karten, weil ihre Lizenzen das verlangen. Der Wunsch vom 25.11.2026
  („keine Quellen“) meinte Studien; die bleiben draußen.

## 2026-12-26 – Roast der ganzen App, Runde 1

Alle Seiten der Store-Ausgabe als Bilder durchgesehen und behoben, was nach Baustelle aussah (gilt für beide Ausgaben):

- **Begrüßung vor der Einwilligung** (nur Store, dort fragt die App): Nutzen in drei Punkten, dann das Formular. Nach einem
  Widerruf kommt gleich das Formular.
- **Leere Abschnitte weg:** Routen zeigen Archiv, Vorlagen und Orte erst mit Inhalt. Die Woche steht oben, der Import am
  Ende, solange ein Plan da ist (bisher immer oben).
- **Zahlen mit Bedeutung:** Kacheln der Auswertungen nennen Bereich, Wert und was er heißt. Energiereserve sagt „Beim
  Aufwachen“ bzw. „jetzt“. Unter dem Erholungsring steht „gut/mittel/niedrig“ statt „Messwert“.
- **Keine Widersprüche:** Vor dem Training heißt es nicht mehr „nichts Intensives mehr“. Rezeptideen rechnen ohne Abo mit
  demselben Tagesziel wie das Tagebuch. Der Satz zur Ampel steht nicht zusätzlich bei den KI-Empfehlungen.
- **Verständlicher:** HRV-Gründe ohne „Status unausgeglichen“. Gleiche Hinweise zu mehreren Muskeln sind eine Empfehlung
  (`InsightRules`); abweichend von Swift, das je Muskel eine zeigte. Wenig Schlaf und niedrige HRV sind orange.
- **Diagramme:** Tagesziel als heller Balken hinter dem Gegessenen, keine senkrechten Linien, Wochen lesbar beschriftet.
- **Daten:** Platzhalter des Fuel Planners werden in einem Schritt ersetzt, damit „Rückgängig“ vollständig bleibt.
- Der Prüfstand zeichnet echte Schatten statt harter Kanten.

## 2026-12-26 – Roast der ganzen App, Runde 2

Englisch dunkel, sportliche Designs und doppelt große Schrift durchgesehen:

- **Große Schrift:** Zeilen mit Beschriftung und Wert stehen ab dem 1,5-Fachen untereinander (`LabeledRow`,
  `hasLargeText`), Kacheln in Auswertungen und Gesundheit bekommen die ganze Breite. Knöpfe in der Kopfzeile wachsen nur
  bis zum 1,3-Fachen wie auf iOS. In der Live-Einheit liegen Gewicht und Wiederholungen auf einer Linie.
- **Knöpfe:** Der Glanz folgt der Form des Knopfs (bisher pillenförmig, an eckigeren Knöpfen sah man die Kante).
- **Gym ohne Trainingspläne:** „Freies Training“ ist der große Startknopf.
- **Texte:** Bewegte Last mit Tausenderpunkt, englische Anführungszeichen “…”, Hauptwörter mitten im englischen Satz klein
  (`inSentence`). Die Legende zu Fitness & Form erklärt beide Farben der Form.
- **Health-Import:** „Gestern“ wird über das Datum gerechnet, nicht über 24 Stunden (Sommerzeit).

## 2026-12-26 – Roast der ganzen App, Runde 3

- **Einrichtung kürzer:** Beim ersten Start entfallen Prioritäten und (ohne Wettkampf oder Gewichtsziel) der Schwerpunkt; beim
  Bearbeiten unter Ich sind alle Schritte da. Ziele werden aus den Sportarten vorgeschlagen, der Wochenplan entsteht schon
  beim Antippen der Tage. Eigene Eingaben überschreibt der Vorschlag nie.
- **Geschlecht ohne Vorauswahl:** Es geht in den Energiebedarf ein, ein übersehener Standard rechnet falsch.
- **Trainingstage** in einer Zeile (`WeekdayPicker`), auch beim Ausdauerplan. Umschalter ohne Häkchen, damit die Schrift im
  gewählten Feld gleich groß bleibt.
- **Prüfstand:** jeder Schritt der Einrichtung und fünfzehn bisher nie fotografierte Seiten.

## 2026-12-26 – App bewerten

Auftrag: an passenden Stellen und in sinnvollen Abständen um eine Bewertung bitten, am liebsten fünf Sterne.

- **Wann:** nach Erfolgen, sobald die Aufgabe zu ist: Einheit beendet (Gym, Aufzeichnung, Fahrt drinnen), alle drei
  Hauptmahlzeiten eingetragen (einmal am Tag), neue Trophäe angesehen (zählt doppelt). Gefragt wird ab fünf Punkten,
  frühestens nach einer Woche, höchstens alle 120 Tage und nicht in den zwei Tagen nach einem Fehler (`ReviewRule`).
- **Wie:** nur das Fenster des Stores. Ob es erscheint, entscheiden Apple (höchstens dreimal im Jahr) und Google.
- **Selbst bewerten:** Ich › App bewerten öffnet die Seite im Store. Auf dem iPhone braucht das `APP_STORE_ID` in
  `store/store.json`, ohne sie bleibt der Eintrag weg.
- **Bewusst nicht:** vorher fragen, ob die App gefällt, und nur Zufriedene weiterschicken, Sterne vorgeben oder etwas dafür
  versprechen. Beide Stores verbieten das. Gute Bewertungen kommen über den Zeitpunkt.
- Nur in der Store-Ausgabe, die private App hat keine Seite im Store.

## 2026-12-26 – Anonyme Statistik

Auftrag: Daten vor allem zum Verbessern der App erheben und für einen möglichen Verkauf anonym vorzeigen können.

- **Summen statt Datensätze:** Die App schickt höchstens einmal im Monat grobe Antworten (`UsageStatistics`), der Worker erhöht nur
  Zähler. Keine Zeile je Person, keine Kennung, kein Token. Einzelne Datensätze ohne Namen wären nicht anonym: Alter, Geschlecht,
  Sportarten und Zeiten zusammen führen oft zu einer Person zurück.
- **Kleine Zahlen verschwinden:** Monate unter 20 Teilnehmenden und Antworten unter 5 sind unsichtbar und werden nach Monatsende
  gelöscht.
- **Freiwillig:** eigenes Häkchen beim ersten Start, nicht vorausgewählt, Schalter unter Ich › Allgemein. Auslesen vom Gerät und
  Angaben mit Gesundheitsbezug brauchen eine freie Einwilligung; sie zur Bedingung zu machen, wäre keine.
- **Nie dabei:** Gewicht, Erkrankungen, freie Texte, Werte aus Health oder verbundenen Diensten. Apple und Google verbieten, sie dafür zu
  nutzen.
- **Ansehen:** Ich › Konto › Nutzungsstatistik, nur mit dem Konto des Betreibers, auch als Tabelle.
- Nur in der Store-Ausgabe. In der privaten App sind es zu wenige Personen, um anonym zu sein.

## 2026-12-26 – Pflichthinweise, an denen niemand vorbeikommt

Auftrag: alles Rechtliche durchgehen, Fehlendes erstellen und jeden Nutzer ohne Ausnahme darauf hinweisen.

- **Sperre im Router:** Ohne Zustimmung zu den Nutzungsbedingungen (Store) und ohne „Wichtige Hinweise“ (beide Ausgaben) zeigt
  der Router keinen anderen Bildschirm, auch nicht über Links. Gilt je Benutzer, auch für alle, die die App schon nutzen.
- **Bis zum Ende:** Der Knopf blättert, bis der ganze Text zu sehen war, und heißt erst dann „Gelesen und verstanden“.
- **Neuer Text, neue Frage:** `ConsentKind.terms` bzw. `.notices` erhöhen. Zeitpunkt und Textstand bleiben als Nachweis auf dem Gerät.
- **Datenschutzerklärung nur verlinkt, ohne Häkchen:** Sie informiert. Ein Häkchen würde wie eine Einwilligung wirken.
- **Demo:** Man erreicht sie nur nach beiden Bildschirmen, dort stehen sie deshalb als erledigt.
- **Private App ohne Bedingungen:** Dort gibt es keinen Verkauf und keinen Anbieter mit AGB; die Hinweise gelten trotzdem.
- Ergänzt: Widerruf, Kontaktstelle nach DSA, § 36 VSBG, Drittländer, Allergien, Verkehr, Rechte an geteilten Inhalten.

## 2026-12-26 – Prüfrunde 4: Tablets, Diagramme, Kopfbild im Store

- **Kopfbild Schwimmen:** Der Schriftzug „IRONDAWG“ auf der Badekappe war ein Wunsch für die private App und bleibt dort. Im Store
  steht unter `store/overlay/assets/hero/` eine Fassung ohne Schriftzug, weil er an eine fremde Marke erinnert.
- **Update-Hinweis:** Die Store-Ausgabe fragt ohne Anmeldung nach der nötigen Version. Sonst bekäme ihn niemand, der kein Konto hat.
- **Bewegte Last je Einheit:** Balken auf derselben Zeitachse wie das Diagramm darüber statt dicht nebeneinander.
- **Tablets:** Das Kopfbild wächst mit der Breite; Lichtflecken im Hintergrund gehen ohne Kante durch.

## 2026-12-26 – Quellenseite nur in der Store-Ausgabe

Der Wunsch vom 25.11.2026 (keine Quellen in der App) gilt weiter, mit einer Ausnahme, die der Nutzer am 26.12.2026 freigegeben hat:

- **Warum:** Apple verlangt bei Gesundheitsempfehlungen leicht auffindbare Belege (Richtlinie 1.4.1).
- **Wo:** Ich › Rechtliches › „Wissenschaftliche Quellen“, nur bei `AppEdition.showsSources`. An den Empfehlungen selbst steht nichts.
- **Was:** alle Regeln aus `Evidence.rules` nach Themen, dazu Studien für das, was die App nur rechnet (Verpflegung, HRV-Messung,
  HFmax-Schätzung, Körperfett). Diese stehen in `SourceTopics`, damit sich an den Fakten für die KI nichts ändert.
- Angaben der neuen Studien am 26.12.2026 in PubMed geprüft.

## 2026-12-26 – Die Store-Ausgabe heißt Trainbalance

- **Entscheidung des Nutzers.** Untertitel in beiden Sprachen: „AI Coach: Training & Food“. Die private App heißt weiter AIronLudi.
- **Nicht „AI Coach“ als Name:** beschreibt nur die Funktion, ist im App Store vielfach vergeben und kaum schützbar. Im Untertitel
  wird die App trotzdem darüber gefunden.
- **Kennung:** `app.trainbalance.coach`, aus dem Namen abgeleitet. Bis zur ersten Veröffentlichung änderbar, danach fest.
- **Offen:** Eine Websuche fand keine gleichnamige App oder Marke; sie ersetzt keine Recherche bei DPMA und EUIPO.

## 2026-12-26 – Meilen und Pfund, amerikanische Schreibweise

Die Store-Ausgabe soll auch in die USA. Dafür rechnet die App um, ohne dass sich an den Daten etwas ändert:

- **Gespeichert, gerechnet, exportiert und an die KI geschickt wird immer metrisch.** `Units` (`coach_core/src/units`) rechnet erst
  beim Anzeigen und beim Lesen einer Eingabe um. So bleiben Sicherungen, Freunde und Garmin verträglich.
- **`tr` rechnet den fertigen Text um** („Noch 5 km“ → „3.1 mi to go“). Ein zweiter Durchlauf ändert nichts mehr. Texte ohne `tr`
  gehen durch `Units.text`, Zahl und Einheit getrennt durch `Units.pair`, Diagrammwerte durch `Units.number`.
- **Wahl:** Ich › Allgemein › Maßeinheiten; ohne Wahl nach dem Land des Geräts (USA, Liberia, Myanmar: Meilen und Pfund). Gilt in
  beiden Ausgaben.
- **Gym in Pfund** hat eigene Scheiben, Stangen und Schritte (5 lb), nicht umgerechnete Kilogramm.
- **Aufzeichnen:** Runde, Ansage, Pace und Splits zählen in ganzen Meilen. Rennen heißen auf Englisch 5K und 10K.
- **Schwimmen bleibt in Metern**, Gramm und Milliliter bei Lebensmitteln ebenso: So stehen sie auf der Uhr und auf der Packung.
- **Amerikanisch** (Land USA): „color“, „Dec 25“, „6:05 PM“. Sonst britisch.
- **Lebensmittelsuche** fragt Open Food Facts nach Produkten des eigenen Landes.
- **`/health-privacy`** im Worker: Washington und Nevada verlangen eine eigene Seite zu Gesundheitsdaten.

## 2026-12-26 – Länder zum Start

Erst Deutschland, Österreich, Schweiz, USA, Irland, Australien und Neuseeland. Großbritannien, Kanada und die übrige EU folgen, weil
dort ein Vertreter oder eine weitere Sprache nötig ist. Tabelle und Preise: `store/listing/angaben.md`.

## 2026-12-26 – Prüfrunde 5: die App mit amerikanischen Augen

- **Datum und Uhrzeit:** Lange Monatsnamen („Saturday, December 26“), Zeiträume („Dec 21–27“) und Stunden („8 AM“) kommen aus
  `GermanFormat.range`/`hour`/`clock`. Feste Uhrzeiten in Texten übersetzt `AmericanEnglish`. Auch Datums- und Zeitwähler folgen dem Land.
- **Gewicht:** Bewegtes Gewicht im Gym steht mit Meilen und Pfund in Pfund (`Units.volume`), nicht in Tonnen.
- **Trophäen:** Halbmarathon und Marathon zeigen 13,1 und 26,2 Meilen. Schwellen (21 und 42 km) und Kennungen bleiben gleich.
- **Notruf:** In den USA 911 statt 112. Der Sinn des Hinweises ist unverändert, deshalb keine neue Version der Zustimmung.
- **Glanz auf Knöpfen:** `FilledButton` schneidet von sich aus nicht zu; der Glanz stand als Rechteck über die runden Ecken. Er
  nimmt jetzt die Form des Knopfs an (betraf beide Ausgaben, sichtbar im Dunkelmodus).

## 2026-12-26 – Körpermaße, Supplemente, Atemübungen

Drei neue Funktionen ohne Vorbild in der Swift-App, in beiden Ausgaben und ohne Abo.

- **Körpermaße** (Ernährung › Verlauf): acht Stellen, gespeichert in Zentimetern (`coach.bodyMeasures`), angezeigt auch in Zoll. Die App
  zeigt die Veränderung, bewertet sie aber nicht: Ob mehr oder weniger gut ist, hängt vom Ziel ab.
- **Supplemente** (Ernährung › Verlauf, offene auf „Heute“): eigene Liste mit freier Mengenangabe (`coach.supplements`). Die App
  schlägt nur Namen zum Hinzufügen vor, keine Mengen und keine Einnahme. Die Erinnerung ist ab Werk aus und entfällt an Tagen, an
  denen alles abgehakt ist.
- **Atemübungen** (Gesundheit): drei feste Rhythmen, 1 bis 10 Minuten, jeder Wechsel vibriert. Mit „Bewegung reduzieren“ bleibt der
  Kreis stehen. Eine beendete Übung beantwortet die Gewohnheit „Atemübung oder Meditation“ für heute, sonst wird nichts gespeichert.
- Körpermaße und Supplemente liegen in den Einstellungen und kommen damit in die Sicherung, nicht in KI-Anfragen.

## 2026-12-28 – Letzte Prüfung vor dem Release

Spec mit 25 Tickets: `docs/specs/release-pruefung.md`. Festgehalten ist hier, was sich nicht aus dem Code ergibt.

- **Health Connect:** HRV kommt dort als RMSSD, nicht als SDNN. Gelesen werden 120 Tage mit bis zu drei Versuchen; ein
  unterbrochener Import gilt als nicht erfolgt.
- **Demo:** `coach.demo` steht nicht in der Sicherung, in der Demo ist Sichern gesperrt, und sie meldet nichts an Rangliste oder
  Challenges.
- **„Überall abmelden“** meldet auf dem Gerät erst ab, wenn der Server es bestätigt hat.
- **Barcodes:** Acht Ziffern gelten zuerst als EAN-8, dann als UPC-E.
- **Sperren** wirkt überall, wo Personen erscheinen, auch in Kommentaren, Squad-Lobby und Challenges.
- **Kauf:** Meldet der Store beim Prüfen einen vorübergehenden Fehler, versucht es der Worker ab `purchases.retry_at` erneut; das
  Abo bleibt bis dahin gültig.
- **Atemübung** pausiert, sobald die App nicht sichtbar ist. **Teile abgelegter Räder** gelten ebenfalls als abgelegt.
- **Android-Widgets:** `RemoteViews` behalten beim erneuten Anwenden ausgeblendete Felder. Jede Ansicht setzt ihre Sichtbarkeit
  deshalb ausdrücklich.
- **Fehlertexte:** Angezeigt wird nur, was für Menschen geschrieben ist (`userErrorText`). `SqliteException` hängt sonst die
  gespeicherten Werte an.

## 2026-12-28 – Store ohne Ringe

Die Übersicht mit drei Ringen für Schlaf, Erholung und Belastung erinnert an eine bekannte Uhren-App. Die Store-Ausgabe zeigt deshalb
eine eigene Karte: Erholung und Belastung laufen von einer Mitte aus gegeneinander (`BalanceCard`), passend zum Namen Trainbalance.
Auch die Widgets haben dort Balken statt Ringe; Fitnessalter und Stress entfallen, weil es sie ohne Garmin nicht gibt. Die private App
behält die Ringe (Entscheidung vom 02.12.2026). Schalter: `AppEdition.usesRings`, `WidgetEdition.isStore`, `IS_STORE`.

## 2026-12-28 – Werte ohne Uhr

- **Fitness & Form** rechnet ohne Garmin selbst, aus Dauer und Intensität der Aktivitäten. Krafttraining zählt je Einheit, wenn 42
  Tage davor und danach keine Garmin-Belastung vorliegt.
- **Einstufung erst nach 42 Tagen**, auch mit Garmin: Vorher ergab ein einzelner lockerer Lauf „Sehr hohe Belastung“.
- **Geschätzt bleibt geschätzt:** Überwiegend geschätzte Werte sind gekennzeichnet und stufen die Tagesampel nicht herab.
- **Kacheln nur mit Quelle:** Werte, die eine Uhr braucht, erscheinen nur, wenn in 30 Tagen etwas gemessen wurde. Leere Seiten
  unterscheiden Laden, keine Quelle, gescheiterten Abruf und keine Werte.
- **Morgen-Check:** Fehlen Messwerte von heute, fragt „Heute“ nach Schlaf und Gefühl (`coach.morningChecks`, 60 Tage). Die Angabe ist
  überall als „Deine Angabe“ gekennzeichnet. Sobald heute ein Erholungswert gemessen ist, kann sie die Ampel nur senken, nie heben.
- **Was die App verlässt:** Die Angabe geht nur an die KI und in den selbst ausgelösten Export, dort als „nicht gemessen“. Notizen an
  Workouts und der Garmin-Abgleich enthalten nur „wegen deiner Tagesform“. Schlaf-Coach und Verläufe nutzen nur Messwerte.

## 2026-12-28 – Store-Fassung als Testversion in SideStore

`ios-build.yml` baut mit der Auswahl `edition=store` eine zweite App mit eigener Kennung für dieselbe SideStore-Quelle. `STORE_TEST`
schaltet dort Anmeldung per Benutzername, App-Token und einen Schalter für das Abo frei. In einem Store-Paket ist das nie gesetzt.

## 2026-12-28 – Kartendienste im Store nur über den eigenen Server

- **Anlass:** Mehrere kostenlose Dienste erlauben gewerbliche Nutzung nicht oder nur in engen Grenzen (FOSSGIS-Server für Valhalla:
  höchstens 10 Anfragen je Minute über alle Nutzer und kein wesentlicher Teil des Angebots; MapTiler Free: nur nicht gewerblich).
- **Entscheidung:** Die Store-Ausgabe ruft Routenberechnung, Höhen, Untergrund, Abbiegehinweise, Ortssuche und Wegdaten nur über
  `/v1/routing/…` des Workers ab. `/v1/health` meldet, was freigegeben ist; alles andere blendet die App aus. Ohne eingerichtete
  Routenberechnung fehlt der Planer, Zeichnen, GPX, Karte und „Route folgen“ bleiben.
- **Direkt vom Gerät** kommen nur OpenFreeMap (Karte) und die Geländedaten von AWS (3D). Beide nennt die Datenschutzerklärung.
- **Schutz:** Tagesdeckel für alle und je Anschluss (IPv6 je /48), gespeichert nur als Hash mit täglich neuem Zufallswert.
- **Private App und Testversion** nutzen die Dienste weiter direkt.
- **Quellenangaben** auf Karten laufen über `MapAttributionLabel` und müssen bei jeder Schriftgröße ganz lesbar sein.

## 2026-12-27 – FTP-Rampentest endet erst bei eingebrochener Leistung

- **Anlass:** Rückmeldung vom 27.12.2026: Der Test war nach etwa 6 Minuten zu Ende und zeigte 68 W.
- **Ursache:** Den Abbruch entschied allein die Trittfrequenz, und eine fehlende zählte als 0. Ohne verwertbare
  Trittfrequenz endete der Test nach der ersten Stufe; 68 W sind 75 % dieser Stufe (90 W).
- **Abbruch jetzt nach Leistung:** zehn Sekunden in Folge unter 10 W, oder unter der halben Zielleistung und dabei ohne
  Trittfrequenz bzw. unter 50 U/min. Ohne gemessene Leistung (Verbindung weg) endet der Test nicht von selbst.
- **Kein Wert statt eines falschen:** Eine FTP gibt es erst ab drei Stufen (180 s mit Leistung nach dem Einfahren).
- **Kleine FTP:** Unter 150 W beginnt die Rampe bei halber FTP (mindestens 50 W) und steigt um 10 W je Minute, sonst wäre
  der Test nach wenigen Stufen vorbei.
- **Grenze:** Wer nach dem Aufgeben mit 50 U/min oder mehr locker weitertritt, beendet den Test selbst, ebenso, wenn der
  Trainer im Stand gar keine Werte mehr sendet.
- **Abweichung von Swift:** keine Vorlage in Coach-App.

## 2026-12-27 – Pulssender: verbunden, aber ohne Messung

- **Anlass:** Rückmeldung vom 27.12.2026: Der Forerunner stand auf „Verbunden – wartet auf Puls (Gurt anlegen)“, es kam
  kein Puls. Ein WHOOP funktionierte am selben Telefon.
- **Lücke im Code:** Nach dem Verbinden prüfte die App nie, ob Messungen kommen. Warum die Uhr schwieg, ist am Gerät nicht
  nachgestellt; am ehesten lief „Herzfrequenz übertragen“ nicht.
- **Lösung:** Kommt 10 s lang nichts, verbindet die App neu, danach alle 30 s, solange eine Ansicht den Puls braucht. Bis zur
  ersten Messung steht „Das Gerät sendet keinen Puls“ da. Die Texte unterscheiden Uhr und Gurt, auf
  den Seiten „Pulssender“ und HRV-Messung gleich. „Erneut versuchen“ verbindet dort sofort neu.
- **Hautkontakt:** Meldet eine Garmin-Uhr einen plausiblen Puls und zugleich „kein Hautkontakt“, gilt der Puls. Bei
  Brustgurten nicht, denn dort ist der Wert dann oft veraltet.
- **Trennen und neu verbinden:** Ein neues Verbinden wartet ein laufendes Trennen ab, höchstens 5 s. Bisher konnte der
  Stand hängen bleiben, wenn eine Ansicht zu- und die nächste sofort aufging.
- **Abweichung von Swift:** keine Vorlage in Coach-App.
