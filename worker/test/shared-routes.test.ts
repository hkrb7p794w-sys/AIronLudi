import { describe, expect, it } from "vitest";
import { handle } from "../src/index";
import { MAX_ROUTES_PER_PERSON, sanitizeSharedRoute } from "../src/shared-routes";
import type { Env } from "../src/types";
import { env, fakeDeps } from "./helpers";
import { memoryDatabase } from "./sqlite";

const NOW = Date.UTC(2026, 11, 15, 18);
const PASSWORD = "Sommer-Lauf-2026";
const base = "https://coach-ai.example.workers.dev";
const roth = {
  title: "Challenge Roth Radstrecke",
  course: "challenge-roth",
  polyline: "_p~iF~ps|U_ulLnnqC_mqNvxq`@",
  elevations: "_ibE_seK",
  length: 180_000,
  gain: 1_300,
  loop: true,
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
  const share = (id: string, token: string, body: unknown = roth) =>
    call(`/v1/routes/${id}`, { method: "PUT", body, token });
  return {
    call,
    person,
    share,
    advance: (ms: number) => {
      clock += ms;
    },
  };
}

describe("Geteilte Strecken", () => {
  it("teilen, alle mit Konto sehen und laden sie, nur wer geteilt hat, entfernt", async () => {
    const { call, person, share, advance } = setup();
    const anna = await person("anna");
    const ben = await person("ben");

    const created = await share("0123456789abcdef", anna, { ...roth, title: "  Challenge   Roth " });
    expect(created.status).toBe(201);
    expect(created.body.route).toMatchObject({
      id: "0123456789abcdef",
      title: "Challenge Roth",
      course: "challenge-roth",
      length: 180_000,
      gain: 1_300,
      loop: true,
      by: { username: "anna", displayName: "ANNA" },
      mine: true,
    });
    expect(created.body.route.polyline).toBeUndefined();

    advance(60_000);
    await share("fedcba9876543210", ben, { ...roth, title: "Hausrunde", course: undefined, loop: false });

    // Ben sieht beide (neueste zuerst), ohne Punkte; nur die eigene ist „mine“.
    const list = await call("/v1/routes", { token: ben });
    expect(list.status).toBe(200);
    expect(list.body.routes.map((r: { title: string; mine: boolean }) => `${r.title}:${r.mine}`)).toEqual([
      "Hausrunde:true",
      "Challenge Roth:false",
    ]);
    expect(list.body.routes[1].polyline).toBeUndefined();
    expect(list.body.routes[0].course).toBeNull();

    // Mit Punkten laden.
    const opened = await call("/v1/routes/0123456789abcdef", { token: ben });
    expect(opened.body.route.polyline).toBe(roth.polyline);
    expect(opened.body.route.elevations).toBe(roth.elevations);
    expect(opened.body.route.by.username).toBe("anna");

    // Dieselbe Strecke noch einmal teilen: bleibt bei Anna, unverändert.
    const again = await share("0123456789abcdef", ben, { ...roth, title: "Meins" });
    expect(again.status).toBe(200);
    expect(again.body.route.title).toBe("Challenge Roth");
    expect(again.body.route.mine).toBe(false);

    // Nur Anna darf sie entfernen.
    expect((await call("/v1/routes/0123456789abcdef", { method: "DELETE", token: ben })).status).toBe(403);
    expect((await call("/v1/routes/0123456789abcdef", { method: "DELETE", token: anna })).status).toBe(200);
    expect((await call("/v1/routes/0123456789abcdef", { token: ben })).status).toBe(404);
    expect((await call("/v1/routes", { token: anna })).body.routes).toHaveLength(1);
  });

  it("eine neue Strecke für dasselbe Rennen ersetzt die alte derselben Person", async () => {
    const { call, person, share, advance } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    await share("1111111111111111", anna);
    await share("2222222222222222", ben);
    advance(1000);
    const replaced = await share("3333333333333333", anna, { ...roth, title: "Roth 2027" });
    expect(replaced.status).toBe(201);
    const ids = (await call("/v1/routes", { token: anna })).body.routes.map((r: { id: string }) => r.id);
    expect(ids).toEqual(["3333333333333333", "2222222222222222"]);

    // Eigene Strecke erneut teilen ändert Titel, aber nicht das Datum.
    const first = (await call("/v1/routes/3333333333333333", { token: anna })).body.route.created;
    advance(1000);
    const updated = await share("3333333333333333", anna, { ...roth, title: "Roth neu" });
    expect(updated.status).toBe(200);
    expect(updated.body.route.title).toBe("Roth neu");
    expect(updated.body.route.created).toBe(first);
  });

  it("Sperren verbergen Strecken in beide Richtungen", async () => {
    const { call, person, share } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    await share("1111111111111111", anna);
    await share("2222222222222222", ben);
    await call("/v1/social/blocks/ben", { body: {}, token: anna });
    expect((await call("/v1/routes", { token: anna })).body.routes.map((r: { id: string }) => r.id)).toEqual([
      "1111111111111111",
    ]);
    expect((await call("/v1/routes", { token: ben })).body.routes.map((r: { id: string }) => r.id)).toEqual([
      "2222222222222222",
    ]);
    expect((await call("/v1/routes/1111111111111111", { token: ben })).status).toBe(404);
    // Die Kennung bleibt trotzdem vergeben.
    expect((await share("1111111111111111", ben)).status).toBe(409);
  });

  it("ohne Konto, mit kaputten Daten und über der Grenze abgelehnt", async () => {
    const { call, person, share } = setup();
    expect((await call("/v1/routes")).status).toBe(401);
    expect((await call("/v1/routes", { token: "app-token-123" })).status).toBe(401);
    const anna = await person("anna");
    expect((await share("XYZ", anna)).status).toBe(404);
    expect(
      (await share("0123456789abcdef", anna, { ...roth, polyline: "kaputt mit Leerzeichen" })).status,
    ).toBe(400);
    expect((await share("0123456789abcdef", anna, { ...roth, course: "Roth!" })).status).toBe(400);
    expect((await call("/v1/routes", { method: "POST", body: roth, token: anna })).status).toBe(405);
    expect((await call("/v1/routes/0123456789abcdef", { method: "DELETE", token: anna })).status).toBe(404);
    for (let i = 0; i < MAX_ROUTES_PER_PERSON; i++) {
      const id = i.toString(16).padStart(16, "0");
      expect((await share(id, anna, { ...roth, course: null })).status).toBe(201);
    }
    expect((await share("ffffffffffffffff", anna, { ...roth, course: null })).status).toBe(429);
  });

  it("beim Löschen des Kontos gehen die Strecken mit", async () => {
    const { call, person, share } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    await share("1111111111111111", anna);
    expect((await call("/v1/account/delete", { body: { password: PASSWORD }, token: anna })).status).toBe(
      200,
    );
    expect((await call("/v1/routes", { token: ben })).body.routes).toEqual([]);
  });
});

describe("sanitizeSharedRoute", () => {
  it("prüft Pflichtfelder, Grenzen und Rennen", () => {
    expect(sanitizeSharedRoute(roth)).toEqual({ ...roth });
    expect(sanitizeSharedRoute({ ...roth, elevations: "" })?.elevations).toBe("");
    expect(sanitizeSharedRoute({ ...roth, course: undefined })?.course).toBeNull();
    expect(sanitizeSharedRoute({ ...roth, loop: "ja" })?.loop).toBe(false);
    expect(sanitizeSharedRoute({ ...roth, length: 50 })).toBeNull();
    expect(sanitizeSharedRoute({ ...roth, gain: -1 })).toBeNull();
    expect(sanitizeSharedRoute({ ...roth, title: "   " })).toBeNull();
    expect(sanitizeSharedRoute({ ...roth, polyline: "?".repeat(200_001) })).toBeNull();
    expect(sanitizeSharedRoute([roth])).toBeNull();
    expect(sanitizeSharedRoute({ ...roth, title: "x".repeat(200) })?.title).toHaveLength(120);
  });
});
