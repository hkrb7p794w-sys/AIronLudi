/**
 * Schutz vor jeder Anfrage: Mengengrenzen (Rate-Limit-Bindings in `wrangler.jsonc`) und Sicherheits-Kopfzeilen.
 *
 * Die Grenzen zählen je Anschluss bzw. Sitzung und Minute im Speicher von Cloudflare; gespeichert oder protokolliert
 * wird nichts. Fehlt ein Binding (Tests, lokal) oder fällt es aus, geht die Anfrage durch: Die harten Grenzen
 * (Sperre nach Fehlversuchen, KI-Kontingent) hängen nicht daran.
 */
import { bearerToken } from "./auth";
import type { Env, RateLimiter } from "./types";

const LOGIN = /^\/v1\/account\/(login|register|recover|sso)$/;
/** Laufen im Sekundentakt und haben nur kleine Folgen: Live-Stand im Squad. */
const FREQUENT = /^\/v1\/squads\/[^/]+\/state$/;
/** Kartenkacheln kommen zu Hunderten auf einmal; sie brauchen eine Anmeldung und liegen im Cache. */
const TILES = /^\/v1\/maps\/tiles\//;
/** Ohne Anmeldung; je Gerät einmal im Monat. */
const STATISTICS = /^\/v1\/statistics$/;
/** Ohne Anmeldung und mit Abruf bei einem fremden Dienst. */
const WEATHER = /^\/v1\/weather\//;

async function hash(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest).slice(0, 16)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

/** Anschluss für die Zählung: bei IPv6 das ganze /64-Netz, sonst wäre die Grenze mit einer neuen Adresse umgangen. */
export function networkOf(address: string, groups = 4): string {
  if (!address.includes(":")) return address;
  const [head = "", tail] = address.toLowerCase().split("::");
  const start = head ? head.split(":") : [];
  const end = tail ? tail.split(":") : [];
  const missing = tail === undefined ? 0 : Math.max(8 - start.length - end.length, 0);
  return [...start, ...Array(missing).fill("0"), ...end]
    .slice(0, groups)
    .map((part) => part.replace(/^0+(?=.)/, ""))
    .join(":");
}

async function exceeded(limiter: RateLimiter | undefined, key: string): Promise<boolean> {
  if (!limiter) return false;
  try {
    return !(await limiter.limit({ key })).success;
  } catch {
    return false;
  }
}

/** Antwort 429, wenn zu viele Anfragen kommen; sonst `null`. */
export async function limitRequest(request: Request, env: Env): Promise<Response | null> {
  const { pathname } = new URL(request.url);
  const network = networkOf(request.headers.get("cf-connecting-ip") ?? "");
  const byNetwork = network !== "";
  const tooMany =
    (byNetwork && !TILES.test(pathname) && (await exceeded(env.LIMIT_ALL, `ip:${network}`))) ||
    (byNetwork && LOGIN.test(pathname) && (await exceeded(env.LIMIT_LOGIN, `login:${network}`))) ||
    (byNetwork && WEATHER.test(pathname) && (await exceeded(env.LIMIT_LOGIN, `weather:${network}`))) ||
    (byNetwork && STATISTICS.test(pathname) && (await exceeded(env.LIMIT_LOGIN, `statistics:${network}`))) ||
    (await exceededWrites(request, env, pathname, network));
  if (!tooMany) return null;
  return new Response(
    JSON.stringify({ error: "Zu viele Anfragen. Bitte warte eine Minute.", code: "rate_limited" }),
    {
      status: 429,
      headers: {
        "content-type": "application/json; charset=utf-8",
        "cache-control": "no-store",
        "retry-after": "60",
      },
    },
  );
}

async function exceededWrites(
  request: Request,
  env: Env,
  pathname: string,
  network: string,
): Promise<boolean> {
  if (request.method === "GET" || request.method === "HEAD" || FREQUENT.test(pathname)) return false;
  if (!env.LIMIT_WRITE) return false;
  const token = bearerToken(request.headers.get("authorization") ?? "");
  const key = token ? `token:${await hash(token)}` : network && `ip:${network}`;
  return key !== "" && exceeded(env.LIMIT_WRITE, key);
}

/** Seiten laden nichts von außen und lassen sich nicht einbetten; nur die private Android-Seite hat ein Skript. */
const PAGE_POLICY =
  "default-src 'none'; style-src 'unsafe-inline'; img-src 'self' data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";
const SCRIPT_POLICY = PAGE_POLICY.replace("style-src", "script-src 'unsafe-inline'; style-src");

export function withSecurityHeaders(response: Response, pathname: string): Response {
  const secured = new Response(response.body, response);
  secured.headers.set("x-content-type-options", "nosniff");
  secured.headers.set("referrer-policy", "no-referrer");
  secured.headers.set("strict-transport-security", "max-age=31536000");
  if ((secured.headers.get("content-type") ?? "").startsWith("text/html")) {
    secured.headers.set(
      "content-security-policy",
      pathname.startsWith("/android/") ? SCRIPT_POLICY : PAGE_POLICY,
    );
    secured.headers.set("x-frame-options", "DENY");
  }
  return secured;
}
