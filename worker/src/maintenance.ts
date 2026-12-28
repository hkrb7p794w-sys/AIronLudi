/**
 * Tägliches Aufräumen (Cron in `wrangler.jsonc`): Abgelaufenes verschwindet auch dann, wenn die Person nicht mehr
 * wiederkommt, und nach dem Löschen eines Kontos bleibt nichts zurück (z. B. durch eine Anfrage, die gleichzeitig lief).
 *
 * Ohne `ensureSchema`: D1 erlaubt im kostenlosen Tarif nur 50 Abfragen je Aufruf. Fehlt nach einem Update noch eine
 * Tabelle, scheitert dieser Lauf, und der nächste holt es nach.
 */
import { SESSION_TTL_MS } from "./accounts";
import type { SqlDatabase } from "./db";
import { REPORT_KEEP_MS } from "./reports";
import { POST_TTL_MS } from "./social";
import { statisticsCleanup } from "./statistics";
import { usageDay } from "./usage";

const DAY_MS = 24 * 3600 * 1000;
const SCORE_KEEP_MS = 84 * DAY_MS;
const CHALLENGE_KEEP_MS = 180 * DAY_MS;

/** Tabellen mit Zeilen je Konto und die Spalte mit dessen Kennung. */
export const ACCOUNT_TABLES: [table: string, column: string][] = [
  ["sessions", "account_id"],
  ["suspensions", "account_id"],
  ["identities", "account_id"],
  ["purchases", "account_id"],
  ["friendships", "a"],
  ["friendships", "b"],
  ["blocks", "blocker"],
  ["blocks", "blocked"],
  ["posts", "author"],
  ["reactions", "account_id"],
  ["comments", "author"],
  ["scores", "account_id"],
  ["trophies", "account_id"],
  ["challenges", "creator"],
  ["challenge_members", "account_id"],
  ["squads", "host"],
  ["squad_members", "account_id"],
  ["shared_routes", "owner"],
  ["shared_workouts", "owner"],
  ["reports", "reporter"],
  ["reports", "author"],
];

/** Zeilen, die an einer anderen Zeile hängen: ohne sie sind sie verwaist. */
const CHILD_TABLES: [table: string, column: string, parent: string][] = [
  ["post_details", "post_id", "posts"],
  ["reactions", "post_id", "posts"],
  ["comments", "post_id", "posts"],
  ["challenge_members", "challenge_id", "challenges"],
  ["squad_members", "squad_id", "squads"],
  ["squad_events", "squad_id", "squads"],
];

export async function cleanUp(db: SqlDatabase, now: number): Promise<void> {
  const remove = (sql: string, ...values: unknown[]) => {
    const statement = db.prepare(`DELETE FROM ${sql}`);
    return values.length ? statement.bind(...values) : statement;
  };
  await db.batch([
    remove("sessions WHERE last_used < ?", now - SESSION_TTL_MS),
    remove("invites WHERE used_by IS NULL AND expires_at < ?", now),
    remove("watch_codes WHERE expires_at < ?", now),
    remove("owned_keys WHERE expires_at < ?", now),
    remove("ai_quota WHERE expires_at < ?", now),
    remove("daily_salts WHERE day < ?", usageDay(now)),
    remove("posts WHERE created_at < ?", now - POST_TTL_MS),
    remove("squads WHERE expires_at < ?", now),
    remove("scores WHERE updated_at < ?", now - SCORE_KEEP_MS),
    remove("challenges WHERE created_at < ?", now - CHALLENGE_KEEP_MS),
    remove("reports WHERE handled_at > 0 AND handled_at < ?", now - REPORT_KEEP_MS),
    statisticsCleanup(db, now),
    ...ACCOUNT_TABLES.map(([table, column]) =>
      remove(`${table} WHERE ${column} NOT IN (SELECT id FROM accounts)`),
    ),
    ...CHILD_TABLES.map(([table, column, parent]) =>
      remove(`${table} WHERE ${column} NOT IN (SELECT id FROM ${parent})`),
    ),
  ]);
}
