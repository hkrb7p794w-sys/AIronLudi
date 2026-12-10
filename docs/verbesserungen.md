# Verbesserungen – Bestandsaufnahme vom 09.12.2026

Die Migration aus Coach-App ist abgeschlossen (Abschnitt 8 des Migrationsplans: alle Zeilen erledigt, die
„Offen:“-Einträge sind in späteren Phasen umgesetzt bis auf Live-Puls per Bluetooth). Diese Liste sammelt, was die App
im Alltag besser macht: Fehler, Robustheit, Zustände, Leistung und Absicherung durch Tests. Abgearbeitet wird von oben
nach unten, eine PR je Punkt (kleine Punkte am selben Screen zusammen), nach den Regeln aus `AGENTS.md`.

**Grundlage:** `flutter analyze` ohne Befund, `dart test` in `coach_core` 1159 Tests grün, Worker 248 Tests grün
(Lint: ein Hinweis auf eine veraltete Einstellung), `flutter test` 435 Tests grün (253 Prüfstand-Varianten übersprungen), Prüfstand-Bilder der Kernscreens vom
25.11.2026, dazu Durchsicht von Heute, Verlauf, Ernährung, Ich, Start/Rückkehr und Hintergrundabruf im Code.

**Freigabe nötig** steht bei Punkten, die sichtbares Verhalten, Regeln, Datenformate oder Abhängigkeiten ändern. Sie
bleiben liegen, bis der Nutzer zustimmt. Alles andere wird ohne Rückfrage umgesetzt. Am 10.12.2026 hat der Nutzer alle
Punkte freigegeben, die der Agent für verbesserungswürdig hält (20–24 und weitere).

| # | Punkt | Art | Aufwand | Stand |
|---|---|---|---|---|
| 1 | Abruffehler bleibt stehen (WHOOP/Health ohne Garmin); Fehler auf Heute mit „Erneut versuchen“ | Fehler | S | erledigt |
| 2 | Einstellungen nach dem Hintergrundabruf neu einlesen (doppelte Wochenanalyse, verlorene Empfehlungen) | Fehler | M | erledigt |
| 3 | Start- und Rückkehrkette robust: ein Fehler bricht nicht alle weiteren Schritte ab | Fehler | S | erledigt (mit 4) |
| 4 | Fehlerprotokoll auf dem Gerät (Diagnose, Teilen) statt stiller Abstürze | Robustheit | M | erledigt |
| 5 | Heute: Lade- und Fehlerzustand statt leerer Seite | Zustände | S | erledigt |
| 6 | Gemeinsame Bausteine Laden/Leer/Fehler und „Erneut versuchen“ überall | Zustände | M | erledigt |
| 7 | Verlauf: lange Listen flüssig („Jahr“, „Alles“) | Leistung | S | erledigt |
| 8 | Prüfstand aktuell und mit Live-Einheit | Tests | S | erledigt |
| 9 | Regel „keine Datei über 800 Zeilen“ als Test; drei Dateien teilen | Code | S | erledigt |
| 10 | Barrierefreiheit mit Daten prüfen: Live-Einheit, Erfassen, Heute mit Inhalt | Tests | M | erledigt |
| 11 | Durchlauf Gym: von „Jetzt dran“ bis „Heute erledigt“ | Tests | M | erledigt |
| 12 | Suche unter „Ich“: Einstellungen finden | Bedienung | M | erledigt |
| 13 | Abgeschnittene Texte bei großer Schrift (Verlauf, Routenplaner) | Layout | S | erledigt |
| 14 | Kleinkram: veraltete Kommentare, Rohfarben in `lib/app`, Biome-Einstellung | Pflege | S | erledigt |
| 15 | Live-Puls per Bluetooth | Funktion | L | erledigt (freigegeben 10.12.2026) |
| 16 | Standard-Ernährungsweise in der Einrichtung abfragen (F-5 aus dem Roast) | Verhalten | S | erledigt (freigegeben 10.12.2026) |
| 17 | Zeile „Pulssender“ zeigt den Sender erst nach erneutem Öffnen | Fehler | S | erledigt (mit 15) |
| 18 | Gerätetest nach jedem Merge, Zeitlimit und Simulator-Protokoll | Tests | S | erledigt |
| 19 | iOS-Gerätetest: App startet im Simulator manchmal nicht | Tests | M | beobachtet (seit 18 sieben Läufe ohne Hänger) |
| 20 | Puls in der gespeicherten Gym-Einheit (Ø, max, Zeit je Zone; Health) | Funktion | M | erledigt (freigegeben 10.12.2026) |
| 21 | Puls auf dem Sperrbildschirm (Live-Aktivität, Mitteilung) | Funktion | L | erledigt (freigegeben 10.12.2026) |
| 22 | Pause nach Puls: „bereit“, wenn der Puls gesunken ist | Funktion | S | erledigt (freigegeben 10.12.2026) |
| 23 | HRV-Messung am Morgen mit Brustgurt | Funktion | L | erledigt (freigegeben 10.12.2026) |
| 24 | Abhängigkeiten auf neue Hauptversionen | Pflege | M | erledigt (freigegeben 10.12.2026) |
| 25 | Barrierefreiheit der Puls-Funktionen (Pulssender, HRV-Messung, Pulsleiste) | Tests | S | erledigt |

---

## 1. Abruffehler bleibt stehen; Fehler auf Heute mit „Erneut versuchen“

- **Befund:** `AppModel.syncNow` setzt `lastError = null` nur nach einem erfolgreichen Garmin-Abruf
  (`lib/app/app_model.dart:245`). Wer nur WHOOP (oder WHOOP und Health) nutzt, sieht nach einem einzigen
  fehlgeschlagenen Abruf (z. B. ohne Netz) die Fehlermeldung auf „Heute“, bis die App neu startet, auch wenn alle
  späteren Abrufe klappen. Der Fehlerhinweis auf „Heute“ (`lib/features/today/today_screen.dart:246-270`) ist reiner
  Text: kein „Erneut versuchen“, kein Weg zur Diagnose („Details unter Einstellungen › Garmin-Diagnose“ – der Weg heißt
  heute Ich › Technik › Diagnose).
- **Warum es stört:** Ein veralteter Fehler lässt glauben, die Werte seien nicht aktuell; ohne Knopf bleibt nur
  „nach unten ziehen“, das nirgends steht.
- **Vorschlag:** Fehler je Quelle merken und bei Erfolg derselben Quelle löschen; Meldung mit Quelle („WHOOP: Keine
  Verbindung zum Server.“). Auf „Heute“: „Erneut versuchen“ (ruft `syncNow`) und bei Garmin-Endpunkten ein Link zur
  Garmin-Diagnose.
- **Akzeptanz:** Test im `AppModel`: WHOOP-Fehler, danach WHOOP-Erfolg → kein Fehler; Garmin-Fehler bleibt bei
  WHOOP-Erfolg stehen. Widget-Test: Fehlerkarte zeigt „Erneut versuchen“, Tippen startet den Abruf.

## 2. Einstellungen nach dem Hintergrundabruf neu einlesen

- **Befund:** Der Hintergrundabruf (`lib/services/background/background_refresh.dart:103`) öffnet über
  `createAppContainer` einen eigenen `SettingsStore` in einem eigenen Isolate. `SettingsStore` liest die Datenbank nur
  beim Öffnen (`lib/data/settings/settings_store.dart:149`), `CoachSettings` dekodiert alle Werte nur im Konstruktor
  (`lib/data/settings/coach_settings.dart:12`). Lebt die App im Hintergrund weiter (Android: WorkManager im selben
  Prozess; iOS: BGAppRefresh weckt den Prozess), behält sie nach der Rückkehr die alten Werte.
- **Folgen:** Die Wochenanalyse läuft im Hintergrund, schreibt `lastRun` und neue Empfehlungen; nach der Rückkehr hält
  die App sie für fällig (`lib/services/ai/weekly_analysis_service.dart:31`), läuft ein zweites Mal (KI-Anfrage,
  zweite Mitteilung) und überschreibt die Empfehlungen mit ihrem alten Stand. Gleiches gilt für Abrufzeitpunkte und
  alles, was der Hintergrund in die Einstellungen schreibt.
- **Vorschlag:** `SettingsStore.reload()` (wartet auf laufende Schreibvorgänge, liest alle Zeilen neu) und
  `CoachSettings.reload()` (Konstruktor-Teil als `_loadAll`, danach `notifyListeners`). Der Hintergrund setzt nach
  seinem Lauf eine Marke in der Datenbank; die App liest beim Zurückkehren neu ein, wenn die Marke neuer ist als ihr
  Stand, und zwar vor `syncIfDue` und der Wochenanalyse.
- **Akzeptanz:** Test mit zwei Speichern auf derselben SQLite-Datei: Schreiben im einen, `reload` im anderen zeigt den
  neuen Wert; eigener noch nicht geschriebener Wert geht nicht verloren. Test: Nach einem Hintergrundlauf mit
  Wochenanalyse läuft sie in der App nicht noch einmal. Label `device-test` (Start, Speicher).

## 3. Start- und Rückkehrkette robust

- **Befund:** `_RootShellState._refresh` (`lib/app/root_shell.dart:170-193`) führt nacheinander Abruf, Erinnerungen,
  Ausdauerplan, Freunde, automatisches Teilen, Update-Prüfung und Wochenanalyse aus, ohne Fehlerbehandlung.
  `EnduranceController.refresh` (`lib/features/endurance/endurance_controller.dart:75-107`) fängt Fehler des
  Garmin-Kalenderabgleichs nicht ab. Schlägt ein Schritt fehl, entfallen alle folgenden, und der Fehler geht ins
  Leere (`unawaited`).
- **Vorschlag:** Jeden Schritt einzeln absichern (Fehler ins Fehlerprotokoll aus Punkt 4). Nachtrag bei der
  Umsetzung: Der Kalenderabgleich selbst fängt Netzfehler schon ab (`syncCalendar`), unsicher sind vor allem
  Plattformteile (Widgets, Mitteilungen) und Datenbankzugriffe.
- **Akzeptanz:** Test: Scheitert ein früher Schritt (Widgets), laufen die späteren (Update-Prüfung) trotzdem, der
  Fehler steht im Protokoll.

## 4. Fehlerprotokoll auf dem Gerät

- **Befund:** `lib/main.dart` setzt weder `FlutterError.onError` noch `PlatformDispatcher.instance.onError`. Fehler
  in `unawaited`-Aufrufen und Widgets verschwinden in Release-Builds spurlos. Der Nutzer hat keinen Mac und kein
  Debugging am Gerät; Fehlerberichte sind heute nur Beschreibungen.
- **Vorschlag:** Kleines Protokoll je Benutzer im App-Support-Ordner (höchstens 200 Einträge oder 256 KB, rollierend):
  Zeit, Art, Meldung, gekürzter Stack, App-Version; **keine** Gesundheits- oder Ernährungsdaten, keine Tokens (Texte
  werden auf bekannte Muster wie `token=`, `Bearer` geprüft und geschwärzt). Ansicht unter Ich › Technik › Diagnose ›
  „Fehlerprotokoll“ mit Kopieren, Teilen und Leeren. Nichts geht automatisch an den Worker.
- **Akzeptanz:** Tests: Ein Fehler in `unawaited` landet im Protokoll; Begrenzung greift; Schwärzung greift;
  Benutzerwechsel zeigt das Protokoll des neuen Benutzers.

## 5. Heute: Lade- und Fehlerzustand

- **Befund:** Bis `_reload` fertig ist, zeigt „Heute“ nur die Überschrift (`lib/features/today/today_screen.dart:300-307`).
  Wirft eine der drei Abfragen (`ParallelWaitError`), bleibt die Seite dauerhaft leer, ohne Hinweis.
- **Vorschlag:** Platzhalter für Ringe und „Jetzt dran“ während des Ladens; bei Fehler Karte mit „Daten konnten nicht
  geladen werden“ und „Erneut versuchen“ (Fehler ins Protokoll).
- **Akzeptanz:** Widget-Tests für Laden (Platzhalter sichtbar) und Fehler (Repository wirft → Karte, Tippen lädt neu).

## 6. Gemeinsame Bausteine Laden/Leer/Fehler

- **Befund:** Die UI-Regel „Laden, Leer (ein Satz + ein Knopf), Fehler (was, was tun, ‚Erneut versuchen‘)“ ist je
  Screen selbst gebaut. „Erneut versuchen“ gibt es in 5 Dateien; viele datengetriebene Fehler zeigen nur Text, z. B.
  Liga (`motivation_views.dart:216`), Spiel (`game_views.dart:449`), KI (`ai_screen.dart:274`), Rezeptideen
  (`recipe_views.dart:208`), Vorrat (`pantry_views.dart:111`), Produktsuche (`product_search_screen.dart:270`), Wecker
  (`wake_alarm_section.dart:147`), Freunde im Verlauf (`activities_screen.dart:437`).
- **Vorschlag:** `lib/ui/state_views.dart` mit `LoadingNotice`, `EmptyNotice`, `ErrorNotice` (Titel, Satz, Knopf) im
  Clean Liquid Design; die genannten Stellen umstellen. Formularfehler (Anmelden, Import) bleiben, wie sie sind.
- **Akzeptanz:** Widget-Test je Baustein (Beschriftung, 44-pt-Knopf, große Schrift); an jeder genannten Stelle löst
  „Erneut versuchen“ das Neuladen aus (Tests für Liga, KI, Rezeptideen).

## 7. Verlauf: lange Listen flüssig

- **Befund:** Der Verlauf baut alle Zeilen auf einmal (`ListView(children: …)`,
  `lib/features/activities/activities_screen.dart:285-340`); `_feed` rechnet bei jedem Neuaufbau alles neu, auch bei
  jedem Tastendruck in der Suche. Mit „Jahr“ oder „Alles“ sind das bei Garmin plus WHOOP schnell Hunderte bis Tausende
  Zeilen.
- **Vorschlag:** `CustomScrollView` mit `SliverList.builder` je Woche (Kopf + Zeilen), Feed nur bei geänderten Daten
  neu berechnen, Filter auf dem Ergebnis.
- **Akzeptanz:** Widget-Test mit 2 000 Aktivitäten: erster Aufbau baut höchstens die sichtbaren Zeilen (Zählung über
  `find`), Suche und Wochenköpfe stimmen.
- **Umgesetzt:** Genauer hingesehen baute `ListView(children: …)` die Elemente schon erst beim Scrollen; teuer war das
  Neurechnen des Feeds (Plan-Bezug über mehrere Wochen) und das Anlegen aller Zeilen-Widgets bei jedem Neuaufbau. Der
  Test zählt deshalb zusätzlich, dass Tippen in der Suche den Feed nicht neu rechnet.

## 8. Prüfstand aktuell und mit Live-Einheit

- **Befund:** Die Bilder der Kernscreens stammen vom 25.11.2026 (Tab-Leiste noch mit „Plan“ statt „Training“); seither
  kamen Widgets, Saisonplan mit KI, Ernährungsziel u. a. dazu. Die Live-Einheit im Gym – im Training der meistbenutzte
  Screen – hat kein Bild.
- **Vorschlag:** Prüfstand neu erzeugen; neue Bilder `60-gym-live` (Satz), `61-gym-pause`, `62-gym-abschluss` mit
  Demo-Daten.
- **Akzeptanz:** `screenshots/layoutfehler.md` leer; neue Bilder in `docs/roast/screenshots.md`.
- **Umgesetzt:** Alle 272 Bilder neu (nach den Punkten 1–14, u. a. Suche unter „Ich“, Wochenstreifen der Ernährung,
  zweizeilige Aktivitätsnamen). Die Live-Einheit startet über „Freies Training“, weil die Demo keinen Gym-Plan hat.

## 9. Regel „keine Datei über 800 Zeilen“ als Test

- **Befund:** Roast-PR 22 hatte alle Dateien in `lib/features` unter 800 Zeilen gebracht; heute liegen wieder drei
  darüber: `nutrition/nutrition_controller.dart` (835), `gym/gym_controller.dart` (821), `plan/plan_screen.dart` (815).
  Kein Test hält die Regel.
- **Vorschlag:** Test in `test/ui/` (wie `ui_tokens_test.dart`), die drei Dateien sinnvoll teilen (z. B. Mahlzeiten-
  bzw. Satz-Aktionen in eigene `part`-Dateien oder Erweiterungen).
- **Akzeptanz:** Test grün, keine Verhaltensänderung (bestehende Tests grün).

## 10. Barrierefreiheit mit Daten prüfen

- **Befund:** `test/a11y/accessibility_test.dart` prüft Tap-Flächen, Beschriftungen und Kontrast nur auf den fünf
  Reitern einer frischen App ohne Daten. Ringe, „Jetzt dran“, Mahlzeiten, die Live-Einheit und „Erfassen“ werden nie
  geprüft (Roast-PR 12 nannte die Live-Einheit ausdrücklich).
- **Vorschlag:** Dieselben Richtlinien mit den Demo-Daten des Prüfstands auf Heute, Ernährung, Erfassen und der
  Live-Einheit (Satz und Pause).
- **Akzeptanz:** Tests grün; gefundene Mängel im selben PR behoben.

## 11. Durchlauf Gym

- **Befund:** `test/walkthrough/` hat Durchläufe für Heute, Plan, Verlauf, Ernährung, Rezepte, Ich, Freunde und
  Quellen, aber keinen für Gym. Die Live-Einheit hat einen einzigen Widget-Test.
- **Vorschlag:** `gym_walkthrough_test.dart`: Einheit aus „Jetzt dran“ starten, Sätze eintragen und abhaken, Pause
  überspringen, Übung ersetzen, beenden; danach „Heute erledigt“, Verlauf und Wochenfortschritt prüfen; Neustart
  mitten in der Einheit.
- **Akzeptanz:** Durchlauf grün; gefundene Fehler im selben PR behoben.
- **Umgesetzt:** Die Demo-Daten haben keinen Trainingsplan und heute keine Krafteinheit; der Durchlauf startet deshalb
  mit „Freies Training“ statt aus „Jetzt dran“. Fehler fand er keine.

## 12. Suche unter „Ich“

- **Befund:** Unter „Ich“ liegen in sieben Bereichen rund 150 Einstellungszeilen; eine Suche gibt es nicht. Wer z. B.
  „Pausenton“ oder „Sperrbildschirm“ sucht, muss raten, unter welchem Bereich es liegt.
- **Vorschlag:** Suchfeld oben unter „Ich“; Treffer mit Weg („Training und Fitness › Gym › Pausenton“) öffnen den
  Bereich. Grundlage ist ein Verzeichnis der Einträge (Titel, Stichwörter, Ziel), das ein Test gegen die Bereiche
  abgleicht.
- **Akzeptanz:** Widget-Test: „pause“ findet „Pausenton“ und öffnet den Bereich; Test, dass jeder Eintrag ein
  existierendes Ziel hat.
- **Umgesetzt:** „pause“ findet „Ton am Pausenende“ (Stichwort „Pausenton“) mit Weg „Training und Fitness › Gym“ und
  öffnet die Gym-Einstellungen direkt. Der Test öffnet alle Einträge im Saisonplan-Profil (dort gibt es alle Seiten).
  Nebenbei gefunden: Wer „Begleiter & Rangliste“ schloss, ohne bis zu den Namensfeldern zu scrollen, bekam einen Fehler
  beim Schließen; die Textfelder entstehen jetzt beim Öffnen (auch in vier Screens mit demselben Muster).

## 13. Abgeschnittene Texte bei großer Schrift

- **Befund:** `docs/roast/screenshots/abgeschnitten.md` meldet „Intervalle 6 × 800 m“ (Verlauf, kleines Android, große
  Schrift) und „Startadresse oder Ort“ (Routenplaner).
- **Vorschlag:** Zeilen umbrechen lassen bzw. Platzhalter kürzen.
- **Akzeptanz:** Prüfstand meldet beide nicht mehr.
- **Umgesetzt:** Aktivitätsnamen zweizeilig, Platzhalter umbrechend; Test mit der Schrift des Prüfstands. Die dritte
  Meldung (KI-Vorschau auf „Heute“, zwei Zeilen) ist gewollt: Der ganze Text steht unter „KI-Empfehlungen“.

## 14. Kleinkram

- `lib/app/root_shell.dart`: Kommentare nennen „vier Reiter“ und den Reiter „Aktivitäten“; Warn- und Update-Leiste
  nutzen `Colors.orange` und feste Schriftgrößen (die Token-Regel prüft nur `lib/features`).
- `worker/biome.json`: `linter.rules.recommended` ist veraltet (Biome schlägt `biome migrate` vor).
- **Akzeptanz:** Token-Test deckt auch `lib/app` ab; `npm run lint` ohne Hinweis.
- **Umgesetzt:** Die Kommentare nannten schon die fünf Reiter (inzwischen nachgeführt). Lint meldete zusätzlich ein
  `any` in `test/usage.test.ts`; es ist durch einen Typ ersetzt.

## 15. Live-Puls per Bluetooth – erledigt (freigegeben am 10.12.2026)

- **Befund:** Seit der neuen Live-Aktivität offen (Abschnitt 8); Voraussetzung für Puls- und Lauf-Karten auf dem
  Sperrbildschirm und für Puls in der Live-Einheit.
- **Warum Freigabe:** neue Abhängigkeit (BLE), Bluetooth-Berechtigung auf beiden Plattformen, Akkuverbrauch, Test nur
  am Gerät möglich.
- **Umsetzung:** Neue Seite *Ich › Training und Fitness › Pulssender*: suchen, koppeln, Verbindung und Puls sehen,
  trennen, vergessen; dazu die HFmax, nach der die Zonen gerechnet werden. In der Live-Einheit zeigt eine Leiste über
  den Satzknöpfen Puls und Zone (nur mit gekoppeltem Sender). Verbunden wird nur, solange Live-Einheit oder
  Einstellungsseite offen sind; bricht die Verbindung ab, versucht die App es nach 2, 5 und 10 s erneut, danach
  „Verbinden“ zum Antippen. Bibliothek `universal_ble` (BSD-3); die Bluetooth-Schicht steckt hinter einer eigenen
  Schnittstelle, Tests laufen mit einer Attrappe.
- **Noch nicht:** Puls auf dem Sperrbildschirm (Live-Aktivität/Benachrichtigung) und Puls in der gespeicherten
  Einheit. Ob Kopplung und Empfang mit echten Sendern klappen, zeigt erst der Gerätetest.

## 16. Standard-Ernährungsweise abfragen – erledigt (freigegeben am 10.12.2026)

- **Befund:** Standard ist „Pescetarisch“ (`coach_core/lib/src/nutrition/nutrition_settings.dart`), eine persönliche
  Vorgabe für alle neuen Benutzer (Roast B-22, F-5 bewusst offen gelassen).
- **Vorschlag:** In der Einrichtung fragen; bestehende Benutzer behalten ihren Wert (gespeichert oder bisheriger
  Standard).
- **Genauer Befund bei der Umsetzung:** Die Einrichtung fragte bereits – als Auswahlliste „Ernährung“ zwischen Gewicht,
  Größe und Alter, vorbelegt mit „Alles“. Neue Benutzer bekamen also schon „Alles“, sahen die Wahl aber leicht nicht.
- **Umsetzung:** Eigene Frage „Wie isst du?“ unter „Über dich“ mit den vier Möglichkeiten zum Antippen und dem Hinweis,
  wofür sie gilt; die Zusammenfassung zeigt die Wahl. Der Standard beim Lesen bleibt „Pescetarisch“ (alte Sicherungen,
  Bestandsnutzer). Dabei gefunden: Jeder Schritt übernahm die Scrollposition des vorigen – nach „Über dich“ lag im
  Wochenplan die Tagesauswahl außerhalb des Bildes; behoben.

---

Die Punkte 17–24 kamen am 10.12.2026 bei der Arbeit an Punkt 15 dazu.

## 17. Zeile „Pulssender“ – erledigt (mit Punkt 15)

- **Befund:** Die Zeile unter *Ich › Training und Fitness* las den gekoppelten Sender nur beim Aufbau der Seite; nach dem
  Koppeln stand bis zum nächsten Öffnen „Brustgurt oder Uhr per Bluetooth“.
- **Umsetzung:** Eigene Zeile, die nur den Namen beobachtet; Test koppelt, kehrt zurück und vergisst.

## 18. Gerätetest nach jedem Merge – erledigt

- **Befund:** Der Gerätetest lief nur mit Label und montags. Nach den PRs #194–#205 (ohne Label) scheiterte der iOS-Lauf
  unbemerkt am Testhelfer `reveal` (zwei Treffer für „Haferflocken“); weil `main` die Fehlerbehandlung des Testgerüsts
  ersetzt, hing er dabei ohne Meldung bis zum Zeitlimit (beides mit Punkt 15 behoben).
- **Umsetzung:** Gerätetest auch nach jedem Merge nach `main`, der die App ändert; eigenes Zeitlimit von 30 min für den
  iOS-Testschritt und bei Fehlschlag das Protokoll des Simulators (App und Absturzberichte) im Lauf;
  `upload-artifact@v7` wie in den anderen Workflows (keine Node-20-Warnung mehr).

## 19. iOS-Gerätetest: App startet im Simulator manchmal nicht – offen

- **Befund:** In drei von sechs Läufen (7.12. auf `main` ohne Bluetooth, 10.12. zweimal) verband sich der Treiber nach
  dem Bau nie mit der App; keine Zeile der App im Protokoll. Ursache unbekannt (Absturz beim Start oder Werkzeug).
- **Vorgehen:** Mit dem Protokoll aus Punkt 18 beim nächsten Hänger die Ursache suchen.
- **Stand 10.12.2026:** Seit dem Protokoll (Punkt 18) sieben iOS-Läufe ohne Hänger, auch mit Bluetooth im Hintergrund
  (21) und den neuen Health-Pods (24). Abgebrochene Läufe sind von neueren Pushes ersetzt, keine Hänger. Der Punkt
  bleibt zur Beobachtung offen; beim nächsten Fehlschlag liegt das Simulator-Protokoll als Artefakt bei.

## 20. Puls in der gespeicherten Gym-Einheit – erledigt

- **Umsetzung:** Mit gekoppeltem Pulssender zeichnet die App den Puls auf, solange eine Einheit offen ist – auch wenn
  die Live-Einheit gerade nicht angezeigt wird. Beim Beenden kommen Durchschnitt, Maximum, gemessene Zeit, Zeit je Zone
  und der Durchschnitt je Minute in die Einheit (neues optionales Feld `heartRate`). Anzeige im Abschluss und in der
  gespeicherten Einheit (Abschnitt „Puls“ mit Zonenbalken und Verlauf); an Apple Health bzw. Health Connect gehen die
  Minutenwerte als Herzfrequenz zum Workout.
- **Robust:** Zwischenstand alle 30 s auf dem Gerät (übersteht einen Neustart der App); Lücken ohne Puls zählen nicht;
  weniger als eine Minute Messung speichert keinen Puls; ein Fehler beim Puls verhindert weder Speichern noch Health.

## 22. Pause nach Puls – erledigt

- **Umsetzung:** Option unter *Ich › Training und Fitness › Gym › Pause nach Puls*. Mit Pulssender endet die Satzpause,
  sobald der Puls 3 s unter der Schwelle liegt – frühestens nach 30 s, spätestens nach der eingestellten Zeit; Ton und
  Vibration wie nach Ablauf. Schwelle automatisch 60 % der maximalen Herzfrequenz (auf 5 bpm gerundet, ohne HFmax
  110 bpm) oder eigener Wert. Die Pulsleiste zeigt in der Pause „bereit unter …“.

## 21. Puls auf dem Sperrbildschirm – erledigt

- **Umsetzung:** Mit gekoppeltem Pulssender steht der Puls in der Live-Aktivität (iOS: Kopf der Karte mit Zone, in der
  Dynamic Island statt der Hantel) bzw. in der Mitteilung der laufenden Einheit (Android: „♥ 128 · Zone 3“ vor dem
  Text). Gedrosselt: höchstens alle 5 s und nur bei 2 bpm Änderung oder neuer Zone; fällt der Puls weg, sofort.
- **Hintergrund:** iOS mit Hintergrundmodus `bluetooth-central` (ohne Wiederherstellung durch das System), Android mit
  einem Vordergrunddienst `connectedDevice`, solange die Einheit mit Pulssender läuft. Damit laufen auch Aufzeichnung
  (Punkt 20) und „Pause nach Puls“ (Punkt 22) bei gesperrtem Bildschirm weiter.

## 23. HRV-Messung am Morgen – erledigt

- **Umsetzung:** Seite „HRV-Messung“ (aus *Pulssender*, dort ohne gekoppelten Sender gesperrt, und mit Sender aus dem
  Morgenbericht): 1 Minute zur
  Ruhe kommen, 1 Minute messen, RMSSD aus den RR-Intervallen mit Filter für Extraschläge und verlorene Schläge.
  Ergebnis mit Puls und üblichem Bereich (ab 5 Messungen), eine Messung je Tag, gespeichert unter
  `coach.hrvMeasurements` (mit der Sicherung).
- **Erholung:** Liefert kein Anbieter eine HRV des Tages, gilt die Messung als HRV des Tages – damit rechnen
  Morgenbericht, HRV-Trend und Erholung auch ohne WHOOP oder Garmin-HRV.

## 24. Abhängigkeiten – erledigt

- **Im erlaubten Rahmen:** `flutter pub upgrade` und `dart pub upgrade` (u. a. drift 2.36, go_router 18.2, flutter_map
  8.4, file_picker 13.6, flutter_local_notifications 23.0.4, sqlite3 3.9); der erzeugte Datenbankcode bleibt gleich.
  Zwei neue Hinweise auf veraltete Aufrufe: Kartenquelle mit `SimpleAttributionLayer`, Ordnerwahl der Sicherung
  bewusst weiter mit Pfad.
- **Hauptversionen:** `health` 14 (Lesefehler werfen jetzt; gesperrtes iPhone und fehlende Hintergrund-Erlaubnis
  bleiben still, Puls zu Workouts optional) und `cupertino_icons` 2. `geolocator` 14.2 lässt sich mit den übrigen
  Paketen noch nicht auflösen; die übrigen der 62 Pakete sind indirekte Abhängigkeiten, die mit ihren Paketen
  kommen.

## 25. Barrierefreiheit der Puls-Funktionen – erledigt

- **Befund:** Die neuen Seiten aus 15–23 standen in keinem Test für Barrierefreiheit oder große Schrift. Ein neuer
  Test (`test/a11y/accessibility_pulse_test.dart`) prüft Pulssender, HRV-Messung (Start, läuft, Ergebnis,
  Fehlschlag) und die Pulsleiste der Live-Einheit (Satz, Pause nach Puls) auf dem iPhone und auf einem kleinen
  Android-Gerät mit großer Schrift, mit der Prüfstand-Schrift Inter. Er fand vier Fehler:
  - Rote Texte („Vergessen“, „Löschen“, „Konto löschen“ …) hatten im hellen Modus nur ~3,5 : 1 → kontrastreiches
    Systemrot `#D70015` (~5,4 : 1), wie 2026-11-24 beim Akzentblau.
  - Umschalter „Fokus/Liste“ der Live-Einheit mit echter Schrift nur 40 pt hoch (Dichte „kompakt“) → Dichte aus dem
    Theme, 44 pt.
  - „bereit unter 115“ in der Pulsleiste bei großer Schrift abgeschnitten → bricht um.
  - Nebentexte direkt auf den getönten Lichtflecken des Hintergrunds 4,46 : 1 → Deckkraft 78 % statt 74 %.
- **Prüfstand:** Bleibt ohne Puls-Bilder; der Test deckt Überlauf und Abschneiden mit derselben Schrift in jeder CI
  ab.
