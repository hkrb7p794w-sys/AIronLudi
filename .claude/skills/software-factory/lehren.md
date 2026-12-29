# Lehren aus Reviews

Gepflegt von der Software Factory am Ende jeder Spec. **Regeln** bekommt jeder Agent mit seinem Auftrag, deshalb höchstens
15 kurze Sätze. **Beobachtet** sammelt Funde, die noch keine Regel sind: Beim zweiten Mal wird daraus eine Regel. Was ein
Test oder Linter abfangen kann, gehört dorthin statt hierher.

## Regeln

- Prüfe zu jedem neuen Test, dass er ohne deine Änderung scheitert; das gilt auch für „erscheint nicht“ und „bleibt gleich“.
- Prüfe Sichtbares mit langen Texten auf 320 bis 360 pt Breite und mit großer Schrift: kein Umbruch mitten im Wort, nichts
  gequetscht oder abgeschnitten.
- Tests hängen nicht von heutigem Datum, Wochentag oder Uhrzeit ab; setze den Tag oder die Zeit im Test selbst.
- Tests gehen über den echten Knopf und die ganze App (`app(…)`), nicht über den Controller allein; Attrappen verhalten sich wie das
  Original, auch bei Verzögerung und Fehlern.
- Zeige nie `'$error'` oder `toString()` einer Ausnahme an, sondern `userErrorText`.
- Antworten können spät kommen: Prüfe nach jedem `await`, ob Screen, Benutzer und Anfrage noch gelten.
- Gespeicherte und eingelesene Werte brauchen dieselbe Bereichsprüfung wie Eingaben; leere Listen vor `first` und `reduce` abfangen.
- Bewerte und warne erst, wenn genug Daten da sind, und kennzeichne Schätzungen und eigene Angaben an jeder Stelle, auch im Export.
- Neue Pflichtangaben als Pflichtparameter, damit der Compiler alle Aufrufer meldet.

## Beobachtet

- 1× Funktion neu gebaut, die es unter anderem Namen schon gab (Probelauf 24.12.2026)
- 1× `findsOneWidget` in einer `ListView` übersah ein Duplikat, weil Zeilen außerhalb des Bildes nicht gebaut werden (Probelauf 24.12.2026)
- 1× Seite wurde länger, vorhandene Tests tippten danach ins Leere, weil das Ziel außerhalb des Bildes lag (Kurze Wege, T4)
- 1× Platzhalter aus dem Plan als echte Daten vorgeschlagen (Kurze Wege, T6)
- 1× `ColoredBox` ohne Kind hatte in einer Zeile die Höhe 0, Balken waren unsichtbar (Release-Prüfung, T21)
- 1× `RemoteViews` ließen beim erneuten Anwenden ausgeblendete Felder stehen (Release-Prüfung, T20)
- 1× Controller direkt nach `showDialog` entsorgt, während der Dialog noch ausblendet (Release-Prüfung, T13)
- 1× `autoDispose`-Provider ohne Zuhörer während eines `await` verworfen (Release-Prüfung, T25)
- 1× Zustand hing an der Uhrzeit und war nach der Rückkehr in die App veraltet (Kurze Wege, T6)
- 1× Ampelfarbe als Textfarbe mit zu wenig Kontrast statt `AppColors.goodFill` bzw. Textfarbe (Kurze Wege, T4)
- 1× Menü öffnete am Rand der Zeile, weil der Kontext der Zeile statt des Knopfs als Anker diente (Kurze Wege, T3)
- 1× Test traf nur einen von zwei Zweigen einer Regel, die Übergabe eines Werts zwischen App und `coach_core` blieb unbelegt (Rampentest, T1)
- 1× Schutzzweige gegen hängende Zustände (Fehler beim Neuaufbau, Zeitgrenze) ohne Test (Rampentest, T2)
