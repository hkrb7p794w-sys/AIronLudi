/**
 * Abo der Store-Ausgabe: fragt Apple bzw. Google selbst, ob ein Abo läuft. Die Angabe der App allein gilt nichts.
 *
 * - Die App schickt nur die Kaufkennung (Apple: Transaktion, Google: Kauf-Token). Alles andere kommt über TLS direkt vom
 *   Store, deshalb müssen dessen signierte Angaben hier nicht noch einmal geprüft werden.
 * - Ein Kauf gehört zu genau einem Konto. So lässt sich ein Abo nicht mit vielen Konten teilen.
 * - Verlängerungen und Rückerstattungen merkt der Worker selbst: Er fragt nach Ablauf und sonst einmal am Tag nach.
 *   Antwortet der Store nicht, gilt der letzte Stand bis zum bezahlten Ende.
 * - Eingeschaltet ist die Unterscheidung kostenlos/Abo erst, wenn ein Store eingerichtet ist (`docs/einrichtung.md`).
 *
 * POST /v1/account/purchase {store: "apple"|"google", purchase} → {plan, expiresAt}
 */
import type { SqlDatabase } from "./db";
import type { Deps, Env } from "./types";

export type Store = "apple" | "google";
export type Plan = "free" | "plus";

const PRODUCTS = new Set(["plus_yearly", "plus_monthly"]);
const APPLE_HOSTS = ["https://api.storekit.apple.com", "https://api.storekit-sandbox.apple.com"];
/** `INVALID_TRANSACTION_ID` und die beiden `…_NOT_FOUND` der App Store Server API. */
const APPLE_UNKNOWN = new Set([4000006, 4040005, 4040010]);
const GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token";
const GOOGLE_API = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications";
/** „Gekündigt“ läuft bis zum bezahlten Ende weiter; pausiert, gesperrt und offen dagegen nicht. */
const GOOGLE_ACCESS = new Set([
  "SUBSCRIPTION_STATE_ACTIVE",
  "SUBSCRIPTION_STATE_IN_GRACE_PERIOD",
  "SUBSCRIPTION_STATE_CANCELED",
]);
const TIMEOUT_MS = 8_000;
const HOUR = 3600 * 1000;
const RECHECK_ACTIVE_MS = 24 * HOUR;
const RECHECK_EXPIRED_MS = HOUR;
/** Nach einem Ausfall des Stores früher noch einmal fragen. */
const RETRY_MS = 5 * 60 * 1000;
/** So lange nach dem Ende kann eine geplatzte Zahlung noch nachgeholt werden. */
const GIVE_UP_MS = 60 * 24 * HOUR;

/** Der Store hat nicht oder unbrauchbar geantwortet; über den Kauf sagt das nichts. */
export class StoreUnavailable extends Error {}

export interface StorePurchase {
  /** Bleibt über alle Verlängerungen gleich. */
  id: string;
  /** Ende des Zugangs in ms; 0 = kein Zugang. */
  expiresAt: number;
  /** Google: Kauf, den dieser ersetzt (Wechsel der Laufzeit). */
  replaces?: string;
}

export const storeReady = (env: Env, store: Store): boolean =>
  store === "apple"
    ? Boolean(env.APPLE_IAP_KEY && env.APPLE_IAP_KEY_ID && env.APPLE_IAP_ISSUER_ID && env.STORE_BUNDLE_ID)
    : Boolean(env.GOOGLE_PLAY_KEY && env.STORE_PACKAGE_NAME);

/** Gibt es hier schon ein Abo zu kaufen? Vorher gelten für offene Konten einheitliche Grenzen. */
export const hasPlans = (env: Env): boolean => storeReady(env, "apple") || storeReady(env, "google");

const base64url = (bytes: Uint8Array): string =>
  btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
const encode = (value: unknown): string => base64url(new TextEncoder().encode(JSON.stringify(value)));

async function signedToken(header: { alg: "ES256" | "RS256"; kid?: string }, claims: object, pem: string) {
  const der = Uint8Array.from(atob(pem.replace(/\\n/g, "\n").replace(/-----[^-]+-----|\s/g, "")), (char) =>
    char.charCodeAt(0),
  );
  const algorithm =
    header.alg === "ES256"
      ? { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" }
      : { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
  const key = await crypto.subtle.importKey("pkcs8", der, algorithm, false, ["sign"]);
  const text = `${encode({ ...header, typ: "JWT" })}.${encode(claims)}`;
  const signature = await crypto.subtle.sign(algorithm, key, new TextEncoder().encode(text));
  return `${text}.${base64url(new Uint8Array(signature))}`;
}

/** Inhalt eines Tokens, das direkt vom Store kam. */
function payload(token: unknown): Record<string, unknown> {
  const part = typeof token === "string" ? (token.split(".")[1] ?? "") : "";
  const bytes = Uint8Array.from(atob(part.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
  return JSON.parse(new TextDecoder().decode(bytes)) as Record<string, unknown>;
}

interface AppleStatus {
  bundleId?: string;
  data?: {
    lastTransactions?: { status?: number; signedTransactionInfo?: string; signedRenewalInfo?: string }[];
  }[];
}

async function askApple(env: Env, transaction: string, deps: Deps): Promise<StorePurchase | null> {
  const seconds = Math.floor(deps.now() / 1000);
  const token = await signedToken(
    { alg: "ES256", kid: env.APPLE_IAP_KEY_ID as string },
    {
      iss: env.APPLE_IAP_ISSUER_ID,
      iat: seconds,
      exp: seconds + 300,
      aud: "appstoreconnect-v1",
      bid: env.STORE_BUNDLE_ID,
    },
    env.APPLE_IAP_KEY as string,
  );
  // Erst der echte Store, dann die Testumgebung: Apples Prüfer und TestFlight kaufen dort.
  for (const host of APPLE_HOSTS) {
    const response = await deps.fetch(`${host}/inApps/v1/subscriptions/${encodeURIComponent(transaction)}`, {
      headers: { authorization: `Bearer ${token}` },
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (!response.ok) {
      const { errorCode } = (await response.json().catch(() => ({}))) as { errorCode?: number };
      if (errorCode !== undefined && APPLE_UNKNOWN.has(errorCode)) continue;
      throw new StoreUnavailable(`Apple: HTTP ${response.status}`);
    }
    const status = (await response.json()) as AppleStatus;
    if (status.bundleId !== env.STORE_BUNDLE_ID) return null;
    let best: StorePurchase | null = null;
    for (const item of (status.data ?? []).flatMap((group) => group.lastTransactions ?? [])) {
      const info = payload(item.signedTransactionInfo);
      if (!PRODUCTS.has(String(info.productId)) || typeof info.originalTransactionId !== "string") continue;
      // 1 = läuft, 4 = Kulanzzeit nach einer geplatzten Zahlung; abgelaufen, gesperrt und erstattet zählen nicht.
      const until =
        item.status === 1
          ? info.expiresDate
          : item.status === 4
            ? payload(item.signedRenewalInfo).gracePeriodExpiresDate
            : 0;
      const expiresAt = typeof until === "number" ? until : 0;
      if (!best || expiresAt > best.expiresAt) best = { id: info.originalTransactionId, expiresAt };
    }
    return best;
  }
  return null;
}

async function askGoogle(env: Env, purchase: string, deps: Deps): Promise<StorePurchase | null> {
  const account = JSON.parse(env.GOOGLE_PLAY_KEY as string) as { client_email: string; private_key: string };
  const seconds = Math.floor(deps.now() / 1000);
  const assertion = await signedToken(
    { alg: "RS256" },
    {
      iss: account.client_email,
      scope: "https://www.googleapis.com/auth/androidpublisher",
      aud: GOOGLE_TOKEN_URL,
      iat: seconds,
      exp: seconds + 300,
    },
    account.private_key,
  );
  const login = await deps.fetch(GOOGLE_TOKEN_URL, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  if (!login.ok) throw new StoreUnavailable(`Google-Anmeldung: HTTP ${login.status}`);
  const { access_token } = (await login.json()) as { access_token?: string };
  const name = encodeURIComponent(env.STORE_PACKAGE_NAME as string);
  const response = await deps.fetch(
    `${GOOGLE_API}/${name}/purchases/subscriptionsv2/tokens/${encodeURIComponent(purchase)}`,
    { headers: { authorization: `Bearer ${access_token}` }, signal: AbortSignal.timeout(TIMEOUT_MS) },
  );
  if ([400, 404, 410].includes(response.status)) return null;
  if (!response.ok) throw new StoreUnavailable(`Google: HTTP ${response.status}`);
  const status = (await response.json()) as {
    subscriptionState?: string;
    linkedPurchaseToken?: string;
    lineItems?: { productId?: string; expiryTime?: string }[];
  };
  const ends = (status.lineItems ?? [])
    .filter((item) => PRODUCTS.has(String(item.productId)))
    .map((item) => Date.parse(item.expiryTime ?? "") || 0);
  if (ends.length === 0) return null;
  return {
    id: purchase,
    expiresAt: GOOGLE_ACCESS.has(String(status.subscriptionState)) ? Math.max(...ends) : 0,
    ...(status.linkedPurchaseToken ? { replaces: status.linkedPurchaseToken } : {}),
  };
}

/** Stand beim Store; `null`, wenn er den Kauf nicht kennt. Jeder andere Fehler ist ein Ausfall. */
async function askStore(env: Env, store: Store, purchase: string, deps: Deps): Promise<StorePurchase | null> {
  try {
    return await (store === "apple" ? askApple : askGoogle)(env, purchase, deps);
  } catch (error) {
    if (error instanceof StoreUnavailable) throw error;
    // Nur die Art des Fehlers: Meldungen könnten Teile des Schlüssels enthalten.
    throw new StoreUnavailable(`${store}: ${error instanceof Error ? error.name : "Fehler"}`);
  }
}

export type LinkResult =
  | { ok: true; plan: Plan; expiresAt: number | null }
  | { ok: false; status: number; code: string; error: string };

const refuse = (status: number, code: string, error: string): LinkResult => ({
  ok: false,
  status,
  code,
  error,
});

/** Verbindet einen Kauf mit dem angemeldeten Konto. */
export async function linkPurchase(
  env: Env,
  db: SqlDatabase,
  accountId: string,
  body: Record<string, unknown>,
  deps: Deps,
): Promise<LinkResult> {
  const { store, purchase } = body;
  if (store !== "apple" && store !== "google") return refuse(400, "invalid_purchase", "Unbekannter Store.");
  const shape = store === "apple" ? /^\d{1,32}$/ : /^[\w.-]{20,1000}$/;
  if (typeof purchase !== "string" || !shape.test(purchase))
    return refuse(400, "invalid_purchase", "Dieser Kauf ist ungültig.");
  if (!storeReady(env, store))
    return refuse(503, "store_unavailable", "Käufe lassen sich hier noch nicht prüfen.");
  let found: StorePurchase | null;
  try {
    found = await askStore(env, store, purchase, deps);
  } catch (error) {
    deps.log(`[abo] ${(error as Error).message}`);
    return refuse(
      502,
      "store_down",
      "Der Store antwortet gerade nicht. Bitte versuche es später noch einmal.",
    );
  }
  if (!found) return refuse(404, "purchase_unknown", "Der Store kennt diesen Kauf nicht.");
  const now = deps.now();
  const { meta } = await db
    .prepare(
      `INSERT INTO purchases (store, id, account_id, expires_at, checked_at) VALUES (?, ?, ?, ?, ?)
       ON CONFLICT(store, id) DO UPDATE SET expires_at = excluded.expires_at, checked_at = excluded.checked_at
       WHERE account_id = excluded.account_id`,
    )
    .bind(store, found.id, accountId, found.expiresAt, now)
    .run();
  if (!meta?.changes)
    return refuse(
      409,
      "purchase_in_use",
      "Dieses Abo gehört schon zu einem anderen Konto. Melde dich dort an, um es zu nutzen.",
    );
  if (found.replaces)
    await db
      .prepare("DELETE FROM purchases WHERE store = ? AND id = ? AND account_id = ?")
      .bind(store, found.replaces, accountId)
      .run();
  const active = found.expiresAt > now;
  return { ok: true, plan: active ? "plus" : "free", expiresAt: active ? found.expiresAt : null };
}

interface Row {
  store: Store;
  id: string;
  expires_at: number;
  checked_at: number;
}

/** Tarif eines Kontos. Fragt den Store nur, wenn der Stand alt genug ist. */
export async function planOf(env: Env, db: SqlDatabase, accountId: string, deps: Deps): Promise<Plan> {
  const now = deps.now();
  const { results } = await db
    .prepare("SELECT store, id, expires_at, checked_at FROM purchases WHERE account_id = ?")
    .bind(accountId)
    .all<Row>();
  let plan: Plan = "free";
  for (const row of results) {
    let expiresAt = row.expires_at;
    const active = expiresAt > now;
    const wait = active ? RECHECK_ACTIVE_MS : RECHECK_EXPIRED_MS;
    const worthIt = active || row.checked_at < expiresAt || now - expiresAt < GIVE_UP_MS;
    if (worthIt && now - row.checked_at >= wait && storeReady(env, row.store)) {
      expiresAt = await recheck(env, db, row, wait, deps);
    }
    if (expiresAt > now) plan = "plus";
  }
  return plan;
}

async function recheck(env: Env, db: SqlDatabase, row: Row, wait: number, deps: Deps): Promise<number> {
  const now = deps.now();
  // Zuerst vormerken: Von mehreren gleichzeitigen Anfragen fragt nur eine nach.
  const claimed = await db
    .prepare("UPDATE purchases SET checked_at = ? WHERE store = ? AND id = ? AND checked_at = ?")
    .bind(now - wait + RETRY_MS, row.store, row.id, row.checked_at)
    .run();
  if (!claimed.meta?.changes) return row.expires_at;
  try {
    const found = await askStore(env, row.store, row.id, deps);
    // Beendet ohne neues Datum (erstattet, gesperrt): Das alte Ende bleibt höchstens als Vergangenheit stehen.
    const expiresAt = found?.expiresAt || Math.min(row.expires_at, now);
    await db
      .prepare("UPDATE purchases SET expires_at = ?, checked_at = ? WHERE store = ? AND id = ?")
      .bind(expiresAt, now, row.store, row.id)
      .run();
    return expiresAt;
  } catch (error) {
    if (!(error instanceof StoreUnavailable)) throw error;
    deps.log(`[abo] ${error.message}`);
    return row.expires_at;
  }
}

export const PURCHASE_CLEANUP = [
  (db: SqlDatabase, id: string) => db.prepare("DELETE FROM purchases WHERE account_id = ?").bind(id),
];
