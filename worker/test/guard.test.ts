import { describe, expect, it } from "vitest";
import { ACCOUNT_CLEANUP, SESSION_TTL_MS } from "../src/accounts";
import { ensureSchema } from "../src/db";
import { networkOf } from "../src/guard";
import { handleSafely } from "../src/index";
import { ACCOUNT_TABLES, cleanUp } from "../src/maintenance";
import { MAX_OWNED, rememberOwned } from "../src/owned";
import { singleLine } from "../src/tasks-util";
import type { Env, RateLimiter } from "../src/types";
import { env, fakeDeps } from "./helpers";
import { memoryDatabase } from "./sqlite";

const NOW = Date.UTC(2026, 11, 26, 12);
const base = "https://coach-ai.example.workers.dev";

function limiter(limit: number): RateLimiter & { keys: string[] } {
  const keys: string[] = [];
  return {
    keys,
    limit: async ({ key }) => {
      keys.push(key);
      return { success: keys.filter((item) => item === key).length <= limit };
    },
  };
}

function memoryKv() {
  const values = new Map<string, string>();
  return {
    values,
    get: async (key: string) => values.get(key) ?? null,
    put: async (key: string, value: string) => {
      values.set(key, value);
    },
    delete: async (key: string) => {
      values.delete(key);
    },
    list: async () => ({ keys: [], list_complete: true }),
  };
}

function call(
  testEnv: Env,
  path: string,
  init: {
    method?: string;
    body?: unknown;
    token?: string;
    ip?: string;
    headers?: Record<string, string>;
  } = {},
) {
  return handleSafely(
    new Request(`${base}${path}`, {
      method: init.method ?? (init.body === undefined ? "GET" : "POST"),
      headers: {
        "content-type": "application/json",
        ...(init.ip ? { "cf-connecting-ip": init.ip } : {}),
        ...(init.token ? { authorization: `Bearer ${init.token}` } : {}),
        ...init.headers,
      },
      body: init.body === undefined ? undefined : JSON.stringify(init.body),
    }),
    testEnv,
    fakeDeps([], NOW),
  );
}

describe("Mengengrenzen", () => {
  it("bremst Anmeldungen je Anschluss, andere Anschlüsse und Abfragen laufen weiter", async () => {
    const testEnv = {
      ...env,
      DB: memoryDatabase() as unknown as D1Database,
      LIMIT_LOGIN: limiter(3),
      LIMIT_ALL: limiter(100),
    };
    const login = (ip: string, username: string) =>
      call(testEnv, "/v1/account/login", { body: { username, password: "falsch-falsch-1" }, ip });
    for (const name of ["anna", "ben", "cara"]) expect((await login("192.0.2.1", name)).status).not.toBe(429);
    const blocked = await login("192.0.2.1", "dora");
    expect(blocked.status).toBe(429);
    expect(blocked.headers.get("retry-after")).toBe("60");
    expect(await blocked.json()).toMatchObject({ code: "rate_limited" });
    expect((await login("192.0.2.2", "dora")).status).not.toBe(429);
    expect((await call(testEnv, "/v1/health", { ip: "192.0.2.1" })).status).toBe(200);
  });

  it("zählt Schreiben je Sitzung, das Token steht nie im Schlüssel; Squad-Stand und Lesen zählen nicht", async () => {
    const write = limiter(1);
    const testEnv = { ...env, LIMIT_WRITE: write };
    await call(testEnv, "/v1/share/meal", { body: {}, token: "app-token-123" });
    expect((await call(testEnv, "/v1/share/meal", { body: {}, token: "app-token-123" })).status).toBe(429);
    await call(testEnv, "/v1/squads/ABC234/state", { method: "PUT", body: {}, token: "app-token-123" });
    await call(testEnv, "/v1/health");
    expect(write.keys).toHaveLength(2);
    expect(write.keys.join()).not.toContain("app-token-123");
  });

  it("lässt Anfragen durch, wenn der Zähler ausfällt", async () => {
    const broken: RateLimiter = {
      limit: async () => {
        throw new Error("weg");
      },
    };
    expect((await call({ ...env, LIMIT_ALL: broken }, "/v1/health", { ip: "192.0.2.1" })).status).toBe(200);
  });

  it("fasst IPv6 je /64-Netz zusammen", () => {
    expect(networkOf("192.0.2.7")).toBe("192.0.2.7");
    expect(networkOf("2001:db8:1:2:aaaa::1")).toBe("2001:db8:1:2");
    expect(networkOf("2001:0DB8:0001:0002:0:0:0:9")).toBe("2001:db8:1:2");
    expect(networkOf("2001:db8::1")).toBe("2001:db8:0:0");
    expect(networkOf("::1")).toBe("0:0:0:0");
    expect(networkOf("")).toBe("");
  });
});

describe("Kopfzeilen und Seiten", () => {
  it("sichert jede Antwort, Seiten lassen sich nicht einbetten und laden nichts nach", async () => {
    const health = await call(env, "/v1/health");
    expect(health.headers.get("x-content-type-options")).toBe("nosniff");
    expect(health.headers.get("strict-transport-security")).toContain("max-age=");
    expect(health.headers.get("content-security-policy")).toBeNull();
    const meal = await call(env, "/m/abcdefgh23");
    expect(meal.headers.get("content-security-policy")).toContain("default-src 'none'");
    expect(meal.headers.get("content-security-policy")).not.toContain("script-src");
    expect(meal.headers.get("x-frame-options")).toBe("DENY");
    expect((await call(env, "/gibt-es-nicht")).headers.get("referrer-policy")).toBe("no-referrer");
  });

  it("zeigt geteilte Links auf Deutsch oder Englisch und ohne App-Namen", async () => {
    for (const path of [
      "/m/abcdefgh23",
      "/k/abcdefgh23",
      "/k/einladen",
      "/i/ABCDEFGH23",
      "/q/ABC234",
      "/w/whoop?code=x",
    ]) {
      const german = await (
        await call(env, path, { headers: { "accept-language": "de-DE,de;q=0.9" } })
      ).text();
      const english = await (
        await call(env, path, { headers: { "accept-language": "en-GB,en;q=0.9,de;q=0.1" } })
      ).text();
      expect(german).toContain('lang="de"');
      expect(english).toContain('lang="en"');
      expect(english).not.toMatch(/[äöüß]|öffnen/);
      expect(german + english).not.toMatch(/IronLudi</);
      expect(german + english).not.toMatch(/IronLudi öffnen|Öffnet IronLudi/);
    }
  });
});

describe("Angezeigter Text", () => {
  it("entfernt Steuerzeichen und unsichtbare Zeichen, Emojis bleiben ganz", () => {
    expect(singleLine("  Lena\n\tM.  ", 40)).toBe("Lena M.");
    expect(singleLine("ad\u200Bmin\u202Exyz\u0000", 40)).toBe("adminxyz");
    expect(singleLine("👩‍🚴 Tour", 40)).toBe("👩‍🚴 Tour");
    expect(singleLine("abc🚴", 4)).toBe("abc");
    expect(singleLine("\u202E\u200B", 40)).toBe("");
    expect(singleLine(5, 40)).toBe("");
  });
});

describe("Löschen und Aufräumen", () => {
  async function account(testEnv: Env, username: string) {
    const invite = (await (
      await call(testEnv, "/v1/account/invites", { method: "POST", body: {}, token: "app-token-123" })
    ).json()) as { code: string };
    const created = (await (
      await call(testEnv, "/v1/account/register", {
        body: { username, password: "Sommer-Lauf-2026", displayName: username, invite: invite.code },
      })
    ).json()) as { token: string; account: { id: string } };
    return created;
  }

  it("Konto löschen nimmt geteilte Mahlzeiten, Koch-Freigaben und die gekoppelte Uhr mit, Fremdes bleibt", async () => {
    const kv = memoryKv();
    const db = memoryDatabase();
    const testEnv = {
      ...env,
      DB: db as unknown as D1Database,
      LEAGUE: kv as unknown as KVNamespace,
    } as Env;
    const anna = await account(testEnv, "anna");
    const ben = await account(testEnv, "ben");
    const meal = { title: "Reis", items: [{ name: "Reis", grams: 100, per100g: { kcal: 130 } }] };
    for (const { token } of [anna, ben]) {
      expect((await call(testEnv, "/v1/share/meal", { body: meal, token })).status).toBe(200);
      expect((await call(testEnv, "/v1/share/cook", { body: { name: "X" }, token })).status).toBe(200);
    }
    const device = "abcdef0123456789abcdef0123456789";
    const hello = (await (await call(testEnv, "/v1/watch/hello", { body: { device } })).json()) as {
      code: string;
    };
    await call(testEnv, "/v1/watch/pair", { body: { code: hello.code }, token: anna.token });
    expect(kv.values.size).toBe(5);
    const deleted = await call(testEnv, "/v1/account/delete", {
      body: { password: "Sommer-Lauf-2026" },
      token: anna.token,
    });
    expect(deleted.status).toBe(200);
    const left = [...kv.values.values()];
    expect(left).toHaveLength(2);
    expect(left.join()).not.toContain(anna.account.id);
    const rows = db.raw.prepare("SELECT DISTINCT owner FROM owned_keys").all();
    expect(rows).toEqual([{ owner: `acct:${ben.account.id}` }]);
  });

  it("begrenzt offene Freigaben je Person", async () => {
    const db = memoryDatabase();
    const testEnv = {
      ...env,
      DB: db as unknown as D1Database,
      LEAGUE: memoryKv() as unknown as KVNamespace,
    } as Env;
    for (let i = 0; i < MAX_OWNED; i++) await rememberOwned(db, `cook:${i}`, "owner", NOW + 1000);
    const cook = await call(testEnv, "/v1/share/cook", { body: { name: "X" }, token: "app-token-123" });
    expect(cook.status).toBe(429);
    const meal = { title: "Reis", items: [{ name: "Reis", grams: 100, per100g: {} }] };
    expect((await call(testEnv, "/v1/share/meal", { body: meal, token: "app-token-123" })).status).toBe(200);
  });

  it("räumt Abgelaufenes und Verwaistes weg, Gültiges bleibt", async () => {
    const db = memoryDatabase();
    const testEnv = { ...env, DB: db as unknown as D1Database } as Env;
    const anna = await account(testEnv, "anna");
    const id = anna.account.id;
    const insertPost = db.raw.prepare(
      "INSERT INTO posts (id, author, kind, created_at, payload) VALUES (?, ?, 'milestone', ?, '{}')",
    );
    insertPost.run("neu", id, NOW);
    insertPost.run("alt", id, NOW - 91 * 24 * 3600 * 1000);
    insertPost.run("verwaist", "geloescht", NOW);
    db.raw.exec("INSERT INTO comments VALUES ('k1', 'neu', 'geloescht', 'Hi', 1)");
    db.raw.exec(`INSERT INTO comments VALUES ('k2', 'alt', '${id}', 'Hi', 1)`);
    db.raw.exec(`INSERT INTO comments VALUES ('k3', 'neu', '${id}', 'Hi', 1)`);
    await cleanUp(db, NOW);
    expect(db.raw.prepare("SELECT id FROM posts").all()).toEqual([{ id: "neu" }]);
    expect(db.raw.prepare("SELECT id FROM comments").all()).toEqual([{ id: "k3" }]);
    expect((await call(testEnv, "/v1/account/me", { token: anna.token })).status).toBe(200);
    await cleanUp(db, NOW + SESSION_TTL_MS + 1);
    expect(db.raw.prepare("SELECT COUNT(*) AS n FROM sessions").get()).toEqual({ n: 0 });
  });

  it("kennt jede Tabelle mit einer Kontospalte, beim Löschen und beim Aufräumen", async () => {
    const db = memoryDatabase();
    await ensureSchema(db);
    const deleted = ACCOUNT_CLEANUP.map((statement) => {
      let sql = "";
      statement(
        {
          prepare: (text: string) => {
            sql = text;
            return { bind: () => ({}) };
          },
        } as never,
        "x",
      );
      return sql;
    }).join("\n");
    const tables = db.raw.prepare("SELECT name FROM sqlite_master WHERE type = 'table'").all() as {
      name: string;
    }[];
    for (const { name } of tables) {
      const columns = db.raw.prepare(`SELECT name FROM pragma_table_info('${name}')`).all() as {
        name: string;
      }[];
      for (const { name: column } of columns) {
        const holdsAccount =
          ["account_id", "author", "creator", "host", "blocker", "blocked", "reporter"].includes(column) ||
          (column === "owner" && name !== "owned_keys");
        if (!holdsAccount) continue;
        expect(ACCOUNT_TABLES, `${name}.${column}`).toContainEqual([name, column]);
        expect(deleted, name).toContain(`DELETE FROM ${name} `);
      }
    }
  });
});
