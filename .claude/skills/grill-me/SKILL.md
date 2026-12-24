---
name: grill-me
description: Fragt den Nutzer zu einer Idee aus, bis Ziel, Umfang und Randfälle klar sind, und schreibt daraus eine Spec mit Tickets nach docs/specs/ für die Software Factory. Verwenden bei „grill me“, „frag mich aus“, „ich habe eine Idee für die App“ oder wenn eine Spec oder Tickets entstehen sollen.
argument-hint: "[Idee]"
---

# Grill me

Idee: $ARGUMENTS

Fehlt die Idee, frage zuerst danach. Du schreibst hier keinen App-Code. Ergebnis ist eine Datei
`docs/specs/<slug>.md`, mit der Agenten ohne Rückfragen arbeiten können.

## 1. Erst lesen, dann fragen

Sieh nach, was es schon gibt: Funktionsübersicht in `AGENTS.md`, passende Abschnitte in `docs/decisions.md`, die
betroffenen Ordner in `lib/features/` und `packages/coach_core/lib/src/`. Suche dabei auch nach englischen Namen und
verwandten Begriffen: Halbfertiges und Doppeltes fällt sonst erst im Review auf. Was der Code beantwortet, fragst du nicht.
Widerspricht die Idee einer früheren Entscheidung oder gibt es die Funktion schon, sprich das als Erstes an.

## 2. Ausfragen

Stelle die Fragen mit `AskUserQuestion`, ohne das Werkzeug als normale Nachricht.

- Je Runde ein bis vier Fragen, die nicht voneinander abhängen. Folgefragen erst nach der Antwort.
- Zuerst die Frage, deren Antwort am meisten verändert: Problem und Nutzen vor Umfang, Umfang vor Details.
- Zu jeder Frage deine Empfehlung als erste Option, mit der Folge jeder Option in einem Satz.
- Frage konkret: „Was zeigt die Karte an einem Ruhetag?“ statt „Gibt es Randfälle?“.
- Hake nach bei vagen Antworten („schneller“, „schöner“, „wie bei X“): Woran merkst du, dass es fertig ist?
- Widersprich, wenn etwas unnötig groß, widersprüchlich oder gegen die Grundregeln ist, und nenne die kleinere Lösung.
- Der Nutzer entscheidet über Verhalten und Aussehen. Technische Details entscheidest du und hältst sie fest.

Geh diese Punkte durch und lass weg, was nicht zutrifft oder schon klar ist:

| Bereich | Offen, solange unklar ist … |
|---|---|
| Problem | wer es wann braucht und was heute stört |
| Erfolg | welches beobachtbare Verhalten „fertig“ bedeutet |
| Umfang | was die kleinste nützliche Fassung ist und was ausdrücklich nicht dazugehört |
| Ort | in welchem Reiter die Funktion wohnt und wie man hinkommt |
| Ablauf | was Schritt für Schritt passiert, auch Abbrechen und Rückgängig |
| Zustände | Laden, Leer, Fehler, offline, ohne Health, ohne Garmin, ohne Konto |
| Daten | was gespeichert wird, je Benutzer, Sicherung, Datenschutz, Folgen für vorhandene Daten |
| Regeln | Formeln, Grenzwerte und wer entscheidet (Regel, nicht KI) |
| Plattformen | iOS, Android, Tablet, Widgets, Uhr |
| Modi | Saisonplan und persönlich |

Hör auf, wenn keine offene Antwort mehr ein Ticket ändern würde. Sagt der Nutzer vorher „reicht“, triff für den Rest
Annahmen und kennzeichne sie.

## 3. Spec schreiben

Fasse das Ergebnis in höchstens zehn Zeilen zusammen. Schreibe dann `docs/specs/<slug>.md` genau nach
`${CLAUDE_SKILL_DIR}/spec-template.md`. Überschriften und Feldnamen bleiben unverändert, weil die Factory sie liest.
Der Slug besteht aus Kleinbuchstaben, Ziffern und Bindestrichen. Das Repo ist öffentlich: keine Zugangsdaten, keine
Gesundheitsdaten und nichts Persönliches in die Spec.

So schneidest du Tickets:

- Ein Ticket ist ein Ergebnis, das für sich getestet und zusammengeführt werden kann. Faustregel: höchstens etwa zehn
  Dateien. Größeres teilen, Kleinkram zusammenlegen.
- Reihenfolge nach Schichten: Logik in `coach_core`, dann Speicher und Dienste, dann Screens, dann Feinschliff.
- Lege Namen und Typen gemeinsamer Schnittstellen im Ticket fest, das sie baut, und nenne sie in den Tickets, die sie
  nutzen.
- Unabhängige Tickets sollen verschiedene Dateien anfassen, dann laufen sie gleichzeitig. Unter **Dateien** stehen
  alle Dateien und Ordner, die das Ticket ändert, mit Tests. Überschneiden sie sich, arbeitet die Factory
  nacheinander. Typische gemeinsame Dateien: `lib/app/router.dart`, `lib/services/providers.dart`, `lib/data/db`,
  `packages/coach_core/lib/coach_core.dart`, `test/screenshots/screenshots_test.dart`, `worker/src/index.ts`.
- **UI: ja**, sobald sich etwas Sichtbares ändert. Dann nennt der Kontext das Bild im Prüfstand
  (`test/screenshots/screenshots_test.dart`); fehlt es, gehört ein neuer `Shot` zum Ticket.
- **Modell:** `sonnet` ist Standard. `opus` nur bei kniffliger Rechnung, Nebenläufigkeit oder nativen Brücken, `haiku` für
  mechanische Änderungen nach Vorbild.
- **Umfang:** `klein` für überschaubare Tickets ohne UI mit höchstens drei Dateien, sonst `normal`. Kleine Tickets bekommen
  ein kürzeres Review und kosten weniger. Im Zweifel `normal`.
- Akzeptanzkriterien sind prüfbar und enthalten konkrete Werte. „Sieht gut aus“ ist keins.
- Kein Ticket für `docs/migrationsplan.md`, `docs/decisions.md` oder `AGENTS.md`: Die pflegt die Factory am Ende.

## 4. Prüfen und übergeben

```sh
node .claude/skills/software-factory/scripts/factory.mjs check docs/specs/<slug>.md
node .claude/skills/software-factory/scripts/factory.mjs plan docs/specs/<slug>.md
```

Behebe gemeldete Fehler. Lass die Spec dann vom Agenten `factory-spec-reviewer` prüfen (kennt die Sitzung ihn nicht:
`general-purpose` mit Modell `sonnet` und dem Auftrag, `.claude/agents/factory-spec-reviewer.md` zu lesen und genau danach zu
handeln). Behebe jedes „Muss“, stelle dem Nutzer jede „Frage“ und lass Geändertes erneut prüfen, höchstens dreimal. Danach
vermerkt `factory.mjs approve docs/specs/<slug>.md` die Prüfung im Kopf der Spec. Nach jeder inhaltlichen Änderung ist sie
hinfällig, dann prüfe und vermerke neu.

Will der Nutzer die Kosten deckeln, trage im Kopf unter „Stand“ die Zeile `Token-Budget: <Zahl>` ein; ohne Wunsch lässt du
sie weg. Anhaltspunkt: 300.000 bis 500.000 Tokens je normales Ticket mit Reviews.

Zeige dem Nutzer dann Tickets, Reihenfolge und deine Annahmen, arbeite Änderungswünsche ein
und committe die Spec (`docs(specs): …`). Nenne zum Schluss den nächsten Schritt:
`/software-factory docs/specs/<slug>.md`. Starte die Factory nicht selbst.
