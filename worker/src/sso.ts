/**
 * Anmelden mit Apple und Google: prüft das ID-Token, das die App vom Anbieter bekommt (OpenID Connect, RS256).
 *
 * - Die öffentlichen Schlüssel kommen von festen Adressen (nie aus dem Token) und bleiben je Isolate eine Stunde im
 *   Speicher. Ein unbekannter Schlüssel lädt sie höchstens einmal je Minute neu.
 * - Gültig ist ein Token nur für die eigenen Apps (`SSO_APPLE_AUDIENCES`, `SSO_GOOGLE_AUDIENCES`). Ohne diese Angaben
 *   ist die Anmeldung mit diesem Anbieter aus; der private Server bleibt so bei Einladungen.
 * - Die App erzeugt eine Zufallszahl und gibt dem Anbieter nur deren SHA-256. Ein abgefangenes Token allein genügt
 *   deshalb nicht.
 * - Weiter geht nur die Kennung des Anbieters (`sub`). E-Mail und Name im Token werden weder gelesen noch gespeichert.
 */
import { signedToken } from "./jwt";
import type { Deps, Env } from "./types";

export type SsoProvider = "apple" | "google";

interface ProviderConfig {
  issuers: string[];
  keysURL: string;
  audiences: (env: Env) => string | undefined;
}

// Aus den OpenID-Beschreibungen beider Anbieter (`/.well-known/openid-configuration`, Stand 24.12.2026). Google nennt
// sich in älteren Tokens auch ohne `https://`.
const PROVIDERS: Record<SsoProvider, ProviderConfig> = {
  apple: {
    issuers: ["https://appleid.apple.com"],
    keysURL: "https://appleid.apple.com/auth/keys",
    audiences: (env) => env.SSO_APPLE_AUDIENCES,
  },
  google: {
    issuers: ["https://accounts.google.com", "accounts.google.com"],
    keysURL: "https://www.googleapis.com/oauth2/v3/certs",
    audiences: (env) => env.SSO_GOOGLE_AUDIENCES,
  },
};

const KEYS_TTL_MS = 60 * 60 * 1000;
const KEYS_RETRY_MS = 60 * 1000;
const KEYS_TIMEOUT_MS = 8_000;
const CLOCK_SKEW_MS = 5 * 60 * 1000;
const MAX_TOKEN = 6_000;

export type SsoFailure = "unavailable" | "invalid" | "expired" | "provider_down";
export type SsoResult =
  | { ok: true; provider: SsoProvider; audience: string; subject: string; issuedAt: number }
  | { ok: false; reason: SsoFailure };

/** Prüft Anmeldedaten aus dem Body einer Anfrage (`provider`, `idToken`, `nonce`). */
export type SsoVerifier = (body: Record<string, unknown>) => Promise<SsoResult>;

type Key = JsonWebKey & { kid?: string };
interface CachedKeys {
  keys: Key[];
  loadedAt: number;
}

/** Je Laufzeitumgebung; im Betrieb gibt es genau eine (`defaultDeps`). */
const cache = new WeakMap<Deps, Map<string, CachedKeys>>();

function decode(part: string): Uint8Array {
  return Uint8Array.from(atob(part.replace(/-/g, "+").replace(/_/g, "/")), (char) => char.charCodeAt(0));
}

function decodeObject(part: string): Record<string, unknown> | null {
  try {
    const value: unknown = JSON.parse(new TextDecoder().decode(decode(part)));
    return typeof value === "object" && value !== null && !Array.isArray(value)
      ? (value as Record<string, unknown>)
      : null;
  } catch {
    return null;
  }
}

async function findKey(url: string, kid: string, deps: Deps): Promise<Key | null> {
  const store = cache.get(deps) ?? new Map<string, CachedKeys>();
  cache.set(deps, store);
  const cached = store.get(url);
  const age = cached ? deps.now() - cached.loadedAt : Number.POSITIVE_INFINITY;
  const known = cached?.keys.find((key) => key.kid === kid);
  if (known && age < KEYS_TTL_MS) return known;
  if (cached && age < KEYS_RETRY_MS) return null;
  const response = await deps.fetch(url, { signal: AbortSignal.timeout(KEYS_TIMEOUT_MS) });
  if (!response.ok) throw new Error(`Schlüssel: HTTP ${response.status}`);
  const { keys } = (await response.json()) as { keys?: Key[] };
  if (!Array.isArray(keys)) throw new Error("Schlüssel: unerwartete Antwort");
  store.set(url, { keys, loadedAt: deps.now() });
  return keys.find((key) => key.kid === kid) ?? null;
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

const failed = (reason: SsoFailure): SsoResult => ({ ok: false, reason });

export function ssoVerifier(env: Env, deps: Deps): SsoVerifier {
  return async ({ provider, idToken, nonce }) => {
    if (provider !== "apple" && provider !== "google") return failed("invalid");
    const config = PROVIDERS[provider];
    const audiences = (config.audiences(env) ?? "")
      .split(",")
      .map((item) => item.trim())
      .filter(Boolean);
    if (audiences.length === 0) return failed("unavailable");
    if (typeof idToken !== "string" || idToken.length > MAX_TOKEN) return failed("invalid");
    if (typeof nonce !== "string" || nonce.length < 16 || nonce.length > 200) return failed("invalid");
    const parts = idToken.split(".");
    if (parts.length !== 3) return failed("invalid");
    const [head = "", payload = "", signature = ""] = parts;
    const header = decodeObject(head);
    const claims = decodeObject(payload);
    if (!header || !claims || header.alg !== "RS256" || typeof header.kid !== "string")
      return failed("invalid");

    // Billige Prüfungen zuerst: Fremde Tokens lösen so keinen Abruf der Schlüssel aus.
    if (typeof claims.iss !== "string" || !config.issuers.includes(claims.iss)) return failed("invalid");
    if (typeof claims.aud !== "string" || !audiences.includes(claims.aud)) return failed("invalid");
    if (claims.nonce !== (await sha256Hex(nonce))) return failed("invalid");
    if (typeof claims.sub !== "string" || !claims.sub || claims.sub.length > 255) return failed("invalid");
    if (typeof claims.exp !== "number" || typeof claims.iat !== "number") return failed("invalid");
    if (claims.iat * 1000 > deps.now() + CLOCK_SKEW_MS) return failed("invalid");
    if (claims.exp * 1000 <= deps.now()) return failed("expired");

    let key: Key | null;
    try {
      key = await findKey(config.keysURL, header.kid, deps);
    } catch (error) {
      deps.log(`Anmeldung (${provider}): ${error instanceof Error ? error.message : "Fehler"}`);
      return failed("provider_down");
    }
    if (key?.kty !== "RSA") return failed("invalid");
    try {
      const algorithm = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
      const imported = await crypto.subtle.importKey(
        "jwk",
        { kty: "RSA", n: key.n, e: key.e },
        algorithm,
        false,
        ["verify"],
      );
      const signed = new TextEncoder().encode(`${head}.${payload}`);
      if (!(await crypto.subtle.verify(algorithm.name, imported, decode(signature), signed)))
        return failed("invalid");
    } catch {
      return failed("invalid");
    }
    return { ok: true, provider, audience: claims.aud, subject: claims.sub, issuedAt: claims.iat * 1000 };
  };
}

/** Widerruft die Anmeldung mit Apple; [audience] stammt aus dem geprüften ID-Token derselben Anmeldung. */
export type AppleRevoker = (audience: string, code: unknown) => Promise<void>;

/**
 * Beim Löschen eines Kontos verlangt Apple, auch die Anmeldung zu widerrufen. Der Einmal-Code der Bestätigung (fünf
 * Minuten gültig) wird dafür gegen ein Token getauscht und dieses sofort widerrufen; gespeichert wird nichts. Fehler
 * landen nur im Protokoll: Das Konto ist da schon gelöscht.
 */
export function appleRevoker(env: Env, deps: Deps): AppleRevoker {
  return async (audience, code) => {
    const { APPLE_SIGNIN_KEY: key, APPLE_SIGNIN_KEY_ID: kid, APPLE_TEAM_ID: team } = env;
    if (!key || !kid || !team || typeof code !== "string" || !code || code.length > 1_000) return;
    try {
      const seconds = Math.floor(deps.now() / 1000);
      const secret = await signedToken(
        { alg: "ES256", kid },
        { iss: team, iat: seconds, exp: seconds + 300, aud: "https://appleid.apple.com", sub: audience },
        key,
      );
      const post = async (path: string, fields: Record<string, string>) => {
        const response = await deps.fetch(`https://appleid.apple.com/auth/${path}`, {
          method: "POST",
          headers: { "content-type": "application/x-www-form-urlencoded" },
          body: new URLSearchParams({ client_id: audience, client_secret: secret, ...fields }).toString(),
          signal: AbortSignal.timeout(KEYS_TIMEOUT_MS),
        });
        if (!response.ok) throw new Error(`${path}: HTTP ${response.status}`);
        return response;
      };
      const exchanged = await post("token", { grant_type: "authorization_code", code });
      const { refresh_token: token } = (await exchanged.json()) as { refresh_token?: string };
      if (!token) throw new Error("token: unerwartete Antwort");
      await post("revoke", { token, token_type_hint: "refresh_token" });
    } catch (error) {
      deps.log(`Widerruf (apple): ${error instanceof Error ? error.message : "Fehler"}`);
    }
  };
}
