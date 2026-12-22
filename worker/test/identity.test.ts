import { describe, expect, it } from "vitest";
import { guestToken } from "../src/auth";
import { handleSafely } from "../src/index";
import type { Deps, Env } from "../src/types";
import { MAX_PENDING_CODES } from "../src/watch";
import { env, fakeDeps } from "./helpers";
import { memoryDatabase } from "./sqlite";

const OWNER = "app-token-123";
const PASSWORD = "Sommer-Lauf-2026";
const DEVICE = "abcdef0123456789abcdef0123456789";
const DAY = 86_400_000;
const route = { name: "A", distanceMeters: 1000, bytes: 100, chunks: ["AAAA"] };
const entry = {
  name: "Lena",
  avatar: "person.fill",
  week: "2026-11-30",
  weekPoints: 5,
  totalPoints: 5,
  streak: 0,
  done: 1,
  planned: 3,
};
const MEMBER = "/v1/league/abcdefgh/members/mitglied-0001";

/** KV mit Ablaufzeiten und, auf Wunsch, der Grenze von einem Schreibvorgang je Sekunde und Schlüssel. */
function setup() {
  const clock = { now: Date.UTC(2026, 11, 1), failPuts: false, strict: false };
  const values = new Map<string, { value: string; metadata?: unknown; expires: number }>();
  const lastWrite = new Map<string, number>();
  const live = (key: string) => {
    const item = values.get(key);
    return item && item.expires > clock.now ? item : undefined;
  };
  const written = (key: string) => {
    if (clock.strict && clock.now - (lastWrite.get(key) ?? 0) < 1000) throw new Error("KV: 429");
    lastWrite.set(key, clock.now);
  };
  const store = {
    get: async (key: string) => live(key)?.value ?? null,
    put: async (key: string, value: string, options: { metadata?: unknown; expirationTtl?: number } = {}) => {
      if (clock.failPuts) throw new Error("KV put() limit exceeded for the day.");
      written(key);
      const expires = options.expirationTtl ? clock.now + options.expirationTtl * 1000 : Infinity;
      values.set(key, { value, metadata: options.metadata, expires });
    },
    delete: async (key: string) => {
      written(key);
      values.delete(key);
    },
    list: async ({ prefix }: { prefix: string }) => ({
      keys: [...values.keys()]
        .filter((key) => key.startsWith(prefix) && live(key))
        .map((name) => ({ name, metadata: values.get(name)?.metadata })),
      list_complete: true,
    }),
  };
  const testEnv = { ...env, LEAGUE: store, DB: memoryDatabase() } as unknown as Env;
  const call = async (method: string, path: string, body?: unknown, token?: string, ip = "203.0.113.1") => {
    const response = await handleSafely(
      new Request(`https://x${path}`, {
        method,
        headers: { "cf-connecting-ip": ip, ...(token ? { authorization: `Bearer ${token}` } : {}) },
        body: body === undefined ? undefined : JSON.stringify(body),
      }),
      testEnv,
      fakeDeps([], clock.now) as Deps,
    );
    // biome-ignore lint/suspicious/noExplicitAny: Antworten verschiedener Endpunkte.
    return { status: response.status, body: (await response.json()) as any };
  };
  const register = async (username: string, token: string) =>
    (
      await call(
        "POST",
        "/v1/account/register",
        { username, password: PASSWORD, displayName: username },
        token,
      )
    ).body.token as string;
  const pair = async (token: string) => {
    const hello = await call("POST", "/v1/watch/hello", { device: DEVICE });
    return call("POST", "/v1/watch/pair", { code: hello.body.code }, token);
  };
  const onWatch = async () =>
    (await call("GET", `/v1/watch/index?device=${DEVICE}`)).body.routes.map(
      (item: { id: string }) => item.id,
    );
  return { clock, values, store, call, register, pair, onWatch };
}

describe("Konto nach dem Koppeln angelegt", () => {
  for (const kind of ["owner", "guest"]) {
    it(`Uhr und Rangliste gehören weiter derselben Person (${kind})`, async () => {
      const { clock, call, register, pair, onWatch } = setup();
      const token = kind === "owner" ? OWNER : await guestToken(OWNER, "abcdefghjkmn");
      expect((await pair(token)).status).toBe(200);
      await call("PUT", "/v1/watch/routes/alt", route, token);
      expect((await call("PUT", MEMBER, entry, token)).status).toBe(200);

      const session = await register("lena", token);
      clock.now += 1000;
      expect((await call("PUT", "/v1/watch/routes/neu", route, session)).status).toBe(200);
      expect(await onWatch()).toEqual(["neu", "alt"]);
      expect((await call("GET", `/v1/watch/chunk?device=${DEVICE}&route=neu&n=0`)).body.data).toBe("AAAA");
      expect((await call("GET", `/v1/watch/chunk?device=${DEVICE}&route=alt&n=0`)).body.data).toBe("AAAA");
      expect((await call("PUT", MEMBER, entry, session)).status).toBe(200);

      // Abgemeldet: wieder das frühere Token, die Uhr sieht auch diese Route.
      clock.now += 1000;
      await call("PUT", "/v1/watch/routes/danach", route, token);
      expect(await onWatch()).toEqual(["danach", "neu", "alt"]);
    });
  }

  it("ein fremdes Konto kommt weder an die Uhr noch an den Eintrag", async () => {
    const { call, register, pair, onWatch } = setup();
    await pair(OWNER);
    await call("PUT", MEMBER, entry, OWNER);
    await register("lena", OWNER);
    const stranger = await register("max", await guestToken(OWNER, "abcdefghjkmn"));
    await call("PUT", "/v1/watch/routes/fremd", route, stranger);
    expect(await onWatch()).toEqual([]);
    expect((await call("PUT", MEMBER, entry, stranger)).status).toBe(403);
    expect((await call("DELETE", MEMBER, undefined, stranger)).status).toBe(403);
  });

  it("ein zweites Konto des Haupt-Tokens übernimmt die Verbindung nicht", async () => {
    const { call, register, pair, onWatch } = setup();
    await pair(OWNER);
    const first = await register("lena", OWNER);
    const second = await register("max", OWNER);
    await call("PUT", "/v1/watch/routes/eins", route, first);
    await call("PUT", "/v1/watch/routes/zwei", route, second);
    expect(await onWatch()).toEqual(["eins"]);
  });
});

describe("Uhr-Routen", () => {
  it("alle auf einmal löschen geht trotz Schreibgrenze", async () => {
    const { clock, values, call } = setup();
    for (const id of ["r1", "r2", "r3"]) {
      clock.now += 2000;
      await call("PUT", `/v1/watch/routes/${id}`, route, OWNER);
    }
    clock.now += 2000;
    clock.strict = true;
    const cleared = await call("DELETE", "/v1/watch/routes", undefined, OWNER);
    expect(cleared).toEqual({ status: 200, body: { routes: [], removed: 3 } });
    expect([...values.keys()].filter((key) => key.startsWith("watch:"))).toEqual([]);
  });

  it("abgelaufene Routen verschwinden aus dem Verzeichnis", async () => {
    const { clock, call, pair, onWatch } = setup();
    await pair(OWNER);
    await call("PUT", "/v1/watch/routes/alt", route, OWNER);
    clock.now += 59 * DAY;
    await call("PUT", "/v1/watch/routes/neu", route, OWNER);
    clock.now += 2 * DAY;
    expect(await onWatch()).toEqual(["neu"]);
  });

  it("Kopplungscodes sind begrenzt und belasten KV nicht", async () => {
    const { clock, values, call } = setup();
    const hello = (n: number, ip?: string) =>
      call("POST", "/v1/watch/hello", { device: `geraet-${String(n).padStart(20, "0")}` }, undefined, ip);
    for (let n = 0; n < MAX_PENDING_CODES; n++) expect((await hello(n)).status).toBe(200);
    expect((await hello(99)).status).toBe(429);
    // Wer schon einen Code hat, bekommt denselben; andere Anschlüsse sind nicht betroffen.
    expect((await hello(0)).body.code).toBe((await hello(0)).body.code);
    expect((await hello(99, "203.0.113.2")).status).toBe(200);
    expect(values.size).toBe(0);
    clock.now += 16 * 60_000;
    expect((await hello(99)).status).toBe(200);
  });

  it("fällt die Ablage aus, kommt eine lesbare Antwort", async () => {
    const { clock, call } = setup();
    clock.failPuts = true;
    const answer = await call("PUT", "/v1/watch/routes/r1", route, OWNER);
    expect(answer.status).toBe(503);
    expect(answer.body.code).toBe("storage_unavailable");
  });
});

describe("Konto", () => {
  it("gleichzeitige Versuche zählen einzeln", async () => {
    const { clock, call, register } = setup();
    await register("lena", OWNER);
    const login = (password: string) => call("POST", "/v1/account/login", { username: "lena", password });
    const all = await Promise.all(Array.from({ length: 20 }, (_, i) => login(`falsch-${i}-xyz`)));
    expect(all.filter((answer) => answer.status === 401)).toHaveLength(5);
    expect(all.filter((answer) => answer.status === 429)).toHaveLength(15);
    expect((await login(PASSWORD)).status).toBe(429);
    clock.now += 16 * 60_000;
    expect((await login(PASSWORD)).status).toBe(200);
  }, 60_000);

  it("der letzte freie Versuch zählt, wenn er stimmt", async () => {
    const { call, register } = setup();
    await register("lena", OWNER);
    const login = (password: string) => call("POST", "/v1/account/login", { username: "lena", password });
    for (let i = 0; i < 4; i++) expect((await login(`falsch-${i}-xyz`)).status).toBe(401);
    expect((await login(PASSWORD)).status).toBe(200);
    expect((await login("falsch-9-xyz")).status).toBe(401);
    expect((await login(PASSWORD)).status).toBe(200);
  }, 60_000);

  it("Löschen nimmt Uhr-Routen und Ranglisteneintrag mit", async () => {
    const { values, call, register } = setup();
    const token = await guestToken(OWNER, "abcdefghjkmn");
    await call("PUT", "/v1/watch/routes/alt", route, token);
    const session = await register("lena", token);
    await call("PUT", "/v1/watch/routes/heim", route, session);
    await call("PUT", MEMBER, entry, session);
    expect((await call("POST", "/v1/account/delete", { password: PASSWORD }, session)).status).toBe(200);
    expect([...values.keys()]).toEqual([]);
  });
});
