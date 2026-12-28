# Spec: Widgets aktualisieren sich von selbst

Stand: 2026-12-28

## Ziel

Die Widgets auf Homescreen und Sperrbildschirm sollen neue Werte zeigen, ohne dass jemand die App öffnet, vor allem morgens
nach dem Aufwachen. Heute versucht der Hintergrundabruf es morgens einmal und danach erst zwei Stunden später wieder. Hat
die Uhr die Nacht noch nicht übertragen, bleiben die Widgets bis dahin alt. Danach fasst die App morgens in kurzen
Abständen nach, holt die Werte vor allem anderen und zeigt, wie die Aktualisierung zur festen Uhrzeit eingerichtet wird.

## Entscheidungen

- **Was gilt als frisch?** Ein Morgen ist fertig, sobald für heute ein gemessener Schlafwert vorliegt (Annahme). Eine eigene
  Angabe aus dem Morgen-Check zählt nicht als gemessen.
- **Wie oft morgens nachfassen?** Frühestens alle 30 Minuten bis vier Stunden nach der Aufstehzeit, danach wieder alle zwei
  Stunden (Annahme). iOS entscheidet weiter selbst, wann es wirklich läuft.
- **Garantie unter iOS:** Zur festen Uhrzeit läuft nur der Kurzbefehl „Daten aktualisieren“ aus einer Automation. Die App
  kann sie nicht selbst anlegen, sie darf also nur darauf hinweisen. Das wird ehrlich so gesagt.
- **Wann erscheint der Hinweis auf „Heute“?** Nur unter iOS, wenn eine Uhr oder Apple Health verbunden ist, an mindestens drei der letzten sieben Tage der
  erste Stand mit der Nacht erst durch das Öffnen der App kam und der Kurzbefehl in den letzten sieben Tagen nicht lief.
  „Nicht mehr zeigen“ gilt dauerhaft (Annahme).
- **Store:** Apple Health weckt die App dort bei neuen Schlaf- und Ruhepulswerten. In der privaten App fehlt die Berechtigung
  dafür mit kostenloser Apple-ID, deshalb bekommt sie sie nicht.

## Nicht im Umfang

- Push-Nachrichten vom Server, Ortsbesuche als Auslöser, Abruf bei Garmin direkt aus der Widget-Erweiterung
- Neue Widgets oder ein anderes Aussehen der Widgets

## Technischer Kontext

- `BackgroundRefreshPlan` (`packages/coach_core/lib/src/app/background_refresh_plan.dart`) legt den frühesten Zeitpunkt fest,
  `BackgroundRefresh` (`lib/services/background/background_refresh.dart`) plant und führt aus.
- `WidgetPublisher.publish` (`lib/services/widgets/widget_publisher.dart`) schreibt den Stand und lädt die Widgets neu.
- `AppModel.syncIfDue`/`syncNow` (`lib/app/app_model.dart`) holen Garmin, WHOOP und Health.
- `BackgroundRefreshSection` und `BackgroundRefreshGuideScreen` (`lib/features/settings/background_refresh_screen.dart`).
- `ShortcutRefresh` (`ios/Runner/AppDelegate.swift`) startet eine eigene Engine ohne Oberfläche.
- Entscheidung „2026-12-12 – Widgets morgens ohne Antippen aktualisieren“ in `docs/decisions.md`.

## Tickets

### T1: Der Plan fasst morgens alle 30 Minuten nach, bis die Nacht da ist

- **Status:** offen
- **Abhängig von:** –
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/app/background_refresh_plan.dart`, `packages/coach_core/lib/src/app/morning_refresh_log.dart`, `packages/coach_core/lib/coach_core.dart`, `packages/coach_core/test`

**Ziel:** Die Logik entscheidet, wann der nächste Abruf frühestens laufen soll und ob der Hinweis auf die Automation nötig
ist.

**Kontext:** `BackgroundRefreshPlan.delay` bekommt den Parameter `hasLastNight` (bool). Neu ist `MorningRefreshLog`
(unveränderlich, `toJson`/`fromJson`, höchstens 14 Tage) mit einem Eintrag je Tag: `RefreshOrigin.background`, `.shortcut`
oder `.app`, dazu `recording(day, origin)` (der erste Eintrag des Tages bleibt) und
`suggestsAutomation({required CalendarDay today, required DateTime? lastShortcut, required DateTime now})`.

**Akzeptanzkriterien:**

- [ ] Aufstehzeit 6:30, jetzt 6:55, keine Nacht: 30 Minuten. Mit Nacht: 2 Stunden.
- [ ] Zwischen Aufstehzeit und Aufstehzeit plus 20 Minuten bleibt der nächste Abruf der Morgenabruf.
- [ ] Ab vier Stunden nach der Aufstehzeit gilt auch ohne Nacht wieder der Abstand von 2 Stunden.
- [ ] Freie Tage und gestellter Wecker zählen wie bisher über `SleepSettings.wakeMinutesOn`.
- [ ] `suggestsAutomation` ist wahr bei drei Tagen `.app` in den letzten sieben Tagen einschließlich heute und ohne Kurzbefehl in den letzten sieben Tagen, sonst falsch; Tage in der Zukunft zählen nicht.
- [ ] Unlesbares JSON ergibt ein leeres Protokoll.

**Tests:** Vorhandene Tests zum Plan ergänzen, neue Datei für das Protokoll: alle Fälle oben, dazu die Nacht der Zeitumstellung.

### T2: Der Hintergrundabruf holt morgens zuerst die Nacht und zeichnet die Widgets neu

- **Status:** offen
- **Abhängig von:** T1
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `lib/services/background`, `lib/services/widgets`, `lib/data/settings/settings_store.dart`, `lib/app/app_model.dart`, `lib/app/bootstrap.dart`, `test/services`, `test/app`

**Ziel:** Jeder Lauf im Hintergrund bringt neue Werte so früh wie möglich in die Widgets und plant sich morgens nach, bis die Nacht da ist.

**Kontext:** Unter iOS hat ein Abruf rund 30 Sekunden. Heute werden zuerst wartende Fotos per KI ausgewertet, das kann die
Zeit aufbrauchen. Android nutzt `morningTask` als einmalige Arbeit; aus ihr selbst heraus bräche `replace` sie ab
(`ExistingWorkPolicy.append` oder eine zweite Kennung). Der neue Schlüssel `background.lastShortcutRun` hält den letzten Lauf des
Kurzbefehls fest, `background.morningLog` das Protokoll aus T1. Beide sind Gerätezustand und gehören nicht in `AppBackup`.

**Akzeptanzkriterien:**

- [ ] Reihenfolge eines Laufs: abrufen, Widgets versorgen, danach Fotos und Wochenanalyse. Hat ein Foto etwas eingetragen, werden die Widgets danach erneut versorgt.
- [ ] Scheitert der Abruf, werden die Widgets trotzdem versorgt und die Fotos trotzdem bearbeitet.
- [ ] Fehlt nach dem Lauf der gemessene Schlaf von heute, plant iOS mit 30 Minuten und Android stellt eine weitere Morgenaufgabe in 30 Minuten, höchstens bis vier Stunden nach der Aufstehzeit.
- [ ] Ohne verbundene Quelle gibt es kein Nachfassen.
- [ ] Der Abstand nach Fehlern (`SyncLedger`) bleibt gültig; ein morgendliches Nachfassen umgeht ihn nicht.
- [ ] Das Protokoll merkt je Tag, wodurch die Nacht zuerst in die App kam: Hintergrund, Kurzbefehl oder Öffnen der App.
- [ ] Demo und nicht eingerichtete App rufen weiter nichts ab.

**Tests:** Vorhandene Tests zum Hintergrundabruf ergänzen: Reihenfolge, Fehler im Abruf, Nachfassen mit und ohne Nacht, Protokoll je Auslöser.

### T3: Die App zeigt, ob die Widgets morgens von selbst frisch werden, und hilft beim Einrichten

- **Status:** offen
- **Abhängig von:** T2
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/settings/background_refresh_screen.dart`, `lib/features/today`, `packages/coach_core/lib/src/l10n/en`, `test/features`, `test/screenshots`

**Ziel:** Wer unter iOS morgens alte Widgets sieht, bekommt auf „Heute“ einmal den Weg gezeigt, und die Einstellungen zeigen, ob die Automation läuft.

**Kontext:** Vorbild für die Karte ist der Hinweis auf eine alte Datensicherung auf „Heute“. Der Prüfstand braucht das neue Bild
„heute-widgets-hinweis“ und ein Bild der Seite „Morgens aktualisieren“, falls keines da ist.

**Akzeptanzkriterien:**

- [ ] Karte „Widgets schon morgens aktuell“ mit einem Satz, dem Knopf „Einrichten“ (öffnet die Anleitung) und „Nicht mehr zeigen“, nur wenn `suggestsAutomation` wahr ist und die App unter iOS läuft.
- [ ] Unter Datenquellen steht „Kurzbefehl zuletzt“ mit relativer Zeit oder „noch nie“ (nur iOS).
- [ ] Der Satz verspricht nichts Falsches: iOS bestimmt selbst, wann die App im Hintergrund abruft, zur festen Uhrzeit geht es mit der Automation.
- [ ] Die Anleitung empfiehlt zwei Tageszeiten: eine halbe Stunde nach der Aufstehzeit und eine Stunde später.
- [ ] Doppelt große Schrift ohne Abschneiden, Tap-Flächen ab 44 pt, Englisch vollständig.

**Tests:** Karte sichtbar und nicht sichtbar (Android, Kurzbefehl lief, ausgeblendet), Knopf öffnet die Anleitung, Zeile in den Einstellungen.

### T4: Store: Apple Health aktualisiert die Widgets bei neuen Werten

- **Status:** offen
- **Abhängig von:** T2
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `ios/Runner`, `tool/store_build.dart`, `test/tool`, `test/app`

**Ziel:** In der Store-Ausgabe weckt iOS die App, wenn neue Schlaf- oder Ruhepulswerte in Apple Health stehen, und die Widgets werden versorgt.

**Kontext:** Nötig sind `HKObserverQuery` und `enableBackgroundDelivery` beim Start in `AppDelegate` und die Berechtigung
`com.apple.developer.healthkit.background-delivery`, die nur `tool/store_build.dart` einträgt. Der Lauf nutzt
dieselbe Engine ohne Oberfläche wie `ShortcutRefresh`, mit dem Auslöser `schedule`. Vor dem Code die Apple-Dokumentation zu beiden Aufrufen lesen.
Swift wird erst in der CI übersetzt.

**Akzeptanzkriterien:**

- [ ] Die private App enthält weder die Berechtigung noch einen Aufruf, der ohne sie scheitert; ihr `Runner.entitlements` bleibt unverändert.
- [ ] Beobachtet wird erst, wenn die Person Health in der App eingeschaltet hat, nie mit einer eigenen Abfrage der Berechtigung.
- [ ] Höchstens ein Lauf je 15 Minuten; der Abschluss-Rückruf der Beobachtung wird immer aufgerufen, auch bei Fehlern.
- [ ] Ist die App offen, passiert nichts.
- [ ] Ohne Health läuft alles wie bisher.

**Tests:** `store_build`-Test: Die Berechtigung steht nur in der Store-Fassung. Dazu der iOS-Build in der CI.
