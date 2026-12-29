import { describe, expect, it } from "vitest";
import { sha256Hex } from "../src/accounts";
import { ensureSchema, type SqlDatabase } from "../src/db";
import { handle } from "../src/index";
import { cleanUp } from "../src/maintenance";
import type { MapsCache } from "../src/maps";
import { takeDailyOfNetwork } from "../src/quota";
import { OPERATIONS, type Operation } from "../src/routing";
import { invalid, parseRequest, polylinePoints } from "../src/routing-formats";
import type { Deps, Env } from "../src/types";
import appRequests from "./fixtures/app-routing-requests.json";
import { env, jsonResponse, textResponse } from "./helpers";
import { memoryDatabase } from "./sqlite";

const KEY = "geheimer/schluessel";
const LINE = "_izlhA~rlgdF_{geC~ywl@";

interface Sent {
  url: string;
  init: RequestInit;
}

function upstream(...answers: (() => Response)[]): Deps & { sent: Sent[]; logs: string[] } {
  const sent: Sent[] = [];
  const logs: string[] = [];
  return {
    sent,
    logs,
    fetch: (async (url: string, init: RequestInit) => {
      sent.push({ url, init });
      const answer = answers.length > 1 ? answers.shift() : answers[0];
      if (!answer) throw new Error("Unerwarteter Aufruf");
      return answer();
    }) as unknown as typeof fetch,
    sleep: async () => {},
    now: () => 1_000_000,
    log: (message) => logs.push(message),
  };
}

function memoryCache(): MapsCache & { entries: Map<string, Response> } {
  const entries = new Map<string, Response>();
  return {
    entries,
    match: async (request) => entries.get(request.url)?.clone(),
    put: async (request, response) => {
      entries.set(request.url, response);
    },
  };
}

const configured = (extra: Partial<Env> = {}): Env => ({
  ...env,
  DB: memoryDatabase() as SqlDatabase as unknown as Env["DB"],
  OPERATOR_EMAIL: "kontakt@example.com",
  MAPS_ROUTE_URL: "https://maps.example/route/v1?api_key={key}",
  MAPS_HEIGHT_URL: "https://maps.example/elevation/v1?api_key={key}",
  MAPS_SURFACE_URL: "https://maps.example/trace_attributes/v1?api_key={key}",
  MAPS_DIRECTIONS_URL: "https://maps.example/map_match/v1?api_key={key}",
  MAPS_ROUTING_KEY: KEY,
  ...extra,
});

const post = (operation: string, body: unknown) =>
  new Request(`https://x/v1/routing/${operation}`, {
    method: "POST",
    headers: { "cf-connecting-ip": "203.0.113.7" },
    body: JSON.stringify(body),
  });

const route = {
  locations: [
    { lat: 52.52, lon: 13.405 },
    { lat: 52.53, lon: 13.41 },
    { lat: 52.54, lon: 13.42 },
  ],
  costing: "bicycle",
  costing_options: { bicycle: { bicycle_type: "Road", use_hills: 0.3 } },
};
const trace = { encoded_polyline: LINE, shape_format: "polyline6", costing: "pedestrian" };
const REQUESTS: Record<Operation, unknown> = {
  route,
  height: { encoded_polyline: LINE, shape_format: "polyline6" },
  surface: trace,
  directions: { ...trace, language: "de-DE" },
  places: { query: "Am Markt", language: "de", near: [52.52437, 13.41053] },
  features: { kind: "area", center: [52.52, 13.405], radius: 3000, wishes: ["water", "nature"] },
};
const routeAnswer = () =>
  jsonResponse(200, { trip: { legs: [{ shape: LINE, note: "x" }], summary: { length: 3.2, cost: 9 } } });

async function send(operation: string, body: unknown, settings: Env, deps: Deps, cache?: MapsCache) {
  const response = await handle(post(operation, body), settings, deps, cache);
  const text = await response.text();
  return { status: response.status, text, body: JSON.parse(text) };
}

describe("Routenberechnung für die Store-Ausgabe", () => {
  it("kennt nur feste Vorgänge und nur POST", async () => {
    const deps = upstream(routeAnswer);
    expect((await send("status", route, configured(), deps)).status).toBe(404);
    expect((await send("route/../height", { url: "https://boese.example" }, configured(), deps)).status).toBe(
      400,
    );
    const get = await handle(new Request("https://x/v1/routing/route"), configured(), deps);
    expect(get.status).toBe(405);
    expect(deps.sent).toHaveLength(0);
  });

  it("baut die Anfrage ohne Anmeldung aus geprüften Werten neu und kürzt die Antwort", async () => {
    const deps = upstream(routeAnswer);
    const answer = await send(
      "route",
      { ...route, url: "https://boese.example", id: "Erika" },
      configured(),
      deps,
    );
    expect(answer.status).toBe(200);
    expect(answer.body).toEqual({
      engine: "maps.example",
      trip: { legs: [{ shape: LINE }], summary: { length: 3.2 } },
    });
    const [sent] = deps.sent;
    expect(sent?.url).toBe(`https://maps.example/route/v1?api_key=${encodeURIComponent(KEY)}`);
    expect(sent?.init.redirect).toBe("manual");
    expect(new Headers(sent?.init.headers).get("user-agent")).toContain("kontakt@example.com");
    const body = JSON.parse(String(sent?.init.body));
    expect(Object.keys(body).sort()).toEqual([
      "costing",
      "costing_options",
      "directions_type",
      "locations",
      "units",
    ]);
    expect(body.locations.map(({ type }: { type: string }) => type)).toEqual(["break", "through", "break"]);
  });

  it("schickt den Schlüssel auf Wunsch als Kopfzeile", async () => {
    const deps = upstream(() => jsonResponse(200, { height: [1, 2] }));
    const settings = configured({
      MAPS_HEIGHT_URL: "https://maps.example/elevation/v1",
      MAPS_KEY_HEADER: "Authorization: Stadia-Auth {key}",
    });
    expect((await send("height", REQUESTS.height, settings, deps)).body).toEqual({ height: [1, 2] });
    expect(deps.sent[0]?.url).toBe("https://maps.example/elevation/v1");
    expect(new Headers(deps.sent[0]?.init.headers).get("authorization")).toBe(`Stadia-Auth ${KEY}`);
  });

  it("gibt den Schlüssel nie in Antwort oder Protokoll weiter", async () => {
    const leaks = [
      () => textResponse(401, `Invalid key ${KEY}`),
      () => jsonResponse(400, { error_code: 442, error: `key ${KEY}` }),
      () => jsonResponse(200, { trip: { legs: [{ shape: KEY }], summary: {} } }),
      () => {
        throw new Error(`https://maps.example?api_key=${KEY}`);
      },
    ];
    for (const leak of leaks) {
      const deps = upstream(leak);
      const answer = await send("route", route, configured(), deps);
      expect(deps.sent).toHaveLength(1);
      expect(answer.status).toBeGreaterThanOrEqual(400);
      expect(answer.text + deps.logs.join()).not.toContain(KEY);
    }
  });

  it("reicht „kein Weg“ ohne den Text des Anbieters weiter und folgt keiner Weiterleitung", async () => {
    const none = upstream(() => jsonResponse(400, { error_code: 442, error: "No path" }));
    expect((await send("route", route, configured(), none)).body).toEqual({
      error: "Hier gibt es keinen passenden Weg.",
      code: "no_route",
    });
    const moved = upstream(
      () => new Response(null, { status: 302, headers: { location: "https://boese.example" } }),
    );
    expect((await send("route", route, configured(), moved)).status).toBe(502);
    expect(moved.sent).toHaveLength(1);
  });

  it("lehnt ungültige Eingaben ab, bevor etwas hinausgeht", async () => {
    const deps = upstream(routeAnswer);
    const wrong: [Operation, unknown][] = [
      ["route", { ...route, locations: [{ lat: 52, lon: 13 }] }],
      ["route", { ...route, locations: Array(11).fill({ lat: 52, lon: 13 }) }],
      [
        "route",
        {
          ...route,
          locations: [
            { lat: 95, lon: 13 },
            { lat: 52, lon: 13 },
          ],
        },
      ],
      ["route", { ...route, costing: "auto" }],
      ["route", { ...route, costing: "constructor" }],
      ["route", { ...route, costing_options: { bicycle: { fremd: 1 } } }],
      ["height", { encoded_polyline: "kaputt", shape_format: "polyline6" }],
      ["height", { encoded_polyline: "?".repeat(802), shape_format: "polyline6" }],
      ["directions", { ...trace, language: "../x" }],
      ["places", { query: "ab", language: "de" }],
      ["places", { query: "Am Markt", language: "de", near: ["52", 13] }],
      ["features", { kind: "frei", query: "[out:json];node(1);out;" }],
      ["features", { kind: "area", center: [52, 13], radius: 3000, wishes: ['"];out;'] }],
      ["features", { kind: "pois", box: [40, 1, 50, 20], kinds: ["water"] }],
      ["features", { kind: "shore", lines: [[[52, 13]]] }],
    ];
    for (const [operation, body] of wrong) {
      expect((await send(operation, body, configured(), deps)).body.code, JSON.stringify(body)).toBe(
        "bad_request",
      );
    }
    const large = await send("places", { query: "x".repeat(3000), language: "de" }, configured(), deps);
    expect(large.status).toBe(413);
    expect(deps.sent).toHaveLength(0);
  });

  it("baut Abfragen für Wegdaten selbst und rundet den Ort der Suche", async () => {
    const overpass = upstream(() => jsonResponse(200, { elements: [] }));
    await send("features", REQUESTS.features, configured(), overpass);
    expect(overpass.sent[0]?.url).toBe("https://overpass-api.de/api/interpreter");
    const query = decodeURIComponent(String(overpass.sent[0]?.init.body).replace("data=", ""));
    expect(query).toMatch(
      /^\[out:json\]\[timeout:25\]\[maxsize:67108864\];.*around:3000,52\.52000,13\.40500/,
    );

    const photon = upstream(() => jsonResponse(200, { features: [] }));
    await send("places", REQUESTS.places, configured(), photon);
    const url = new URL(photon.sent[0]?.url ?? "");
    expect(url.origin).toBe("https://photon.komoot.io");
    expect(url.searchParams.get("lat")).toBe("52.52");
  });

  it("speichert abgebrochene Wegdaten nicht", async () => {
    const cache = memoryCache();
    const broken = upstream(() => jsonResponse(200, { elements: [], remark: "runtime error: timeout" }));
    expect((await send("features", REQUESTS.features, configured(), broken, cache)).status).toBe(502);
    expect(cache.entries.size).toBe(0);
  });

  it("merkt sich Antworten ohne Bezug zur Person, auf Wunsch gar nicht", async () => {
    const cache = memoryCache();
    const settings = configured({ MAPS_ROUTING_DAILY_LIMIT: "1" });
    const deps = upstream(routeAnswer);
    const first = await send("route", route, settings, deps, cache);
    expect(await send("route", route, settings, deps, cache)).toEqual(first);
    expect(deps.sent).toHaveLength(1);
    expect([...cache.entries.keys()][0]).toMatch(/^https:\/\/routing\.cache\/route\/[0-9a-f]{64}$/);

    const off = memoryCache();
    await send("route", route, configured({ MAPS_CACHE: "off" }), deps, off);
    expect(off.entries.size).toBe(0);
  });

  it("hat einen Tagesdeckel für alle zusammen und eine Grenze je Anschluss", async () => {
    const deps = upstream(routeAnswer);
    const settings = configured({ MAPS_ROUTING_DAILY_LIMIT: "1" });
    expect((await send("route", route, settings, deps)).status).toBe(200);
    const over = await send("height", REQUESTS.height, settings, deps);
    expect(over.status).toBe(429);
    expect(over.body.code).toBe("maps_quota");
    expect(over.body.error).toContain("Morgen geht es weiter");

    const keys: string[] = [];
    const LIMIT_MAPS = {
      limit: async ({ key }: { key: string }) => {
        keys.push(key);
        return { success: false };
      },
    };
    const busy = await send("route", route, configured({ LIMIT_MAPS }), deps);
    expect(busy.body.code).toBe("rate_limited");
    expect(keys).toEqual(["maps:203.0.113.7"]);
    expect(deps.sent).toHaveLength(1);
  });

  it("ist ohne Einrichtung aus; voreingestellt sind nur Ortssuche und Wegdaten", async () => {
    const released = async (settings: Env) => {
      const response = await handle(new Request("https://x/v1/health"), settings, upstream());
      return ((await response.json()) as { maps: { store: Record<string, boolean> } }).maps.store;
    };
    const none = { route: false, height: false, surface: false, directions: false };
    const blank = { MAPS_ROUTE_URL: "", MAPS_HEIGHT_URL: "", MAPS_SURFACE_URL: "", MAPS_DIRECTIONS_URL: "" };
    expect(await released(configured(blank))).toMatchObject({ ...none, places: true, features: true });
    expect(await released(configured({ ...blank, OPERATOR_EMAIL: "" }))).toMatchObject({
      places: false,
      features: false,
    });
    expect(await released(configured({ MAPS_PLACES_DAILY_LIMIT: "0" }))).toMatchObject({
      route: true,
      places: false,
    });
    expect(await released(configured({ MAPS_ROUTING_KEY: "" }))).toMatchObject(none);
    expect(await released(configured({ MAPS_ROUTE_URL: "http://maps.example/route" }))).toMatchObject({
      route: false,
    });
    for (const operation of OPERATIONS) {
      const answer = await send(operation, REQUESTS[operation], env, upstream());
      expect(answer.status).toBe(503);
      expect(answer.body.code).toBe("not_configured");
    }
  });

  it("gibt Kacheln und Rundwege für den Store nur nach Freigabe an", async () => {
    const keys = { MAPTILER_API_KEY: "tiles", ORS_API_KEY: "ors" };
    const maps = async (extra: Partial<Env>) =>
      (
        (await (
          await handle(new Request("https://x/v1/health"), { ...env, ...keys, ...extra }, upstream())
        ).json()) as { maps: Record<string, unknown> }
      ).maps;
    expect(await maps({})).toMatchObject({
      roundTrip: true,
      tiles: true,
      store: { roundTrip: false, tiles: false },
    });
    expect(await maps({ MAPS_STORE_RELEASED: "tiles" })).toMatchObject({
      store: { roundTrip: false, tiles: true },
    });
  });

  it("zählt Punkte einer Linie und erkennt kaputte", () => {
    expect(polylinePoints(LINE, 10)).toBe(2);
    expect(polylinePoints(LINE, 1)).toBeNull();
    expect(polylinePoints("_", 10)).toBeNull();
    expect(polylinePoints("", 10)).toBe(0);
  });

  it("nimmt jede Anfrage an, die die App schickt", () => {
    expect(new Set(appRequests.map(({ operation }) => operation))).toEqual(new Set(OPERATIONS));
    for (const { operation, body } of appRequests) {
      expect(parseRequest(operation as Operation, JSON.stringify(body)), JSON.stringify(body)).not.toBe(
        invalid,
      );
    }
  });

  it("lässt einen Anschluss nicht den Tagesdeckel aller leeren", async () => {
    const settings = configured({ MAPS_ROUTING_DAILY_LIMIT: "20" });
    const deps = upstream(routeAnswer);
    const from = async (address: string) => {
      const request = post("route", route);
      request.headers.set("cf-connecting-ip", address);
      const response = await handle(request, settings, deps);
      return { status: response.status, body: (await response.json()) as { code?: string; error?: string } };
    };
    expect((await from("203.0.113.7")).status).toBe(200);
    expect((await from("203.0.113.7")).status).toBe(200);
    const over = await from("203.0.113.7");
    expect(over.status).toBe(429);
    expect(over.body.code).toBe("maps_quota");
    expect(over.body.error).toContain("Von deinem Anschluss");
    expect((await from("203.0.113.8")).status).toBe(200);
    expect(deps.sent).toHaveLength(3);
  });

  it("merkt sich den Anschluss nur als täglich wechselnden Prüfwert und räumt ihn weg", async () => {
    const db = memoryDatabase();
    await ensureSchema(db);
    const day = 24 * 3600 * 1000;
    const network = "203.0.113.7";
    for (const now of [day, 2 * day]) await takeDailyOfNetwork(db, "maps-net:routing", network, 5, now);
    const buckets = db.raw
      .prepare("SELECT bucket FROM ai_quota")
      .all()
      .map(({ bucket }) => String(bucket));
    const hashes = buckets.map((bucket) => bucket.split(":").at(-1));
    expect(new Set(hashes).size).toBe(2);
    expect(hashes).not.toContain(await sha256Hex(network));
    expect(JSON.stringify([buckets, db.raw.prepare("SELECT * FROM daily_salts").all()])).not.toContain(
      network,
    );
    await cleanUp(db, 4 * day);
    for (const table of ["ai_quota", "daily_salts"])
      expect(db.raw.prepare(`SELECT * FROM ${table}`).all()).toHaveLength(0);
  });

  it("liefert die Antwort auch bei kaputtem Zwischenspeicher", async () => {
    const failing = async () => {
      throw new Error("Cache kaputt");
    };
    const deps = upstream(routeAnswer);
    const answer = await send("route", route, configured(), deps, { match: failing, put: failing });
    expect(answer.status).toBe(200);
    expect(answer.body.trip.legs).toHaveLength(1);
  });

  it("schreibt bei vollem Tagesdeckel nichts mehr, auch bei ständig neuen Netzen", async () => {
    const db = memoryDatabase();
    const writes: string[] = [];
    const watched = {
      ...db,
      prepare: (sql: string) => {
        if (/^\s*(INSERT|UPDATE)/.test(sql)) writes.push(sql);
        return db.prepare(sql);
      },
    };
    const settings = configured({ DB: watched as unknown as Env["DB"], MAPS_ROUTING_DAILY_LIMIT: "1" });
    const deps = upstream(routeAnswer);
    const from = async (address: string) => {
      const request = post("route", route);
      request.headers.set("cf-connecting-ip", address);
      return (await handle(request, settings, deps)).status;
    };
    expect(await from("2001:db8:1::1")).toBe(200);
    expect(writes.length).toBeGreaterThan(0);
    writes.length = 0;
    for (let net = 2; net < 12; net++) expect(await from(`2001:db8:${net}::1`)).toBe(429);
    expect(writes).toEqual([]);
    expect(deps.sent).toHaveLength(1);
  });

  it("zählt ein ganzes IPv6-/48-Netz als einen Anschluss", async () => {
    const settings = configured({ MAPS_ROUTING_DAILY_LIMIT: "10" });
    const deps = upstream(routeAnswer);
    const from = async (address: string) => {
      const request = post("route", route);
      request.headers.set("cf-connecting-ip", address);
      return (await handle(request, settings, deps)).status;
    };
    expect(await from("2001:db8:1:1::1")).toBe(200);
    expect(await from("2001:db8:1:2::1")).toBe(429);
    expect(await from("2001:db8:2:1::1")).toBe(200);
  });
});
