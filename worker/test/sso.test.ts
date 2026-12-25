import { beforeAll, describe, expect, it } from "vitest";
import { FRESH_SSO_MS, sha256Hex } from "../src/accounts";
import { handle } from "../src/index";
import type { Env } from "../src/types";
import { env, fakeDeps, jsonResponse } from "./helpers";
import { memoryDatabase } from "./sqlite";

const NOW = Date.UTC(2026, 11, 24, 12);
const NONCE = "zufall-0123456789abcdef";
const APPLE_APP = "app.example.store";
const GOOGLE_APP = "123.apps.googleusercontent.com";
const PASSWORD = "Sommer-Lauf-2026";

const RSA = {
  name: "RSASSA-PKCS1-v1_5",
  modulusLength: 2048,
  publicExponent: new Uint8Array([1, 0, 1]),
  hash: "SHA-256",
};
let own: CryptoKeyPair;
let foreign: CryptoKeyPair;

beforeAll(async () => {
  own = (await crypto.subtle.generateKey(RSA, true, ["sign", "verify"])) as CryptoKeyPair;
  foreign = (await crypto.subtle.generateKey(RSA, true, ["sign", "verify"])) as CryptoKeyPair;
});

const part = (value: unknown) => Buffer.from(JSON.stringify(value)).toString("base64url");

async function token(
  provider: "apple" | "google",
  claims: Record<string, unknown> = {},
  options: { header?: Record<string, unknown>; key?: CryptoKey } = {},
) {
  const head = part({ alg: "RS256", kid: "k1", ...options.header });
  const payload = part({
    iss: provider === "apple" ? "https://appleid.apple.com" : "https://accounts.google.com",
    aud: provider === "apple" ? APPLE_APP : GOOGLE_APP,
    sub: "person-1",
    iat: NOW / 1000,
    exp: NOW / 1000 + 3600,
    nonce: await sha256Hex(NONCE),
    email: "geheim@example.com",
    ...claims,
  });
  const signature = await crypto.subtle.sign(
    RSA.name,
    options.key ?? own.privateKey,
    new TextEncoder().encode(`${head}.${payload}`),
  );
  return `${head}.${payload}.${Buffer.from(signature).toString("base64url")}`;
}

function setup(
  vars: Partial<Env> = { SSO_APPLE_AUDIENCES: APPLE_APP, SSO_GOOGLE_AUDIENCES: `andere, ${GOOGLE_APP}` },
) {
  const db = memoryDatabase();
  let clock = NOW;
  let keysStatus = 200;
  const fetched: string[] = [];
  const forms: Record<string, string>[] = [];
  const logs: string[] = [];
  let appleStatus = 200;
  const keys = async () => {
    const jwk = await crypto.subtle.exportKey("jwk", own.publicKey);
    return jsonResponse(keysStatus, { keys: [{ ...jwk, kid: "k1" }] });
  };
  const deps = {
    ...fakeDeps([]),
    now: () => clock,
    log: (line: string) => {
      logs.push(line);
    },
    fetch: (async (url: string, init?: RequestInit) => {
      fetched.push(url);
      if (url.includes("/auth/token") || url.includes("/auth/revoke")) {
        forms.push(Object.fromEntries(new URLSearchParams(String(init?.body))));
        return jsonResponse(appleStatus, { refresh_token: "r-1" });
      }
      return keys();
    }) as unknown as typeof fetch,
  };
  const call = async (path: string, init: { body?: unknown; token?: string } = {}) => {
    const headers: Record<string, string> = { "content-type": "application/json" };
    if (init.token) headers.authorization = `Bearer ${init.token}`;
    const response = await handle(
      new Request(`https://coach-ai.example.workers.dev${path}`, {
        method: init.body === undefined ? "GET" : "POST",
        headers,
        body: init.body === undefined ? undefined : JSON.stringify(init.body),
      }),
      { ...env, ...vars, DB: db as unknown as D1Database } as Env,
      deps,
    );
    // biome-ignore lint/suspicious/noExplicitAny: Testhilfe
    return { status: response.status, body: (await response.json()) as any };
  };
  return {
    db,
    call,
    fetched,
    forms,
    logs,
    failApple: () => {
      appleStatus = 400;
    },
    advance: (ms: number) => {
      clock += ms;
    },
    failKeys: () => {
      keysStatus = 500;
    },
    sso: (provider: "apple" | "google", idToken: string, extra: Record<string, unknown> = {}) =>
      call("/v1/account/sso", { body: { provider, idToken, nonce: NONCE, ...extra } }),
  };
}

describe("Anmelden mit Apple und Google", () => {
  it("fragt beim ersten Mal nach dem Benutzernamen und meldet danach direkt an", async () => {
    for (const provider of ["apple", "google"] as const) {
      const { sso, call, db } = setup();
      const idToken = await token(provider);
      const first = await sso(provider, idToken);
      expect([first.status, first.body.code]).toEqual([404, "sso_new"]);

      const created = await sso(provider, idToken, { username: "Lena", displayName: "Lena M." });
      expect(created.status).toBe(201);
      expect(created.body.account).toMatchObject({
        username: "lena",
        displayName: "Lena M.",
        isAdmin: false,
      });
      expect(created.body.recoveryCode).toBeUndefined();

      const again = await sso(provider, idToken);
      expect(again.status).toBe(200);
      expect(again.body.account.id).toBe(created.body.account.id);

      const me = await call("/v1/account/me", { token: again.body.token });
      expect(me.body.signIn).toEqual({ password: false, providers: [provider] });
      expect(JSON.stringify(db.raw.prepare("SELECT * FROM accounts, identities").all())).not.toContain(
        "geheim@",
      );
    }
  });

  it("trennt Personen und Anbieter mit gleicher Kennung", async () => {
    const { sso } = setup();
    const apple = await sso("apple", await token("apple"), { username: "lena" });
    expect((await sso("google", await token("google"))).body.code).toBe("sso_new");
    expect((await sso("apple", await token("apple", { sub: "person-2" }))).body.code).toBe("sso_new");
    const taken = await sso("google", await token("google"), { username: "lena" });
    expect([taken.status, taken.body.code]).toEqual([409, "username_taken"]);
    const google = await sso("google", await token("google"), { username: "max" });
    expect(google.body.account.id).not.toBe(apple.body.account.id);
  });

  it("legt bei doppelter Anfrage nur ein Konto an", async () => {
    const { sso, db } = setup();
    const idToken = await token("apple");
    const both = await Promise.all([
      sso("apple", idToken, { username: "lena" }),
      sso("apple", idToken, { username: "lena" }),
    ]);
    expect(both[0].body.account.id).toBe(both[1].body.account.id);
    expect(db.raw.prepare("SELECT COUNT(*) AS n FROM accounts").get()).toEqual({ n: 1 });
  });

  it("weist gefälschte und fremde Tokens ab", async () => {
    const cases: [string, Promise<string>][] = [
      ["fremde Signatur", token("apple", {}, { key: foreign.privateKey })],
      ["fremde App", token("apple", { aud: "fremde.app" })],
      ["mehrere Apps", token("apple", { aud: [APPLE_APP, "fremde.app"] })],
      ["anderer Aussteller", token("apple", { iss: "https://accounts.google.com" })],
      ["ohne Signaturverfahren", token("apple", {}, { header: { alg: "none" } })],
      ["symmetrisches Verfahren", token("apple", {}, { header: { alg: "HS256" } })],
      ["unbekannter Schlüssel", token("apple", {}, { header: { kid: "k9" } })],
      ["falsche Zufallszahl", token("apple", { nonce: NONCE })],
      ["ohne Zufallszahl", token("apple", { nonce: undefined })],
      ["ohne Kennung", token("apple", { sub: "" })],
      ["aus der Zukunft", token("apple", { iat: NOW / 1000 + 3600, exp: NOW / 1000 + 7200 })],
      ["kein Token", Promise.resolve("a.b.c")],
    ];
    for (const [name, idToken] of cases) {
      const { sso, db } = setup();
      const response = await sso("apple", await idToken, { username: "lena" });
      expect([name, response.status, response.body.code]).toEqual([name, 401, "sso_invalid"]);
      expect(db.raw.prepare("SELECT COUNT(*) AS n FROM accounts").get()).toEqual({ n: 0 });
    }
  });

  it("weist einen nachträglich geänderten Inhalt ab", async () => {
    const { sso } = setup();
    const [head, , signature] = (await token("apple")).split(".");
    const [, other] = (await token("apple", { sub: "opfer" })).split(".");
    expect((await sso("apple", `${head}.${other}.${signature}`)).body.code).toBe("sso_invalid");
  });

  it("weist abgelaufene Tokens ab", async () => {
    const { sso, advance } = setup();
    const idToken = await token("apple");
    advance(3600 * 1000);
    expect((await sso("apple", idToken)).body.code).toBe("sso_expired");
  });

  it("ist ohne eingetragene App-Kennungen aus", async () => {
    const { sso, fetched } = setup({});
    for (const provider of ["apple", "google"] as const) {
      const response = await sso(provider, await token(provider), { username: "lena" });
      expect([response.status, response.body.code]).toEqual([503, "sso_unavailable"]);
    }
    expect(fetched).toEqual([]);
  });

  it("lädt die Schlüssel stündlich, bei unbekannten höchstens einmal je Minute", async () => {
    const { sso, fetched, advance } = setup();
    const idToken = await token("apple", { exp: NOW / 1000 + 86_400 });
    const unknown = await token("apple", { exp: NOW / 1000 + 86_400 }, { header: { kid: "k9" } });
    await sso("apple", idToken);
    await sso("apple", idToken);
    await sso("apple", unknown);
    expect(fetched).toEqual(["https://appleid.apple.com/auth/keys"]);
    advance(61_000);
    await sso("apple", unknown);
    expect(fetched).toHaveLength(2);
    advance(3600 * 1000);
    await sso("apple", idToken);
    expect(fetched).toHaveLength(3);
  });

  it("meldet einen Ausfall des Anbieters verständlich", async () => {
    const { sso, failKeys } = setup();
    failKeys();
    const response = await sso("google", await token("google"));
    expect([response.status, response.body.code]).toEqual([503, "sso_provider_down"]);
  });
});

describe("Konto ohne Passwort", () => {
  async function account() {
    const server = setup();
    const created = await server.sso("apple", await token("apple"), { username: "lena" });
    return { ...server, session: created.body.token as string };
  }

  it("lässt sich nicht mit Passwort oder Code öffnen", async () => {
    const { call, session } = await account();
    for (const password of ["none", "", PASSWORD]) {
      const login = await call("/v1/account/login", { body: { username: "lena", password } });
      expect(login.status).toBeGreaterThanOrEqual(400);
    }
    const recover = await call("/v1/account/recover", {
      body: { username: "lena", recoveryCode: "none", newPassword: PASSWORD },
    });
    expect(recover.status).toBe(401);
    const change = await call("/v1/account/password", {
      body: { oldPassword: "none", newPassword: PASSWORD },
      token: session,
    });
    expect(change.body.code).toBe("no_password");
  });

  it("wird nur mit einer frischen eigenen Anmeldung gelöscht", async () => {
    const { call, sso, session, advance, db } = await account();
    const remove = (body: unknown) => call("/v1/account/delete", { body, token: session });
    const old = await token("apple");
    expect((await remove({ password: "none" })).body.code).toBe("sso_required");
    await sso("google", await token("google"), { username: "max" });
    const other = { provider: "google", idToken: await token("google"), nonce: NONCE };
    expect((await remove(other)).body.code).toBe("sso_other_account");
    advance(FRESH_SSO_MS + 1000);
    const late = await remove({ provider: "apple", idToken: old, nonce: NONCE });
    expect([late.status, late.body.code]).toEqual([403, "sso_expired"]);
    const fresh = await token("apple", { iat: NOW / 1000 + 600 });
    expect((await remove({ provider: "apple", idToken: fresh, nonce: NONCE })).status).toBe(200);
    expect(db.raw.prepare("SELECT provider FROM identities").all()).toEqual([{ provider: "google" }]);
    expect((await sso("apple", fresh)).body.code).toBe("sso_new");
  });

  it("widerruft beim Löschen die Anmeldung mit Apple", async () => {
    const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, [
      "sign",
      "verify",
    ])) as CryptoKeyPair;
    const der = Buffer.from((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
    const keys = {
      APPLE_SIGNIN_KEY: `-----BEGIN PRIVATE KEY-----\n${der.toString("base64")}\n-----END PRIVATE KEY-----`,
      APPLE_SIGNIN_KEY_ID: "KEY1234567",
      APPLE_TEAM_ID: "TEAM123456",
    };
    const remove = async (vars: Partial<Env>, code?: string, broken = false) => {
      const test = setup({ SSO_APPLE_AUDIENCES: APPLE_APP, ...vars });
      const idToken = await token("apple");
      const { body } = await test.sso("apple", idToken, { username: "lena" });
      if (broken) test.failApple();
      const answer = await test.call("/v1/account/delete", {
        body: { provider: "apple", idToken, nonce: NONCE, authorizationCode: code },
        token: body.token,
      });
      expect(answer.status).toBe(200);
      expect(test.db.raw.prepare("SELECT id FROM accounts").all()).toEqual([]);
      return test;
    };

    const { forms, logs } = await remove(keys, "code-1");
    expect(forms).toMatchObject([
      { client_id: APPLE_APP, grant_type: "authorization_code", code: "code-1" },
      { client_id: APPLE_APP, token: "r-1", token_type_hint: "refresh_token" },
    ]);
    expect(logs.filter((line) => line.startsWith("Widerruf"))).toEqual([]);
    const [head = "", claims = "", signature = ""] = (forms[0]?.client_secret ?? "").split(".");
    const read = (value: string) => JSON.parse(Buffer.from(value, "base64url").toString());
    expect(read(head)).toMatchObject({ alg: "ES256", kid: "KEY1234567" });
    expect(read(claims)).toMatchObject({
      iss: "TEAM123456",
      sub: APPLE_APP,
      aud: "https://appleid.apple.com",
    });
    expect(
      await crypto.subtle.verify(
        { name: "ECDSA", hash: "SHA-256" },
        pair.publicKey,
        Buffer.from(signature, "base64url"),
        new TextEncoder().encode(`${head}.${claims}`),
      ),
    ).toBe(true);

    // Ohne Schlüssel oder ohne Code bleibt es beim Löschen; ein Fehler bei Apple hält es nicht auf.
    expect((await remove({}, "code-1")).forms).toEqual([]);
    expect((await remove(keys)).forms).toEqual([]);
    const failedRun = await remove(keys, "code-1", true);
    expect(failedRun.forms).toHaveLength(1);
    expect(failedRun.logs).toContain("Widerruf (apple): token: HTTP 400");
    expect(failedRun.logs.join()).not.toContain("code-1");
  });
});
