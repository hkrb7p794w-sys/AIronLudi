/**
 * Freiwillige Nutzungsstatistik der Store-Ausgabe: hilft, die App zu verbessern, und liefert Gesamtzahlen.
 *
 * Anonym durch den Aufbau: Die App schickt höchstens einmal im Monat grobe Antworten („Altersgruppe 30 bis 39“), der Worker
 * erhöht damit nur Zähler. Es gibt keine Zeile je Person, keine Kennung, keine Uhrzeit und keine Netzadresse, und
 * Antworten lassen sich nicht miteinander verknüpfen. Ist ein Monat vorbei, löscht das tägliche Aufräumen ihn bei zu
 * wenigen Teilnehmenden ganz und sonst jede Antwort, die nur wenige gegeben haben ([statisticsCleanup]).
 *
 * POST /v1/statistics {answers: {frage: [antwort, …]}} – ohne Anmeldung, damit der Worker nicht weiß, wer antwortet
 * GET  /v1/statistics                                  – Summen je Monat (nur Konto des Betreibers)
 *
 * Fragen und Antworten stehen in `statistics-catalog.json`, gemeinsam mit `coach_core/src/app/usage_statistics.dart`.
 */
import { ensureSchema, type SqlDatabase, type SqlStatement } from "./db";
import CATALOG from "./statistics-catalog.json";
import { readLimited } from "./tasks-util";

/** So viele müssen in einem Monat mitgemacht haben, bevor er sichtbar wird und bleibt. */
export const MIN_PARTICIPANTS = 20;
/** Antworten, die seltener vorkommen, bleiben unsichtbar. */
export const MIN_ANSWERS = 5;
const TOTAL = "total";
/** Einzige Frage mit mehreren Antworten; sonst zählt die erste. */
const MULTIPLE = "sport";
const MAX_MONTHS = 24;

const QUESTIONS = new Map<string, Set<string>>(
  Object.entries(CATALOG).map(([question, answers]) => [question, new Set(answers)]),
);

export function monthOf(now: number): string {
  return new Date(now).toISOString().slice(0, 7);
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

const fail = (status: number, error: string, code: string) => json(status, { error, code });

/** Nur bekannte Fragen und Antworten, jede einmal; alles andere wird verworfen, nie gespeichert. */
export function knownAnswers(input: unknown): [question: string, answer: string][] {
  if (typeof input !== "object" || input === null || Array.isArray(input)) return [];
  const known: [string, string][] = [];
  for (const [question, allowed] of QUESTIONS) {
    const given = (input as Record<string, unknown>)[question];
    if (!Array.isArray(given)) continue;
    const valid = [...new Set(given)].filter((answer) => typeof answer === "string" && allowed.has(answer));
    for (const answer of question === MULTIPLE ? valid : valid.slice(0, 1)) known.push([question, answer]);
  }
  return known;
}

export async function submitStatistics(
  request: Request,
  db: SqlDatabase | undefined,
  now: number,
): Promise<Response> {
  if (!db) return fail(503, "Auf diesem Server nicht eingerichtet (D1 fehlt).", "unavailable");
  const raw = await readLimited(request, 4_000);
  if (raw === null) return fail(413, "Anfrage zu groß", "too_large");
  let answers: [string, string][];
  try {
    answers = knownAnswers((JSON.parse(raw) as { answers?: unknown } | null)?.answers);
  } catch {
    answers = [];
  }
  if (!answers.length) return fail(400, "Ungültige Anfrage", "bad_request");
  await ensureSchema(db);
  const rows = [[TOTAL, "all"], ...answers];
  await db
    .prepare(
      `INSERT INTO statistics (month, question, answer, count)
       VALUES ${rows.map((_, index) => `(?1, ?${2 * index + 2}, ?${2 * index + 3}, 1)`).join(", ")}
       ON CONFLICT (month, question, answer) DO UPDATE SET count = count + 1`,
    )
    .bind(monthOf(now), ...rows.flat())
    .run();
  return json(200, { ok: true });
}

export async function readStatistics(db: SqlDatabase | undefined, admin: boolean): Promise<Response> {
  if (!db) return fail(503, "Auf diesem Server nicht eingerichtet (D1 fehlt).", "unavailable");
  if (!admin) return fail(403, "Das darf nur der Betreiber.", "forbidden");
  await ensureSchema(db);
  const { results } = await db
    .prepare(
      `SELECT month, question, answer, count FROM statistics
       WHERE count >= ?1 AND month IN (
         SELECT month FROM statistics WHERE question = '${TOTAL}' AND count >= ?2 ORDER BY month DESC LIMIT ${MAX_MONTHS})
       ORDER BY month DESC, question, answer`,
    )
    .bind(MIN_ANSWERS, MIN_PARTICIPANTS)
    .all<{ month: string; question: string; answer: string; count: number }>();
  const months = new Map<
    string,
    { month: string; participants: number; answers: Record<string, Record<string, number>> }
  >();
  for (const { month, question, answer, count } of results) {
    const entry = months.get(month) ?? { month, participants: 0, answers: {} };
    months.set(month, entry);
    if (question === TOTAL) {
      entry.participants = count;
    } else {
      const answers = entry.answers[question] ?? {};
      entry.answers[question] = answers;
      answers[answer] = count;
    }
  }
  return json(200, { minParticipants: MIN_PARTICIPANTS, months: [...months.values()] });
}

/** Vergangene Monate: zu wenige Teilnehmende oder seltene Antworten endgültig löschen. */
export function statisticsCleanup(db: SqlDatabase, now: number): SqlStatement {
  return db
    .prepare(
      `DELETE FROM statistics WHERE month < ?1 AND (count < ?2 OR month NOT IN (
         SELECT month FROM statistics WHERE question = '${TOTAL}' AND count >= ?3))`,
    )
    .bind(monthOf(now), MIN_ANSWERS, MIN_PARTICIPANTS);
}
