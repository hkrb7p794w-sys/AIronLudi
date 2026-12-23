import { describe, expect, it } from "vitest";
import { handle } from "../src/index";
import { MAX_STEPS, MAX_WORKOUTS_PER_PERSON, sanitizeWorkout } from "../src/shared-workouts";
import type { Env } from "../src/types";
import { env, fakeDeps } from "./helpers";
import { memoryDatabase } from "./sqlite";

const NOW = Date.UTC(2026, 11, 23, 18);
const PASSWORD = "Sommer-Lauf-2026";
const base = "https://coach-ai.example.workers.dev";
const step = { kind: "interval", seconds: 480, target: "ftpPercent", value: 90 };
const sweet = {
  title: "Sweet Spot",
  blocks: [
    { repeat: 1, steps: [{ kind: "warmup", seconds: 600, target: "ftpPercent", value: 50, endValue: 75 }] },
    {
      repeat: 3,
      steps: [step, { kind: "recovery", seconds: 180, target: "ftpPercent", value: 55, cadence: 85 }],
    },
  ],
};

function setup() {
  const db = memoryDatabase();
  const withDb = { ...env, DB: db as unknown as D1Database } as Env;
  let clock = NOW;
  const call = async (path: string, init: { method?: string; body?: unknown; token?: string } = {}) => {
    const headers: Record<string, string> = { "content-type": "application/json" };
    if (init.token) headers.authorization = `Bearer ${init.token}`;
    const response = await handle(
      new Request(`${base}${path}`, {
        method: init.method ?? (init.body === undefined ? "GET" : "POST"),
        headers,
        body: init.body === undefined ? undefined : JSON.stringify(init.body),
      }),
      withDb,
      fakeDeps([], clock),
    );
    // biome-ignore lint/suspicious/noExplicitAny: Testhilfe
    const body: any = JSON.parse(await response.text());
    return { status: response.status, body };
  };
  const person = async (username: string) => {
    const invite = await call("/v1/account/invites", { method: "POST", body: {}, token: "app-token-123" });
    const created = await call("/v1/account/register", {
      body: { username, displayName: username.toUpperCase(), password: PASSWORD, invite: invite.body.code },
    });
    return created.body.token as string;
  };
  const befriend = async (one: string, oneName: string, other: string, otherName: string) => {
    await call(`/v1/social/friends/${otherName}`, { method: "POST", body: {}, token: one });
    await call(`/v1/social/friends/${oneName}`, { method: "POST", body: {}, token: other });
  };
  const share = (id: string, token: string, body: unknown = sweet) =>
    call(`/v1/workouts/${id}`, { method: "PUT", body, token });
  const titles = async (token: string) =>
    (await call("/v1/workouts", { token })).body.workouts.map(
      (w: { title: string; mine: boolean; by: { username: string } }) =>
        `${w.title}:${w.by.username}:${w.mine}`,
    );
  return {
    call,
    person,
    befriend,
    share,
    titles,
    advance: (ms: number) => {
      clock += ms;
    },
  };
}

describe("Geteilte Workouts", () => {
  it("nur Freunde sehen sie; ändern, beenden, Sperre", async () => {
    const { call, person, befriend, share, titles, advance } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    const carl = await person("carl");
    await befriend(anna, "anna", ben, "ben");

    expect((await share("w1", anna)).status).toBe(201);
    advance(1000);
    expect((await share("w1", ben, { ...sweet, title: "Bens" })).status).toBe(201);
    expect(await titles(ben)).toEqual(["Bens:ben:true", "Sweet Spot:anna:false"]);
    expect(await titles(anna)).toEqual(["Bens:ben:false", "Sweet Spot:anna:true"]);
    expect(await titles(carl)).toEqual([]);
    const listed = (await call("/v1/workouts", { token: ben })).body.workouts[1];
    expect(listed.blocks).toEqual(sweet.blocks);

    // Eine offene Anfrage reicht nicht.
    await call("/v1/social/friends/anna", { method: "POST", body: {}, token: carl });
    expect(await titles(carl)).toEqual([]);

    expect((await share("w1", anna, { ...sweet, title: "Neu" })).status).toBe(200);
    expect(await titles(ben)).toEqual(["Bens:ben:true", "Neu:anna:false"]);

    // Beenden trifft nur das eigene mit derselben Kennung.
    expect((await call("/v1/workouts/w1", { method: "DELETE", token: ben })).status).toBe(200);
    expect(await titles(ben)).toEqual(["Neu:anna:false"]);
    await call("/v1/social/blocks/ben", { body: {}, token: anna });
    expect(await titles(ben)).toEqual([]);
  });

  it("mit dem Konto verschwinden die Workouts", async () => {
    const { call, person, befriend, share, titles } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    await befriend(anna, "anna", ben, "ben");
    await share("w1", anna);
    const gone = await call("/v1/account/delete", { body: { password: PASSWORD }, token: anna });
    expect(gone.status).toBe(200);
    expect(await titles(ben)).toEqual([]);
  });

  it("ohne Konto, falsche Methode, falsche Kennung, Grenze je Person", async () => {
    const { call, person, share } = setup();
    expect((await call("/v1/workouts")).status).toBe(401);
    expect((await call("/v1/workouts", { token: "app-token-123" })).body.code).toBe("account_required");
    const anna = await person("anna");
    expect((await call("/v1/workouts", { body: {}, token: anna })).status).toBe(405);
    expect((await call("/v1/workouts/w1", { token: anna })).status).toBe(405);
    expect((await share("%20", anna)).status).toBe(404);
    expect((await share("w1", anna, { title: "x" })).body.code).toBe("invalid_workout");
    expect((await share("w1", anna, { title: "x".repeat(70_000) })).status).toBe(413);
    for (let index = 0; index < MAX_WORKOUTS_PER_PERSON; index++) await share(`w${index}`, anna);
    expect((await share("zuviel", anna)).status).toBe(429);
    expect((await share("w1", anna)).status).toBe(200);
  });

  it("prüft Abschnitte streng und lässt Unbekanntes weg", () => {
    const one = (value: unknown, repeat: unknown = 1) =>
      sanitizeWorkout({ title: "T", blocks: [{ repeat, steps: [value] }] });
    expect(one({ ...step, note: "weg" })?.blocks[0]?.steps[0]).toEqual(step);
    for (const bad of [
      null,
      { ...step, kind: "sprint" },
      { ...step, target: "toString" },
      { ...step, target: "heartRateZone", value: 6 },
      { ...step, seconds: 5 },
      { ...step, seconds: 20.5 },
      { ...step, value: "90" },
      { ...step, endValue: 500 },
      { ...step, cadence: 10 },
    ])
      expect(one(bad)).toBeNull();
    expect(one(step, 31)).toBeNull();
    expect(sanitizeWorkout({ title: " ", blocks: sweet.blocks })).toBeNull();
    expect(sanitizeWorkout({ title: "T", blocks: [] })).toBeNull();
    const many = Array.from({ length: MAX_STEPS + 1 }, () => step);
    expect(sanitizeWorkout({ title: "T", blocks: [{ repeat: 1, steps: many }] })).toBeNull();
  });
});
