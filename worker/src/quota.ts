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
 * - Mit eingerichtetem Abo (purchases.ts) gilt zusätzlich der Tarif: kostenlos drei Mahlzeiten je Woche und ein
 *   Trainingsplan, im Abo alles, Trainingspläne zwei je Monat. Die Zahlen stehen auch in `AppAccess` der App.
 * - Gespeichert werden nur Zähler unter einem Hash der Kennung, höchstens so lange, wie ihr Zeitraum zählt.
 */
import { sha256Hex } from "./accounts";
import type { Principal } from "./auth";
import type { SqlDatabase } from "./db";
import type { Plan } from "./purchases";
import type { Env } from "./types";
import { nextReset, usageDay } from "./usage";

export const DEFAULT_OPEN_DAILY_LIMIT = 20;
export const DEFAULT_OPEN_MINUTE_LIMIT = 10;
export const DEFAULT_OPEN_TOTAL_LIMIT = 500;
const DAY_MS = 24 * 3600 * 1000;
const KEEP_MS = 2 * DAY_MS;

export const FREE_MEALS_PER_WEEK = 3;
/** Berichtigen gehört zur Mahlzeit und verbraucht deshalb keine davon. */
export const FREE_AMENDS_PER_WEEK = 6;
export const FREE_GYM_PLANS = 1;
export const PLUS_GYM_PLANS_PER_MONTH = 2;

/** Erfassen einer Mahlzeit; alle teilen sich die kostenlosen Anfragen der Woche. */
const MEAL_TASKS = new Set(["meal_analyze", "meal_leftovers", "nutrition_label"]);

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
async function take(
  db: SqlDatabase,
  bucket: string,
  limit: number,
  now: number,
  keep = KEEP_MS,
): Promise<boolean> {
  if (limit <= 0) return false;
  const result = await db
    .prepare(
      `INSERT INTO ai_quota (bucket, used, expires_at) VALUES (?, 1, ?)
       ON CONFLICT(bucket) DO UPDATE SET used = used + 1 WHERE used < ?`,
    )
    .bind(bucket, now + keep, limit)
    .run();
  if (result.meta?.changes === undefined) throw new Error("Zähler ohne Rückmeldung");
  return result.meta.changes > 0;
}

export const takeDaily = (db: SqlDatabase, name: string, limit: number, now: number) =>
  take(db, `${name}:${usageDay(now)}`, limit, now);

export async function dailyExhausted(
  db: SqlDatabase,
  name: string,
  limit: number,
  now: number,
): Promise<boolean> {
  if (limit <= 0) return true;
  const row = await db
    .prepare("SELECT used FROM ai_quota WHERE bucket = ?")
    .bind(`${name}:${usageDay(now)}`)
    .first<{ used: number }>();
  return (row?.used ?? 0) >= limit;
}

async function dailySalt(db: SqlDatabase, day: string): Promise<string> {
  const read = () =>
    db.prepare("SELECT salt FROM daily_salts WHERE day = ?").bind(day).first<{ salt: string }>();
  const known = await read();
  if (known) return known.salt;
  const fresh = [...crypto.getRandomValues(new Uint8Array(32))].map((byte) => byte.toString(16)).join("-");
  await db.prepare("INSERT OR IGNORE INTO daily_salts (day, salt) VALUES (?, ?)").bind(day, fresh).run();
  const row = await read();
  if (!row) throw new Error("Kein Tagessalz");
  return row.salt;
}

export async function takeDailyOfNetwork(
  db: SqlDatabase,
  name: string,
  network: string,
  limit: number,
  now: number,
): Promise<boolean> {
  const day = usageDay(now);
  const hash = await sha256Hex(`${await dailySalt(db, day)}:${network}`);
  return take(db, `${name}:${day}:${hash}`, limit, now, DAY_MS);
}

async function giveBack(db: SqlDatabase, bucket: string): Promise<void> {
  await db.prepare("UPDATE ai_quota SET used = used - 1 WHERE bucket = ? AND used > 0").bind(bucket).run();
}

const dayBucket = async (identity: string, now: number) =>
  `day:${usageDay(now)}:${await sha256Hex(`quota:${identity}`)}`;

interface TaskLimit {
  period: string;
  limit: number;
  keep: number;
  code: "plus_required" | "quota_exceeded";
  error: string;
}

/** Montag der Woche (UTC), zu der [now] gehört. */
const weekStart = (now: number) => {
  const day = Math.floor(now / DAY_MS);
  return day - ((day + 3) % 7);
};

/** Zusätzliche Grenze einer Aufgabe im Tarif; `limit: 0` heißt: nur im Abo. */
function taskLimit(plan: Plan, task: string, now: number): TaskLimit | null {
  if (plan === "plus") {
    if (task !== "gym_plan") return null;
    return {
      period: `plan:${usageDay(now).slice(0, 7)}`,
      limit: PLUS_GYM_PLANS_PER_MONTH,
      keep: 32 * DAY_MS,
      code: "quota_exceeded",
      error: `Diesen Monat hast du schon ${PLUS_GYM_PLANS_PER_MONTH} Trainingspläne erstellt. Im nächsten geht es weiter.`,
    };
  }
  if (task === "ping") return null;
  if (task === "gym_plan")
    return {
      period: "plan:free",
      limit: FREE_GYM_PLANS,
      keep: 400 * DAY_MS,
      code: "plus_required",
      error: "Dein kostenloser KI-Trainingsplan ist schon erstellt. Weitere gibt es im Abo.",
    };
  if (task === "meal_amend")
    return {
      period: `amends:${weekStart(now)}`,
      limit: FREE_AMENDS_PER_WEEK,
      keep: 8 * DAY_MS,
      code: "plus_required",
      error: "Weitere Berichtigungen per KI gibt es diese Woche nur im Abo. Von Hand geht es immer.",
    };
  if (MEAL_TASKS.has(task))
    return {
      period: `meals:${weekStart(now)}`,
      limit: FREE_MEALS_PER_WEEK,
      keep: 8 * DAY_MS,
      code: "plus_required",
      error: `Deine ${FREE_MEALS_PER_WEEK} kostenlosen KI-Mahlzeiten für diese Woche sind verbraucht. Mehr gibt es im Abo. Suchen und Scannen geht immer.`,
    };
  return { period: "", limit: 0, keep: 0, code: "plus_required", error: "Diese KI-Funktion gehört zum Abo." };
}

/** Höchstens so oft am Tag lässt sich ein Kauf vorlegen; schützt die Zugänge zu den Stores. */
export const takePurchaseCheck = (db: SqlDatabase, accountId: string, now: number) =>
  take(db, `purchase:${usageDay(now)}:${accountId}`, 20, now);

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
  plan: Plan = "plus",
): Promise<Reservation> {
  if (CLOSED_TASKS.has(task))
    return refused(403, "task_unavailable", "Diese Funktion gibt es mit deinem Konto nicht.");
  const extra = taskLimit(plan, task, now);
  if (extra?.limit === 0) return refused(403, extra.code, extra.error);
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
  const own = extra ? `${extra.period}:${await sha256Hex(`quota:${identity}`)}` : null;
  if (extra && own && !(await take(db, own, extra.limit, now, extra.keep))) {
    await giveBack(db, day);
    return refused(extra.code === "plus_required" ? 403 : 429, extra.code, extra.error, {
      limit: extra.limit,
    });
  }
  const refund = async () => {
    await giveBack(db, day);
    if (own) await giveBack(db, own);
  };
  if (!(await take(db, `total:${usageDay(now)}`, limits.total, now))) {
    await refund();
    return refused(429, "total_exceeded", "Die KI ist heute ausgelastet. Morgen geht es weiter.", {
      resetsAt,
    });
  }
  return {
    ok: true,
    used: await openUsed(db, identity, now),
    limit: limits.day,
    refund,
  };
}
