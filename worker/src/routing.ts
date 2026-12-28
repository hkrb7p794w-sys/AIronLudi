/**
 * Routenberechnung, Höhen, Untergrund, Abbiegehinweise, Ortssuche und Wegdaten für die Store-Ausgabe.
 *
 *   POST /v1/routing/<route|height|surface|directions|places|features>
 *
 * Ohne Anmeldung, weil ein Konto in der Store-Ausgabe freiwillig ist und Routen auch ohne gehen. Der Schutz hängt
 * deshalb nicht am Konto: Grenze je Anschluss und Minute (Binding `LIMIT_MAPS`), Tagesdeckel je Anschluss (nur als Hash
 * mit täglich neuem Zufallswert) und für alle zusammen in D1 (Einrichtung ohne D1 gilt als aus), feste Liste von
 * Vorgängen, und jede Anfrage wird aus geprüften Werten neu gebaut.
 * Die Adressen kommen nur aus der Umgebung, Weiterleitungen des Anbieters werden nicht befolgt. Der Zwischenspeicher
 * kennt nur den Hash der Anfrage, protokolliert werden nur Vorgang und Status.
 */

import { ensureSchema, type SqlDatabase } from "./db";
import { networkOf } from "./guard";
import type { MapsCache } from "./maps";
import { dailyExhausted, takeDaily, takeDailyOfNetwork } from "./quota";
import { type Checked, invalid, parseRequest, tidyAnswer } from "./routing-formats";
import { readLimited } from "./tasks-util";
import type { Deps, Env } from "./types";

type Group = "routing" | "places" | "features";

interface Service {
  group: Group;
  address:
    | "MAPS_ROUTE_URL"
    | "MAPS_HEIGHT_URL"
    | "MAPS_SURFACE_URL"
    | "MAPS_DIRECTIONS_URL"
    | "MAPS_PLACES_URL"
    | "MAPS_FEATURES_URL";
  fallback?: string;
  timeoutMs: number;
  maxRequestBytes: number;
  cacheSeconds: number;
}

const DAY_SECONDS = 24 * 60 * 60;
const MAX_ANSWER_BYTES = 10 * 1024 * 1024;

const SERVICES = {
  route: {
    group: "routing",
    address: "MAPS_ROUTE_URL",
    timeoutMs: 25_000,
    maxRequestBytes: 8_192,
    cacheSeconds: DAY_SECONDS,
  },
  height: {
    group: "routing",
    address: "MAPS_HEIGHT_URL",
    timeoutMs: 20_000,
    maxRequestBytes: 16_384,
    cacheSeconds: 7 * DAY_SECONDS,
  },
  surface: {
    group: "routing",
    address: "MAPS_SURFACE_URL",
    timeoutMs: 35_000,
    maxRequestBytes: 262_144,
    cacheSeconds: 7 * DAY_SECONDS,
  },
  directions: {
    group: "routing",
    address: "MAPS_DIRECTIONS_URL",
    timeoutMs: 35_000,
    maxRequestBytes: 262_144,
    cacheSeconds: 7 * DAY_SECONDS,
  },
  places: {
    group: "places",
    address: "MAPS_PLACES_URL",
    fallback: "https://photon.komoot.io/api/",
    timeoutMs: 10_000,
    maxRequestBytes: 2_048,
    cacheSeconds: 7 * DAY_SECONDS,
  },
  features: {
    group: "features",
    address: "MAPS_FEATURES_URL",
    fallback: "https://overpass-api.de/api/interpreter",
    timeoutMs: 60_000,
    maxRequestBytes: 131_072,
    cacheSeconds: DAY_SECONDS,
  },
} as const satisfies Record<string, Service>;

export type Operation = keyof typeof SERVICES;
export const OPERATIONS = Object.keys(SERVICES) as Operation[];

export const DEFAULT_DAILY_LIMITS: Record<Group, number> = { routing: 5_000, places: 2_000, features: 2_000 };

export const DEFAULT_NETWORK_SHARE_PERCENT = 10;

const SITE_GROUPS = 3;

const EXHAUSTED: Record<Group, string> = {
  routing: "Die Routenberechnung ist heute ausgelastet. Morgen geht es weiter.",
  places: "Die Ortssuche ist heute ausgelastet. Morgen geht es weiter.",
  features: "Die Wegdaten sind heute ausgelastet. Morgen geht es weiter.",
};

const KNOWN_PROVIDERS: Record<string, string> = {
  "photon.komoot.io": "Photon (komoot)",
  "overpass-api.de": "Overpass (FOSSGIS)",
};

export interface RoutingContext {
  env: Env;
  deps: Deps;
  version: string;
  cache?: MapsCache;
}

function json(status: number, body: unknown): Response {
  return new Response(typeof body === "string" ? body : JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

function dailyLimit(env: Env, group: Group): number {
  const value = {
    routing: env.MAPS_ROUTING_DAILY_LIMIT,
    places: env.MAPS_PLACES_DAILY_LIMIT,
    features: env.MAPS_FEATURES_DAILY_LIMIT,
  }[group]?.trim();
  return value && /^\d{1,9}$/.test(value) ? Number(value) : DEFAULT_DAILY_LIMITS[group];
}

function networkLimit(env: Env, group: Group): number {
  const value = env.MAPS_NETWORK_SHARE_PERCENT?.trim() ?? "";
  const percent = /^\d{1,3}$/.test(value) ? Math.min(Number(value), 100) : DEFAULT_NETWORK_SHARE_PERCENT;
  return Math.ceil((dailyLimit(env, group) * percent) / 100);
}

function secretOf(env: Env, group: Group): string {
  const secret = {
    routing: env.MAPS_ROUTING_KEY,
    places: env.MAPS_PLACES_KEY,
    features: env.MAPS_FEATURES_KEY,
  }[group];
  return secret?.trim() ?? "";
}

function authHeader(env: Env, key: string): [string, string] | null {
  const template = env.MAPS_KEY_HEADER?.trim() || "Authorization: Bearer {key}";
  const match = /^([A-Za-z0-9-]+):\s*(.*\{key\}.*)$/.exec(template);
  return match?.[1] && match[2] ? [match[1], match[2].replace("{key}", key)] : null;
}

function httpsUrl(address: string): URL | null {
  try {
    const url = new URL(address);
    return url.protocol === "https:" ? url : null;
  } catch {
    return null;
  }
}

interface Target {
  template: string;
  url: URL;
  headers: Record<string, string>;
  key: string;
}

function targetOf(env: Env, operation: Operation): Target | null {
  const service: Service = SERVICES[operation];
  const contact = env.OPERATOR_EMAIL?.trim();
  const template = env[service.address]?.trim() || (contact ? service.fallback : undefined);
  if (!env.DB || !template || dailyLimit(env, service.group) === 0) return null;
  const key = secretOf(env, service.group);
  const keyInUrl = template.includes("{key}");
  if (keyInUrl && !key) return null;
  const url = httpsUrl(template.replace("{key}", encodeURIComponent(key)));
  if (!url) return null;
  const header = key && !keyInUrl ? authHeader(env, key) : null;
  if (key && !keyInUrl && !header) return null;
  return { template, url, headers: header ? { [header[0]]: header[1] } : {}, key };
}

export function routingInfo(env: Env): Record<Operation, boolean> {
  return Object.fromEntries(
    OPERATIONS.map((operation) => [operation, targetOf(env, operation) !== null]),
  ) as Record<Operation, boolean>;
}

function providerName(env: Env, operation: Operation): string | null {
  const target = targetOf(env, operation);
  if (!target) return null;
  const named = SERVICES[operation].group === "routing" ? env.MAPS_ROUTING_NAME?.trim() : "";
  return named || (KNOWN_PROVIDERS[target.url.hostname] ?? target.url.hostname);
}

export function providerNames(env: Env): string[] {
  return [...new Set(OPERATIONS.map((operation) => providerName(env, operation)))].filter(
    (name) => name !== null,
  );
}

async function overMinuteLimit(network: string, env: Env): Promise<boolean> {
  if (!env.LIMIT_MAPS || !network) return false;
  try {
    return !(await env.LIMIT_MAPS.limit({ key: `maps:${network}` })).success;
  } catch {
    return false;
  }
}

async function cacheKeyOf(operation: Operation, template: string, checked: Checked): Promise<Request> {
  const text = new TextEncoder().encode(`${template}\n${JSON.stringify(checked)}`);
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", text));
  const hash = [...digest].map((byte) => byte.toString(16).padStart(2, "0")).join("");
  return new Request(`https://routing.cache/${operation}/${hash}`);
}

function upstreamRequest(target: Target, checked: Checked, { env, version }: RoutingContext) {
  const url = new URL(target.url);
  for (const [name, value] of Object.entries(checked.query ?? {})) url.searchParams.set(name, value);
  const contact = env.OPERATOR_EMAIL?.trim();
  return {
    url: url.toString(),
    init: {
      method: checked.body === undefined ? "GET" : "POST",
      headers: {
        accept: "application/json",
        "user-agent": `coach-worker/${version}${contact ? ` (${contact})` : ""}`,
        ...(checked.contentType ? { "content-type": checked.contentType } : {}),
        ...target.headers,
      },
      ...(checked.body === undefined ? {} : { body: checked.body }),
      redirect: "manual" as const,
    },
  };
}

const unavailable = (status = 502) =>
  json(status, { error: "Der Kartendienst ist gerade nicht erreichbar.", code: "unavailable" });

async function ask(
  operation: Operation,
  target: Target,
  checked: Checked,
  context: RoutingContext,
): Promise<{ response: Response; keep: boolean }> {
  const { deps, env } = context;
  const { url, init } = upstreamRequest(target, checked, context);
  let status = 0;
  let text: string | null = null;
  try {
    const signal = AbortSignal.timeout(SERVICES[operation].timeoutMs);
    const upstream = await deps.fetch(url, { ...init, signal });
    status = upstream.status;
    text = await readLimited(upstream, MAX_ANSWER_BYTES);
  } catch {
    deps.log(`[routing] ${operation}: keine Antwort`);
    return { response: unavailable(), keep: false };
  }
  if (status === 429)
    return {
      response: json(429, {
        error: "Der Kartendienst ist gerade ausgelastet. Bitte versuche es gleich noch einmal.",
        code: "rate_limited",
      }),
      keep: false,
    };
  const answer =
    text === null ? null : tidyAnswer(operation, status, text, providerName(env, operation) ?? "");
  if (!answer || (target.key && answer.text.includes(target.key))) {
    deps.log(`[routing] ${operation}: Status ${status}, Antwort nicht brauchbar`);
    return { response: unavailable(), keep: false };
  }
  return { response: json(answer.found ? 200 : 400, answer.text), keep: answer.found };
}

async function remembered(store: MapsCache, key: Request): Promise<string | null> {
  try {
    return (await (await store.match(key))?.text()) ?? null;
  } catch {
    return null;
  }
}

export async function handleRouting(request: Request, context: RoutingContext): Promise<Response> {
  const { env, deps, cache } = context;
  const name = new URL(request.url).pathname.slice("/v1/routing/".length);
  const operation = OPERATIONS.find((candidate) => candidate === name);
  if (!operation) return json(404, { error: "Nicht gefunden" });
  if (request.method !== "POST") return json(405, { error: "Nur POST" });
  const target = targetOf(env, operation);
  if (!target)
    return json(503, { error: "Dieser Kartendienst ist nicht eingerichtet.", code: "not_configured" });
  const address = request.headers.get("cf-connecting-ip") ?? "";
  if (await overMinuteLimit(networkOf(address), env))
    return json(429, { error: "Zu viele Anfragen. Bitte warte eine Minute.", code: "rate_limited" });

  const service = SERVICES[operation];
  const raw = await readLimited(request, service.maxRequestBytes);
  if (raw === null) return json(413, { error: "Anfrage zu groß", code: "too_large" });
  const checked = parseRequest(operation, raw);
  if (checked === invalid) return json(400, { error: "Ungültige Anfrage", code: "bad_request" });

  const store = env.MAPS_CACHE?.trim() === "off" ? undefined : cache;
  const cacheKey = await cacheKeyOf(operation, target.template, checked);
  const cached = store && (await remembered(store, cacheKey));
  if (cached) return json(200, cached);

  const db = env.DB as unknown as SqlDatabase;
  await ensureSchema(db);
  const now = deps.now();
  const bucket = `maps:${service.group}`;
  const limit = dailyLimit(env, service.group);
  const exhausted = () => json(429, { error: EXHAUSTED[service.group], code: "maps_quota" });
  if (await dailyExhausted(db, bucket, limit, now)) return exhausted();
  const site = networkOf(address, SITE_GROUPS);
  const share = networkLimit(env, service.group);
  if (site && !(await takeDailyOfNetwork(db, `maps-net:${service.group}`, site, share, now)))
    return json(429, {
      error: "Von deinem Anschluss kamen heute sehr viele Kartenanfragen. Morgen geht es weiter.",
      code: "maps_quota",
    });
  if (!(await takeDaily(db, bucket, limit, now))) return exhausted();

  const { response, keep } = await ask(operation, target, checked, context);
  if (keep && store) {
    const copy = new Response(response.clone().body, response);
    copy.headers.set("cache-control", `public, max-age=${service.cacheSeconds}`);
    await store
      .put(cacheKey, copy)
      .catch(() => deps.log(`[routing] ${operation}: nicht zwischengespeichert`));
  }
  return response;
}
