# Spec: Widgets aktualisieren sich von selbst

Stand: 2026-12-28
Geprüft: 2026-12-28 (eae7e59ef8)

## Ziel

Die Widgets auf Homescreen und Sperrbildschirm sollen neue Werte zeigen, ohne dass jemand die App öffnet, vor allem morgens
nach dem Aufwachen. Heute versucht der Hintergrundabruf es morgens einmal und danach erst zwei Stunden später wieder. Hat
die Uhr die Nacht noch nicht übertragen, bleiben die Widgets bis dahin alt. Danach fasst die App morgens in kurzen
Abständen nach, holt die Werte vor allem anderen und zeigt, wie die Aktualisierung zur festen Uhrzeit eingerichtet wird.

## Entscheidungen

- **Was gilt als frisch?** Die Nacht ist da, sobald der gespeicherte Tageswert von heute `sleepSeconds` hat (Annahme). Eine
  eigene Angabe aus dem Morgen-Check zählt nicht, sie kommt erst beim Lesen dazu.
- **Wie oft morgens nachfassen?** Frühestens alle 30 Minuten. Kein Nachfassen liegt später als vier Stunden nach der
  Aufstehzeit, danach gelten wieder zwei Stunden (Annahme). iOS entscheidet weiter selbst, wann es wirklich läuft.
- **Garantie unter iOS:** Zur festen Uhrzeit läuft nur der Kurzbefehl „Daten aktualisieren“ aus einer Automation. Die App
  kann sie nicht selbst anlegen, sie darf also nur darauf hinweisen. Das wird ehrlich so gesagt.
- **Wann erscheint der Hinweis auf „Heute“?** Nur unter iOS, wenn eine Uhr oder Apple Health verbunden ist, an mindestens drei der letzten sieben Tage der
  erste Stand mit der Nacht erst durch das Öffnen der App kam und der Kurzbefehl in den letzten sieben Tagen nicht lief.
  „Nicht mehr zeigen“ gilt dauerhaft (Annahme).
- **Android:** Die Widgets zeichnen sich nach jedem Hintergrundlauf sofort neu, nicht erst im 30-Minuten-Takt. Das hebt den
  Ausschluss in der Spec „release-pruefung“ auf.
- **Reihenfolge:** Neue Werte und Widgets kommen vor wartenden Fotos. Das kehrt die bisherige Entscheidung um, weil ein Foto
  die knappe Zeit unter iOS aufbrauchen kann. Der Kurzbefehl bearbeitet weiter keine Fotos.

## Nicht im Umfang

- Push-Nachrichten vom Server, Ortsbesuche als Auslöser, Abruf bei Garmin direkt aus der Widget-Erweiterung
- Aufwecken durch neue Werte in Apple Health (nur Store): erst mit Entwicklerkonto und TestFlight prüfbar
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

- **Status:** erledigt
- **Verbrauch:** 146931
- **Abhängig von:** –
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/app/background_refresh_plan.dart`, `packages/coach_core/lib/src/app/morning_refresh_log.dart`, `packages/coach_core/lib/coach_core.dart`, `packages/coach_core/test`

**Ziel:** Die Logik entscheidet, wann der nächste Abruf frühestens laufen soll und ob der Hinweis auf die Automation nötig ist.

**Kontext:** `BackgroundRefreshPlan` bekommt `next({required DateTime now, required SleepSettings sleep, required bool hasLastNight, required bool hasSource})`
mit dem Zeitpunkt des nächsten Abrufs und `retry` (gleiche Angaben) mit dem Nachfasstermin oder `null`; `delay` und `nextMorning` bauen darauf auf oder bleiben. Neu ist
`MorningRefreshLog` (unveränderlich, JSON, höchstens 14 Tage) mit einem `RefreshOrigin` je Tag (`background`, `shortcut`, `app`),
`recording(day, origin)` (der erste Eintrag des Tages bleibt) und
`suggestsAutomation({required CalendarDay today, required DateTime? lastShortcut, required DateTime now, required bool hasSource})`.

**Akzeptanzkriterien:**

- [ ] Aufstehzeit 6:30: Vor 6:50 ist der nächste Abruf 6:50, auch wenn die Nacht schon da ist.
- [ ] Ab 6:50 (einschließlich) ohne Nacht: jetzt plus 30 Minuten, solange dieser Zeitpunkt nicht nach 10:30 liegt, sonst jetzt plus zwei Stunden. Mit Nacht oder ohne Quelle: zwei Stunden.
- [ ] Abends und nachts gilt weiter der nächste Morgen, freie Tage und gestellter Wecker über `SleepSettings.wakeMinutesOn`.
- [ ] `suggestsAutomation` ist wahr mit Quelle, drei Tagen `app` unter den letzten sieben Tagen einschließlich heute und ohne Kurzbefehl in den letzten sieben Tagen, sonst falsch. Tage in der Zukunft zählen nicht.
- [ ] Unlesbares JSON ergibt ein leeres Protokoll.

**Tests:** vorhandene Tests zum Plan ergänzen, neue Datei für das Protokoll; alle Grenzen oben, dazu die Zeitumstellung.

### T2: Die Nacht steht in den Widgets, bevor der Rest geladen ist

- **Status:** erledigt
- **Verbrauch:** 969719
- **Abhängig von:** –
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `lib/services/background`, `lib/services/widgets`, `lib/services/garmin`, `lib/services/whoop`, `lib/services/health`, `lib/app/app_model.dart`, `lib/app/bootstrap.dart`, `test/services`, `test/app`

**Ziel:** Jeder Lauf im Hintergrund bringt neue Werte so früh wie möglich in die Widgets, auch wenn iOS ihn danach abbricht.

**Kontext:** iOS gibt einem Lauf rund 30 Sekunden. `syncNow` holt nacheinander Garmin ganz, WHOOP und Health; die Tageswerte liegen
schon früh vor (`lib/services/garmin/garmin_sync_service.dart`), danach folgen Aktivitäten und Details. `syncNow` meldet nach den
Tageswerten jeder Quelle zurück, der Hintergrundlauf versorgt dann die Widgets. `run` baut Container und Plattform heute selbst:
Beides wird einsetzbar, damit Tests unter Linux laufen (neue Datei `test/services/background_refresh_test.dart`).

**Akzeptanzkriterien:**

- [ ] Bricht der Lauf bei den Aktivitäten ab, steht die Nacht schon im Stand der Widgets, auch wenn sie von WHOOP oder Apple Health kommt und zusätzlich Garmin verbunden ist (Tageswerte aller Quellen vor den Aktivitäten).
- [ ] Reihenfolge: abrufen, Widgets, danach Fotos und Wochenanalyse. Hat ein Foto etwas eingetragen, werden die Widgets erneut versorgt; das gilt auch für den eigenen Foto-Lauf (`runMeals`).
- [ ] Scheitert der Abruf, werden die Widgets trotzdem versorgt und die Fotos trotzdem bearbeitet.
- [ ] Der Kurzbefehl bearbeitet weiter weder Fotos noch Wochenanalyse.
- [ ] Bei geöffneter App ändert sich nichts Sichtbares; Demo und nicht eingerichtete App rufen nichts ab.

**Tests:** Reihenfolge, Abbruch bei den Aktivitäten, Fehler im Abruf, Foto-Lauf, Demo.

### T3: Morgens fasst die App unter iOS und Android nach

- **Status:** in Arbeit
- **Abhängig von:** T1, T2
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `lib/services/background`, `lib/data/settings/settings_store.dart`, `lib/app`, `test/services`, `test/app`

**Ziel:** Fehlt die Nacht noch, läuft der nächste Versuch nach 30 Minuten, und die App merkt sich, wodurch die Nacht zuerst ankam.

**Kontext:** `schedule` wird auch beim Verlassen der App aufgerufen (`lib/app/root_shell.dart`) und ersetzt unter Android die Morgenaufgabe;
es ermittelt deshalb selbst, ob die Nacht da ist, und nutzt unter iOS `BackgroundRefreshPlan.next`. Unter Android steht die Morgenaufgabe auf `retry`, wenn ein Nachfassen ansteht, sonst wie bisher auf `nextMorning`; der 2-Stunden-Lauf bleibt daneben bestehen. `workmanager_apple` stellt vor dem Dart-Lauf
den nächsten Termin auf zwei Stunden: Der eigene Termin wird deshalb schon vor dem Abruf gestellt und danach berichtigt. Unter Android darf sich weder die
Morgenaufgabe noch eine Nachfass-Aufgabe beim Planen der nächsten selbst abbrechen; eine einzige zweite Kennung reicht dafür nicht. Neue Schlüssel je Benutzer, nicht in der Sicherung:
`background.lastShortcutRun`, `background.morningLog`.

**Akzeptanzkriterien:**

- [ ] Endet der Lauf vorzeitig, steht der nächste Termin trotzdem auf 30 Minuten, solange die Nacht fehlt.
- [ ] Verlassen der App oder ein regelmäßiger Lauf am Morgen löscht ein anstehendes Nachfassen nicht.
- [ ] Android, Aufstehzeit 6:30: Verlassen der App um 14:00 oder 20:00 stellt die Morgenaufgabe auf 6:50 am Folgetag.
- [ ] Der Abstand nach Fehlern (`SyncLedger`) bleibt gültig, ein Nachfassen umgeht ihn nicht.
- [ ] Protokolliert wird nur, wenn die Nacht vor dem Abruf fehlte und danach da ist: Hintergrund, Kurzbefehl oder Öffnen der App. Der Eintrag entsteht mit der Rückmeldung nach den Tageswerten aus T2, nicht erst am Ende.
- [ ] `lastShortcutRun` steht nach jedem Lauf des Kurzbefehls, auch ohne neue Werte.

**Tests:** Planung für beide Systeme mit und ohne Nacht, vorzeitiges Ende, Verlassen der App am Morgen, Protokoll je Auslöser.

### T4: Die App zeigt, ob die Widgets morgens von selbst frisch werden, und hilft beim Einrichten

- **Status:** offen
- **Abhängig von:** T3
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/settings/background_refresh_screen.dart`, `lib/features/today`, `lib/data/settings/settings_store.dart`, `packages/coach_core/lib/src/l10n/en`, `docs/anleitung.md`, `test/features`, `test/screenshots`

**Ziel:** Wer unter iOS morgens alte Widgets sieht, bekommt auf „Heute“ den Weg gezeigt, und die Einstellungen zeigen, ob die Automation läuft.

**Kontext:** Vorbild für die Karte ist der Hinweis auf eine alte Datensicherung auf „Heute“. Die Seite fragt heute `Platform.isIOS`; für Prüfstand und
Tests wird daraus `defaultTargetPlatform`. Neue Bilder: „heute-widgets-hinweis“ (der Prüfstand muss dafür Protokoll und verbundene Quelle vorbelegen; `Shot.overrides` schreibt nichts in die Einstellungen) und „widgets-morgens“ (Anleitung).
„Nicht mehr zeigen“ steht unter `background.automationHintHidden`, je Benutzer, nicht in der Sicherung.

**Akzeptanzkriterien:**

- [ ] Karte „Widgets schon morgens aktuell“ mit einem Satz, dem Knopf „Einrichten“ (öffnet die Anleitung) und „Nicht mehr zeigen“, nur unter iOS, mit verbundener Uhr oder Apple Health und wenn `suggestsAutomation` wahr ist.
- [ ] Unter Datenquellen steht unter iOS „Kurzbefehl zuletzt“ mit relativer Zeit oder „noch nie“.
- [ ] Der Satz verspricht nichts Falsches: iOS bestimmt selbst, wann die App im Hintergrund abruft; zur festen Uhrzeit geht es mit der Automation.
- [ ] Schritt 2 der Anleitung nennt zwei Tageszeiten: Aufstehzeit plus 30 und plus 90 Minuten. Die Kachel „Zweite Tageszeit“ entfällt. Für freie Tage bleibt der bisherige Zusatz mit einer Uhrzeit.
- [ ] Der Text für Android nennt das Nachfassen am Morgen.
- [ ] Doppelt große Schrift ohne Abschneiden, Tap-Flächen ab 44 pt, Englisch vollständig.

**Tests:** Karte sichtbar und nicht sichtbar (Android, ohne Quelle, Kurzbefehl lief, ausgeblendet), Knopf öffnet die Anleitung, neue Zeile; der vorhandene Test zu „noch nie“ wird angepasst.

### T5: Android zeichnet die Widgets nach jedem Hintergrundlauf neu

- **Status:** offen
- **Abhängig von:** –
- **UI:** nein
- **Modell:** opus
- **Umfang:** normal
- **Dateien:** `android/app/src/main`, `packages/widget_refresh`, `pubspec.yaml`, `pubspec.lock`, `lib/services/widgets/widget_store.dart`, `test/services`

**Ziel:** Neue Werte aus dem Hintergrund stehen unter Android sofort in den Widgets.

**Kontext:** Den Kanal `aironludi/widgets` meldet nur die `MainActivity` an, im Hintergrund fehlt er; die Widgets zeichnen dann erst im 30-Minuten-Takt
(`docs/decisions.md`). Vorschlag: ein kleines eigenes Flutter-Plugin im Repo, das jede Engine beim Anmelden der Plugins bekommt und
`APPWIDGET_UPDATE` an die Widgets der App schickt. Sein Namespace ist neutral, denn `store_build.dart` durchsucht den Ordner nicht. Führt ein einfacherer Weg zum selben Ergebnis, ist er vorzuziehen. Zuerst die Dokumentation zu Flutter-Plugins lesen.

**Akzeptanzkriterien:**

- [ ] `reloadWidgets` wirkt unter Android auch ohne `MainActivity`; mit offener App bleibt alles wie bisher.
- [ ] Nur die eigenen Widgets werden angesprochen, auch in der Store-Ausgabe mit anderer Kennung.
- [ ] iOS bleibt unverändert, dort lädt der Hintergrundlauf die Widgets schon neu.
- [ ] Ohne native Gegenseite passiert nichts.

**Tests:** Dart-Seite des Kanals mit und ohne Gegenseite; Android-Build in der CI.
