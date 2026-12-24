---
name: software-factory
description: Baut die Tickets einer Spec aus docs/specs/ mit bis zu vier Subagenten gleichzeitig, lässt Code und UI von anderen Agenten prüfen, bessert nach und führt alles zu einer PR zusammen. Nur verwenden, wenn der Nutzer die Factory starten oder fortsetzen will.
argument-hint: "docs/specs/<slug>.md"
allowed-tools: Bash(node "${CLAUDE_SKILL_DIR}/scripts/factory.mjs" *)
---

# Software Factory

Spec: $ARGUMENTS

Fehlt der Pfad, nimm die einzige Spec in `docs/specs/` mit offenen Tickets; bei mehreren frage. Gibt es keine, verweise
auf `/grill-me`.

Du leitest die Factory und schreibst selbst keinen App-Code. `F` steht unten für
`node "${CLAUDE_SKILL_DIR}/scripts/factory.mjs"`, `SPEC` für den Pfad der Spec.

| Agent | Aufgabe | Modell |
|---|---|---|
| `factory-coder` | setzt ein Ticket um und bessert nach | laut Ticket, sonst Sonnet |
| `factory-code-reviewer` | prüft Verhalten, Tests und Architektur | Sonnet |
| `factory-ui-reviewer` | prüft Bilder und UI-Regeln, nur bei „UI: ja“ | Sonnet |

**Höchstens vier Subagenten laufen gleichzeitig**, Coder und Reviewer zusammengezählt.

Kennt die Sitzung diese Agententypen nicht, nimm `general-purpose` mit demselben Modell und stelle dem Auftrag voran:
„Deine Rolle steht in `.claude/agents/<name>.md` (absoluter Pfad). Lies sie zuerst ganz und handle genau danach. Starte
keine weiteren Agenten.“

## 1. Vorbereiten

1. Du bist auf einem Feature-Branch, `git status` ist bis auf die Spec leer. Ist die Spec nicht committet, committe sie.
2. `bash "${CLAUDE_SKILL_DIR}/scripts/setup.sh"` richtet Flutter und die Pakete ein. Scheitert es, sag dem Nutzer,
   was fehlt, und starte nicht: Ungeprüfter Code geht nicht weiter.
3. `F check SPEC`, dann `F recover SPEC` (nach einem Abbruch), dann `F plan SPEC`. Zeige die Reihenfolge kurz und fang
   ohne Rückfrage an. Passt die Spec nicht mehr zum Code, kläre das vorher mit dem Nutzer.

## 2. Schleife

Wiederhole bei jeder Rückmeldung eines Agenten, bis nichts mehr läuft und nichts mehr startbar ist. Freie Plätze gehen
zuerst an Nachbesserungen, dann an Reviews, dann an neue Tickets. Warte nicht auf ganze Wellen.

**Neues Ticket:** `F next SPEC <freie Plätze>`, dann je Ticket `F start SPEC T1`. Die Ausgabe ist der Auftrag. Starte
`factory-coder` im Hintergrund mit `model` laut Ticket und gib die Ausgabe **vollständig und unverändert** mit, dazu
nur, was der Agent sonst nicht wissen kann (etwa Hinweise aus fertigen Tickets).

**Coder fertig:** `F verify SPEC T1`. Gemeldete Probleme gehen zurück an denselben Coder. Hinweise auf Dateien außerhalb
des Tickets beurteilst du selbst: Überschneiden sie sich mit einem laufenden Ticket, warne dessen Coder. Ist alles
gut, starte `factory-code-reviewer` und bei „UI: ja“ gleichzeitig `factory-ui-reviewer`, jeweils mit der Ausgabe von
`F brief SPEC T1` und der Übergabe des Coders.

**Reviews da:** Warte, bis alle Reviews des Tickets vorliegen.

- Alle `VERDIKT: FREIGABE` → `F merge SPEC T1`, dann den Branch pushen, damit nichts verloren geht.
- `VERDIKT: NACHBESSERN` → alle Punkte unter „Muss“ gesammelt per `SendMessage` an denselben Coder. Ist er nicht mehr
  erreichbar, starte einen neuen mit `F brief`, der letzten Übergabe und den Punkten. Danach wieder `verify`, dann
  prüfen die Reviewer erneut, die etwas beanstandet hatten. Hat die Nachbesserung Sichtbares geändert, prüft auch der
  UI-Reviewer erneut.
- Hält der Coder einen Punkt mit Begründung für falsch, entscheidest du anhand von Spec und Code.
- Liegt der Fehler in der Spec selbst, entscheide im Sinn ihres Ziels, passe das Ticket samt „Dateien“ an und gib die
  Entscheidung dem Coder mit. Ändert sie, was der Nutzer sieht oder wollte, blockiere das Ticket und frage.
- Nach drei Runden ohne Freigabe: `F block SPEC T1`.

**Konflikt beim Merge:** Der Coder übernimmt den Integrationsbranch in seine Arbeitskopie, löst den Konflikt und testet
erneut. War die Lösung mehr als ein Zusammenlegen, prüft der Code-Reviewer noch einmal.

**Rückfrage oder Blockade:** Beantworte aus Spec und Code, was geht. Braucht es den Nutzer, blockiere das Ticket, baue
die unabhängigen Tickets weiter und frage gesammelt. Nach der Antwort `F reopen SPEC T1`; die Arbeit bleibt erhalten.

Melde dem Nutzer je zusammengeführtem Ticket eine Zeile.

## 3. Abschluss

1. Alles zusammen prüfen: `dart format lib test packages` (keine Änderung), `flutter analyze`, `flutter test`,
   `dart test` in `packages/coach_core`; bei Änderungen in `worker/` auch dort Lint, Typen und Tests. Fehler behebt ein
   `factory-coder` in einem neuen Ticket, das du an die Spec anhängst.
2. Aus den Übergaben in einem Zug nachführen: Zeile in Abschnitt 8 von `docs/migrationsplan.md`, Abschnitt in
   `docs/decisions.md`, Funktionsübersicht in `AGENTS.md`, sofern sich dort etwas ändert.
3. Eine PR für die ganze Spec, danach nach den CI-Regeln in `AGENTS.md`. Mit blockierten Tickets bleibt sie ein Entwurf.
4. Bericht an den Nutzer: was gebaut ist, was blockiert ist und warum, Runden je Ticket, offene Punkte unter „Kann“.
