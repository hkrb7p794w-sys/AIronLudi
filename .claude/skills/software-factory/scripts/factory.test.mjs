import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import {
  addedComments,
  Factory,
  isApproved,
  isKnownTest,
  nextTickets,
  overlaps,
  parseDartReport,
  parseSpec,
  parseTapReport,
  parseVitestReport,
  planWaves,
  validate,
  withApproval,
  withStatus,
} from "./factory.mjs";

const ticket = (id, { status = "offen", dependsOn = "–", ui = "nein", model = "sonnet", files = `lib/${id}`, size = "normal" } = {}) => `### ${id}: Titel ${id}

- **Status:** ${status}
- **Abhängig von:** ${dependsOn}
- **UI:** ${ui}
- **Modell:** ${model}
- **Umfang:** ${size}
- **Dateien:** ${files}

**Ziel:** Etwas.

**Akzeptanzkriterien:**

- [ ] Es geht.

**Tests:** Ein Test.
`;

const spec = (...tickets) => `# Spec: Probe\n\nStand: 2026-12-24\n\n## Ziel\n\nProbe.\n\n## Tickets\n\n${tickets.join("\n")}`;
const parsed = (...tickets) => parseSpec(spec(...tickets)).tickets;
const ids = (tickets) => tickets.map((entry) => entry.id);

function repository(t, ...tickets) {
  const root = realpathSync(mkdtempSync(join(tmpdir(), "factory-")));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const git = (cwd, ...args) => execFileSync("git", args, { cwd, encoding: "utf8", stdio: "pipe" }).trim();
  const write = (base, path, content) => {
    mkdirSync(dirname(join(base, path)), { recursive: true });
    writeFileSync(join(base, path), content);
  };
  git(root, "init", "-q", "-b", "main");
  git(root, "config", "user.email", "test@example.com");
  git(root, "config", "user.name", "Test");
  git(root, "config", "commit.gpgsign", "false");
  write(root, ".gitignore", "/.factory/\n");
  write(root, "lib/shared.dart", "const a = 1;\n");
  write(root, "docs/specs/probe.md", withApproval(spec(...tickets), "2026-12-24"));
  git(root, "add", ".");
  git(root, "commit", "-qm", "start");
  git(root, "checkout", "-qb", "feature");
  const path = join(root, "docs/specs/probe.md");
  const commit = (id, file, content) => {
    const cwd = new Factory(path).worktree(id);
    write(cwd, file, content);
    git(cwd, "add", ".");
    git(cwd, "commit", "-qm", `feat: ${id}`);
  };
  return { root, path, git, commit, factory: () => new Factory(path) };
}

test("liest Kopf, Felder und Tickets", () => {
  const result = parseSpec(spec(ticket("T1"), ticket("T2", { dependsOn: "T1", ui: "ja", files: "`lib/a`, `lib/b.dart`" })));
  assert.match(result.header, /# Spec: Probe/);
  assert.doesNotMatch(result.header, /T1/);
  assert.deepEqual(result.tickets[0].dependsOn, []);
  assert.deepEqual(result.tickets[1].dependsOn, ["T1"]);
  assert.deepEqual(result.tickets[1].files, ["lib/a", "lib/b.dart"]);
  assert.deepEqual(validate(result), []);
});

test("nimmt spätere Abschnitte in den Kopf und liest Windows-Zeilenenden", () => {
  const text = `${spec(ticket("T1"))}\n## Offene Punkte\n\nNichts.\n`.replaceAll("\n", "\r\n");
  const result = parseSpec(text);
  assert.match(result.header, /Offene Punkte/);
  assert.doesNotMatch(result.tickets[0].text, /Offene Punkte/);
  assert.deepEqual(validate(result), []);
  assert.match(withStatus(text, "T1", "erledigt"), /\*\*Status:\*\* erledigt\r\n/);
});

test("die Vorlage lässt sich lesen und ist gültig", () => {
  const template = readFileSync(new URL("../../grill-me/spec-template.md", import.meta.url), "utf8");
  assert.deepEqual(validate(parseSpec(template)), []);
});

test("meldet Fehler in der Spec", () => {
  const broken = ticket("T2", { status: "fertig", dependsOn: "T9", ui: "", model: "gpt", files: "–" }).replace("Es geht.", "");
  const problems = validate({ tickets: parsed(ticket("T1"), ticket("T1"), broken) }).join("\n");
  for (const part of ["doppelt", "fertig", "T9", "UI", "gpt", "Dateien", "Akzeptanzkriterien"]) assert.match(problems, new RegExp(part));
  assert.throws(() => parseSpec("# Spec"), /Tickets/);
  assert.throws(() => parseSpec(spec("### Ohne Nummer\n")), /Ungültige/);
});

test("meldet Kreise", () => {
  const tickets = parsed(ticket("T1", { dependsOn: "T2" }), ticket("T2", { dependsOn: "T1" }));
  assert.match(validate({ tickets }).join(), /T1 → T2 → T1/);
});

test("erkennt Überschneidungen an Ordnern, nicht an Namensanfängen", () => {
  const [folder, inside, similar, glob] = parsed(
    ticket("T1", { files: "`lib/gym/`" }),
    ticket("T2", { files: "lib/gym/a.dart" }),
    ticket("T3", { files: "lib/gym_extra" }),
    ticket("T4", { files: "lib/gym/*.dart" }),
  );
  assert.equal(overlaps(folder, inside), true);
  assert.equal(overlaps(folder, similar), false);
  assert.equal(overlaps(glob, inside), true);
});

test("startet höchstens vier und die längste Kette zuerst", () => {
  const tickets = parsed(...["T1", "T2", "T3", "T4", "T5"].map((id) => ticket(id)), ticket("T6", { dependsOn: "T5" }));
  assert.deepEqual(ids(nextTickets(tickets)), ["T5", "T1", "T2", "T3"]);
  assert.deepEqual(ids(nextTickets(tickets, 1)), ["T5"]);
  assert.deepEqual(ids(nextTickets(tickets, 0)), []);
});

test("rechnet laufende Tickets an und meidet deren Dateien", () => {
  const tickets = parsed(
    ticket("T1", { status: "in Arbeit" }),
    ticket("T2", { status: "in Arbeit" }),
    ticket("T3", { files: "lib/T1/a.dart" }),
    ticket("T4"),
    ticket("T5"),
    ticket("T6"),
  );
  assert.deepEqual(ids(nextTickets(tickets)), ["T4", "T5"]);
});

test("plant Wellen und nennt, was hinter einer Blockade liegt", () => {
  const plan = planWaves(
    parsed(
      ticket("T1"),
      ticket("T2", { files: "lib/T1" }),
      ticket("T3", { dependsOn: "T1, T2" }),
      ticket("T4", { status: "blockiert" }),
      ticket("T5", { dependsOn: "T4" }),
    ),
  );
  assert.deepEqual(plan, { waves: [["T1"], ["T2"], ["T3"]], stuck: ["T4", "T5"] });
});

test("ändert nur den Status des gemeinten Tickets", () => {
  const { tickets } = parseSpec(withStatus(spec(ticket("T1"), ticket("T10")), "T1", "erledigt"));
  assert.deepEqual(tickets.map((entry) => entry.status), ["erledigt", "offen"]);
  assert.throws(() => withStatus(spec(ticket("T1")), "T2", "offen"), /T2/);
});

test("findet neue Kommentare, aber keine Direktiven, Links oder erzeugten Dateien", () => {
  const diff = [
    "diff --git a/lib/a.dart b/lib/a.dart",
    "+++ b/lib/a.dart",
    "@@ -0,0 +5,7 @@",
    "+/// Doku",
    "+final url = 'https://example.com';",
    "+run(); // Hinweis",
    "+// ignore: avoid_print",
    "+final product = a",
    "+    * b;",
    "+++ counter;",
    "+// nach dem Zähler",
    "diff --git a/lib/a.g.dart b/lib/a.g.dart",
    "+++ b/lib/a.g.dart",
    "@@ -0,0 +1 @@",
    "+// erzeugt",
    "diff --git a/docs/a.md b/docs/a.md",
    "+++ b/docs/a.md",
    "@@ -0,0 +1 @@",
    "+// Text",
  ].join("\n");
  assert.deepEqual(addedComments(diff), ["lib/a.dart:5: /// Doku", "lib/a.dart:7: run(); // Hinweis", "lib/a.dart:12: // nach dem Zähler"]);
});

test("führt Tickets vom Start bis zum Merge", (t) => {
  const repo = repository(t, ticket("T1"), ticket("T2", { dependsOn: "T1" }));
  const brief = repo.factory().start("T1");
  assert.match(brief, /# Spec: Probe/);
  assert.match(brief, /### T1/);
  assert.doesNotMatch(brief, /### T2/);
  assert.throws(() => repo.factory().start("T2"), /nicht an der Reihe/);
  assert.match(repo.factory().verify("T1").problems.join(), /keine Änderungen/);
  repo.commit("T1", "lib/T1/a.dart", "const b = 2;\n");
  assert.deepEqual(repo.factory().verify("T1").problems, []);
  repo.factory().merge("T1");
  assert.equal(repo.factory().ticket("T1").status, "erledigt");
  assert.equal(existsSync(join(repo.root, "lib/T1/a.dart")), true);
  assert.equal(existsSync(repo.factory().worktree("T1")), false);
  assert.equal(repo.git(repo.root, "status", "--porcelain"), "");
  assert.match(repo.factory().start("T2"), /T1: Titel T1 \(Commit \w+/);
  assert.equal(existsSync(join(repo.factory().worktree("T2"), "lib/T1/a.dart")), true);
});

test("weist Kommentare, gemeinsame Dokumente und offene Änderungen ab", (t) => {
  const repo = repository(t, ticket("T1"));
  repo.factory().start("T1");
  repo.commit("T1", "lib/T1/a.dart", "// nein\nconst b = 2;\n");
  repo.commit("T1", "docs/decisions.md", "x\n");
  appendFileSync(join(repo.factory().worktree("T1"), "lib/shared.dart"), "const c = 3;\n");
  const problems = repo.factory().verify("T1").problems.join("\n");
  assert.match(problems, /lib\/T1\/a\.dart:1/);
  assert.match(problems, /decisions\.md/);
  assert.match(problems, /nicht committet/);
  assert.throws(() => repo.factory().merge("T1"), /nicht bereit/);
});

test("bricht einen Merge mit Konflikt sauber ab", (t) => {
  const repo = repository(t, ticket("T1"), ticket("T2"));
  repo.factory().start("T1");
  repo.factory().start("T2");
  repo.commit("T1", "lib/shared.dart", "const a = 10;\n");
  repo.commit("T2", "lib/shared.dart", "const a = 20;\n");
  repo.factory().merge("T1");
  assert.throws(() => repo.factory().merge("T2"), /lib\/shared\.dart/);
  assert.equal(repo.factory().ticket("T2").status, "in Arbeit");
  assert.equal(repo.git(repo.root, "diff", "--name-only", "--diff-filter=U"), "");
});

test("überschreibt keine fremden Änderungen im Haupt-Checkout", (t) => {
  const repo = repository(t, ticket("T1"));
  repo.factory().start("T1");
  repo.commit("T1", "lib/T1/a.dart", "const b = 2;\n");
  writeFileSync(join(repo.root, "lib/shared.dart"), "const a = 99;\n");
  assert.throws(() => repo.factory().merge("T1"), /fremde Änderungen/);
});

test("läuft nicht auf main", (t) => {
  const repo = repository(t, ticket("T1"));
  repo.git(repo.root, "checkout", "-q", "main");
  assert.throws(() => repo.factory().start("T1"), /Feature-Branch/);
});

test("nimmt nach einem Abbruch und nach einer Blockade die Arbeit wieder auf", (t) => {
  const repo = repository(t, ticket("T1"), ticket("T2"));
  repo.factory().start("T1");
  repo.factory().start("T2");
  repo.commit("T1", "lib/T1/a.dart", "const b = 2;\n");
  rmSync(repo.factory().worktree("T1"), { recursive: true });
  assert.deepEqual(repo.factory().recover(), { reopened: ["T1"], active: ["T2"] });
  repo.factory().start("T1");
  assert.equal(existsSync(join(repo.factory().worktree("T1"), "lib/T1/a.dart")), true);
  repo.factory().block("T1");
  assert.throws(() => repo.factory().start("T1"), /blockiert/);
  repo.factory().reopen("T1");
  assert.match(repo.factory().start("T1"), /### T1/);
});

test("die Freigabe gilt, bis sich der Inhalt ändert", () => {
  const approved = withApproval(spec(ticket("T1")), "2026-12-24");
  assert.equal(isApproved(spec(ticket("T1"))), false);
  assert.equal(isApproved(approved), true);
  assert.equal(isApproved(withStatus(approved, "T1", "erledigt").replace("- [ ]", "- [x]")), true);
  assert.equal(isApproved(approved.replace("Es geht.", "Es geht anders.")), false);
  assert.equal(isApproved(withApproval(approved.replace("Es geht.", "Es geht anders."), "2026-12-25")), true);
  assert.equal(isApproved(withApproval(spec(ticket("T1")).replaceAll("\n", "\r\n"), "2026-12-24")), true);
});

test("startet keine ungeprüfte Spec", (t) => {
  const repo = repository(t, ticket("T1"));
  writeFileSync(repo.path, repo.factory().text.replace("Etwas.", "Etwas anderes."));
  assert.throws(() => repo.factory().start("T1"), /nicht geprüft/);
  repo.factory().approve();
  assert.match(repo.factory().start("T1"), /Etwas anderes/);
});

test("zählt Tokens und stoppt am Budget", (t) => {
  const repo = repository(t, ticket("T1"), ticket("T2"));
  writeFileSync(repo.path, repo.factory().text.replace("## Ziel", "Token-Budget: 1.000\n\n## Ziel"));
  repo.factory().approve();
  repo.factory().start("T1");
  repo.factory().log("T1", 600);
  assert.match(repo.factory().log("T1", 500), /T1: 1\.100\nGesamt: 1\.100 von 1\.000/);
  assert.throws(() => repo.factory().start("T2"), /Budget/);
  assert.match(repo.factory().start("T1"), /### T1/);
  assert.throws(() => repo.factory().log("T1", Number("x")), /ganze Zahl/);
});

test("erlaubt „klein“ nur für wirklich kleine Tickets", () => {
  assert.deepEqual(validate({ tickets: parsed(ticket("T1", { size: "klein", model: "haiku" })) }), []);
  for (const options of [{ ui: "ja" }, { model: "opus" }, { files: "a, b, c, d" }]) {
    assert.match(validate({ tickets: parsed(ticket("T1", { size: "klein", ...options })) }).join(), /klein/);
  }
});

test("liest die Berichte von dart test und vitest", () => {
  const dart = [
    '{"test":{"id":1,"name":"loading a"},"type":"testStart"}',
    '{"testID":1,"result":"success","skipped":false,"hidden":true,"type":"testDone"}',
    '{"test":{"id":2,"name":"Gruppe geht"},"type":"testStart"}',
    "kein JSON",
    '{"testID":2,"result":"failure","skipped":false,"hidden":false,"type":"testDone"}',
  ].join("\n");
  assert.deepEqual(parseDartReport(dart), [{ name: "Gruppe geht", passed: false }]);
  const vitest = JSON.stringify({
    numTotalTests: 1,
    testResults: [
      { name: "a", status: "passed", assertionResults: [{ fullName: "x y", status: "passed" }] },
      { name: "b", status: "failed", assertionResults: [] },
    ],
  });
  assert.deepEqual(parseVitestReport(vitest), [
    { name: "x y", passed: true },
    { name: "b", passed: false },
  ]);
});

test("liest den Bericht von node --test", () => {
  const tap = ["TAP version 13", "# Subtest: Wellen", "    ok 1 - schnell", "    not ok 2 - langsam", "not ok 1 - Wellen", "ok 2 - fehlt # SKIP", "1..2"].join("\n");
  assert.deepEqual(parseTapReport(tap), [
    { name: "schnell", passed: true },
    { name: "langsam", passed: false },
    { name: "Wellen", passed: false },
  ]);
});

test("unterscheidet neue von vorhandenen Tests", () => {
  const source = "group('Gruppe', () { test('geht', () {}); });";
  assert.equal(isKnownTest("Gruppe geht", source), true);
  assert.equal(isKnownTest("Gruppe geht nicht", source), false);
});

test("baut die Bildtabelle nur aus geänderten Bildern", (t) => {
  const repo = repository(t, ticket("T1"));
  repo.git(repo.root, "remote", "add", "origin", "https://github.com/wer/was.git");
  const before = repo.git(repo.root, "rev-parse", "HEAD");
  const file = "docs/roast/screenshots/iphone15/hell/01-heute.png";
  mkdirSync(dirname(join(repo.root, file)), { recursive: true });
  writeFileSync(join(repo.root, file), "x");
  repo.git(repo.root, "add", ".");
  repo.git(repo.root, "commit", "-qm", "bild");
  const after = repo.git(repo.root, "rev-parse", "HEAD");
  const table = repo.factory().gallery([file], before, after);
  assert.match(table, new RegExp(`iPhone hell \\| neu \\| <img src="https://raw.githubusercontent.com/wer/was/${after}/${file}"`));
  assert.doesNotMatch(table, /dunkel/);
  assert.match(repo.factory().gallery([], before, after), /Keine sichtbare/);
});
