import { describe, expect, it } from "vitest";
import { handle } from "../src/index";
import { MAX_REPORTS_PER_DAY, REPORT_KEEP_MS } from "../src/reports";
import type { Env } from "../src/types";
import { env, fakeDeps } from "./helpers";
import { memoryDatabase } from "./sqlite";

const PASSWORD = "Sommer-Lauf-2026";
const ROUTE = "0123456789abcdef";

function setup() {
  const db = memoryDatabase();
  const withDb = { ...env, DB: db as unknown as D1Database } as Env;
  let clock = Date.UTC(2026, 11, 25, 12);
  const call = async (path: string, token: string, body?: unknown, method?: string) => {
    const response = await handle(
      new Request(`https://coach-ai.example.workers.dev${path}`, {
        method: method ?? (body === undefined ? "GET" : "POST"),
        headers: { "content-type": "application/json", authorization: `Bearer ${token}` },
        body: body === undefined ? undefined : JSON.stringify(body),
      }),
      withDb,
      fakeDeps([], clock),
    );
    // biome-ignore lint/suspicious/noExplicitAny: Testhilfe
    return { status: response.status, body: (await response.json()) as any };
  };
  const person = async (username: string) => {
    const invite = await call("/v1/account/invites", "app-token-123", {});
    const created = await call("/v1/account/register", "", {
      username,
      displayName: username.toUpperCase(),
      password: PASSWORD,
      invite: invite.body.code,
    });
    return created.body.token as string;
  };
  const friends = async () => {
    const [anna, ben, chef] = [await person("anna"), await person("ben"), await person("chef")];
    await db.prepare("UPDATE accounts SET is_admin = 1 WHERE username = 'chef'").run();
    await call("/v1/social/friends/ben", anna, {});
    await call("/v1/social/friends/anna", ben, {});
    return { anna, ben, chef };
  };
  return {
    db,
    call,
    person,
    friends,
    advance: (ms: number) => {
      clock += ms;
    },
  };
}

const post = { kind: "workout", sport: "run", title: "Lauf", durationMin: 45, note: "Unfug" };

describe("Melden", () => {
  it("Beitrag: für die meldende Person sofort weg, für den Betreiber in der Liste, entfernen löscht ihn", async () => {
    const { call, friends } = setup();
    const { anna, ben, chef } = await friends();
    const id = (await call("/v1/social/posts", ben, post)).body.post.id;

    expect((await call("/v1/reports", anna, { kind: "post", id, reason: "insult" })).status).toBe(201);
    expect((await call("/v1/social/feed", anna)).body.posts).toEqual([]);
    expect((await call("/v1/social/people/ben", anna)).body.posts).toEqual([]);
    expect((await call("/v1/social/feed", ben)).body.posts).toHaveLength(1);

    expect((await call("/v1/reports", anna)).status).toBe(403);
    expect((await call("/v1/reports/resolve", anna, { kind: "post", id, remove: true })).status).toBe(403);
    const { reports } = (await call("/v1/reports", chef)).body;
    expect(reports).toMatchObject([
      {
        kind: "post",
        id,
        excerpt: "Lauf – Unfug",
        count: 1,
        reasons: ["insult"],
        author: { username: "ben" },
      },
    ]);
    expect(JSON.stringify(reports)).not.toContain("anna");

    expect((await call("/v1/reports/resolve", chef, { kind: "post", id, remove: true })).status).toBe(200);
    expect((await call("/v1/social/feed", ben)).body.posts).toEqual([]);
    expect((await call("/v1/reports", chef)).body.reports).toEqual([]);
    expect((await call("/v1/reports/resolve", chef, { kind: "post", id, remove: true })).status).toBe(404);
  });

  it("Kommentar behalten: bleibt für andere, nicht für die meldende Person", async () => {
    const { call, friends } = setup();
    const { anna, ben, chef } = await friends();
    const id = (await call("/v1/social/posts", anna, post)).body.post.id;
    const comment = (await call(`/v1/social/posts/${id}/comments`, ben, { text: "Blöd" })).body.id;
    await call("/v1/reports", anna, { kind: "comment", id: comment, reason: "erfunden" });
    expect((await call("/v1/reports", chef)).body.reports[0]).toMatchObject({
      excerpt: "Blöd",
      reasons: ["other"],
    });
    await call("/v1/reports/resolve", chef, { kind: "comment", id: comment });
    expect((await call(`/v1/social/posts/${id}/comments`, anna)).body.comments).toEqual([]);
    expect((await call(`/v1/social/posts/${id}/comments`, ben)).body.comments).toHaveLength(1);
  });

  it("Strecke, Event und Person", async () => {
    const { call, friends } = setup();
    const { anna, ben, chef } = await friends();
    const plan = { polyline: "_p~iF~ps|U_ulLnnqC", elevations: "" };
    const route = { ...plan, title: "Runde", length: 5000, gain: 10, loop: true };
    expect((await call(`/v1/routes/${ROUTE}`, ben, route, "PUT")).status).toBe(201);
    await call("/v1/reports", anna, { kind: "route", id: ROUTE, reason: "privacy" });
    expect((await call("/v1/routes", anna)).body.routes).toEqual([]);
    expect((await call("/v1/routes", chef)).body.routes).toHaveLength(1);
    await call("/v1/reports/resolve", chef, { kind: "route", id: ROUTE, remove: true });
    expect((await call("/v1/routes", chef)).body.routes).toEqual([]);

    const created = await call("/v1/squads", ben, {
      title: "Tour",
      route,
      startsIn: 3600,
      public: true,
    });
    const { code } = created.body.squad;
    await call("/v1/reports", anna, { kind: "event", id: code, reason: "spam" });
    expect((await call("/v1/squads", anna)).body.events).toEqual([]);
    const [event] = (await call("/v1/reports", chef)).body.reports;
    expect(event).toMatchObject({ kind: "event", excerpt: "Tour" });
    await call("/v1/reports/resolve", chef, { kind: "event", id: event.id, remove: true });
    expect((await call("/v1/squads", ben)).body.events).toEqual([]);

    await call("/v1/reports", anna, { kind: "person", id: "ben", reason: "spam" });
    const [person] = (await call("/v1/reports", chef)).body.reports;
    expect(person).toMatchObject({ kind: "person", excerpt: "BEN" });
    await call("/v1/reports/resolve", chef, { kind: "person", id: person.id, remove: true });
    expect((await call("/v1/social/people/ben", anna)).body.displayName).toBe("ben");
  });

  it("nur Sichtbares von anderen; Grenze am Tag; Löschen des Kontos nimmt Meldungen mit", async () => {
    const { db, call, person, friends, advance } = setup();
    const { anna, ben, chef } = await friends();
    const fremd = await person("fremd");
    const id = (await call("/v1/social/posts", ben, post)).body.post.id;
    const report = (token: string, body: object) => call("/v1/reports", token, { reason: "spam", ...body });
    expect((await report(fremd, { kind: "post", id })).status).toBe(404);
    expect((await report(ben, { kind: "post", id })).status).toBe(404);
    expect((await report(anna, { kind: "toString", id })).status).toBe(400);
    expect((await report("app-token-123", { kind: "post", id })).status).toBe(401);

    await report(anna, { kind: "post", id });
    for (let index = 1; index < MAX_REPORTS_PER_DAY; index++) {
      const next = (await call("/v1/social/posts", ben, post)).body.post.id;
      expect((await report(anna, { kind: "post", id: next })).status).toBe(201);
    }
    expect((await report(anna, { kind: "person", id: "ben" })).status).toBe(429);
    expect((await call("/v1/reports", chef)).body.reports).toHaveLength(MAX_REPORTS_PER_DAY);

    await call("/v1/reports/resolve", chef, { kind: "post", id });
    advance(REPORT_KEEP_MS + 1);
    await report(anna, { kind: "person", id: "ben" });
    const kept = await db.prepare("SELECT COUNT(*) AS n FROM reports").first<{ n: number }>();
    expect(kept?.n).toBe(MAX_REPORTS_PER_DAY);

    expect((await call("/v1/account/delete", ben, { password: PASSWORD })).status).toBe(200);
    expect((await call("/v1/reports", chef)).body.reports).toEqual([]);
  });

  it("Konto sperren: abgemeldet, keine Anmeldung mehr, der Betreiber selbst ist geschützt", async () => {
    const { call, friends, db } = setup();
    const { anna, ben, chef } = await friends();
    expect((await call("/v1/reports", anna, { kind: "person", id: "ben", reason: "insult" })).status).toBe(
      201,
    );
    const [report] = (await call("/v1/reports", chef)).body.reports;
    const resolve = { kind: "person", id: report.id, suspend: true };
    expect((await call("/v1/reports/resolve", anna, resolve)).status).toBe(403);
    expect((await call("/v1/account/me", ben)).status).toBe(200);
    expect((await call("/v1/reports/resolve", chef, resolve)).status).toBe(200);

    expect((await call("/v1/account/me", ben)).status).toBe(401);
    const login = (password: string) => call("/v1/account/login", "", { username: "ben", password });
    expect((await login(PASSWORD)).body.code).toBe("account_suspended");
    expect((await login("falsch-falsch-1")).body.code).toBe("wrong_login");
    expect((await call("/v1/account/me", anna)).status).toBe(200);
    await db.prepare("DELETE FROM suspensions").run();
    expect((await login(PASSWORD)).status).toBe(200);

    await call("/v1/reports", anna, { kind: "person", id: "chef", reason: "other" });
    const [own] = (await call("/v1/reports", chef)).body.reports;
    expect((await call("/v1/reports/resolve", chef, { ...resolve, id: own.id })).status).toBe(400);
  });
});
