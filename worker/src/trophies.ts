/**
 * Trophäen unter Freunden (nur mit Konto, eingehängt in game.ts). Welche Trophäe erreicht ist, rechnet die App
 * (coach_core `TrophyProgress`); hier liegen nur Kennung und Tag. Sichtbar für die Person selbst und ihre Freunde.
 *
 * PUT    /v1/game/trophies {items: {<Kennung>: yyyy-MM-dd}} – ergänzt den eigenen Stand, Antwort: der ganze Stand
 * GET    /v1/game/trophies                                    – du und deine Freunde, soweit sie ihre zeigen
 * DELETE /v1/game/trophies                                    – eigene nicht mehr zeigen
 */
import type { SqlDatabase } from "./db";
import { friendIdsSql, type Me } from "./social";
import { readLimited } from "./tasks-util";

export const MAX_TROPHIES = 300;
const ID = /^[a-z]+(?:\.[a-z0-9_]+){1,3}$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;

type Items = Record<string, string>;

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

function fail(status: number, error: string, code: string): Response {
  return json(status, { error, code });
}

function parse(raw: string | undefined): Items {
  try {
    const value: unknown = JSON.parse(raw ?? "{}");
    return typeof value === "object" && value !== null && !Array.isArray(value) ? (value as Items) : {};
  } catch {
    return {};
  }
}

/** Nur gültige Kennungen mit einem Tag, der nicht in der Zukunft liegt (ein Tag Spielraum für Zeitzonen). */
export function sanitizeTrophies(value: unknown, now: number): Items | null {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return null;
  const latest = new Date(now + 24 * 3600 * 1000).toISOString().slice(0, 10);
  const items: Items = {};
  for (const [id, day] of Object.entries(value).slice(0, MAX_TROPHIES)) {
    if (id.length > 40 || !ID.test(id) || typeof day !== "string" || !DAY.test(day)) continue;
    if (Number.isNaN(Date.parse(`${day}T00:00:00Z`)) || day > latest) continue;
    items[id] = day;
  }
  return items;
}

export async function handleTrophies(
  request: Request,
  db: SqlDatabase,
  me: Me,
  now: number,
): Promise<Response> {
  if (request.method === "GET") {
    const { results } = await db
      .prepare(
        `SELECT a.id, a.username, a.display_name, t.items FROM trophies t JOIN accounts a ON a.id = t.account_id
         WHERE a.id = ?1 OR a.id IN (${friendIdsSql("?1")}) ORDER BY a.username`,
      )
      .bind(me.id)
      .all<{ id: string; username: string; display_name: string; items: string }>();
    return json(200, {
      people: results.map((row) => ({
        username: row.username,
        displayName: row.display_name,
        me: row.id === me.id,
        items: parse(row.items),
      })),
    });
  }

  if (request.method === "PUT") {
    const raw = await readLimited(request, 32_768);
    if (raw === null) return fail(413, "Anfrage zu groß", "too_large");
    const items = sanitizeTrophies(parse(raw).items, now);
    if (!items) return fail(400, "Ungültige Werte.", "invalid_trophies");
    const row = await db
      .prepare("SELECT items FROM trophies WHERE account_id = ?")
      .bind(me.id)
      .first<{ items: string }>();
    const merged = parse(row?.items);
    for (const [id, day] of Object.entries(items)) {
      const known = merged[id];
      if (known ? day < known : Object.keys(merged).length < MAX_TROPHIES) merged[id] = day;
    }
    await db
      .prepare(
        `INSERT INTO trophies (account_id, items, updated_at) VALUES (?, ?, ?)
         ON CONFLICT (account_id) DO UPDATE SET items = excluded.items, updated_at = excluded.updated_at`,
      )
      .bind(me.id, JSON.stringify(merged), now)
      .run();
    return json(200, { items: merged });
  }

  if (request.method === "DELETE") {
    await db.prepare("DELETE FROM trophies WHERE account_id = ?").bind(me.id).run();
    return json(200, { ok: true });
  }

  return fail(404, "Nicht gefunden", "not_found");
}
