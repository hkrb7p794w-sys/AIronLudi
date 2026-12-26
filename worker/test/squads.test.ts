import { describe, expect, it } from "vitest";
import { handle } from "../src/index";
import {
  CODE_ALPHABET,
  EVENT_LISTED_AFTER_START_MS,
  MAX_MEMBERS,
  MAX_PLANNED_SQUADS,
  MAX_SEGMENTS,
  newCode,
  SQUAD_TTL_MS,
  sanitizeRoute,
  sanitizeState,
  sanitizeWorkout,
} from "../src/squads";
import type { Env } from "../src/types";
import { env, fakeDeps } from "./helpers";
import { memoryDatabase } from "./sqlite";

const NOW = Date.UTC(2026, 11, 13, 18);
const PASSWORD = "Sommer-Lauf-2026";
const base = "https://coach-ai.example.workers.dev";
const workout = {
  title: "Sweet Spot 3 × 10 min",
  segments: [
    { s: 600, a: 450, b: 750, k: "warmup", l: "Aufwärmen" },
    { s: 600, a: 900, k: "interval", l: "Sweet Spot 1/3", c: 90 },
    { s: 300, a: 550, k: "recovery", z: 2 },
  ],
};
const route = {
  polyline: "_p~iF~ps|U_ulLnnqC_mqNvxq`@",
  elevations: "_ibE_seK",
  length: 25_000,
  loop: false,
  limit: { meters: 20_000 },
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
    const text = await response.text();
    // biome-ignore lint/suspicious/noExplicitAny: Testhilfe
    let body: any = text;
    try {
      body = JSON.parse(text);
    } catch {
      // HTML-Seite
    }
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
  return {
    call,
    person,
    befriend,
    advance: (ms: number) => {
      clock += ms;
    },
  };
}

describe("Squads", () => {
  it("erstellen, Freunde einladen, mit Code beitreten, gemeinsam starten und Stände tauschen", async () => {
    const { call, person, befriend, advance } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    const cara = await person("cara");
    const dora = await person("dora");
    await befriend(anna, "anna", ben, "ben");

    // Nur Freunde werden eingeladen (dora ist keine Freundin).
    const created = await call("/v1/squads", {
      body: { title: "  Roth   am Abend ", route, invite: ["@Ben", "dora"] },
      token: anna,
    });
    expect(created.status).toBe(201);
    const squad = created.body.squad;
    expect(squad.code).toMatch(new RegExp(`^[${CODE_ALPHABET}]{6}$`));
    expect(squad.title).toBe("Roth am Abend");
    expect(squad.isHost).toBe(true);
    expect(squad.status).toBe("joined");
    expect(squad.startsIn).toBeNull();
    expect(squad.limit).toEqual({ meters: 20_000 });
    expect(squad.route).toEqual({ polyline: route.polyline, elevations: route.elevations });
    expect(
      squad.members.map((m: { username: string; status: string }) => `${m.username}:${m.status}`),
    ).toEqual(["anna:joined", "ben:invited"]);

    // Ben sieht die Einladung in seiner Liste (ohne Strecke).
    const list = await call("/v1/squads", { token: ben });
    expect(list.body.squads).toHaveLength(1);
    expect(list.body.squads[0].status).toBe("invited");
    expect(list.body.squads[0].route).toBeUndefined();
    expect(list.body.squads[0].host).toEqual({ username: "anna", displayName: "ANNA" });

    // Ohne Beitritt kein Stand.
    expect(
      (await call(`/v1/squads/${squad.code}/state`, { method: "PUT", body: { meters: 1 }, token: ben }))
        .status,
    ).toBe(403);

    // Cara kennt nur den Code (klein geschrieben, mit Bindestrich).
    const code = `${squad.code.slice(0, 3).toLowerCase()}-${squad.code.slice(3)}`;
    const opened = await call(`/v1/squads/${code}`, { token: cara });
    expect(opened.status).toBe(200);
    expect(opened.body.squad.status).toBe("none");
    expect(opened.body.squad.route.polyline).toBe(route.polyline);
    expect((await call(`/v1/squads/${code}/join`, { body: {}, token: cara })).body.squad.status).toBe(
      "joined",
    );
    expect((await call(`/v1/squads/${squad.code}/join`, { body: {}, token: ben })).body.squad.status).toBe(
      "joined",
    );

    // Nur Anna gibt den Start.
    expect((await call(`/v1/squads/${squad.code}/start`, { body: { delay: 10 }, token: ben })).status).toBe(
      403,
    );
    const started = await call(`/v1/squads/${squad.code}/start`, { body: { delay: 10 }, token: anna });
    expect(started.body.squad.startsIn).toBe(10);
    advance(4_000);
    // Ein zweiter Start verschiebt nichts.
    expect(
      (await call(`/v1/squads/${squad.code}/start`, { body: { delay: 30 }, token: anna })).body.squad
        .startsIn,
    ).toBe(6);

    advance(20_000);
    const first = await call(`/v1/squads/${squad.code}/state`, {
      method: "PUT",
      body: {
        meters: 512.34,
        watts: 231.6,
        speed: 33.33,
        wkg: 3.1234,
        elapsed: 14,
        finished: false,
        heartRate: 150,
      },
      token: ben,
    });
    expect(first.status).toBe(200);
    expect(first.body.startsIn).toBe(-14);
    advance(2_000);
    const second = await call(`/v1/squads/${squad.code}/state`, {
      method: "PUT",
      body: { meters: 480, watts: 210, speed: 31, elapsed: 16 },
      token: anna,
    });
    const byName = Object.fromEntries(
      second.body.members.map((m: { username: string }) => [m.username, m]),
    ) as Record<string, { state?: Record<string, unknown>; age?: number; host: boolean }>;
    expect(byName.ben?.state).toEqual({
      meters: 512.3,
      watts: 232,
      speed: 33.3,
      wkg: 3.1,
      elapsed: 14,
      finished: false,
    });
    expect(byName.ben?.age).toBe(2);
    expect(byName.anna?.host).toBe(true);
    expect(byName.anna?.state?.wkg).toBeUndefined();
    expect(byName.cara?.state).toBeUndefined();

    // Cara geht; sie fehlt danach in der Liste.
    expect(
      (await call(`/v1/squads/${squad.code}/membership`, { method: "DELETE", token: cara })).status,
    ).toBe(200);
    const after = await call(`/v1/squads/${squad.code}`, { token: anna });
    expect(after.body.squad.members.map((m: { username: string }) => m.username)).toEqual(["anna", "ben"]);

    // Nur Anna beendet; danach ist der Squad weg.
    expect((await call(`/v1/squads/${squad.code}`, { method: "DELETE", token: ben })).status).toBe(403);
    expect((await call(`/v1/squads/${squad.code}`, { method: "DELETE", token: anna })).status).toBe(200);
    expect((await call(`/v1/squads/${squad.code}`, { token: ben })).status).toBe(404);
    expect((await call("/v1/squads", { token: ben })).body.squads).toEqual([]);
    expect(dora).toBeTruthy();
  });

  it("Grenzen: Konto nötig, Strecke geprüft, höchstens drei offene, zehn Mitglieder, Ablauf, Sperre", async () => {
    const { call, person, advance } = setup();
    const anna = await person("anna");
    expect((await call("/v1/squads", { token: "app-token-123" })).status).toBe(401);
    expect(
      (await call("/v1/squads", { body: { route: { ...route, polyline: "ä" } }, token: anna })).status,
    ).toBe(400);
    expect(
      (await call("/v1/squads", { body: { route: { ...route, length: 20 } }, token: anna })).status,
    ).toBe(400);

    const codes: string[] = [];
    for (let index = 0; index < 3; index++) {
      const created = await call("/v1/squads", { body: { route }, token: anna });
      expect(created.status).toBe(201);
      codes.push(created.body.squad.code);
    }
    expect((await call("/v1/squads", { body: { route }, token: anna })).status).toBe(429);

    const code = codes[0] as string;
    for (let index = 1; index < MAX_MEMBERS; index++) {
      const token = await person(`fahrer${index}`);
      expect((await call(`/v1/squads/${code}/join`, { body: {}, token })).status).toBe(200);
    }
    const late = await person("spaet");
    expect((await call(`/v1/squads/${code}/join`, { body: {}, token: late })).status).toBe(409);

    // Wer die Person sperrt, die den Squad erstellt hat, sieht ihn nicht.
    const blocker = await person("blocker");
    await call("/v1/social/blocks/anna", { body: {}, token: blocker });
    expect((await call(`/v1/squads/${codes[1]}`, { token: blocker })).status).toBe(404);

    // Unbekannter Code.
    expect((await call("/v1/squads/AAAAAA", { token: anna })).status).toBe(404);

    // Nach Ablauf sind alle weg; danach geht wieder ein neuer.
    advance(SQUAD_TTL_MS);
    expect((await call(`/v1/squads/${code}`, { token: anna })).status).toBe(404);
    expect((await call("/v1/squads", { body: { route }, token: anna })).status).toBe(201);
  });

  it("Workout im Squad: ohne Strecke oder auf einer Strecke, Ziel-Watt im Stand", async () => {
    const { call, person } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    const created = await call("/v1/squads", { body: { workout }, token: anna });
    expect(created.status).toBe(201);
    const squad = created.body.squad;
    expect(squad.title).toBe("Sweet Spot 3 × 10 min");
    expect(squad.hasRoute).toBe(false);
    expect(squad.length).toBe(0);
    expect(squad.route).toBeUndefined();
    expect(squad.workoutTitle).toBe("Sweet Spot 3 × 10 min");
    expect(squad.workout.segments[0]).toEqual({ s: 600, a: 450, b: 750, k: "warmup", l: "Aufwärmen" });
    expect(squad.workout.segments[1].b).toBe(900);
    expect(squad.workout.erg).toBe(true);

    const joined = await call(`/v1/squads/${squad.code}/join`, { body: {}, token: ben });
    expect(joined.body.squad.workout.segments).toHaveLength(3);
    const state = await call(`/v1/squads/${squad.code}/state`, {
      method: "PUT",
      body: { meters: 120, watts: 231, target: 240, speed: 30, elapsed: 12 },
      token: ben,
    });
    expect(state.status).toBe(200);
    const mine = state.body.members.find((m: { username: string }) => m.username === "ben");
    expect(mine.state).toMatchObject({ watts: 231, target: 240 });

    // Liste ohne Workout im Detail, mit Titel.
    const list = await call("/v1/squads", { token: ben });
    expect(list.body.squads[0].workout).toBeUndefined();
    expect(list.body.squads[0].workoutTitle).toBe("Sweet Spot 3 × 10 min");

    // Strecke und Workout zusammen; in der Simulation statt ERG.
    const both = await call("/v1/squads", {
      body: { title: "Roth", route, workout: { ...workout, erg: false } },
      token: anna,
    });
    expect(both.status).toBe(201);
    expect(both.body.squad.hasRoute).toBe(true);
    expect(both.body.squad.route.polyline).toBe(route.polyline);
    expect(both.body.squad.workout.erg).toBe(false);
    expect(both.body.squad.limit).toEqual({ meters: 20_000 });

    // Weder Strecke noch Workout bzw. kaputtes Workout.
    expect((await call("/v1/squads", { body: { title: "Leer" }, token: anna })).status).toBe(400);
    const broken = await call("/v1/squads", { body: { workout: { segments: [] } }, token: anna });
    expect(broken.status).toBe(400);
    expect(broken.body.code).toBe("invalid_workout");
  });

  it("Events: feste Startzeit, für alle mit Konto in der Liste, beitreten ohne Code, Sperre und Ablauf", async () => {
    const { call, person, advance } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    const cleo = await person("cleo");

    // Start in zwei Stunden, für alle sichtbar.
    const created = await call("/v1/squads", {
      body: { title: "Sonntagsrunde", route, startsIn: 7200, public: true },
      token: anna,
    });
    expect(created.status).toBe(201);
    const event = created.body.squad;
    expect(event.public).toBe(true);
    expect(event.planned).toBe(true);
    expect(event.startsIn).toBe(7200);
    expect(event.expiresIn).toBe(7200 + SQUAD_TTL_MS / 1000);

    // Ben ist nicht befreundet und sieht das Event trotzdem; Annas eigene Liste führt es unter beiden.
    const list = await call("/v1/squads", { token: ben });
    expect(list.body.squads).toEqual([]);
    expect(list.body.events).toHaveLength(1);
    expect(list.body.events[0]).toMatchObject({
      code: event.code,
      title: "Sonntagsrunde",
      status: "none",
      startsIn: 7200,
    });
    expect(list.body.events[0].route).toBeUndefined();
    const own = await call("/v1/squads", { token: anna });
    expect(own.body.squads[0].code).toBe(event.code);
    expect(own.body.events[0].status).toBe("joined");

    // Beitreten ohne Einladung; der Start bleibt fest (auch „gemeinsam starten“ ändert ihn nicht).
    const joined = await call(`/v1/squads/${event.code}/join`, { body: {}, token: ben });
    expect(joined.body.squad.status).toBe("joined");
    const started = await call(`/v1/squads/${event.code}/start`, { body: { delay: 10 }, token: anna });
    expect(started.body.squad.startsIn).toBe(7200);
    advance(3600 * 1000);
    expect((await call(`/v1/squads/${event.code}`, { token: ben })).body.squad.startsIn).toBe(3600);

    // Wer Anna sperrt, sieht ihre Events nicht mehr (und Anna nicht die der Person).
    await call("/v1/social/blocks/anna", { body: {}, token: cleo });
    expect((await call("/v1/squads", { token: cleo })).body.events).toEqual([]);

    // Nur für Eingeladene bzw. mit Code: geplant, aber nicht in der Liste.
    const hidden = await call("/v1/squads", { body: { workout, startsIn: 600 }, token: ben });
    expect(hidden.body.squad.public).toBe(false);
    expect(hidden.body.squad.planned).toBe(true);
    expect(
      (await call("/v1/squads", { token: anna })).body.events.map((e: { code: string }) => e.code),
    ).toEqual([event.code]);

    // Bis zwei Stunden nach dem Start in der Liste, verfällt erst 10 h nach dem Start.
    advance(3600 * 1000 + EVENT_LISTED_AFTER_START_MS - 1000);
    expect((await call("/v1/squads", { token: ben })).body.events).toHaveLength(1);
    advance(2000);
    expect((await call("/v1/squads", { token: ben })).body.events).toEqual([]);
    expect((await call(`/v1/squads/${event.code}`, { token: ben })).status).toBe(200);

    // Abgesagt: weg aus der Liste.
    const next = await call("/v1/squads", { body: { route, startsIn: 3600, public: true }, token: anna });
    expect((await call("/v1/squads", { token: ben })).body.events).toHaveLength(1);
    await call(`/v1/squads/${next.body.squad.code}`, { method: "DELETE", token: anna });
    expect((await call("/v1/squads", { token: ben })).body.events).toEqual([]);
  });

  it("Events: Startzeit geprüft, geplante getrennt gezählt, Konto löschen nimmt sie mit", async () => {
    const { call, person } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    for (const startsIn of [30, 14 * 24 * 3600 + 1, 90.5, "3600"]) {
      const response = await call("/v1/squads", { body: { route, startsIn, public: true }, token: anna });
      expect(response.status).toBe(400);
      expect(response.body.code).toBe("invalid_start");
    }
    // Für alle sichtbar nur mit Startzeit.
    expect((await call("/v1/squads", { body: { route, public: true }, token: anna })).body.code).toBe(
      "invalid_start",
    );

    // Drei sofortige Squads und daneben fünf geplante Events.
    for (let index = 0; index < 3; index++)
      expect((await call("/v1/squads", { body: { route }, token: anna })).status).toBe(201);
    for (let index = 0; index < MAX_PLANNED_SQUADS; index++)
      expect(
        (
          await call("/v1/squads", {
            body: { route, startsIn: 3600 * (index + 1), public: true },
            token: anna,
          })
        ).status,
      ).toBe(201);
    const full = await call("/v1/squads", { body: { route, startsIn: 600 }, token: anna });
    expect(full.status).toBe(429);
    expect(full.body.code).toBe("too_many_events");
    expect((await call("/v1/squads", { token: ben })).body.events).toHaveLength(MAX_PLANNED_SQUADS);

    const deleted = await call("/v1/account/delete", { body: { password: PASSWORD }, token: anna });
    expect(deleted.status).toBe(200);
    expect((await call("/v1/squads", { token: ben })).body.events).toEqual([]);
  });

  it("Seite zum Link öffnet die App mit Server und Code", async () => {
    const { call } = setup();
    const page = await call("/q/ABC234");
    expect(page.status).toBe(200);
    expect(page.body).toContain(
      "coach://squad?worker=https%3A%2F%2Fcoach-ai.example.workers.dev&#38;code=ABC234",
    );
    expect(page.body).toContain("ironludi://squad?");
    expect((await call("/q/ABC10I")).status).not.toBe(200);
  });

  it("Konto löschen nimmt Squads und Mitgliedschaften mit", async () => {
    const { call, person } = setup();
    const anna = await person("anna");
    const ben = await person("ben");
    const created = await call("/v1/squads", { body: { route }, token: anna });
    await call(`/v1/squads/${created.body.squad.code}/join`, { body: {}, token: ben });
    const deleted = await call("/v1/account/delete", { body: { password: PASSWORD }, token: anna });
    expect(deleted.status).toBe(200);
    expect((await call(`/v1/squads/${created.body.squad.code}`, { token: ben })).status).toBe(404);
  });

  it("Prüfung von Strecke, Stand und Code", () => {
    expect(sanitizeRoute({ ...route, limit: { seconds: 3600.4 } })).toEqual({
      ...route,
      limit: { seconds: 3600 },
    });
    expect(sanitizeRoute({ ...route, elevations: "" })?.elevations).toBe("");
    expect(sanitizeRoute({ ...route, limit: { meters: -1 } })).toBeNull();
    expect(sanitizeRoute({ ...route, polyline: "x".repeat(200_001) })).toBeNull();
    expect(sanitizeState({ meters: 10, watts: 4000, speed: 30, elapsed: 5 })).toBeNull();
    expect(sanitizeState({ meters: 10, watts: 100, speed: 30, elapsed: 5, wkg: null })).toEqual({
      meters: 10,
      watts: 100,
      speed: 30,
      elapsed: 5,
      finished: false,
    });
    expect(sanitizeState({ meters: 10, watts: 100, speed: 30, elapsed: 5, target: 5000 })).toBeNull();
    expect(sanitizeWorkout({ segments: [{ s: 60, a: 900, k: "interval" }] })).toEqual({
      title: "Workout",
      erg: true,
      segments: [{ s: 60, a: 900, b: 900, k: "interval" }],
    });
    expect(sanitizeWorkout({ segments: [{ s: 60, a: 900, k: "sprint" }] })).toBeNull();
    expect(sanitizeWorkout({ segments: [{ s: 60, a: 3001, k: "interval" }] })).toBeNull();
    expect(sanitizeWorkout({ segments: [{ s: 60, a: 900, k: "interval", z: 6 }] })).toBeNull();
    expect(sanitizeWorkout({ segments: [{ s: 1.5, a: 900, k: "interval" }] })).toBeNull();
    const many = Array.from({ length: MAX_SEGMENTS + 1 }, () => ({ s: 10, a: 500, k: "interval" }));
    expect(sanitizeWorkout({ segments: many })).toBeNull();
    expect(
      sanitizeWorkout({
        segments: [
          { s: 43_200, a: 500, k: "interval" },
          { s: 1, a: 500, k: "interval" },
        ],
      }),
    ).toBeNull();
    for (let index = 0; index < 50; index++) expect(newCode()).toMatch(new RegExp(`^[${CODE_ALPHABET}]{6}$`));
  });
});
