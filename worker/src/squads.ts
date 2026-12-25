/**
 * Squads in AIronQuads: gemeinsam auf derselben Strecke oder im selben Workout fahren (nur mit Konto, siehe
 * accounts.ts und social.ts).
 *
 * Wer einen Squad erstellt, schickt die Strecke mit (Polyline mit Genauigkeit 5, Höhen als eigene Polyline-Zahlen in
 * Dezimetern, höchstens `MAX_ROUTE` Zeichen), ein Workout (Abschnitte in Promille der FTP, damit alle nach ihrer
 * eigenen FTP fahren; höchstens `MAX_SEGMENTS`) oder beides, und bekommt einen Code aus sechs Zeichen. Dazu kommt man über den Code,
 * den Link `/q/<code>` oder eine Einladung aus der Freundesliste (nur Freunde). Wer gesperrt ist, sieht den Squad nicht.
 *
 * Während der Fahrt meldet jede App etwa alle 2 s ihren Stand (Meter, Watt, km/h, auf Wunsch W/kg, Fahrzeit) und
 * bekommt dafür den Stand aller anderen zurück: eine Anfrage je Takt, kein offener Kanal (D1 statt Durable Objects,
 * keine neue Bindung im Deploy). Zeiten gehen als Abstand zu „jetzt“ des Workers hinaus (`startsIn`, `age`), damit
 * falsch gehende Uhren nichts verschieben. Squads verfallen nach `SQUAD_TTL_MS`; Puls, Gewicht und Position außerhalb
 * der Strecke werden nie übertragen.
 *
 * Events: Ein Squad mit `startsIn` hat eine feste Startzeit (bis `MAX_EVENT_LEAD_MS` voraus) und verfällt erst
 * `SQUAD_TTL_MS` nach dem Start. Mit `public` steht er für alle mit Konto in der Liste (`events`, bis
 * `EVENT_LISTED_AFTER_START_MS` nach dem Start); beitreten geht dann ohne Code. Gesperrte sehen ihn nicht.
 *
 * GET    /v1/squads                       – offene Squads, in denen du dabei oder eingeladen bist, und offene Events
 * POST   /v1/squads {title, route?, workout?, invite: [username], startsIn?, public?} – neuer Squad (höchstens 3 offene
 *                                           je Person) bzw. Event mit Start in `startsIn` Sekunden (höchstens 5 geplante)
 * GET    /v1/squads/<code>                – Squad mit Strecke und Mitgliedern
 * POST   /v1/squads/<code>/join           – beitreten (höchstens `MAX_MEMBERS`)
 * POST   /v1/squads/<code>/invite {invite: [username]} – Freunde einladen (wer dabei ist)
 * POST   /v1/squads/<code>/start {delay}  – gemeinsamer Start in `delay` Sekunden (nur wer erstellt hat)
 * PUT    /v1/squads/<code>/state {meters, watts, target?, speed, wkg?, elapsed, finished} – eigener Stand → alle
 * DELETE /v1/squads/<code>/membership     – verlassen
 * DELETE /v1/squads/<code>                – beenden (nur wer erstellt hat)
 */
import { ensureSchema, type SqlDatabase, type SqlStatement } from "./db";
import { friendIdsSql, type Me } from "./social";
import { readLimited } from "./tasks-util";

export const SQUAD_TTL_MS = 10 * 3600 * 1000;
export const MAX_MEMBERS = 10;
export const MAX_OPEN_SQUADS = 3;
export const MAX_ROUTE = 200_000;
export const MAX_INVITES = 10;
/** Events: Start frühestens in einer Minute, höchstens 14 Tage voraus; höchstens 5 geplante je Person. */
export const MIN_EVENT_LEAD_S = 60;
export const MAX_EVENT_LEAD_MS = 14 * 24 * 3600 * 1000;
export const MAX_PLANNED_SQUADS = 5;
/** Offene Events stehen bis so lange nach dem Start in der Liste (wer später kommt, fährt hinterher). */
export const EVENT_LISTED_AFTER_START_MS = 2 * 3600 * 1000;
export const MAX_LISTED_EVENTS = 30;
/** Höchstens so viele Abschnitte in einem Workout (ausgeschriebene Wiederholungen) und so lang insgesamt. */
export const MAX_SEGMENTS = 500;
export const MAX_WORKOUT_SECONDS = 12 * 3600;
const WORKOUT_KINDS = new Set(["warmup", "interval", "recovery", "cooldown"]);
/** Code ohne leicht verwechselbare Zeichen (0/O, 1/I). */
export const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
export const CODE_LENGTH = 6;
const CODE = new RegExp(`^[${CODE_ALPHABET}]{${CODE_LENGTH}}$`);
const POLYLINE = /^[\x3f-\x7e]+$/;
const MAX_BODY = MAX_ROUTE + 64_000;

export const SQUAD_CLEANUP: ((db: SqlDatabase, id: string) => SqlStatement)[] = [
  (db, id) => db.prepare("DELETE FROM squad_members WHERE account_id = ?").bind(id),
  (db, id) =>
    db.prepare("DELETE FROM squad_members WHERE squad_id IN (SELECT id FROM squads WHERE host = ?)").bind(id),
  (db, id) =>
    db.prepare("DELETE FROM squad_events WHERE squad_id IN (SELECT id FROM squads WHERE host = ?)").bind(id),
  (db, id) => db.prepare("DELETE FROM squads WHERE host = ?").bind(id),
];

/** Squad mit Event-Angaben: `public` ist `null` ohne feste Startzeit. */
const SQUAD_SELECT =
  "SELECT s.*, e.public AS public FROM squads s LEFT JOIN squad_events e ON e.squad_id = s.id";

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

function fail(status: number, error: string, code: string): Response {
  return json(status, { error, code });
}

async function readBody(request: Request): Promise<Record<string, unknown> | Response> {
  const raw = await readLimited(request, MAX_BODY);
  if (raw === null) return fail(413, "Anfrage zu groß", "too_large");
  if (!raw.trim()) return {};
  try {
    const parsed: unknown = JSON.parse(raw);
    if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed))
      throw new Error("kein Objekt");
    return parsed as Record<string, unknown>;
  } catch {
    return fail(400, "Ungültiges JSON", "invalid_json");
  }
}

function number(value: unknown, max: number, digits = 1): number | null {
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0 || value > max) return null;
  const factor = 10 ** digits;
  return Math.round(value * factor) / factor;
}

export function newCode(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(CODE_LENGTH));
  return [...bytes].map((byte) => CODE_ALPHABET[byte % CODE_ALPHABET.length]).join("");
}

export function normalizeCode(value: string): string {
  return value.toUpperCase().replace(/[^A-Z0-9]/g, "");
}

/** Strecke prüfen: Polyline, Höhen, Länge, Rundkurs und Ziel aus „Wie weit?“. */
export function sanitizeRoute(value: unknown): Record<string, unknown> | null {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return null;
  const route = value as Record<string, unknown>;
  const { polyline, elevations } = route;
  if (typeof polyline !== "string" || !POLYLINE.test(polyline)) return null;
  if (typeof elevations !== "string" || (elevations !== "" && !POLYLINE.test(elevations))) return null;
  if (polyline.length + elevations.length > MAX_ROUTE) return null;
  const length = number(route.length, 2_000_000, 0);
  if (length === null || length < 100) return null;
  const limit =
    typeof route.limit === "object" && route.limit !== null ? (route.limit as Record<string, unknown>) : {};
  const meters = limit.meters === undefined ? undefined : number(limit.meters, 2_000_000, 0);
  const seconds = limit.seconds === undefined ? undefined : number(limit.seconds, 24 * 3600, 0);
  if (meters === null || seconds === null) return null;
  return {
    polyline,
    elevations,
    length,
    loop: route.loop === true,
    limit: { ...(meters === undefined ? {} : { meters }), ...(seconds === undefined ? {} : { seconds }) },
  };
}

function integer(value: unknown, min: number, max: number): number | null {
  return typeof value === "number" && Number.isInteger(value) && value >= min && value <= max ? value : null;
}

/**
 * Workout prüfen: Titel, auf Wunsch im ERG (auf einer Strecke), Abschnitte mit Dauer `s` (Sekunden), Start `a` und
 * Ende `b` in Promille der FTP, Art `k`, Bezeichnung `l`, Trittfrequenz `c` und Pulszone `z` (1–5).
 */
export function sanitizeWorkout(value: unknown): Record<string, unknown> | null {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return null;
  const workout = value as Record<string, unknown>;
  const { segments } = workout;
  if (!Array.isArray(segments) || segments.length === 0 || segments.length > MAX_SEGMENTS) return null;
  const clean: Record<string, unknown>[] = [];
  let total = 0;
  for (const item of segments) {
    if (typeof item !== "object" || item === null || Array.isArray(item)) return null;
    const segment = item as Record<string, unknown>;
    const seconds = integer(segment.s, 1, MAX_WORKOUT_SECONDS);
    const start = integer(segment.a, 0, 3_000);
    const end = segment.b === undefined ? start : integer(segment.b, 0, 3_000);
    const kind = typeof segment.k === "string" && WORKOUT_KINDS.has(segment.k) ? segment.k : null;
    const cadence = segment.c === undefined ? undefined : integer(segment.c, 30, 150);
    const zone = segment.z === undefined ? undefined : integer(segment.z, 1, 5);
    if (
      seconds === null ||
      start === null ||
      end === null ||
      kind === null ||
      cadence === null ||
      zone === null
    )
      return null;
    total += seconds;
    const label = typeof segment.l === "string" ? segment.l.trim().replace(/\s+/g, " ").slice(0, 60) : "";
    clean.push({
      s: seconds,
      a: start,
      b: end,
      k: kind,
      ...(label ? { l: label } : {}),
      ...(cadence === undefined ? {} : { c: cadence }),
      ...(zone === undefined ? {} : { z: zone }),
    });
  }
  if (total > MAX_WORKOUT_SECONDS) return null;
  const title =
    typeof workout.title === "string" && workout.title.trim()
      ? workout.title.trim().replace(/\s+/g, " ").slice(0, 80)
      : "Workout";
  return { title, erg: workout.erg !== false, segments: clean };
}

/** Eigener Stand während der Fahrt (Grenzen großzügig, unter Freunden gilt Vertrauen). */
export function sanitizeState(value: Record<string, unknown>): Record<string, unknown> | null {
  const meters = number(value.meters, 2_000_000);
  const watts = number(value.watts, 3_000, 0);
  const speed = number(value.speed, 150);
  const elapsed = number(value.elapsed, 24 * 3600, 0);
  const wkg = value.wkg === undefined || value.wkg === null ? undefined : number(value.wkg, 30);
  const target =
    value.target === undefined || value.target === null ? undefined : number(value.target, 3_000, 0);
  if (
    meters === null ||
    watts === null ||
    speed === null ||
    elapsed === null ||
    wkg === null ||
    target === null
  )
    return null;
  return {
    meters,
    watts,
    speed,
    elapsed,
    finished: value.finished === true,
    ...(wkg === undefined ? {} : { wkg }),
    ...(target === undefined ? {} : { target }),
  };
}

interface SquadRow {
  id: string;
  code: string;
  host: string;
  title: string;
  route: string;
  created_at: number;
  expires_at: number;
  start_at: number | null;
  ended: number;
  public: number | null;
}

interface MemberRow {
  account_id: string;
  status: string;
  state: string | null;
  updated_at: number;
  username: string;
  display_name: string;
}

async function squadByCode(db: SqlDatabase, code: string, now: number): Promise<SquadRow | null> {
  const row = await db.prepare(`${SQUAD_SELECT} WHERE s.code = ?`).bind(code).first<SquadRow>();
  if (!row || row.ended === 1 || row.expires_at <= now) return null;
  return row;
}

async function members(db: SqlDatabase, squadId: string): Promise<MemberRow[]> {
  const { results } = await db
    .prepare(
      `SELECT m.account_id, m.status, m.state, m.updated_at, a.username, a.display_name FROM squad_members m
       JOIN accounts a ON a.id = m.account_id WHERE m.squad_id = ? AND m.status != 'left'
       ORDER BY a.display_name COLLATE NOCASE`,
    )
    .bind(squadId)
    .all<MemberRow>();
  return results;
}

async function blockedByOrBlocking(db: SqlDatabase, me: string, other: string): Promise<boolean> {
  const row = await db
    .prepare(
      "SELECT 1 AS x FROM blocks WHERE (blocker = ?1 AND blocked = ?2) OR (blocker = ?2 AND blocked = ?1) LIMIT 1",
    )
    .bind(me, other)
    .first();
  return Boolean(row);
}

function memberView(row: MemberRow, host: string, now: number) {
  let state: unknown = null;
  if (row.status === "joined" && row.state) {
    try {
      state = JSON.parse(row.state);
    } catch {
      state = null;
    }
  }
  return {
    username: row.username,
    displayName: row.display_name,
    status: row.status,
    host: row.account_id === host,
    ...(state ? { state, age: Math.max(0, Math.round((now - row.updated_at) / 1000)) } : {}),
  };
}

function startsIn(row: SquadRow, now: number): number | null {
  return row.start_at === null ? null : Math.round((row.start_at - now) / 1000);
}

async function squadView(db: SqlDatabase, me: Me, row: SquadRow, now: number, withRoute: boolean) {
  const list = await members(db, row.id);
  const mine = list.find((member) => member.account_id === me.id);
  // Strecke und Workout liegen gemeinsam in der Spalte `route`; ein Squad nur mit Workout hat keine Polyline.
  const route = JSON.parse(row.route) as Record<string, unknown>;
  const hasRoute = typeof route.polyline === "string";
  const workout = route.workout as Record<string, unknown> | undefined;
  const hostRow = list.find((member) => member.account_id === row.host);
  return {
    code: row.code,
    title: row.title,
    host: hostRow ? { username: hostRow.username, displayName: hostRow.display_name } : null,
    isHost: row.host === me.id,
    status: mine?.status ?? "none",
    public: row.public === 1,
    planned: row.public !== null,
    startsIn: startsIn(row, now),
    expiresIn: Math.round((row.expires_at - now) / 1000),
    length: route.length ?? 0,
    loop: route.loop === true,
    limit: route.limit ?? {},
    hasRoute,
    ...(workout ? { workoutTitle: workout.title } : {}),
    members: list.map((member) => memberView(member, row.host, now)),
    ...(withRoute && hasRoute ? { route: { polyline: route.polyline, elevations: route.elevations } } : {}),
    ...(withRoute && workout ? { workout } : {}),
  };
}

async function inviteFriends(db: SqlDatabase, me: Me, squadId: string, value: unknown, now: number) {
  const usernames = (Array.isArray(value) ? value : [])
    .filter((item): item is string => typeof item === "string")
    .map((item) => item.trim().toLowerCase().replace(/^@/, ""))
    .slice(0, MAX_INVITES);
  const statements: SqlStatement[] = [];
  for (const username of usernames) {
    const friend = await db
      .prepare(`SELECT id FROM accounts WHERE username = ?2 AND id IN (${friendIdsSql("?1")})`)
      .bind(me.id, username)
      .first<{ id: string }>();
    if (!friend) continue;
    // Wer schon dabei ist oder eingeladen wurde, behält den Stand; wer gegangen ist, wird wieder eingeladen.
    statements.push(
      db
        .prepare(
          `INSERT INTO squad_members (squad_id, account_id, status, state, updated_at) VALUES (?, ?, 'invited', NULL, ?)
           ON CONFLICT(squad_id, account_id) DO UPDATE SET status = 'invited', updated_at = excluded.updated_at
           WHERE squad_members.status = 'left'`,
        )
        .bind(squadId, friend.id, now),
    );
  }
  if (statements.length) await db.batch(statements);
  return statements.length;
}

/** Seite für den geteilten Link: öffnet die App (iPhone `coach://`, Android `ironludi://`). */
export function squadPage(pathname: string, origin: string): Response | null {
  const match = new RegExp(`^/q/([${CODE_ALPHABET}]{${CODE_LENGTH}})$`).exec(pathname);
  if (!match) return null;
  const code = match[1] as string;
  const query = `worker=${encodeURIComponent(origin)}&code=${code}`;
  const html = `<!doctype html><html lang="de"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>AIronQuads</title></head>
<body style="font-family:-apple-system,system-ui,sans-serif;padding:24px;line-height:1.5;max-width:560px">
<h1 style="font-size:22px">Fahr mit im Squad</h1>
<p>Gemeinsam auf derselben Strecke oder im selben Workout, live mit Freunden.</p>
<p><a href="coach://squad?${query}" style="font-size:18px">Auf dem iPhone öffnen</a></p>
<p><a href="ironludi://squad?${query}" style="font-size:18px">Auf Android öffnen</a></p>
<p>Falls nichts passiert: App öffnen › Training › AIronQuads › „Squad beitreten“ und den Code
<strong>${code}</strong> eingeben. Du brauchst ein Konto auf diesem Server.</p></body></html>`;
  return new Response(html, {
    status: 200,
    headers: {
      "content-type": "text/html; charset=utf-8",
      "cache-control": "no-store",
      "x-robots-tag": "noindex",
    },
  });
}

export async function handleSquads(
  request: Request,
  db: SqlDatabase | undefined,
  me: Me | null,
  now: number,
): Promise<Response | null> {
  const url = new URL(request.url);
  if (url.pathname !== "/v1/squads" && !url.pathname.startsWith("/v1/squads/")) return null;
  if (!db)
    return fail(503, "Squads sind auf diesem Server nicht eingerichtet (D1 fehlt).", "squads_unavailable");
  if (!me) return fail(401, "Für Squads brauchst du ein Konto. Bitte anmelden.", "account_required");
  await ensureSchema(db);
  const [rawCode, action] = url.pathname.slice("/v1/squads".length).split("/").filter(Boolean);
  const method = request.method;

  if (!rawCode && method === "GET") {
    const { results } = await db
      .prepare(
        `${SQUAD_SELECT} JOIN squad_members m ON m.squad_id = s.id
         WHERE m.account_id = ? AND m.status IN ('joined', 'invited') AND s.ended = 0 AND s.expires_at > ?
         ORDER BY s.created_at DESC LIMIT 20`,
      )
      .bind(me.id, now)
      .all<SquadRow>();
    const squads = [];
    for (const row of results) squads.push(await squadView(db, me, row, now, false));
    // Offene Events aller mit Konto, nach Startzeit; ohne die von Personen, die du gesperrt hast oder die dich.
    const open = await db
      .prepare(
        `${SQUAD_SELECT} WHERE e.public = 1 AND s.ended = 0 AND s.expires_at > ?1 AND e.start_at > ?2
         AND s.host NOT IN (SELECT blocked FROM blocks WHERE blocker = ?3)
         AND s.host NOT IN (SELECT blocker FROM blocks WHERE blocked = ?3)
         AND s.id NOT IN (SELECT item FROM reports WHERE reporter = ?3 AND kind = 'event')
         ORDER BY e.start_at LIMIT ${MAX_LISTED_EVENTS}`,
      )
      .bind(now, now - EVENT_LISTED_AFTER_START_MS, me.id)
      .all<SquadRow>();
    const events = [];
    for (const row of open.results) events.push(await squadView(db, me, row, now, false));
    return json(200, { squads, events });
  }

  if (!rawCode && method === "POST") {
    const body = await readBody(request);
    if (body instanceof Response) return body;
    const route = body.route === undefined ? null : sanitizeRoute(body.route);
    const workout = body.workout === undefined ? null : sanitizeWorkout(body.workout);
    if ((body.route !== undefined && !route) || (body.route === undefined && body.workout === undefined))
      return fail(400, "Die Strecke fehlt oder ist zu groß.", "invalid_route");
    if (body.workout !== undefined && !workout)
      return fail(400, "Das Workout ist ungültig oder zu lang.", "invalid_workout");
    const title =
      typeof body.title === "string" && body.title.trim()
        ? body.title.trim().replace(/\s+/g, " ").slice(0, 80)
        : ((workout?.title as string | undefined) ?? "Squad");
    const plan = { ...(route ?? { length: 0, loop: false, limit: {} }), ...(workout ? { workout } : {}) };
    // Event: feste Startzeit (ganze Sekunden ab jetzt), auf Wunsch für alle sichtbar.
    const lead =
      body.startsIn === undefined ? null : integer(body.startsIn, MIN_EVENT_LEAD_S, MAX_EVENT_LEAD_MS / 1000);
    if ((body.startsIn !== undefined && lead === null) || (body.public === true && lead === null))
      return fail(400, "Der Start muss zwischen einer Minute und 14 Tagen voraus liegen.", "invalid_start");
    const startAt = lead === null ? null : now + lead * 1000;
    // Abgelaufene Squads aufräumen (selten genug, dass es hier nichts kostet).
    await db.batch([
      db
        .prepare("DELETE FROM squad_members WHERE squad_id IN (SELECT id FROM squads WHERE expires_at <= ?)")
        .bind(now),
      db
        .prepare("DELETE FROM squad_events WHERE squad_id IN (SELECT id FROM squads WHERE expires_at <= ?)")
        .bind(now),
      db.prepare("DELETE FROM squads WHERE expires_at <= ?").bind(now),
    ]);
    // Sofortige Squads und geplante Events zählen getrennt.
    const open = await db
      .prepare(
        `SELECT COUNT(*) AS n FROM squads WHERE host = ? AND ended = 0 AND expires_at > ?
         AND id ${startAt === null ? "NOT IN" : "IN"} (SELECT squad_id FROM squad_events)`,
      )
      .bind(me.id, now)
      .first<{ n: number }>();
    if (startAt === null && (open?.n ?? 0) >= MAX_OPEN_SQUADS)
      return fail(429, "Du hast schon drei offene Squads. Beende einen davon.", "too_many_squads");
    if (startAt !== null && (open?.n ?? 0) >= MAX_PLANNED_SQUADS)
      return fail(429, "Du hast schon fünf geplante Events. Sag eines davon ab.", "too_many_events");
    const id = [...crypto.getRandomValues(new Uint8Array(12))]
      .map((b) => b.toString(16).padStart(2, "0"))
      .join("");
    let code = newCode();
    for (let attempt = 0; attempt < 5; attempt++) {
      const taken = await db.prepare("SELECT 1 AS x FROM squads WHERE code = ?").bind(code).first();
      if (!taken) break;
      code = newCode();
    }
    await db.batch([
      db
        .prepare(
          "INSERT INTO squads (id, code, host, title, route, created_at, expires_at, start_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
        )
        .bind(id, code, me.id, title, JSON.stringify(plan), now, (startAt ?? now) + SQUAD_TTL_MS, startAt),
      db
        .prepare(
          "INSERT INTO squad_members (squad_id, account_id, status, state, updated_at) VALUES (?, ?, 'joined', NULL, ?)",
        )
        .bind(id, me.id, now),
      ...(startAt === null
        ? []
        : [
            db
              .prepare("INSERT INTO squad_events (squad_id, public, start_at) VALUES (?, ?, ?)")
              .bind(id, body.public === true ? 1 : 0, startAt),
          ]),
    ]);
    await inviteFriends(db, me, id, body.invite, now);
    const row = await squadByCode(db, code, now);
    return json(201, { squad: await squadView(db, me, row as SquadRow, now, true) });
  }

  const code = normalizeCode(rawCode ?? "");
  if (!CODE.test(code)) return fail(404, "Diesen Squad gibt es nicht (mehr).", "squad_not_found");
  const row = await squadByCode(db, code, now);
  if (!row || (row.host !== me.id && (await blockedByOrBlocking(db, me.id, row.host))))
    return fail(404, "Diesen Squad gibt es nicht (mehr).", "squad_not_found");
  const membership = await db
    .prepare("SELECT status FROM squad_members WHERE squad_id = ? AND account_id = ?")
    .bind(row.id, me.id)
    .first<{ status: string }>();
  const joined = membership?.status === "joined";

  if (!action && method === "GET") return json(200, { squad: await squadView(db, me, row, now, true) });

  if (!action && method === "DELETE") {
    if (row.host !== me.id) return fail(403, "Nur wer den Squad erstellt hat, kann ihn beenden.", "not_host");
    await db.prepare("UPDATE squads SET ended = 1 WHERE id = ?").bind(row.id).run();
    return json(200, { ok: true });
  }

  if (action === "join" && method === "POST") {
    if (!joined) {
      const count = await db
        .prepare("SELECT COUNT(*) AS n FROM squad_members WHERE squad_id = ? AND status = 'joined'")
        .bind(row.id)
        .first<{ n: number }>();
      if ((count?.n ?? 0) >= MAX_MEMBERS) return fail(409, "Der Squad ist voll (10 Personen).", "squad_full");
      await db
        .prepare(
          `INSERT INTO squad_members (squad_id, account_id, status, state, updated_at) VALUES (?, ?, 'joined', NULL, ?)
           ON CONFLICT(squad_id, account_id) DO UPDATE SET status = 'joined', state = NULL, updated_at = excluded.updated_at`,
        )
        .bind(row.id, me.id, now)
        .run();
    }
    return json(200, { squad: await squadView(db, me, row, now, true) });
  }

  if (!joined) return fail(403, "Tritt dem Squad zuerst bei.", "not_member");

  if (action === "invite" && method === "POST") {
    const body = await readBody(request);
    if (body instanceof Response) return body;
    const invited = await inviteFriends(db, me, row.id, body.invite, now);
    if (invited === 0) return fail(400, "Lade mindestens eine befreundete Person ein.", "no_friends");
    return json(200, { squad: await squadView(db, me, row, now, false) });
  }

  if (action === "start" && method === "POST") {
    if (row.host !== me.id) return fail(403, "Den Start gibt, wer den Squad erstellt hat.", "not_host");
    const body = await readBody(request);
    if (body instanceof Response) return body;
    const delay = Math.min(Math.max(Math.round(Number(body.delay ?? 10)) || 10, 5), 60);
    if (row.start_at === null) {
      row.start_at = now + delay * 1000;
      await db.prepare("UPDATE squads SET start_at = ? WHERE id = ?").bind(row.start_at, row.id).run();
    }
    return json(200, { squad: await squadView(db, me, row, now, false) });
  }

  if (action === "state" && method === "PUT") {
    const body = await readBody(request);
    if (body instanceof Response) return body;
    const state = sanitizeState(body);
    if (!state) return fail(400, "Ungültiger Stand.", "invalid_state");
    await db
      .prepare("UPDATE squad_members SET state = ?, updated_at = ? WHERE squad_id = ? AND account_id = ?")
      .bind(JSON.stringify(state), now, row.id, me.id)
      .run();
    const list = await members(db, row.id);
    return json(200, {
      startsIn: startsIn(row, now),
      members: list.map((member) => memberView(member, row.host, now)),
    });
  }

  if (action === "membership" && method === "DELETE") {
    await db
      .prepare(
        "UPDATE squad_members SET status = 'left', state = NULL, updated_at = ? WHERE squad_id = ? AND account_id = ?",
      )
      .bind(now, row.id, me.id)
      .run();
    return json(200, { ok: true });
  }

  return fail(404, "Nicht gefunden", "not_found");
}
