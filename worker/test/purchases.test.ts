import { describe, expect, it } from "vitest";
import { sha256Hex } from "../src/accounts";
import { ensureSchema } from "../src/db";
import { handle } from "../src/index";
import { planOf } from "../src/purchases";
import type { Env } from "../src/types";
import { env, fakeDeps, geminiText, jsonResponse } from "./helpers";
import { memoryDatabase } from "./sqlite";

const NOW = Date.UTC(2026, 11, 23, 12); // Mittwoch
const HOUR = 3600 * 1000;
const DAY = 24 * HOUR;

const ES256 = { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" };
const RS256 = {
  name: "RSASSA-PKCS1-v1_5",
  modulusLength: 2048,
  publicExponent: new Uint8Array([1, 0, 1]),
  hash: "SHA-256",
};
const pair = async (algorithm: typeof ES256 | typeof RS256) =>
  (await crypto.subtle.generateKey(algorithm, true, ["sign", "verify"])) as CryptoKeyPair;
const apple = await pair(ES256);
const google = await pair(RS256);
const pem = async (key: CryptoKey) => {
  const der = (await crypto.subtle.exportKey("pkcs8", key)) as ArrayBuffer;
  const text = btoa(String.fromCharCode(...new Uint8Array(der)));
  return `-----BEGIN PRIVATE KEY-----\n${text.replace(/(.{64})/g, "$1\n")}\n-----END PRIVATE KEY-----\n`;
};

const STORES: Partial<Env> = {
  APPLE_IAP_KEY: await pem(apple.privateKey),
  APPLE_IAP_KEY_ID: "KEY1",
  APPLE_IAP_ISSUER_ID: "issuer-1",
  STORE_BUNDLE_ID: "app.test",
  GOOGLE_PLAY_KEY: JSON.stringify({
    client_email: "pruefer@example.com",
    private_key: await pem(google.privateKey),
  }),
  STORE_PACKAGE_NAME: "app.test",
};

const part = (value: unknown) => Buffer.from(JSON.stringify(value)).toString("base64url");
const jws = (value: unknown) => `e30.${part(value)}.c2ln`;
const GOOGLE_PURCHASE = "google-token-0123456789";

interface AppleState {
  status: number;
  expires: number;
  grace?: number;
  product?: string;
  bundle?: string;
  sandbox?: boolean;
}

async function setup(vars: Partial<Env> = STORES) {
  const db = memoryDatabase();
  await ensureSchema(db);
  let clock = NOW;
  let down = false;
  let appleState: AppleState | null = { status: 1, expires: NOW + 30 * DAY };
  // biome-ignore lint/suspicious/noExplicitAny: Antwort des Stores
  let googleState: any = null;
  let googleStatus = 200;
  const calls: { url: string; init?: RequestInit }[] = [];

  const storeAnswer = (url: string): Response => {
    if (down) return new Response("kaputt", { status: 503 });
    if (url.includes("storekit")) {
      const sandbox = url.includes("sandbox");
      if (!appleState || sandbox !== (appleState.sandbox ?? false))
        return jsonResponse(404, { errorCode: 4040010, errorMessage: "Transaction id not found." });
      const { status, expires, grace, product = "plus_yearly", bundle = "app.test" } = appleState;
      return jsonResponse(200, {
        bundleId: bundle,
        data: [
          {
            lastTransactions: [
              {
                status,
                signedTransactionInfo: jws({
                  productId: product,
                  originalTransactionId: "100",
                  expiresDate: expires,
                }),
                signedRenewalInfo: jws({ gracePeriodExpiresDate: grace }),
              },
            ],
          },
        ],
      });
    }
    if (url.includes("oauth2")) return jsonResponse(200, { access_token: "zugang" });
    return jsonResponse(googleStatus, googleState);
  };

  const call = async (path: string, bearer: string, body: unknown) => {
    const deps = {
      ...fakeDeps([]),
      now: () => clock,
      fetch: (async (input: string | URL, init?: RequestInit) => {
        const url = String(input);
        if (!/storekit|oauth2|androidpublisher/.test(url))
          return geminiText('{"punkte": ["Locker bleiben."]}');
        calls.push({ url, init });
        return storeAnswer(url);
      }) as unknown as typeof fetch,
    };
    const response = await handle(
      new Request(`https://coach-ai.example.workers.dev${path}`, {
        method: "POST",
        headers: { authorization: `Bearer ${bearer}`, "content-type": "application/json" },
        body: JSON.stringify(body),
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
    calls,
    call,
    account: async (name: string, open = true) => {
      const token = `s1.${name.padEnd(43, "x")}`;
      db.raw
        .prepare(
          "INSERT INTO accounts (id, username, display_name, pw_hash, recovery_hash, created_at) VALUES (?,?,?,?,?,?)",
        )
        .run(name, name, name, "none", "none", clock);
      if (open) db.raw.prepare("INSERT INTO identities VALUES ('apple', ?, ?, ?)").run(name, name, clock);
      db.raw
        .prepare("INSERT INTO sessions VALUES (?, ?, 'Test', ?, ?)")
        .run(await sha256Hex(token), name, clock, clock);
      return token;
    },
    ask: (bearer: string, task: string) => call("/v1/ai/generate", bearer, { task }),
    link: (bearer: string, purchase = "2000", store = "apple") =>
      call("/v1/account/purchase", bearer, { store, purchase }),
    advance: (ms: number) => {
      clock += ms;
    },
    setDown: (value: boolean) => {
      down = value;
    },
    setApple: (value: AppleState | null) => {
      appleState = value;
    },
    setGoogle: (value: unknown, status = 200) => {
      googleState = value;
      googleStatus = status;
    },
  };
}

describe("Kauf prüfen", () => {
  it("fragt Apple mit gültig signiertem Zugang und schaltet frei", async () => {
    const { account, ask, link, calls } = await setup();
    const lena = await account("lena");
    expect((await ask(lena, "coach_chat")).body.code).toBe("plus_required");
    const linked = await link(lena);
    expect(linked).toEqual({ status: 200, body: { plan: "plus", expiresAt: NOW + 30 * DAY } });
    expect((await ask(lena, "daily_note")).status).toBe(200);

    expect(calls[0]?.url).toBe("https://api.storekit.apple.com/inApps/v1/subscriptions/2000");
    const token = new Headers(calls[0]?.init?.headers).get("authorization")?.slice(7) ?? "";
    const [head = "", claims = "", signature = ""] = token.split(".");
    const read = (text: string) => JSON.parse(Buffer.from(text, "base64url").toString());
    expect(read(head)).toEqual({ alg: "ES256", kid: "KEY1", typ: "JWT" });
    expect(read(claims)).toMatchObject({ iss: "issuer-1", aud: "appstoreconnect-v1", bid: "app.test" });
    expect(
      await crypto.subtle.verify(
        ES256,
        apple.publicKey,
        Uint8Array.from(Buffer.from(signature, "base64url")),
        new TextEncoder().encode(`${head}.${claims}`),
      ),
    ).toBe(true);
  });

  it("nimmt Käufe aus Apples Testumgebung an, die der echte Store nicht kennt", async () => {
    const { account, link, setApple, calls } = await setup();
    setApple({ status: 1, expires: NOW + HOUR, sandbox: true });
    expect((await link(await account("pruefer"))).body.plan).toBe("plus");
    expect(calls.map((item) => new URL(item.url).host)).toEqual([
      "api.storekit.apple.com",
      "api.storekit-sandbox.apple.com",
    ]);
  });

  it.each([
    ["abgelaufen", { status: 2, expires: NOW - DAY }],
    ["Zahlung offen", { status: 3, expires: NOW - DAY }],
    ["erstattet, obwohl das Datum noch läuft", { status: 5, expires: NOW + 30 * DAY }],
  ])("Apple, %s: kein Abo", async (_, state) => {
    const { account, link, setApple } = await setup();
    setApple(state);
    expect((await link(await account("lena"))).body).toEqual({ plan: "free", expiresAt: null });
  });

  it("Apple, Kulanzzeit: Zugang bis zu deren Ende", async () => {
    const { account, link, setApple } = await setup();
    setApple({ status: 4, expires: NOW - DAY, grace: NOW + 5 * DAY });
    expect((await link(await account("lena"))).body.expiresAt).toBe(NOW + 5 * DAY);
  });

  it("lehnt fremde Apps, fremde Produkte und erfundene Käufe ab", async () => {
    const { account, link, setApple } = await setup();
    const lena = await account("lena");
    setApple({ status: 1, expires: NOW + DAY, bundle: "app.fremd" });
    expect((await link(lena)).body.code).toBe("purchase_unknown");
    setApple({ status: 1, expires: NOW + DAY, product: "etwas_anderes" });
    expect((await link(lena)).body.code).toBe("purchase_unknown");
    setApple(null);
    expect((await link(lena)).body.code).toBe("purchase_unknown");
    for (const purchase of ["../../x", "", "abc"]) expect((await link(lena, purchase)).status).toBe(400);
    expect((await link(lena, "1", "amazon")).status).toBe(400);
  });

  it("Google: läuft, gekündigt bis zum Ende, pausiert, ungültig", async () => {
    const { account, link, setGoogle, calls } = await setup();
    const lena = await account("lena");
    const state = (name: string) => ({
      subscriptionState: `SUBSCRIPTION_STATE_${name}`,
      lineItems: [{ productId: "plus_monthly", expiryTime: new Date(NOW + 3 * DAY).toISOString() }],
    });
    for (const [name, plan] of [
      ["ACTIVE", "plus"],
      ["CANCELED", "plus"],
      ["IN_GRACE_PERIOD", "plus"],
      ["PAUSED", "free"],
      ["ON_HOLD", "free"],
      ["PENDING", "free"],
      ["EXPIRED", "free"],
    ] as const) {
      setGoogle(state(name));
      expect((await link(lena, GOOGLE_PURCHASE, "google")).body.plan, name).toBe(plan);
    }
    expect(calls[1]?.url).toBe(
      `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/app.test/purchases/subscriptionsv2/tokens/${GOOGLE_PURCHASE}`,
    );
    setGoogle({}, 410);
    expect((await link(lena, GOOGLE_PURCHASE, "google")).body.code).toBe("purchase_unknown");
  });

  it("Google: Wechsel der Laufzeit ersetzt den alten Kauf", async () => {
    const { account, link, setGoogle, db } = await setup();
    const lena = await account("lena");
    const lineItems = [{ productId: "plus_monthly", expiryTime: new Date(NOW + DAY).toISOString() }];
    setGoogle({ subscriptionState: "SUBSCRIPTION_STATE_ACTIVE", lineItems });
    await link(lena, GOOGLE_PURCHASE, "google");
    setGoogle({
      subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
      lineItems,
      linkedPurchaseToken: GOOGLE_PURCHASE,
    });
    await link(lena, "neuer-token-0123456789", "google");
    expect(db.raw.prepare("SELECT id FROM purchases").all()).toEqual([{ id: "neuer-token-0123456789" }]);
  });

  it("ein Abo gehört zu einem Konto, bis dieses gelöscht ist", async () => {
    const { account, link, ask, db } = await setup();
    const [lena, max] = [await account("lena"), await account("max")];
    await link(lena);
    const second = await link(max);
    expect([second.status, second.body.code]).toEqual([409, "purchase_in_use"]);
    expect((await ask(max, "coach_chat")).status).toBe(403);
    db.raw.exec("DELETE FROM purchases WHERE account_id = 'lena'");
    expect((await link(max)).body.plan).toBe("plus");
  });

  it("Ausfall des Stores heißt später noch einmal, ohne Einzelheiten zu verraten", async () => {
    const { account, link, setDown } = await setup();
    setDown(true);
    const answer = await link(await account("lena"));
    expect([answer.status, answer.body.code]).toEqual([502, "store_down"]);
    expect(answer.body.error).not.toContain("503");
  });

  it("braucht ein Konto und einen eingerichteten Store, höchstens 20 Versuche am Tag", async () => {
    const { account, link } = await setup({ ...STORES, APPLE_IAP_KEY: undefined });
    expect((await link("falsch")).status).toBe(401);
    const lena = await account("lena");
    expect((await link(lena)).body.code).toBe("store_unavailable");
    for (let i = 0; i < 19; i++) await link(lena);
    expect((await link(lena)).body.code).toBe("rate_limited");
  });
});

describe("Stand nachführen", () => {
  it("merkt eine Verlängerung nach dem Ablauf selbst", async () => {
    const { account, link, ask, setApple, advance, calls } = await setup();
    const lena = await account("lena");
    setApple({ status: 1, expires: NOW + 2 * HOUR });
    await link(lena);
    setApple({ status: 1, expires: NOW + 30 * DAY });
    advance(3 * HOUR);
    expect((await ask(lena, "daily_note")).status).toBe(200);
    expect((await ask(lena, "daily_note")).status).toBe(200);
    expect(calls).toHaveLength(2);
  });

  it("fragt nach dem Ablauf sofort, auch kurz nach der letzten Prüfung", async () => {
    const { account, link, ask, setApple, advance, calls } = await setup();
    const lena = await account("lena");
    setApple({ status: 1, expires: NOW + HOUR / 2 });
    await link(lena);
    setApple({ status: 1, expires: NOW + 30 * DAY });
    advance(HOUR / 2 + 1000);
    expect((await ask(lena, "daily_note")).status).toBe(200);
    expect(calls).toHaveLength(2);
  });

  it("fragt bei einem Ausfall nach dem Ablauf erst nach fünf Minuten erneut, danach stündlich", async () => {
    const { account, link, ask, setApple, setDown, advance, calls } = await setup();
    const lena = await account("lena");
    setApple({ status: 1, expires: NOW + HOUR / 2 });
    await link(lena);
    const askedAfter = async (minutes: number) => {
      advance(minutes * 60 * 1000);
      await ask(lena, "ping");
      return calls.length;
    };
    setDown(true);
    expect(await askedAfter(31)).toBe(2);
    expect(await askedAfter(4)).toBe(2);
    expect(await askedAfter(1)).toBe(3);
    setDown(false);
    expect(await askedAfter(5)).toBe(4);
    expect(await askedAfter(59)).toBe(4);
    expect(await askedAfter(1)).toBe(5);
  });

  it("hält bei einem Ausfall die letzte Prüfung fest und merkt nur den nächsten Versuch vor", async () => {
    const { db, account, link, ask, setDown, advance } = await setup();
    const lena = await account("lena");
    await link(lena);
    const state = () => db.raw.prepare("SELECT checked_at, retry_at FROM purchases").get();
    setDown(true);
    advance(DAY);
    await ask(lena, "ping");
    expect(state()).toEqual({ checked_at: NOW, retry_at: NOW + DAY + 5 * 60 * 1000 });
    setDown(false);
    advance(5 * 60 * 1000);
    await ask(lena, "ping");
    expect(state()).toEqual({ checked_at: NOW + DAY + 5 * 60 * 1000, retry_at: 0 });
  });

  it("fragt bei gleichzeitigen Anfragen nur einmal nach", async () => {
    const { db, account, link, setApple, calls } = await setup();
    setApple({ status: 1, expires: NOW + HOUR / 2 });
    await link(await account("lena"));
    let asked = 0;
    const deps = {
      ...fakeDeps([], NOW + HOUR),
      fetch: (async () => {
        asked++;
        return new Response("kaputt", { status: 503 });
      }) as unknown as typeof fetch,
    };
    const plan = () => planOf({ ...env, ...STORES }, db, "lena", deps);
    await Promise.all([plan(), plan(), plan()]);
    expect(calls).toHaveLength(1);
    expect(asked).toBe(1);
  });

  it("versucht es nach 60 Tagen bei einem Ausfall nur noch einmal", async () => {
    const { account, link, ask, setDown, advance, calls } = await setup();
    const lena = await account("lena");
    await link(lena);
    setDown(true);
    advance(100 * DAY);
    await ask(lena, "ping");
    advance(HOUR);
    await ask(lena, "ping");
    expect(calls).toHaveLength(2);
  });

  it("ergänzt die Spalte für den nächsten Versuch in einer vorhandenen Datenbank", async () => {
    const db = memoryDatabase();
    db.raw.exec(
      `CREATE TABLE purchases (store TEXT NOT NULL, id TEXT NOT NULL, account_id TEXT NOT NULL,
         expires_at INTEGER NOT NULL, checked_at INTEGER NOT NULL, PRIMARY KEY (store, id))`,
    );
    db.raw.prepare("INSERT INTO purchases VALUES ('apple', '100', 'lena', 2, 1)").run();
    await ensureSchema(db);
    await ensureSchema({ ...db });
    expect(db.raw.prepare("SELECT checked_at, retry_at FROM purchases").get()).toEqual({
      checked_at: 1,
      retry_at: 0,
    });
  });

  it("fragt nach einem Ausfall vor dem Ablauf auch nach mehr als 60 Tagen noch einmal", async () => {
    const { account, link, ask, setApple, setDown, advance, calls } = await setup();
    const lena = await account("lena");
    setApple({ status: 1, expires: NOW + 2 * DAY });
    await link(lena);
    setDown(true);
    advance(25 * HOUR);
    await ask(lena, "ping");
    setDown(false);
    setApple({ status: 1, expires: NOW + 200 * DAY });
    advance(90 * DAY);
    expect((await ask(lena, "daily_note")).status).toBe(200);
    expect(calls).toHaveLength(3);
  });

  it("vergisst den vorgemerkten Versuch, wenn der Kauf neu verbunden wird", async () => {
    const { db, account, link, ask, setDown, advance } = await setup();
    const lena = await account("lena");
    await link(lena);
    setDown(true);
    advance(DAY);
    await ask(lena, "ping");
    setDown(false);
    await link(lena);
    expect(db.raw.prepare("SELECT retry_at FROM purchases").get()).toEqual({ retry_at: 0 });
  });

  it("merkt eine Rückerstattung spätestens nach einem Tag", async () => {
    const { account, link, ask, setApple, advance } = await setup();
    const lena = await account("lena");
    await link(lena);
    setApple({ status: 5, expires: NOW + 30 * DAY });
    expect((await ask(lena, "daily_note")).status).toBe(200);
    advance(DAY);
    expect((await ask(lena, "daily_note")).body.code).toBe("plus_required");
    expect((await ask(lena, "daily_note")).body.code).toBe("plus_required");
  });

  it("sperrt bei einem Ausfall niemanden vor dem bezahlten Ende und fragt bald wieder", async () => {
    const { account, link, ask, setDown, advance, calls } = await setup();
    const lena = await account("lena");
    await link(lena);
    setDown(true);
    advance(DAY);
    expect((await ask(lena, "daily_note")).status).toBe(200);
    expect((await ask(lena, "daily_note")).status).toBe(200);
    expect(calls).toHaveLength(2);
    advance(5 * 60 * 1000);
    await ask(lena, "daily_note");
    expect(calls).toHaveLength(3);
  });

  it("fragt nach 60 Tagen ohne Verlängerung nicht mehr", async () => {
    const { account, link, ask, setApple, advance, calls } = await setup();
    const lena = await account("lena");
    await link(lena);
    setApple({ status: 2, expires: NOW + 30 * DAY });
    advance(31 * DAY);
    await ask(lena, "ping");
    advance(100 * DAY);
    await ask(lena, "ping");
    expect(calls).toHaveLength(2);
  });
});

describe("KI je Tarif", () => {
  it("kostenlos: drei Mahlzeiten je Woche, zusammen gezählt, montags neu", async () => {
    const { account, ask, advance } = await setup();
    const lena = await account("lena");
    for (const task of ["meal_analyze", "nutrition_label", "meal_leftovers"])
      expect((await ask(lena, task)).body.code, task).not.toBe("plus_required");
    const blocked = await ask(lena, "meal_analyze");
    expect([blocked.status, blocked.body.code, blocked.body.limit]).toEqual([403, "plus_required", 3]);
    // Berichtigen geht danach noch.
    expect((await ask(lena, "meal_amend")).body.code).not.toBe("plus_required");
    advance(4 * DAY); // Sonntag
    expect((await ask(lena, "meal_analyze")).body.code).toBe("plus_required");
    advance(DAY);
    expect((await ask(lena, "meal_analyze")).body.code).not.toBe("plus_required");
  });

  it("die Aufgabe im Abo zählt nicht gegen das Tageslimit, wenn sie gesperrt ist", async () => {
    const { account, ask } = await setup({ ...STORES, AI_OPEN_DAILY_LIMIT: "1" });
    const lena = await account("lena");
    for (let i = 0; i < 3; i++) expect((await ask(lena, "daily_note")).status).toBe(403);
    expect((await ask(lena, "ping")).status).toBe(200);
  });

  it("im Abo zwei Trainingspläne je Monat", async () => {
    const { db } = await setup();
    const { reserveOpen } = await import("../src/quota");
    const plan = (now: number, tier: "free" | "plus") =>
      reserveOpen(env, db, "apple:x", "gym_plan", now, tier);
    expect((await plan(NOW, "free")).ok).toBe(true);
    expect(await plan(NOW, "free")).toMatchObject({
      ok: false,
      status: 403,
      body: { code: "plus_required" },
    });
    expect((await plan(NOW, "plus")).ok).toBe(true);
    const second = await plan(NOW, "plus");
    expect(second.ok).toBe(true);
    expect(await plan(NOW, "plus")).toMatchObject({
      ok: false,
      status: 429,
      body: { code: "quota_exceeded" },
    });
    // Scheitert die KI, ist der Plan nicht verbraucht.
    if (second.ok) await second.refund();
    expect((await plan(NOW, "plus")).ok).toBe(true);
    expect((await plan(Date.UTC(2027, 0, 1), "plus")).ok).toBe(true);
  });

  it("Eingeladene und Server ohne Abo bleiben wie bisher", async () => {
    const { account, ask } = await setup();
    expect((await ask(await account("gast", false), "daily_note")).status).toBe(200);
    const before = await setup({});
    expect((await before.ask(await before.account("lena"), "daily_note")).status).toBe(200);
  });
});
