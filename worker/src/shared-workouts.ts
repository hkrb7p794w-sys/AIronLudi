/**
 * Workouts mit Freunden teilen (Auftrag vom 23.12.2026): Ein eigenes AIronQuads-Workout sehen alle Freundinnen und
 * Freunde und können es bei sich speichern. Anders als Strecken nicht für alle mit Konto.
 *
 * Gespeichert werden Titel und Abschnitte (Art, Dauer, Ziel in Watt, % FTP oder Pulszone), keine FTP und keine
 * Fahrten. Die Kennung kommt aus der App und gilt je Person.
 *
 * GET    /v1/workouts       – eigene geteilte und die der Freunde (neueste zuerst), mit Abschnitten
 * PUT    /v1/workouts/<id> {title, blocks} – teilen (eigenes ersetzen)
 * DELETE /v1/workouts/<id>  – nicht mehr teilen
 */
import { ensureSchema, type SqlDatabase, type SqlStatement } from "./db";
import { friendIdsSql, type Me } from "./social";
import { readLimited } from "./tasks-util";

export const MAX_WORKOUTS_PER_PERSON = 100;
export const MAX_LISTED = 300;
export const MAX_STEPS = 500;
const MAX_BODY = 64_000;
const ID = /^[A-Za-z0-9][A-Za-z0-9._-]{0,79}$/;
const KINDS = new Set(["warmup", "interval", "recovery", "cooldown"]);
/** Erlaubte Werte je Ziel (wie `CustomTarget.range` in der App). */
const TARGETS: Record<string, [number, number]> = {
  watts: [50, 1000],
  ftpPercent: [30, 200],
  heartRateZone: [1, 5],
};

export const SHARED_WORKOUT_CLEANUP: ((db: SqlDatabase, id: string) => SqlStatement)[] = [
  (db, id) => db.prepare("DELETE FROM shared_workouts WHERE owner = ?").bind(id),
];

interface WorkoutRow {
  id: string;
  owner: string;
  title: string;
  blocks: string;
  created_at: number;
  username: string;
  display_name: string;
}

interface Step {
  kind: string;
  seconds: number;
  target: string;
  value: number;
  endValue?: number;
  cadence?: number;
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

function fail(status: number, error: string, code: string): Response {
  return json(status, { error, code });
}

function integer(value: unknown, min: number, max: number): number | null {
  return typeof value === "number" && Number.isInteger(value) && value >= min && value <= max ? value : null;
}

function sanitizeStep(value: unknown): Step | null {
  if (typeof value !== "object" || value === null) return null;
  const step = value as Record<string, unknown>;
  const { kind, target } = step;
  if (typeof kind !== "string" || !KINDS.has(kind) || typeof target !== "string") return null;
  const range = Object.hasOwn(TARGETS, target) ? TARGETS[target] : undefined;
  if (!range) return null;
  const seconds = integer(step.seconds, 10, 4 * 3600);
  const amount = integer(step.value, ...range);
  if (seconds === null || amount === null) return null;
  const result: Step = { kind, seconds, target, value: amount };
  if (step.endValue !== undefined && step.endValue !== null) {
    const end = integer(step.endValue, ...range);
    if (end === null) return null;
    result.endValue = end;
  }
  if (step.cadence !== undefined && step.cadence !== null) {
    const cadence = integer(step.cadence, 30, 150);
    if (cadence === null) return null;
    result.cadence = cadence;
  }
  return result;
}

/** Workout prüfen; `null`, wenn etwas fehlt, kaputt oder zu groß ist. Unbekannte Felder fallen weg. */
export function sanitizeWorkout(
  value: unknown,
): { title: string; blocks: { repeat: number; steps: Step[] }[] } | null {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return null;
  const body = value as Record<string, unknown>;
  const title = typeof body.title === "string" ? body.title.trim().replace(/\s+/g, " ").slice(0, 120) : "";
  if (!title || !Array.isArray(body.blocks) || body.blocks.length === 0) return null;
  const blocks: { repeat: number; steps: Step[] }[] = [];
  let count = 0;
  for (const raw of body.blocks as unknown[]) {
    if (typeof raw !== "object" || raw === null) return null;
    const block = raw as Record<string, unknown>;
    const repeat = integer(block.repeat, 1, 30);
    if (repeat === null || !Array.isArray(block.steps) || block.steps.length === 0) return null;
    count += block.steps.length;
    if (count > MAX_STEPS) return null;
    const steps: Step[] = [];
    for (const item of block.steps as unknown[]) {
      const step = sanitizeStep(item);
      if (!step) return null;
      steps.push(step);
    }
    blocks.push({ repeat, steps });
  }
  return { title, blocks };
}

function view(row: WorkoutRow, me: Me): Record<string, unknown> {
  return {
    id: row.id,
    title: row.title,
    blocks: JSON.parse(row.blocks) as unknown,
    by: { username: row.username, displayName: row.display_name },
    mine: row.owner === me.id,
    created: new Date(row.created_at).toISOString(),
  };
}

export async function handleSharedWorkouts(
  request: Request,
  db: SqlDatabase | undefined,
  me: Me | null,
  now: number,
): Promise<Response | null> {
  const url = new URL(request.url);
  if (url.pathname !== "/v1/workouts" && !url.pathname.startsWith("/v1/workouts/")) return null;
  if (!db)
    return fail(
      503,
      "Geteilte Workouts sind auf diesem Server nicht eingerichtet (D1 fehlt).",
      "workouts_unavailable",
    );
  if (!me)
    return fail(401, "Für geteilte Workouts brauchst du ein Konto. Bitte anmelden.", "account_required");
  await ensureSchema(db);
  const parts = url.pathname.slice("/v1/workouts".length).split("/").filter(Boolean);
  const method = request.method;

  if (parts.length === 0) {
    if (method !== "GET") return fail(405, "Methode nicht erlaubt", "method_not_allowed");
    const { results } = await db
      .prepare(
        `SELECT w.*, a.username, a.display_name FROM shared_workouts w JOIN accounts a ON a.id = w.owner
         WHERE w.owner = ?1 OR w.owner IN (${friendIdsSql("?1")})
         ORDER BY w.created_at DESC LIMIT ${MAX_LISTED}`,
      )
      .bind(me.id)
      .all<WorkoutRow>();
    return json(200, { workouts: results.map((row) => view(row, me)) });
  }

  const id = parts[0] ?? "";
  if (parts.length !== 1 || !ID.test(id)) return fail(404, "Workout nicht gefunden", "not_found");

  if (method === "PUT") {
    const raw = await readLimited(request, MAX_BODY);
    if (raw === null) return fail(413, "Das Workout ist zu groß.", "too_large");
    let body: unknown;
    try {
      body = JSON.parse(raw);
    } catch {
      return fail(400, "Ungültiges JSON", "invalid_json");
    }
    const workout = sanitizeWorkout(body);
    if (!workout) return fail(400, "Das Workout fehlt, ist kaputt oder zu groß.", "invalid_workout");
    const existing = await db
      .prepare("SELECT 1 AS x FROM shared_workouts WHERE owner = ? AND id = ?")
      .bind(me.id, id)
      .first();
    if (!existing) {
      const count = await db
        .prepare("SELECT COUNT(*) AS n FROM shared_workouts WHERE owner = ?")
        .bind(me.id)
        .first<{ n: number }>();
      if ((count?.n ?? 0) >= MAX_WORKOUTS_PER_PERSON)
        return fail(
          429,
          `Du teilst schon ${MAX_WORKOUTS_PER_PERSON} Workouts. Beende das Teilen bei alten zuerst.`,
          "too_many_workouts",
        );
    }
    await db
      .prepare(
        `INSERT INTO shared_workouts (owner, id, title, blocks, created_at) VALUES (?, ?, ?, ?, ?)
         ON CONFLICT(owner, id) DO UPDATE SET title = excluded.title, blocks = excluded.blocks`,
      )
      .bind(me.id, id, workout.title, JSON.stringify(workout.blocks), now)
      .run();
    return json(existing ? 200 : 201, { ok: true });
  }

  if (method === "DELETE") {
    await db.prepare("DELETE FROM shared_workouts WHERE owner = ? AND id = ?").bind(me.id, id).run();
    return json(200, { ok: true });
  }

  return fail(405, "Methode nicht erlaubt", "method_not_allowed");
}
