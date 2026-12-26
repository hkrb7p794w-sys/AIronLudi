/**
 * Inhalte anderer melden (Apple-Richtlinie 1.2, Nutzungsinhalte in Google Play): Beitrag, Kommentar, geteilte Strecke,
 * offenes Event oder Person. Wer meldet, sieht den Inhalt danach nicht mehr; die gemeldete Person erfährt nichts.
 * Der Betreiber (Konto mit `is_admin`) entscheidet: entfernen oder behalten.
 *
 * Gespeichert wird ein kurzer Auszug, damit eine Meldung auch nach dem Löschen des Inhalts prüfbar bleibt. Erledigte
 * Meldungen verfallen nach 90 Tagen, alle beim Löschen eines beteiligten Kontos.
 *
 * POST /v1/reports {kind, id, reason}   – melden (höchstens 30 am Tag); `id`: Beitrag, Kommentar, Strecke, Code des
 *                                         Events oder Benutzername
 * GET  /v1/reports                      – offene Meldungen (nur Betreiber)
 * POST /v1/reports/resolve {kind, id, remove, suspend} – erledigen, mit `remove` den Inhalt entfernen, mit `suspend`
 *                                         das Konto sperren (nur Betreiber). Aufheben: `docs/betrieb.md`.
 */
import { ensureSchema, type SqlDatabase, type SqlStatement } from "./db";
import type { Me } from "./social";
import { readLimited } from "./tasks-util";

export const REPORT_REASONS = ["spam", "insult", "harmful", "privacy", "other"] as const;
export const MAX_REPORTS_PER_DAY = 30;
const DAY_MS = 24 * 3600 * 1000;
export const REPORT_KEEP_MS = 90 * DAY_MS;
const MAX_LISTED = 100;
const MAX_EXCERPT = 300;

export const REPORT_CLEANUP: ((db: SqlDatabase, id: string) => SqlStatement)[] = [
  (db, id) => db.prepare("DELETE FROM reports WHERE reporter = ?1 OR author = ?1").bind(id),
  (db, id) => db.prepare("DELETE FROM suspensions WHERE account_id = ?").bind(id),
];

interface Found {
  item: string;
  author: string;
  excerpt: string;
}

/** Bei einer Sperre (in beide Richtungen) unsichtbar. */
const NOT_BLOCKED = `NOT IN (SELECT blocked FROM blocks WHERE blocker = ?2 UNION SELECT blocker FROM blocks WHERE blocked = ?2)`;
/** Beiträge und Kommentare sieht nur, wer mit der Verfasserin oder dem Verfasser des Beitrags befreundet ist. */
const POST_AUTHOR_VISIBLE = `(p.author = ?2 OR EXISTS (SELECT 1 FROM friendships f WHERE f.status = 'accepted'
  AND ((f.a = ?2 AND f.b = p.author) OR (f.b = ?2 AND f.a = p.author))))`;

/** Nur was die Person selbst sehen kann, lässt sich melden. */
const LOOKUPS: Record<string, string> = {
  post: `SELECT p.id AS item, p.author, p.payload AS excerpt FROM posts p WHERE p.id = ?1 AND ${POST_AUTHOR_VISIBLE}`,
  comment: `SELECT c.id AS item, c.author, c.text AS excerpt FROM comments c JOIN posts p ON p.id = c.post_id
    WHERE c.id = ?1 AND ${POST_AUTHOR_VISIBLE}`,
  route: `SELECT id AS item, owner AS author, title AS excerpt FROM shared_routes WHERE id = ?1 AND owner ${NOT_BLOCKED}`,
  event: `SELECT s.id AS item, s.host AS author, s.title AS excerpt FROM squads s JOIN squad_events e ON e.squad_id = s.id
    WHERE s.code = ?1 AND e.public = 1 AND s.host ${NOT_BLOCKED}`,
  person: `SELECT id AS item, id AS author, display_name AS excerpt FROM accounts WHERE username = ?1 AND ?2 = ?2`,
};

/** Text eines Beitrags: Titel und Notiz, ohne Werte. */
function postExcerpt(payload: string): string {
  try {
    const parsed = JSON.parse(payload) as { title?: unknown; note?: unknown; meal?: { title?: unknown } };
    return [parsed.title, parsed.meal?.title, parsed.note]
      .filter((part) => typeof part === "string")
      .join(" – ");
  } catch {
    return "";
  }
}

function removal(db: SqlDatabase, kind: string, item: string): SqlStatement[] {
  const run = (sql: string) => db.prepare(sql).bind(item);
  switch (kind) {
    case "post":
      return [
        run("DELETE FROM reactions WHERE post_id = ?"),
        run("DELETE FROM comments WHERE post_id = ?"),
        run("DELETE FROM post_details WHERE post_id = ?"),
        run("DELETE FROM posts WHERE id = ?"),
      ];
    case "comment":
      return [run("DELETE FROM comments WHERE id = ?")];
    case "route":
      return [run("DELETE FROM shared_routes WHERE id = ?")];
    case "event":
      return [run("UPDATE squads SET ended = 1 WHERE id = ?")];
    default:
      // Das Konto bleibt, nur der frei gewählte Name geht.
      return [run("UPDATE accounts SET display_name = username WHERE id = ?")];
  }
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

export async function handleReports(
  request: Request,
  db: SqlDatabase | undefined,
  me: (Me & { admin: boolean }) | null,
  now: number,
): Promise<Response | null> {
  const { pathname } = new URL(request.url);
  if (pathname !== "/v1/reports" && pathname !== "/v1/reports/resolve") return null;
  if (!db)
    return fail(503, "Melden ist auf diesem Server nicht eingerichtet (D1 fehlt).", "reports_unavailable");
  if (!me) return fail(401, "Zum Melden brauchst du ein Konto. Bitte anmelden.", "account_required");
  await ensureSchema(db);
  const resolving = pathname.endsWith("/resolve");
  if ((resolving || request.method === "GET") && !me.admin)
    return fail(403, "Das darf nur der Betreiber.", "forbidden");

  if (!resolving && request.method === "GET") {
    const { results } = await db
      .prepare(
        `SELECT r.kind, r.item, MAX(r.excerpt) AS excerpt, COUNT(*) AS n, MIN(r.created_at) AS first,
                GROUP_CONCAT(DISTINCT r.reason) AS reasons, a.username, a.display_name
         FROM reports r JOIN accounts a ON a.id = r.author
         WHERE r.handled_at = 0 GROUP BY r.kind, r.item ORDER BY first LIMIT ${MAX_LISTED}`,
      )
      .all<{
        kind: string;
        item: string;
        excerpt: string;
        n: number;
        first: number;
        reasons: string;
        username: string;
        display_name: string;
      }>();
    return json(200, {
      reports: results.map((row) => ({
        kind: row.kind,
        id: row.item,
        excerpt: row.excerpt,
        count: row.n,
        reasons: row.reasons.split(","),
        createdAt: new Date(row.first).toISOString(),
        author: { username: row.username, displayName: row.display_name },
      })),
    });
  }
  if (request.method !== "POST") return fail(405, "Methode nicht erlaubt", "method_not_allowed");

  const raw = await readLimited(request, 2_000);
  if (raw === null) return fail(413, "Anfrage zu groß", "too_large");
  let body: { kind?: unknown; id?: unknown; reason?: unknown; remove?: unknown; suspend?: unknown } | null;
  try {
    body = JSON.parse(raw);
  } catch {
    return fail(400, "Ungültiges JSON", "invalid_json");
  }
  const kind = typeof body?.kind === "string" ? body.kind : "";
  const id = typeof body?.id === "string" ? body.id.slice(0, 80) : "";
  if (!Object.hasOwn(LOOKUPS, kind) || !id) return fail(400, "Unbekannter Inhalt.", "invalid_report");

  if (resolving) {
    const open = await db
      .prepare(
        `SELECT r.author, a.is_admin FROM reports r JOIN accounts a ON a.id = r.author
         WHERE r.kind = ? AND r.item = ? AND r.handled_at = 0 LIMIT 1`,
      )
      .bind(kind, id)
      .first<{ author: string; is_admin: number }>();
    if (!open) return fail(404, "Diese Meldung ist schon erledigt.", "not_found");
    const suspend = body?.suspend === true;
    if (suspend && open.is_admin === 1)
      return fail(400, "Das Konto des Betreibers lässt sich nicht sperren.", "invalid_report");
    await db.batch([
      ...(body?.remove === true ? removal(db, kind, id) : []),
      ...(suspend
        ? [
            db
              .prepare("INSERT OR IGNORE INTO suspensions (account_id, created_at) VALUES (?, ?)")
              .bind(open.author, now),
            db.prepare("DELETE FROM sessions WHERE account_id = ?").bind(open.author),
          ]
        : []),
      db.prepare("UPDATE reports SET handled_at = ? WHERE kind = ? AND item = ?").bind(now, kind, id),
    ]);
    return json(200, { ok: true });
  }

  const reason = (REPORT_REASONS as readonly unknown[]).includes(body?.reason)
    ? (body?.reason as string)
    : "other";
  const today = await db
    .prepare("SELECT COUNT(*) AS n FROM reports WHERE reporter = ? AND created_at > ?")
    .bind(me.id, now - DAY_MS)
    .first<{ n: number }>();
  if ((today?.n ?? 0) >= MAX_REPORTS_PER_DAY)
    return fail(429, `Höchstens ${MAX_REPORTS_PER_DAY} Meldungen am Tag.`, "too_many_reports");
  const found = await db
    .prepare(LOOKUPS[kind] as string)
    .bind(id, me.id)
    .first<Found>();
  if (!found || found.author === me.id) return fail(404, "Der Inhalt ist nicht mehr da.", "not_found");
  const excerpt = (kind === "post" ? postExcerpt(found.excerpt) : found.excerpt).slice(0, MAX_EXCERPT);
  await db.batch([
    db.prepare("DELETE FROM reports WHERE handled_at > 0 AND handled_at < ?").bind(now - REPORT_KEEP_MS),
    db
      .prepare(
        `INSERT INTO reports (reporter, kind, item, author, reason, excerpt, created_at, handled_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, 0)
         ON CONFLICT (reporter, kind, item) DO UPDATE SET reason = excluded.reason, excerpt = excluded.excerpt,
           created_at = excluded.created_at, handled_at = 0`,
      )
      .bind(me.id, kind, found.item, found.author, reason, excerpt, now),
  ]);
  return json(201, { ok: true });
}
