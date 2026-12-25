import { describe, expect, it } from "vitest";
import { sha256Hex } from "../src/accounts";
import { ensureSchema } from "../src/db";
import { handle } from "../src/index";
import { openLimits, reserveOpen } from "../src/quota";
import type { Env } from "../src/types";
import { env, fakeDeps, geminiText } from "./helpers";
import { memoryDatabase } from "./sqlite";

const NOW = Date.UTC(2026, 11, 25, 12);
const DAY = 24 * 3600 * 1000;
const GEMINI = "generativelanguage.googleapis.com";

async function setup(vars: Partial<Env> = {}) {
  const db = memoryDatabase();
  await ensureSchema(db);
  let clock = NOW;
  let working = true;
  let aiCalls = 0;
  const hosts = new Set<string>();
  const token = (name: string) => `s1.${name.padEnd(43, "x")}`;
  /** Angemeldetes Konto; mit Kennung offen, ohne Kennung eingeladen. */
  const account = async (name: string, subject: string | null) => {
    db.raw
      .prepare(
        "INSERT INTO accounts (id, username, display_name, pw_hash, recovery_hash, created_at) VALUES (?,?,?,?,?,?)",
      )
      .run(name, name, name, "none", "none", clock);
    if (subject) db.raw.prepare("INSERT INTO identities VALUES ('apple', ?, ?, ?)").run(subject, name, clock);
    db.raw
      .prepare("INSERT INTO sessions VALUES (?, ?, 'Test', ?, ?)")
      .run(await sha256Hex(token(name)), name, clock, clock);
    return token(name);
  };
  const call = async (path: string, bearer: string, body?: unknown) => {
    const deps = {
      ...fakeDeps([]),
      now: () => clock,
      fetch: (async (url: string | URL | Request) => {
        aiCalls += 1;
        hosts.add(new URL(url instanceof Request ? url.url : url).host);
        return working ? geminiText('{"punkte": ["Locker bleiben."]}') : new Response("{}", { status: 500 });
      }) as unknown as typeof fetch,
    };
    const response = await handle(
      new Request(`https://coach-ai.example.workers.dev${path}`, {
        method: body === undefined ? "GET" : "POST",
        headers: { authorization: `Bearer ${bearer}`, "content-type": "application/json" },
        body: body === undefined ? undefined : JSON.stringify(body),
      }),
      {
        ...env,
        AI_OPEN_MINUTE_LIMIT: "1000",
        AI_PAID_PROVIDERS: "gemini",
        ...vars,
        DB: db as unknown as D1Database,
      } as Env,
      deps,
    );
    // biome-ignore lint/suspicious/noExplicitAny: Testhilfe
    return { status: response.status, body: (await response.json()) as any };
  };
  return {
    db,
    account,
    call,
    ask: (bearer: string, task = "daily_note") => call("/v1/ai/generate", bearer, { task }),
    advance: (ms: number) => {
      clock += ms;
    },
    setWorking: (value: boolean) => {
      working = value;
    },
    aiCalls: () => aiCalls,
    hosts: () => [...hosts],
  };
}

describe("KI-Grenzen offener Konten", () => {
  it("schickt nichts an Anbieter, die mit Eingaben trainieren dürfen, außer mit bezahltem Zugang", async () => {
    const free = await setup({ AI_PAID_PROVIDERS: "" });
    const lena = await free.account("lena", "a1");
    await free.ask(lena);
    await free.call("/v1/ai/generate", lena, { task: "daily_note", provider: "gemini" });
    expect(free.hosts()).not.toContain(GEMINI);
    // Eingeladene haben sich bewusst für die private App entschieden: unverändert.
    await free.ask(await free.account("gast", null));
    expect(free.hosts()).toContain(GEMINI);

    const paid = await setup({ AI_PAID_PROVIDERS: "mistral, gemini" });
    await paid.ask(await paid.account("max", "a2"));
    expect(paid.hosts()).toContain(GEMINI);
  });

  it("sperrt nach dem Tageslimit und zählt am nächsten Tag neu", async () => {
    const { account, ask, call, advance, aiCalls } = await setup({ AI_OPEN_DAILY_LIMIT: "2" });
    const lena = await account("lena", "a1");
    expect((await ask(lena)).body.quota).toEqual({ used: 1, limit: 2 });
    expect((await ask(lena)).body.quota).toEqual({ used: 2, limit: 2 });
    const blocked = await ask(lena);
    expect(blocked.status).toBe(429);
    expect(blocked.body).toMatchObject({
      code: "quota_exceeded",
      used: 2,
      limit: 2,
      resetsAt: "2026-12-26T00:00:00.000Z",
    });
    expect(aiCalls()).toBe(2);
    expect((await call("/v1/usage", lena)).body).toMatchObject({ used: 2, limit: 2 });
    expect((await ask(await account("max", "a2"))).status).toBe(200);
    advance(DAY);
    expect((await ask(lena)).status).toBe(200);
  });

  it("hält auch bei vielen gleichzeitigen Anfragen", async () => {
    const { account, ask, aiCalls } = await setup({ AI_OPEN_DAILY_LIMIT: "3" });
    const lena = await account("lena", "a1");
    const all = await Promise.all(Array.from({ length: 20 }, () => ask(lena)));
    expect(all.filter((response) => response.status === 200)).toHaveLength(3);
    expect(aiCalls()).toBe(3);
  });

  it("begrenzt Anfragen je Minute, auch den Verbindungstest", async () => {
    const { account, ask, advance } = await setup({ AI_OPEN_MINUTE_LIMIT: "2" });
    const lena = await account("lena", "a1");
    await ask(lena, "ping");
    await ask(lena, "ping");
    const blocked = await ask(lena, "ping");
    expect([blocked.status, blocked.body.code, blocked.body.retryAfterSeconds]).toEqual([
      429,
      "rate_limited",
      60,
    ]);
    advance(60_000);
    expect((await ask(lena)).status).toBe(200);
  });

  it("deckelt alle offenen Konten zusammen, Eingeladene und Betreiber bleiben frei", async () => {
    const { account, ask, call } = await setup({ AI_OPEN_TOTAL_DAILY_LIMIT: "2" });
    const people = [await account("a", "a1"), await account("b", "a2"), await account("c", "a3")] as const;
    await ask(people[0]);
    await ask(people[1]);
    expect((await ask(people[2])).body.code).toBe("total_exceeded");
    // Die abgewiesene Person hat nichts verbraucht.
    expect((await call("/v1/usage", people[2])).body.used).toBe(0);
    expect((await ask(await account("gast", null))).status).toBe(200);
    expect((await ask("app-token-123")).status).toBe(200);
  });

  it("gibt die Anfrage zurück, wenn die KI ausfällt, der Gesamtdeckel zählt sie", async () => {
    const { account, ask, call, setWorking } = await setup({ AI_OPEN_TOTAL_DAILY_LIMIT: "2" });
    const lena = await account("lena", "a1");
    setWorking(false);
    expect((await ask(lena)).status).toBe(502);
    expect((await call("/v1/usage", lena)).body.used).toBe(0);
    setWorking(true);
    expect((await ask(lena)).status).toBe(200);
    expect((await ask(lena)).body.code).toBe("total_exceeded");
  });

  it("Konto löschen und neu anlegen setzt das Limit nicht zurück", async () => {
    const { account, ask, db } = await setup({ AI_OPEN_DAILY_LIMIT: "1" });
    await ask(await account("lena", "a1"));
    db.raw.exec("DELETE FROM identities; DELETE FROM sessions; DELETE FROM accounts");
    expect((await ask(await account("lena2", "a1"))).body.code).toBe("quota_exceeded");
    expect(JSON.stringify(db.raw.prepare("SELECT * FROM ai_quota").all())).not.toContain('a1"');
  });

  it("sperrt bezahlte Websuche und Einladungen", async () => {
    const { account, ask, call } = await setup();
    const lena = await account("lena", "a1");
    for (const task of ["offer_search", "offer_scan"])
      expect([(await ask(lena, task)).status, (await ask(lena, task)).body.code]).toEqual([
        403,
        "task_unavailable",
      ]);
    expect((await call("/v1/account/invites", lena, {})).body.code).toBe("invites_closed");
    expect((await call("/v1/account/invites", await account("gast", null), {})).status).toBe(200);
  });

  it("räumt alte Zähler auf", async () => {
    const { account, ask, advance, db } = await setup();
    const lena = await account("lena", "a1");
    await ask(lena);
    advance(3 * DAY);
    await ask(lena);
    expect(db.raw.prepare("SELECT COUNT(*) AS n FROM ai_quota").get()).toEqual({ n: 3 });
  });

  it("ohne Datenbank keine KI", async () => {
    const broken = {
      prepare: () => {
        throw new Error("D1 weg");
      },
      batch: async () => [],
    };
    await expect(reserveOpen(env, broken, "apple:a1", "daily_note", NOW)).rejects.toThrow("D1 weg");
  });

  it("Tippfehler heißt Standard, 0 heißt aus", async () => {
    expect(openLimits({ ...env, AI_OPEN_DAILY_LIMIT: "viel", AI_OPEN_TOTAL_DAILY_LIMIT: "-1" })).toEqual({
      minute: 10,
      day: 20,
      total: 500,
    });
    const { account, ask, aiCalls } = await setup({ AI_OPEN_TOTAL_DAILY_LIMIT: "0" });
    expect((await ask(await account("lena", "a1"))).status).toBe(429);
    expect(aiCalls()).toBe(0);
  });
});
