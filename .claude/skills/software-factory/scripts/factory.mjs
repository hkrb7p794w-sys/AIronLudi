#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { basename, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const MAX_AGENTS = 4;
export const STATUSES = ["offen", "in Arbeit", "erledigt", "blockiert"];
const MODELS = ["sonnet", "opus", "haiku"];
const REQUIRED_SECTIONS = ["Ziel", "Akzeptanzkriterien", "Tests"];
const SHARED_DOCS = ["docs/migrationsplan.md", "docs/decisions.md", "AGENTS.md"];
const CODE_FILE = /\.(dart|ts|js|mjs|swift|kt|kts|mc|java)$/;
const GENERATED_FILE = /(\.g\.dart|\.freezed\.dart|package-lock\.json)$/;
const COMMENT = /^\s*(\/\/|\/\*)|[;,{})\]]\s*\/\/\s/;
const DIRECTIVE = /\/\/\s*(ignore(_for_file)?:|@ts-|biome-ignore|dart format|swiftlint:)|^\s*\/\/\/\s*<reference/;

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
      files: listOf(fields.Dateien ?? ""),
      text: body.join("\n").trim(),
    };
  });
  return { header: [...lines.slice(0, ticketsAt), ...lines.slice(end)].join("\n").trim(), tickets };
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

export function withStatus(text, id, status) {
  if (!STATUSES.includes(status)) throw new FactoryError(`Status „${status}“ unbekannt.`);
  const lines = text.split("\n");
  const start = lines.findIndex((line) => line.startsWith(`### ${id}: `));
  const at = lines.findIndex((line, index) => index > start && /^- \*\*Status:\*\*/.test(line));
  const next = lines.findIndex((line, index) => index > start && /^##/.test(line));
  if (start < 0 || at < 0 || (next >= 0 && at > next)) throw new FactoryError(`${id}: Statuszeile nicht gefunden.`);
  lines[at] = `- **Status:** ${status}${lines[at].endsWith("\r") ? "\r" : ""}`;
  return lines.join("\n");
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

  setStatus(id, status) {
    writeFileSync(this.path, withStatus(this.text, id, status));
    this.reload();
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
    if (!existsSync(cwd)) throw new FactoryError(`${id}: Arbeitskopie fehlt (${cwd}).`);
    const problems = [];
    const notes = [];
    const range = `${git(this.root, "rev-parse", "HEAD")}...HEAD`;
    if (git(cwd, "status", "--porcelain")) problems.push("Es gibt Änderungen, die nicht committet sind.");
    const files = git(cwd, "-c", "core.quotepath=off", "diff", "--name-only", "--no-renames", range).split("\n").filter(Boolean);
    if (!files.length) problems.push("Der Branch enthält keine Änderungen.");
    for (const doc of files.filter((file) => SHARED_DOCS.includes(file) || file === relative(this.root, this.path))) {
      if (!ticket.files.includes(doc)) problems.push(`${doc} pflegt die Factory am Ende, bitte zurücknehmen.`);
    }
    for (const comment of addedComments(git(cwd, "-c", "core.quotepath=off", "diff", "-U0", "--no-ext-diff", "--no-color", "--src-prefix=a/", "--dst-prefix=b/", range))) {
      problems.push(`Kommentar im Code: ${comment}`);
    }
    const scopes = ticket.files.map(scopeOf);
    const outside = files.filter((file) => !scopes.some((scope) => covers(scope, file)) && !SHARED_DOCS.includes(file));
    if (outside.length) notes.push(`Außerhalb der Dateien des Tickets: ${outside.join(", ")}`);
    return { problems, notes, files };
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
    git(this.root, "worktree", "remove", "--force", this.worktree(id));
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

const USAGE = `Aufruf: factory.mjs <befehl> <spec.md> [Ticket | freie Plätze]
  check    Spec prüfen
  plan     Reihenfolge und Stand zeigen
  recover  nach einem Abbruch aufräumen
  next     nächste startbare Tickets, höchstens so viele wie freie Plätze
  start    Arbeitskopie anlegen und Auftrag ausgeben
  brief    Auftrag erneut ausgeben
  verify   Stand eines Tickets vor Review und Merge prüfen
  merge    Ticket in den aktuellen Branch übernehmen
  block    Ticket als blockiert markieren
  reopen   Ticket wieder öffnen`;

const describe = (ticket) => `${ticket.id} | ${ticket.model} | UI ${ticket.ui} | ${ticket.title}`;

function run([command, specPath, argument]) {
  const needsTicket = ["start", "brief", "verify", "merge", "block", "reopen"].includes(command);
  if (!specPath || (needsTicket && !argument)) throw new FactoryError(USAGE);
  const factory = new Factory(specPath);
  const { tickets } = factory.spec;
  switch (command) {
    case "check":
      factory.requireValid();
      return `${tickets.length} Tickets, startklar.`;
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
      return nextTickets(tickets, slots).map(describe).join("\n") || "Nichts startbar.";
    }
    case "verify": {
      const { problems, notes, files } = factory.verify(argument);
      if (problems.length) throw new FactoryError(`${argument} ist nicht bereit:\n- ${problems.join("\n- ")}`);
      return [`${argument} ist bereit (${files.length} Dateien).`, ...notes].join("\n");
    }
    case "start":
    case "brief":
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
