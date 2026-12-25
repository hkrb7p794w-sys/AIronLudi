/**
 * Geteilte Strecken in AIronQuads (Wunsch vom 15.12.2026): Wer eine GPX-Strecke oder die Radstrecke eines Rennens
 * lädt, teilt sie mit allen, die ein Konto haben (je Strecke abschaltbar: „Nur für mich“ löscht sie hier). So muss
 * nicht jede Person dieselbe Rennstrecke selbst suchen.
 *
 * Gespeichert wird die Strecke wie bei den Squads (Polyline mit Genauigkeit 5, Höhen in Dezimetern als
 * Polyline-Zahlen, höchstens `MAX_ROUTE` Zeichen), dazu Titel, Rennen aus dem Katalog, Länge, Höhenmeter und ob es ein
 * Rundkurs ist. Die Kennung kommt aus der App (Hash der Koordinaten, 16 Hex-Zeichen): Dieselbe Strecke gibt es nur
 * einmal, und wer sie zuerst geteilt hat, bleibt Besitzerin bzw. Besitzer. Je Person und Rennen gilt eine Strecke –
 * eine neue ersetzt die alte. Wer gesperrt hat oder gesperrt wurde, sieht die Strecken der anderen Seite nicht.
 *
 * GET    /v1/routes          – alle geteilten Strecken ohne Punkte (neueste zuerst)
 * GET    /v1/routes/<id>     – eine Strecke mit Punkten
 * PUT    /v1/routes/<id> {title, course?, polyline, elevations, length, gain, loop} – teilen (eigene ersetzen)
 * DELETE /v1/routes/<id>     – nicht mehr teilen (nur wer geteilt hat)
 */
import { ensureSchema, type SqlDatabase, type SqlStatement } from "./db";
import type { Me } from "./social";
import { MAX_ROUTE } from "./squads";
import { readLimited } from "./tasks-util";

/** Höchstens so viele geteilte Strecken je Person und so viele in der Liste. */
export const MAX_ROUTES_PER_PERSON = 300;
export const MAX_LISTED = 1000;
const ID = /^[0-9a-f]{16}$/;
const COURSE = /^[a-z0-9][a-z0-9-]{2,79}$/;
const POLYLINE = /^[\x3f-\x7e]+$/;
const MAX_BODY = MAX_ROUTE + 8_000;

export const SHARED_ROUTE_CLEANUP: ((db: SqlDatabase, id: string) => SqlStatement)[] = [
  (db, id) => db.prepare("DELETE FROM shared_routes WHERE owner = ?").bind(id),
];

interface RouteRow {
  id: string;
  owner: string;
  course: string | null;
  title: string;
  route: string;
  length: number;
  gain: number;
  loop: number;
  created_at: number;
  username: string;
  display_name: string;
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

function number(value: unknown, max: number): number | null {
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0 || value > max) return null;
  return Math.round(value);
}

/** Geteilte Strecke prüfen; `null`, wenn etwas fehlt, kaputt oder zu groß ist. */
export function sanitizeSharedRoute(value: unknown): {
  title: string;
  course: string | null;
  polyline: string;
  elevations: string;
  length: number;
  gain: number;
  loop: boolean;
} | null {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return null;
  const body = value as Record<string, unknown>;
  const { polyline, elevations } = body;
  if (typeof polyline !== "string" || !POLYLINE.test(polyline)) return null;
  if (typeof elevations !== "string" || (elevations !== "" && !POLYLINE.test(elevations))) return null;
  if (polyline.length + elevations.length > MAX_ROUTE) return null;
  const title = typeof body.title === "string" ? body.title.trim().replace(/\s+/g, " ").slice(0, 120) : "";
  if (!title) return null;
  const course = body.course === undefined || body.course === null ? null : body.course;
  if (course !== null && (typeof course !== "string" || !COURSE.test(course))) return null;
  const length = number(body.length, 2_000_000);
  const gain = number(body.gain, 100_000);
  if (length === null || length < 100 || gain === null) return null;
  return { title, course, polyline, elevations, length, gain, loop: body.loop === true };
}

/** Strecken von Personen, mit denen eine Sperre besteht (in beide Richtungen), und gemeldete bleiben unsichtbar. */
const VISIBLE = `r.owner NOT IN (SELECT blocked FROM blocks WHERE blocker = ?1)
  AND r.owner NOT IN (SELECT blocker FROM blocks WHERE blocked = ?1)
  AND r.id NOT IN (SELECT item FROM reports WHERE reporter = ?1 AND kind = 'route')`;

function view(row: RouteRow, me: Me, withPoints: boolean): Record<string, unknown> {
  const points = withPoints ? (JSON.parse(row.route) as { polyline: string; elevations: string }) : null;
  return {
    id: row.id,
    title: row.title,
    course: row.course,
    length: row.length,
    gain: row.gain,
    loop: row.loop === 1,
    by: { username: row.username, displayName: row.display_name },
    mine: row.owner === me.id,
    created: new Date(row.created_at).toISOString(),
    ...(points ? { polyline: points.polyline, elevations: points.elevations } : {}),
  };
}

async function readBody(request: Request): Promise<unknown | Response> {
  const raw = await readLimited(request, MAX_BODY);
  if (raw === null) return fail(413, "Die Strecke ist zu groß.", "too_large");
  try {
    return JSON.parse(raw);
  } catch {
    return fail(400, "Ungültiges JSON", "invalid_json");
  }
}

export async function handleSharedRoutes(
  request: Request,
  db: SqlDatabase | undefined,
  me: Me | null,
  now: number,
): Promise<Response | null> {
  const url = new URL(request.url);
  if (url.pathname !== "/v1/routes" && !url.pathname.startsWith("/v1/routes/")) return null;
  if (!db)
    return fail(
      503,
      "Geteilte Strecken sind auf diesem Server nicht eingerichtet (D1 fehlt).",
      "routes_unavailable",
    );
  if (!me)
    return fail(401, "Für geteilte Strecken brauchst du ein Konto. Bitte anmelden.", "account_required");
  await ensureSchema(db);
  const parts = url.pathname.slice("/v1/routes".length).split("/").filter(Boolean);
  const method = request.method;

  if (parts.length === 0) {
    if (method !== "GET") return fail(405, "Methode nicht erlaubt", "method_not_allowed");
    const { results } = await db
      .prepare(
        `SELECT r.id, r.owner, r.course, r.title, '' AS route, r.length, r.gain, r.loop, r.created_at,
                a.username, a.display_name
         FROM shared_routes r JOIN accounts a ON a.id = r.owner
         WHERE ${VISIBLE} ORDER BY r.created_at DESC LIMIT ${MAX_LISTED}`,
      )
      .bind(me.id)
      .all<RouteRow>();
    return json(200, { routes: results.map((row) => view(row, me, false)) });
  }

  const id = parts[0] ?? "";
  if (parts.length !== 1 || !ID.test(id)) return fail(404, "Strecke nicht gefunden", "not_found");
  const existing = await db
    .prepare(
      `SELECT r.*, a.username, a.display_name FROM shared_routes r JOIN accounts a ON a.id = r.owner
       WHERE r.id = ?2 AND ${VISIBLE}`,
    )
    .bind(me.id, id)
    .first<RouteRow>();

  if (method === "GET") {
    if (!existing) return fail(404, "Strecke nicht gefunden", "not_found");
    return json(200, { route: view(existing, me, true) });
  }

  if (method === "PUT") {
    const body = await readBody(request);
    if (body instanceof Response) return body;
    const route = sanitizeSharedRoute(body);
    if (!route) return fail(400, "Die Strecke fehlt, ist kaputt oder zu groß.", "invalid_route");
    // Schon geteilt (auch von jemand anderem): dieselbe Strecke gibt es nur einmal.
    if (existing && existing.owner !== me.id) return json(200, { route: view(existing, me, false) });
    const taken = await db
      .prepare("SELECT 1 AS x FROM shared_routes WHERE id = ? AND owner != ?")
      .bind(id, me.id)
      .first();
    if (taken) return fail(409, "Diese Strecke hat schon jemand geteilt.", "taken");
    if (!existing) {
      const count = await db
        .prepare("SELECT COUNT(*) AS n FROM shared_routes WHERE owner = ?")
        .bind(me.id)
        .first<{ n: number }>();
      if ((count?.n ?? 0) >= MAX_ROUTES_PER_PERSON)
        return fail(
          429,
          `Du teilst schon ${MAX_ROUTES_PER_PERSON} Strecken. Lösche alte zuerst.`,
          "too_many_routes",
        );
    }
    const statements: SqlStatement[] = [];
    // Je Person und Rennen eine Strecke: die neue ersetzt die alte.
    if (route.course)
      statements.push(
        db
          .prepare("DELETE FROM shared_routes WHERE owner = ? AND course = ? AND id != ?")
          .bind(me.id, route.course, id),
      );
    statements.push(
      db
        .prepare(
          `INSERT INTO shared_routes (id, owner, course, title, route, length, gain, loop, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
           ON CONFLICT(id) DO UPDATE SET course = excluded.course, title = excluded.title, route = excluded.route,
             length = excluded.length, gain = excluded.gain, loop = excluded.loop`,
        )
        .bind(
          id,
          me.id,
          route.course,
          route.title,
          JSON.stringify({ polyline: route.polyline, elevations: route.elevations }),
          route.length,
          route.gain,
          route.loop ? 1 : 0,
          existing?.created_at ?? now,
        ),
    );
    await db.batch(statements);
    const saved = await db
      .prepare(
        `SELECT r.*, a.username, a.display_name FROM shared_routes r JOIN accounts a ON a.id = r.owner
         WHERE r.id = ?`,
      )
      .bind(id)
      .first<RouteRow>();
    if (!saved) return fail(500, "Die Strecke ließ sich nicht speichern.", "not_saved");
    return json(existing ? 200 : 201, { route: view(saved, me, false) });
  }

  if (method === "DELETE") {
    if (!existing) return fail(404, "Strecke nicht gefunden", "not_found");
    if (existing.owner !== me.id)
      return fail(403, "Nur wer die Strecke geteilt hat, kann sie entfernen.", "not_owner");
    await db.prepare("DELETE FROM shared_routes WHERE id = ? AND owner = ?").bind(id, me.id).run();
    return json(200, { ok: true });
  }

  return fail(405, "Methode nicht erlaubt", "method_not_allowed");
}
