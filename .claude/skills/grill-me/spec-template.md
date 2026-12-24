# Spec: <Titel>

Stand: <JJJJ-MM-TT>

## Ziel

<Zwei bis vier Sätze: Welches Problem hat wer, und was ist danach anders?>

## Entscheidungen

- **<Frage>:** <Antwort des Nutzers oder begründete Annahme, dann mit „(Annahme)“>

## Nicht im Umfang

- <Was ausdrücklich nicht gebaut wird>

## Technischer Kontext

- <Vorhandene Klassen, Bausteine und Muster mit Pfad, an die alle Tickets anschließen>

## Tickets

### T1: <Titel als Ergebnis>

- **Status:** offen
- **Abhängig von:** –
- **UI:** nein
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `packages/coach_core/lib/src/<bereich>`, `packages/coach_core/test/<bereich>_test.dart`

**Ziel:** <Ein bis drei Sätze: Was kann die App danach?>

**Kontext:** <Vorbild im Code mit Pfad, Schnittstellen mit Namen und Typen, auf die andere Tickets bauen>

**Akzeptanzkriterien:**

- [ ] <Beobachtbares Verhalten mit konkreten Werten>
- [ ] <Verhalten im Randfall: leer, Fehler, ohne Health, beide Modi>

**Tests:** <Testdatei und die Fälle, die sie abdecken muss>

### T2: <Titel als Ergebnis>

- **Status:** offen
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `lib/features/<bereich>`, `test/features/<bereich>_test.dart`, `test/screenshots/screenshots_test.dart`

**Ziel:** <…>

**Kontext:** <Screen, Route und Bausteine; Name des Bildes im Prüfstand für den UI-Review>

**Akzeptanzkriterien:**

- [ ] <Laden, Leer und Fehler>
- [ ] <…>

**Tests:** <…>
