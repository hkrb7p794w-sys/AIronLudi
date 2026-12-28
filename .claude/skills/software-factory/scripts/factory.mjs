#!/usr/bin/env node
import { execFileSync, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { copyFileSync, existsSync, mkdirSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { basename, dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const MAX_AGENTS = 4;
export const STATUSES = ["offen", "in Arbeit", "erledigt", "blockiert"];
const MODELS = ["sonnet", "opus", "haiku"];
const SIZES = ["klein", "normal"];
const SMALL_FILE_LIMIT = 3;
const REQUIRED_SECTIONS = ["Ziel", "Akzeptanzkriterien", "Tests"];
const SHARED_DOCS = ["docs/migrationsplan.md", "docs/decisions.md", "AGENTS.md"];
const CODE_FILE = /\.(dart|ts|js|mjs|swift|kt|kts|mc|java)$/;
const GENERATED_FILE = /(\.g\.dart|\.freezed\.dart|package-lock\.json)$|^assets\/map3d\/three\.js$/;
const COMMENT = /^\s*(\/\/|\/\*)|[;,{})\]]\s*\/\/\s/;
const DIRECTIVE = /\/\/\s*(ignore(_for_file)?:|@ts-|biome-ignore|dart format|swiftlint:)|^\s*\/\/\/\s*<reference/;

const TEST_SIDE = /(^|\/)(test|integration_test)\/|\.test\.mjs$/;
const LESSONS = fileURLToPath(new URL("../lehren.md", import.meta.url));
const SCREENSHOTS = "docs/roast/screenshots";
const PREVIEWS = [
  ["iPhone hell", "iphone15/hell"],
  ["iPhone dunkel", "iphone15/dunkel"],
  ["Android große Schrift", "android-klein/grossschrift"],
];
const RUNNERS = [
  {
    match: /^packages\/coach_core\/test\/.*_test\.dart$/,
    folder: "packages/coach_core",
    prepare: ["dart", "pub", "get", "--offline"],
    command: ["dart", "test", "--reporter", "json"],
    parse: parseDartReport,
  },
  {
    match: /^test\/.*_test\.dart$/,
    folder: ".",
    prepare: ["flutter", "pub", "get", "--offline"],
    command: ["flutter", "test", "--machine"],
    parse: parseDartReport,
  },
  {
    match: /^worker\/test\/.*\.test\.ts$/,
    folder: "worker",
    link: "node_modules",
    command: ["npx", "--no-install", "vitest", "run", "--reporter=json", "--outputFile=gegenprobe.json"],
    report: "gegenprobe.json",
    parse: parseVitestReport,
  },
  {
    match: /^tool\/.*\.test\.mjs$/,
    folder: ".",
    command: [process.execPath, "--test", "--test-reporter=tap"],
    parse: parseTapReport,
  },
];

export class FactoryError extends Error {}

const listOf = (value) =>
  value
    .split(",")
    .map((item) => item.replaceAll("`", "").trim())
    .filter((item) => item && !/^[–—-]$/.test(item));

export function parseSpec(text) {
  const lines = text.replaceAll("\r\n", "\n").split("\n");
  const ticketsAt = lines.findIndex((line) => /^## Tickets\s*$/.test(line));
  if (ticketsAt < 0) throw new FactoryError("Abschnitt „## Tickets“ fehlt.");
  const nextSection = lines.findIndex((line, index) => index > ticketsAt && /^## /.test(line));
  const end = nextSection < 0 ? lines.length : nextSection;
  const starts = [];
  for (let index = ticketsAt + 1; index < end; index++) {
    if (/^### /.test(lines[index])) starts.push(index);
  }
  const tickets = starts.map((start, position) => {
    const body = lines.slice(start, starts[position + 1] ?? end);
    const heading = body[0].match(/^### (T\d+): (.+)$/);
    if (!heading) throw new FactoryError(`Ungültige Ticket-Überschrift: „${body[0]}“ (erwartet „### T1: Titel“).`);
    const fields = Object.fromEntries(
      body.map((line) => line.match(/^- \*\*(.+?):\*\*\s*(.*)$/)).filter(Boolean).map((match) => [match[1], match[2].trim()]),
    );
    return {
      id: heading[1],
      title: heading[2].trim(),
      status: fields.Status ?? "",
      dependsOn: listOf(fields["Abhängig von"] ?? ""),
      ui: fields.UI ?? "",
      model: fields.Modell || "sonnet",
      size: fields.Umfang || "normal",
      tokens: Number(fields.Verbrauch ?? 0),
      files: listOf(fields.Dateien ?? ""),
      text: body.join("\n").trim(),
    };
  });
  return { header: [...lines.slice(0, ticketsAt), ...lines.slice(end)].join("\n").trim(), tickets };
}

export function fingerprint(text) {
  const stable = text
    .replaceAll("\r\n", "\n")
    .split("\n")
    .filter((line) => !/^(Geprüft:|- \*\*(Status|Verbrauch):\*\*)/.test(line))
    .join("\n")
    .replaceAll("- [x]", "- [ ]");
  return createHash("sha256").update(stable).digest("hex").slice(0, 10);
}

export const isApproved = (text) => text.match(/^Geprüft: \S+ \((\w+)\)\s*$/m)?.[1] === fingerprint(text);

export function withApproval(text, date) {
  const plain = text.replace(/^Geprüft:.*(\r?\n)/m, "");
  if (!/^Stand:.*$/m.test(plain)) throw new FactoryError("Zeile „Stand: …“ fehlt im Kopf der Spec.");
  const line = `Geprüft: ${date} (${fingerprint(plain)})`;
  return plain.replace(/^Stand:.*(\r?\n)/m, (stand, newline) => `${stand}${line}${newline}`);
}

export const budgetOf = (header) => Number(header.match(/^Token-Budget: ([\d.]+)\s*$/m)?.[1].replaceAll(".", "") ?? Infinity);

export function parseDartReport(output) {
  const names = new Map();
  const results = [];
  for (const line of output.split("\n")) {
    if (!line.startsWith("{")) continue;
    let event;
    try {
      event = JSON.parse(line);
    } catch {
      continue;
    }
    if (event.type === "testStart") names.set(event.test.id, event.test.name);
    if (event.type === "testDone" && !event.hidden && !event.skipped) {
      results.push({ name: names.get(event.testID) ?? "", passed: event.result === "success" });
    }
  }
  return results;
}

export function parseVitestReport(output) {
  if (!output) return [];
  return JSON.parse(output).testResults.flatMap((file) =>
    file.assertionResults.length
      ? file.assertionResults
          .filter((test) => ["passed", "failed"].includes(test.status))
          .map((test) => ({ name: test.fullName, passed: test.status === "passed" }))
      : [{ name: file.name, passed: file.status === "passed" }],
  );
}

export function parseTapReport(output) {
  return [...output.matchAll(/^ *(not ok|ok) \d+ - (.*?)( # (?:SKIP|TODO).*)?$/gm)]
    .filter((match) => !match[3])
    .map((match) => ({ name: match[2], passed: match[1] === "ok" }));
}

export function isKnownTest(name, source) {
  const literals = [...source.matchAll(/(['"`])((?:\\.|(?!\1).)*)\1/g)].map((match) => match[2].replaceAll("\\", ""));
  return literals.some((literal) => literal && (name === literal || name.endsWith(` ${literal}`)));
}

const scopeOf = (path) => {
  const star = path.indexOf("*");
  const plain = star < 0 ? path : path.slice(0, path.lastIndexOf("/", star) + 1);
  return plain.replace(/^\.\//, "").replace(/\/+$/, "");
};

const covers = (scope, path) => scope === "" || scope === path || path.startsWith(`${scope}/`);

export function overlaps(first, second) {
  return first.files.map(scopeOf).some((a) => second.files.map(scopeOf).some((b) => covers(a, b) || covers(b, a)));
}

function findCycle(tickets) {
  const byId = new Map(tickets.map((ticket) => [ticket.id, ticket]));
  const done = new Set();
  const visit = (id, path) => {
    if (path.includes(id)) return [...path.slice(path.indexOf(id)), id];
    if (done.has(id) || !byId.has(id)) return null;
    for (const dependency of byId.get(id).dependsOn) {
      const cycle = visit(dependency, [...path, id]);
      if (cycle) return cycle;
    }
    done.add(id);
    return null;
  };
  for (const ticket of tickets) {
    const cycle = visit(ticket.id, []);
    if (cycle) return cycle;
  }
  return null;
}

export function validate({ tickets }) {
  const problems = [];
  const ids = tickets.map((ticket) => ticket.id);
  if (!tickets.length) problems.push("Keine Tickets gefunden.");
  for (const id of new Set(ids.filter((id, index) => ids.indexOf(id) !== index))) problems.push(`${id}: Nummer doppelt.`);
  for (const ticket of tickets) {
    const report = (message) => problems.push(`${ticket.id}: ${message}`);
    if (!STATUSES.includes(ticket.status)) report(`Status „${ticket.status}“ unbekannt (${STATUSES.join(", ")}).`);
    if (!["ja", "nein"].includes(ticket.ui)) report("UI muss „ja“ oder „nein“ sein.");
    if (!MODELS.includes(ticket.model)) report(`Modell „${ticket.model}“ unbekannt (${MODELS.join(", ")}).`);
    if (!ticket.files.length) report("Dateien fehlen.");
    if (!SIZES.includes(ticket.size)) report(`Umfang „${ticket.size}“ unbekannt (${SIZES.join(", ")}).`);
    if (ticket.size === "klein" && (ticket.ui === "ja" || ticket.model === "opus" || ticket.files.length > SMALL_FILE_LIMIT)) {
      report(`Umfang „klein“ nur ohne UI, ohne Opus und mit höchstens ${SMALL_FILE_LIMIT} Dateien.`);
    }
    for (const dependency of ticket.dependsOn) {
      if (!ids.includes(dependency)) report(`hängt von unbekanntem Ticket „${dependency}“ ab.`);
    }
    for (const section of REQUIRED_SECTIONS) {
      const at = ticket.text.indexOf(`**${section}:**`);
      const content = at < 0 ? "" : ticket.text.slice(at + section.length + 5).split(/\n\*\*[^*]+:\*\*/)[0];
      if (!content.replace(/[\s–—-]/g, "")) report(`Abschnitt „${section}“ fehlt oder ist leer.`);
    }
    if (!/^- \[[ x]\] \S/m.test(ticket.text)) report("Akzeptanzkriterien brauchen mindestens einen Punkt „- [ ] …“.");
  }
  const cycle = findCycle(tickets);
  if (cycle) problems.push(`Kreis in den Abhängigkeiten: ${cycle.join(" → ")}.`);
  return problems;
}

function chainLength(ticket, tickets) {
  const followers = tickets.filter((other) => other.dependsOn.includes(ticket.id));
  return 1 + Math.max(0, ...followers.map((follower) => chainLength(follower, tickets)));
}

export function nextTickets(tickets, slots = MAX_AGENTS) {
  const done = new Set(tickets.filter((ticket) => ticket.status === "erledigt").map((ticket) => ticket.id));
  const active = tickets.filter((ticket) => ticket.status === "in Arbeit");
  const limit = Math.min(slots, MAX_AGENTS - active.length);
  const ready = tickets
    .filter((ticket) => ticket.status === "offen" && ticket.dependsOn.every((id) => done.has(id)))
    .map((ticket) => ({ ticket, chain: chainLength(ticket, tickets) }))
    .sort((a, b) => b.chain - a.chain)
    .map(({ ticket }) => ticket);
  const chosen = [];
  for (const ticket of ready) {
    if (chosen.length >= limit) break;
    if (![...active, ...chosen].some((other) => overlaps(ticket, other))) chosen.push(ticket);
  }
  return chosen;
}

export function planWaves(tickets) {
  const state = tickets.map((ticket) => ({ ...ticket, status: ticket.status === "in Arbeit" ? "offen" : ticket.status }));
  const waves = [];
  for (let wave = nextTickets(state); wave.length; wave = nextTickets(state)) {
    waves.push(wave.map((ticket) => ticket.id));
    for (const ticket of wave) ticket.status = "erledigt";
  }
  return { waves, stuck: state.filter((ticket) => ticket.status !== "erledigt").map((ticket) => ticket.id) };
}

export function withField(text, id, name, value) {
  const lines = text.split("\n");
  const start = lines.findIndex((line) => line.startsWith(`### ${id}: `));
  const following = lines.findIndex((line, index) => index > start && /^##/.test(line));
  const end = following < 0 ? lines.length : following;
  const find = (field) => lines.findIndex((line, index) => index > start && index < end && line.startsWith(`- **${field}:**`));
  const status = find("Status");
  if (start < 0 || status < 0) throw new FactoryError(`${id}: Statuszeile nicht gefunden.`);
  const line = `- **${name}:** ${value}${lines[status].endsWith("\r") ? "\r" : ""}`;
  const at = find(name);
  if (at < 0) lines.splice(status + 1, 0, line);
  else lines[at] = line;
  return lines.join("\n");
}

export function withStatus(text, id, status) {
  if (!STATUSES.includes(status)) throw new FactoryError(`Status „${status}“ unbekannt.`);
  return withField(text, id, "Status", status);
}

export function addedComments(diff) {
  const found = [];
  let file = "";
  let line = 0;
  let inHunk = false;
  for (const row of diff.split("\n")) {
    if (row.startsWith("diff --git ")) inHunk = false;
    else if (!inHunk && row.startsWith("+++ ")) file = row.slice(4).replace(/^b\//, "");
    else if (row.startsWith("@@")) {
      inHunk = true;
      line = Number(row.match(/\+(\d+)/)[1]);
    } else if (inHunk && row.startsWith("+")) {
      const code = row.slice(1);
      if (CODE_FILE.test(file) && !GENERATED_FILE.test(file) && COMMENT.test(code) && !DIRECTIVE.test(code)) {
        found.push(`${file}:${line}: ${code.trim()}`);
      }
      line++;
    } else if (inHunk && row.startsWith(" ")) line++;
  }
  return found;
}

const git = (cwd, ...args) =>
  execFileSync("git", args, { cwd, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], maxBuffer: 256 * 1024 * 1024 }).trimEnd();

const succeeds = (cwd, ...args) => {
  try {
    git(cwd, ...args);
    return true;
  } catch {
    return false;
  }
};

function execute(cwd, [program, ...args]) {
  const result = spawnSync(program, args, {
    cwd,
    encoding: "utf8",
    maxBuffer: 256 * 1024 * 1024,
    shell: process.platform === "win32",
  });
  if (result.error) throw new FactoryError(`${program} lässt sich nicht starten: ${result.error.message}`);
  return result;
}

function requireSuccess(cwd, command) {
  const { status, stdout, stderr } = execute(cwd, command);
  if (status !== 0) throw new FactoryError(`„${command.join(" ")}“ ist gescheitert:\n${`${stdout}\n${stderr}`.trim().slice(-2000)}`);
}

const rowsOf = (text) => text.split("\n").filter(Boolean);

function lessons() {
  if (!existsSync(LESSONS)) return "";
  const rules = readFileSync(LESSONS, "utf8").split(/^## Regeln\s*$/m)[1]?.split(/^## /m)[0].trim();
  return rules && /^- /m.test(rules) ? `## Lehren aus früheren Reviews\n\n${rules}` : "";
}

export class Factory {
  constructor(specPath) {
    this.path = resolve(specPath);
    if (!existsSync(this.path)) throw new FactoryError(`Spec nicht gefunden: ${specPath}`);
    this.path = realpathSync(this.path);
    this.root = realpathSync(git(resolve(this.path, ".."), "rev-parse", "--show-toplevel"));
    this.slug = basename(this.path, ".md");
    this.reload();
  }

  reload() {
    this.text = readFileSync(this.path, "utf8");
    this.spec = parseSpec(this.text);
  }

  ticket(id) {
    const ticket = this.spec.tickets.find((candidate) => candidate.id === id);
    if (!ticket) throw new FactoryError(`Ticket ${id} gibt es nicht.`);
    return ticket;
  }

  branch(id) {
    return `factory/${this.slug}/${id.toLowerCase()}`;
  }

  worktree(id) {
    return join(this.root, ".factory", this.slug, id.toLowerCase());
  }

  write(text) {
    writeFileSync(this.path, text);
    this.reload();
  }

  setStatus(id, status) {
    this.write(withStatus(this.text, id, status));
  }

  approve(date = new Date().toISOString().slice(0, 10)) {
    this.requireValid();
    this.write(withApproval(this.text, date));
    return "Die Spec ist als geprüft vermerkt.";
  }

  log(id, tokens) {
    if (!Number.isInteger(tokens) || tokens <= 0) throw new FactoryError("Tokens müssen eine positive ganze Zahl sein.");
    this.write(withField(this.text, id, "Verbrauch", this.ticket(id).tokens + tokens));
    return this.usage();
  }

  usage() {
    const total = this.spec.tickets.reduce((sum, ticket) => sum + ticket.tokens, 0);
    const budget = budgetOf(this.spec.header);
    const format = (value) => value.toLocaleString("de-DE");
    return [
      ...this.spec.tickets.filter((ticket) => ticket.tokens).map((ticket) => `${ticket.id}: ${format(ticket.tokens)}`),
      `Gesamt: ${format(total)}${budget < Infinity ? ` von ${format(budget)}` : ""} Tokens`,
    ].join("\n");
  }

  budgetSpent() {
    return this.spec.tickets.reduce((sum, ticket) => sum + ticket.tokens, 0) >= budgetOf(this.spec.header);
  }

  requireValid() {
    const problems = validate(this.spec);
    if (problems.length) throw new FactoryError(`Die Spec ist nicht startklar:\n- ${problems.join("\n- ")}`);
  }

  requireFeatureBranch() {
    const branch = git(this.root, "branch", "--show-current");
    if (!branch || branch === "main" || branch === "master") {
      throw new FactoryError("Die Factory läuft nur auf einem Feature-Branch, nicht auf main oder ohne Branch.");
    }
  }

  brief(id) {
    const ticket = this.ticket(id);
    const dependencies = ticket.dependsOn.map((dependency) => {
      const commits = git(this.root, "log", "--format=%h %s", "--fixed-strings", `--grep=factory(${this.slug}): ${dependency} `);
      return `- ${dependency}: ${this.ticket(dependency).title}${commits ? ` (Commit ${commits})` : ""}`;
    });
    return [
      this.spec.header,
      "## Dein Ticket",
      ticket.text,
      dependencies.length ? `## Schon umgesetzt, darauf baust du auf\n\n${dependencies.join("\n")}` : "",
      lessons(),
      `## Arbeitsplatz\n\n- Arbeitskopie: ${this.worktree(id)}\n- Branch: ${this.branch(id)}\n- Integrationsbranch: ${git(this.root, "branch", "--show-current")}`,
    ]
      .filter(Boolean)
      .join("\n\n");
  }

  start(id) {
    this.requireValid();
    this.requireFeatureBranch();
    const ticket = this.ticket(id);
    const resumed = ticket.status === "in Arbeit" && existsSync(this.worktree(id));
    if (!resumed) {
      if (!isApproved(this.text)) throw new FactoryError("Die Spec ist nicht geprüft oder wurde seitdem geändert (Befehl approve).");
      if (this.budgetSpent()) throw new FactoryError("Das Token-Budget der Spec ist aufgebraucht.");
      if (ticket.status !== "offen") throw new FactoryError(`${id} ist „${ticket.status}“ und kann nicht starten.`);
      if (!nextTickets(this.spec.tickets).some((candidate) => candidate.id === id) && !this.canStart(ticket)) {
        throw new FactoryError(`${id} ist noch nicht an der Reihe (Abhängigkeit, Datei-Überschneidung oder kein freier Platz).`);
      }
      if (!existsSync(this.worktree(id))) {
        git(this.root, "worktree", "prune");
        const known = succeeds(this.root, "rev-parse", "--verify", `refs/heads/${this.branch(id)}`);
        const target = known ? [this.worktree(id), this.branch(id)] : ["-b", this.branch(id), this.worktree(id), "HEAD"];
        git(this.root, "worktree", "add", ...target);
      }
      this.setStatus(id, "in Arbeit");
    }
    return this.brief(id);
  }

  canStart(ticket) {
    const active = this.spec.tickets.filter((other) => other.status === "in Arbeit");
    return (
      active.length < MAX_AGENTS &&
      ticket.dependsOn.every((id) => this.ticket(id).status === "erledigt") &&
      !active.some((other) => overlaps(ticket, other))
    );
  }

  verify(id) {
    const cwd = this.worktree(id);
    const ticket = this.ticket(id);
    this.requireWorktree(id);
    const problems = [];
    const notes = [];
    const { base, files } = this.changes(id);
    if (git(cwd, "status", "--porcelain")) problems.push("Es gibt Änderungen, die nicht committet sind.");
    if (!files.length) problems.push("Der Branch enthält keine Änderungen.");
    for (const doc of files.filter((file) => SHARED_DOCS.includes(file) || file === relative(this.root, this.path))) {
      if (!ticket.files.includes(doc)) problems.push(`${doc} pflegt die Factory am Ende, bitte zurücknehmen.`);
    }
    for (const comment of addedComments(git(cwd, "-c", "core.quotepath=off", "diff", "-U0", "--no-ext-diff", "--no-color", "--src-prefix=a/", "--dst-prefix=b/", `${base}..HEAD`))) {
      problems.push(`Kommentar im Code: ${comment}`);
    }
    const scopes = ticket.files.map(scopeOf);
    const outside = files.filter((file) => !scopes.some((scope) => covers(scope, file)) && !SHARED_DOCS.includes(file));
    if (outside.length) notes.push(`Außerhalb der Dateien des Tickets: ${outside.join(", ")}`);
    return { problems, notes, files };
  }

  changes(id) {
    const cwd = this.worktree(id);
    const base = git(cwd, "merge-base", git(this.root, "rev-parse", "HEAD"), "HEAD");
    const files = rowsOf(git(cwd, "-c", "core.quotepath=off", "diff", "--name-only", "--no-renames", `${base}..HEAD`));
    return { base, files };
  }

  copyOf(ref, path) {
    this.discard(path);
    git(this.root, "worktree", "add", "--detach", path, ref);
    return path;
  }

  discard(path) {
    if (existsSync(path)) git(this.root, "worktree", "remove", "--force", path);
    git(this.root, "worktree", "prune");
  }

  sandbox(id) {
    this.requireWorktree(id);
    return this.copyOf(this.branch(id), `${this.worktree(id)}-probe`);
  }

  requireWorktree(id) {
    if (!existsSync(this.worktree(id))) throw new FactoryError(`${id}: Arbeitskopie fehlt (${this.worktree(id)}).`);
  }

  prove(id) {
    this.requireWorktree(id);
    const { base, files } = this.changes(id);
    const sources = files.filter((file) => !TEST_SIDE.test(file));
    if (!sources.length) return `${id}: nur Tests geändert, keine Gegenprobe nötig.`;
    const groups = RUNNERS.map((runner) => ({
      runner,
      tests: files.filter((file) => runner.match.test(file) && existsSync(join(this.worktree(id), file))),
    })).filter(({ tests }) => tests.length);
    if (!groups.length) throw new FactoryError(`${id}: Kein geänderter Test, der sich gegenprüfen lässt.`);
    const path = this.copyOf(this.branch(id), `${this.worktree(id)}-gegenprobe`);
    try {
      for (const file of sources) {
        if (succeeds(path, "cat-file", "-e", `${base}:${file}`)) git(path, "checkout", base, "--", file);
        else rmSync(join(path, file), { force: true });
      }
      const suspicious = [];
      const caught = [];
      for (const { runner, tests } of groups) {
        const cwd = join(path, runner.folder);
        if (runner.link && !existsSync(join(cwd, runner.link))) {
          const source = [this.worktree(id), this.root].map((root) => join(root, runner.folder, runner.link)).find(existsSync);
          if (!source) throw new FactoryError(`${runner.folder}/${runner.link} fehlt, bitte Pakete installieren.`);
          symlinkSync(source, join(cwd, runner.link), "junction");
        }
        if (runner.prepare) requireSuccess(cwd, runner.prepare);
        const { stdout, stderr } = execute(cwd, [...runner.command, ...tests.map((test) => relative(cwd, join(path, test)))]);
        const report = runner.report && join(cwd, runner.report);
        const results = runner.parse(report ? (existsSync(report) ? readFileSync(report, "utf8") : "") : stdout);
        if (!results.length) throw new FactoryError(`${id}: Die Gegenprobe lieferte kein Testergebnis.\n${stderr.slice(-2000)}`);
        const known = tests
          .filter((test) => succeeds(path, "cat-file", "-e", `${base}:${test}`))
          .map((test) => git(path, "show", `${base}:${test}`))
          .join("\n");
        caught.push(...results.filter((result) => !result.passed));
        suspicious.push(...results.filter((result) => result.passed && !isKnownTest(result.name, known)));
      }
      const list = suspicious.map((result) => `\n- ${result.name}`).join("");
      if (!caught.length) throw new FactoryError(`${id}: Ohne die Änderung scheitert kein einziger Test.${list}`);
      return suspicious.length
        ? `${id}: ${caught.length} Tests scheitern ohne die Änderung. Diese neuen bestehen auch ohne sie:${list}`
        : `${id}: Gegenprobe bestanden, ${caught.length} Tests scheitern ohne die Änderung.`;
    } finally {
      this.discard(path);
    }
  }

  images(names) {
    this.requireFeatureBranch();
    if (!/^[\w-]+(,[\w-]+)*$/.test(names)) throw new FactoryError("Bildnamen mit Komma trennen, ohne Leerzeichen.");
    if (git(this.root, "status", "--porcelain")) throw new FactoryError("Der Haupt-Checkout muss für die Bilder sauber sein.");
    const main = succeeds(this.root, "rev-parse", "--verify", "origin/main") ? "origin/main" : "main";
    const base = git(this.root, "merge-base", main, "HEAD");
    const wanted = names.split(",");
    const belongs = (file) => file.endsWith(".png") && wanted.some((name) => basename(file).includes(name));
    const render = (cwd) =>
      requireSuccess(cwd, [
        "flutter",
        "test",
        "--tags",
        "screenshots",
        "--dart-define=SCREENSHOTS=true",
        `--dart-define=SHOTS=${names}`,
        "--update-goldens",
        "test/screenshots",
      ]);
    const commit = (message) => {
      git(this.root, "add", "--", SCREENSHOTS);
      if (!succeeds(this.root, "diff", "--cached", "--quiet")) git(this.root, "commit", "-m", message);
      return git(this.root, "rev-parse", "HEAD");
    };
    const path = this.copyOf(base, join(this.root, ".factory", this.slug, "vorher"));
    let before;
    try {
      requireSuccess(path, ["flutter", "pub", "get", "--offline"]);
      render(path);
      const files = rowsOf(git(path, "ls-files", "--cached", "--others", "--exclude-standard", "--", SCREENSHOTS));
      for (const file of files.filter(belongs)) {
        mkdirSync(dirname(join(this.root, file)), { recursive: true });
        copyFileSync(join(path, file), join(this.root, file));
      }
      before = commit(`docs(screens): ${this.slug}, Bilder vorher`);
    } finally {
      this.discard(path);
    }
    render(this.root);
    const after = commit(`docs(screens): ${this.slug}, Bilder nachher`);
    const changed = rowsOf(git(this.root, "diff", "--name-only", before, after, "--", SCREENSHOTS));
    return this.gallery(changed, before, after);
  }

  gallery(changed, before, after) {
    if (!changed.length) return "Keine sichtbare Änderung in diesen Bildern.";
    const repository = git(this.root, "remote", "get-url", "origin").match(/([^/:]+\/[^/]+?)(?:\.git)?\/?$/)[1];
    const image = (sha, file) =>
      succeeds(this.root, "cat-file", "-e", `${sha}:${file}`)
        ? `<img src="https://raw.githubusercontent.com/${repository}/${sha}/${file}" width="220">`
        : "neu";
    const names = [...new Set(changed.map((file) => basename(file, ".png")))].filter((name) => !name.endsWith("-lang")).sort();
    return names
      .map((name) => {
        const rows = PREVIEWS.map(([label, folder]) => [label, `${SCREENSHOTS}/${folder}/${name}.png`])
          .filter(([, file]) => changed.includes(file))
          .map(([label, file]) => `| ${label} | ${image(before, file)} | ${image(after, file)} |`);
        return `### ${name}\n\n| | Vorher | Nachher |\n|---|---|---|\n${rows.join("\n")}`;
      })
      .join("\n\n");
  }

  merge(id) {
    this.requireFeatureBranch();
    if (this.ticket(id).status !== "in Arbeit") throw new FactoryError(`${id} ist nicht „in Arbeit“.`);
    const { problems } = this.verify(id);
    if (problems.length) throw new FactoryError(`${id} ist nicht bereit:\n- ${problems.join("\n- ")}`);
    const spec = relative(this.root, this.path);
    const foreign = git(this.root, "-c", "core.quotepath=off", "status", "--porcelain")
      .split("\n")
      .filter((line) => line && line.slice(3) !== spec);
    if (foreign.length) throw new FactoryError(`Der Haupt-Checkout enthält fremde Änderungen:\n${foreign.join("\n")}`);
    try {
      git(this.root, "merge", "--no-ff", "-m", `factory(${this.slug}): ${id} ${this.ticket(id).title}`, this.branch(id));
    } catch (error) {
      const conflicts = git(this.root, "diff", "--name-only", "--diff-filter=U");
      if (succeeds(this.root, "rev-parse", "--verify", "MERGE_HEAD")) git(this.root, "merge", "--abort");
      throw new FactoryError(`${id}: Zusammenführen gescheitert.\n${conflicts || error.stderr || error.message}`);
    }
    this.setStatus(id, "erledigt");
    git(this.root, "add", "--", spec);
    git(this.root, "commit", "-m", `chore(factory): ${this.slug} ${id} erledigt`, "--", spec);
    for (const path of [`${this.worktree(id)}-probe`, this.worktree(id)]) this.discard(path);
    git(this.root, "branch", "-d", this.branch(id));
    return `${id} ist zusammengeführt.`;
  }

  block(id) {
    if (this.ticket(id).status === "erledigt") throw new FactoryError(`${id} ist schon erledigt.`);
    this.setStatus(id, "blockiert");
    return `${id} ist blockiert. Die Arbeitskopie bleibt erhalten.`;
  }

  reopen(id) {
    if (this.ticket(id).status === "erledigt") throw new FactoryError(`${id} ist schon erledigt.`);
    this.setStatus(id, "offen");
    return `${id} ist wieder offen.`;
  }

  recover() {
    const lost = this.spec.tickets.filter((ticket) => ticket.status === "in Arbeit" && !existsSync(this.worktree(ticket.id)));
    for (const ticket of lost) this.setStatus(ticket.id, "offen");
    const active = this.spec.tickets.filter((ticket) => ticket.status === "in Arbeit").map((ticket) => ticket.id);
    return { reopened: lost.map((ticket) => ticket.id), active };
  }
}

const USAGE = `Aufruf: factory.mjs <befehl> <spec.md> [Ticket | freie Plätze | Bildnamen] [Tokens]
  check    Spec auf Form prüfen
  approve  Spec als inhaltlich geprüft vermerken
  plan     Reihenfolge und Stand zeigen
  recover  nach einem Abbruch aufräumen
  next     nächste startbare Tickets, höchstens so viele wie freie Plätze
  start    Arbeitskopie anlegen und Auftrag ausgeben
  brief    Auftrag erneut ausgeben
  verify   Stand eines Tickets vor Review und Merge prüfen
  prove    prüfen, ob die neuen Tests ohne die Änderung scheitern
  sandbox  Wegwerf-Kopie eines Tickets für Gegenproben anlegen
  merge    Ticket in den aktuellen Branch übernehmen
  block    Ticket als blockiert markieren
  reopen   Ticket wieder öffnen
  log      Tokens eines Agenten zum Ticket zählen
  usage    Verbrauch zeigen
  images   Bilder vorher und nachher erzeugen, committen und für die PR ausgeben`;

const TICKET_COMMANDS = ["start", "brief", "verify", "prove", "sandbox", "merge", "block", "reopen", "log"];
const describe = (ticket) => `${ticket.id} | ${ticket.model} | ${ticket.size} | UI ${ticket.ui} | ${ticket.title}`;

function run([command, specPath, argument, amount]) {
  if (!specPath || ([...TICKET_COMMANDS, "images"].includes(command) && !argument)) throw new FactoryError(USAGE);
  const factory = new Factory(specPath);
  const { tickets } = factory.spec;
  switch (command) {
    case "check":
      factory.requireValid();
      return `${tickets.length} Tickets, Form in Ordnung. Inhaltlich geprüft: ${isApproved(factory.text) ? "ja" : "nein"}.`;
    case "approve":
    case "usage":
      return factory[command]();
    case "log":
      return factory.log(argument, Number(amount));
    case "plan": {
      factory.requireValid();
      const { waves, stuck } = planWaves(tickets);
      return [
        ...tickets.map((ticket) => `${ticket.status.padEnd(9)} | ${describe(ticket)}`),
        "",
        ...waves.map((wave, index) => `Welle ${index + 1}: ${wave.join(", ")}`),
        ...(stuck.length ? [`Nicht erreichbar: ${stuck.join(", ")}`] : []),
      ].join("\n");
    }
    case "recover": {
      const { reopened, active } = factory.recover();
      return `Wieder offen: ${reopened.join(", ") || "–"}\nWeiterführen: ${active.join(", ") || "–"}`;
    }
    case "next": {
      factory.requireValid();
      const slots = argument === undefined ? MAX_AGENTS : Number(argument);
      if (!Number.isInteger(slots) || slots < 0) throw new FactoryError("Freie Plätze müssen eine ganze Zahl sein.");
      if (factory.budgetSpent()) return "Token-Budget aufgebraucht, keine neuen Tickets.";
      return nextTickets(tickets, slots).map(describe).join("\n") || "Nichts startbar.";
    }
    case "verify": {
      const { problems, notes, files } = factory.verify(argument);
      if (problems.length) throw new FactoryError(`${argument} ist nicht bereit:\n- ${problems.join("\n- ")}`);
      return [`${argument} ist bereit (${files.length} Dateien).`, ...notes].join("\n");
    }
    case "start":
    case "brief":
    case "prove":
    case "sandbox":
    case "images":
    case "merge":
    case "block":
    case "reopen":
      return factory[command](argument);
    default:
      throw new FactoryError(USAGE);
  }
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  try {
    console.log(run(process.argv.slice(2)));
  } catch (error) {
    console.error(error instanceof FactoryError ? error.message : error);
    process.exitCode = 1;
  }
}
