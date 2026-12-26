import { describe, expect, it } from "vitest";
import { handle } from "../src/index";
import { cleanUp } from "../src/maintenance";
import { knownAnswers, MIN_PARTICIPANTS } from "../src/statistics";
import CATALOG from "../src/statistics-catalog.json";
import type { Env } from "../src/types";
import { env, fakeDeps } from "./helpers";
import { memoryDatabase } from "./sqlite";

function setup() {
  const db = memoryDatabase();
  const withDb = { ...env, DB: db as unknown as D1Database } as Env;
  let clock = Date.UTC(2027, 2, 10, 12);
  const call = async (path: string, body?: unknown, token = "") => {
    const response = await handle(
      new Request(`https://coach-ai.example.workers.dev${path}`, {
        method: body === undefined ? "GET" : "POST",
        headers: {
          "content-type": "application/json",
          ...(token ? { authorization: `Bearer ${token}` } : {}),
        },
        body: body === undefined ? undefined : typeof body === "string" ? body : JSON.stringify(body),
      }),
      withDb,
      fakeDeps([], clock),
    );
    // biome-ignore lint/suspicious/noExplicitAny: Testhilfe
    return { status: response.status, body: (await response.json()) as any };
  };
  const send = (answers: unknown) => call("/v1/statistics", { answers });
  const operator = async () => {
    const invite = await call("/v1/account/invites", {}, "app-token-123");
    const created = await call("/v1/account/register", {
      username: "chef",
      displayName: "Chef",
      password: "Sommer-Lauf-2026",
      invite: invite.body.code,
    });
    const token = created.body.token as string;
    expect((await call("/v1/statistics", undefined, token)).status).toBe(403);
    await db.prepare("UPDATE accounts SET is_admin = 1").run();
    return token;
  };
  return {
    db,
    call,
    send,
    operator,
    now: () => clock,
    advance: (days: number) => {
      clock += days * 24 * 3600 * 1000;
    },
  };
}

describe("Freiwillige Statistik", () => {
  it("zählt nur bekannte Antworten, ohne Anmeldung und ohne Zeile je Person", async () => {
    const { db, send, call } = setup();
    expect(
      (await send({ sport: ["run", "bike", "run", "Curling"], age: ["30-39"], name: ["Anna"] })).status,
    ).toBe(200);
    expect((await send({ sport: ["run"] })).status).toBe(200);
    const { results } = await db.prepare("SELECT * FROM statistics ORDER BY question, answer").all();
    expect(results).toEqual([
      { month: "2027-03", question: "age", answer: "30-39", count: 1 },
      { month: "2027-03", question: "sport", answer: "bike", count: 1 },
      { month: "2027-03", question: "sport", answer: "run", count: 2 },
      { month: "2027-03", question: "total", answer: "all", count: 2 },
    ]);
    for (const bad of ["kaputt", "null", { answers: [] }, { answers: { name: ["Anna"] } }]) {
      expect((await call("/v1/statistics", bad)).status).toBe(400);
    }
    expect((await call("/v1/statistics", { answers: { x: "y".repeat(5000) } })).status).toBe(413);
  });

  it("je Frage eine Antwort, nur Sportarten mehrere; alles zusammen passt in eine Abfrage", async () => {
    const { send } = setup();
    const known = knownAnswers(CATALOG);
    expect(known).toHaveLength(Object.keys(CATALOG).length - 1 + CATALOG.sport.length);
    // D1 erlaubt 100 Werte je Abfrage: Monat, dazu zwei je Zeile samt Summe.
    expect(known.length * 2 + 3).toBeLessThanOrEqual(100);
    expect((await send(CATALOG)).status).toBe(200);
  });

  it("zeigt Summen nur dem Betreiber, erst ab genug Teilnehmenden und ohne seltene Antworten", async () => {
    const { send, call, operator } = setup();
    const token = await operator();
    expect((await call("/v1/statistics")).status).toBe(401);
    expect((await call("/v1/statistics", undefined, "app-token-123")).status).toBe(403);
    for (let index = 1; index < MIN_PARTICIPANTS; index++)
      await send({ sport: index < 5 ? ["run", "swim"] : ["run"] });
    expect((await call("/v1/statistics", undefined, token)).body.months).toEqual([]);
    await send({ sport: ["run"] });
    expect((await call("/v1/statistics", undefined, token)).body).toEqual({
      minParticipants: 20,
      months: [{ month: "2027-03", participants: 20, answers: { sport: { run: 20 } } }],
    });
  });

  it("löscht nach Monatsende kleine Monate ganz und sonst seltene Antworten", async () => {
    const { db, send, advance, now } = setup();
    const rows = async () =>
      (await db.prepare("SELECT month, answer, count FROM statistics ORDER BY month, answer").all()).results;
    await send({ age: ["60+"] });
    await cleanUp(db, now());
    expect(await rows()).toHaveLength(2);
    advance(31);
    for (let index = 0; index < 20; index++) await send({ age: [index === 0 ? "60+" : "30-39"] });
    await cleanUp(db, now());
    expect(await rows()).toEqual([
      { month: "2027-04", answer: "30-39", count: 19 },
      { month: "2027-04", answer: "60+", count: 1 },
      { month: "2027-04", answer: "all", count: 20 },
    ]);
    advance(31);
    await cleanUp(db, now());
    expect(await rows()).toEqual([
      { month: "2027-04", answer: "30-39", count: 19 },
      { month: "2027-04", answer: "all", count: 20 },
    ]);
  });

  it("speichert in der Tabelle nichts, was zu einer Person führt", async () => {
    const { db, send } = setup();
    await send({ age: ["60+"] });
    const row = (await db.prepare("SELECT * FROM statistics").all()).results[0] as object;
    expect(Object.keys(row).sort()).toEqual(["answer", "count", "month", "question"]);
  });
});
