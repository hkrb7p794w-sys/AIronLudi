/**
 * Harte KI-Grenzen für offene Konten (Anmeldung mit Apple oder Google, sso.ts). Dort kann sich jeder anmelden, deshalb
 * gilt das Gegenteil der weichen Grenze für Eingeladene (usage.ts): **Erst abbuchen, dann fragen**, und ohne
 * funktionierenden Zähler keine KI.
 *
 * - Je Person: Anfragen in der Minute und am Tag (UTC). Gezählt wird nach der Kennung des Anbieters, nicht nach dem
 *   Konto: Löschen und neu anlegen setzt das Limit nicht zurück.
 * - Alle offenen Konten zusammen: Obergrenze am Tag. Sie deckelt die Rechnung, auch bei vielen erfundenen Personen.
 * - Jede Buchung ist eine einzige SQL-Anweisung, gleichzeitige Anfragen können die Grenze nicht überschreiten.
 * - Scheitert die KI, bekommt die Person ihre Anfrage zurück. Die gemeinsame Obergrenze zählt sie trotzdem, denn auch
 *   eine unbrauchbare Antwort kostet.
 * - Gespeichert werden nur Zähler unter einem Hash der Kennung, höchstens zwei Tage.
 */
import { sha256Hex } from "./accounts";
import type { Principal } from "./auth";
import type { SqlDatabase } from "./db";
import type { Env } from "./types";
import { nextReset, usageDay } from "./usage";

export const DEFAULT_OPEN_DAILY_LIMIT = 20;
export const DEFAULT_OPEN_MINUTE_LIMIT = 10;
export const DEFAULT_OPEN_TOTAL_LIMIT = 500;
const KEEP_MS = 2 * 24 * 3600 * 1000;

/** Aufgaben mit bezahlter Websuche und die Prospekte dazu: nur für Eingeladene. */
const CLOSED_TASKS = new Set(["offer_search", "offer_scan"]);

export interface OpenLimits {
  minute: number;
  day: number;
  total: number;
}

/** `0` sperrt die KI für offene Konten; ein Tippfehler fällt auf den Standard zurück, nie auf „unbegrenzt“. */
export function openLimits(env: Env): OpenLimits {
  const read = (value: string | undefined, fallback: number) =>
    /^\d{1,9}$/.test(value?.trim() ?? "") ? Number(value) : fallback;
  return {
    minute: read(env.AI_OPEN_MINUTE_LIMIT, DEFAULT_OPEN_MINUTE_LIMIT),
    day: read(env.AI_OPEN_DAILY_LIMIT, DEFAULT_OPEN_DAILY_LIMIT),
    total: read(env.AI_OPEN_TOTAL_DAILY_LIMIT, DEFAULT_OPEN_TOTAL_LIMIT),
  };
}

/** Offenes Konto: angelegt über Apple oder Google. */
export function openIdentity(principal: Principal): string | null {
  return principal.kind === "account" ? (principal.identity ?? null) : null;
}

/** Bucht eine Anfrage ab; `false`, wenn [limit] schon erreicht ist (dann bleibt der Zähler unverändert). */
async function take(db: SqlDatabase, bucket: string, limit: number, now: number): Promise<boolean> {
  if (limit <= 0) return false;
  const result = await db
    .prepare(
      `INSERT INTO ai_quota (bucket, used, expires_at) VALUES (?, 1, ?)
       ON CONFLICT(bucket) DO UPDATE SET used = used + 1 WHERE used < ?`,
    )
    .bind(bucket, now + KEEP_MS, limit)
    .run();
  if (result.meta?.changes === undefined) throw new Error("Zähler ohne Rückmeldung");
  return result.meta.changes > 0;
}

async function giveBack(db: SqlDatabase, bucket: string): Promise<void> {
  await db.prepare("UPDATE ai_quota SET used = used - 1 WHERE bucket = ? AND used > 0").bind(bucket).run();
}

const dayBucket = async (identity: string, now: number) =>
  `day:${usageDay(now)}:${await sha256Hex(`quota:${identity}`)}`;

export type Reservation =
  | { ok: true; used: number; limit: number; refund: () => Promise<void> }
  | { ok: false; status: number; body: Record<string, unknown> };

const refused = (status: number, code: string, error: string, extra = {}): Reservation => ({
  ok: false,
  status,
  body: { error, code, ...extra },
});

/** Heute verbrauchte Anfragen eines offenen Kontos. */
export async function openUsed(db: SqlDatabase, identity: string, now: number): Promise<number> {
  const row = await db
    .prepare("SELECT used FROM ai_quota WHERE bucket = ?")
    .bind(await dayBucket(identity, now))
    .first<{ used: number }>();
  return row?.used ?? 0;
}

/** Vor jeder KI-Anfrage eines offenen Kontos. Wirft bei Ausfall der Datenbank; dann läuft keine KI. */
export async function reserveOpen(
  env: Env,
  db: SqlDatabase,
  identity: string,
  task: string,
  now: number,
): Promise<Reservation> {
  if (CLOSED_TASKS.has(task))
    return refused(403, "task_unavailable", "Diese Funktion gibt es mit deinem Konto nicht.");
  const limits = openLimits(env);
  const resetsAt = nextReset(now);
  const day = await dayBucket(identity, now);
  const minute = `minute:${Math.floor(now / 60_000)}:${day}`;

  await db.prepare("DELETE FROM ai_quota WHERE expires_at < ?").bind(now).run();
  if (!(await take(db, minute, limits.minute, now)))
    return refused(429, "rate_limited", "Das waren viele Anfragen auf einmal. Bitte warte eine Minute.", {
      retryAfterSeconds: 60 - Math.floor((now % 60_000) / 1000),
    });
  if (!(await take(db, day, limits.day, now)))
    return refused(
      429,
      "quota_exceeded",
      `Dein KI-Tageslimit (${limits.day} Anfragen) ist erreicht. Morgen geht es weiter.`,
      { used: limits.day, limit: limits.day, resetsAt },
    );
  if (!(await take(db, `total:${usageDay(now)}`, limits.total, now))) {
    await giveBack(db, day);
    return refused(429, "total_exceeded", "Die KI ist heute ausgelastet. Morgen geht es weiter.", {
      resetsAt,
    });
  }
  return {
    ok: true,
    used: await openUsed(db, identity, now),
    limit: limits.day,
    refund: () => giveBack(db, day),
  };
}
