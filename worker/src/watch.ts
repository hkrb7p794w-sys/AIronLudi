/**
 * Karte auf der Garmin-Uhr (Connect-IQ-Datenfeld `garmin/`): Kopplung von Uhr und Konto, Ablage der Uhr-Pakete
 * (Route, Varianten, Wegenetz; Format `garmin/FORMAT.md`) und Abruf in Teilen durch die Uhr.
 *
 * Uhr (ohne App-Anmeldung – die Uhr hat kein Token; ihr Geräteschlüssel ist das Geheimnis):
 *   POST /v1/watch/hello  { "device": "<Geräteschlüssel>" } → { "paired": false, "code": "K7Q2PX" } bzw. { "paired": true }
 *   GET  /v1/watch/index?device=…                       → { "routes": [{ id, name, distanceMeters, bytes, chunks, updatedAt }] }
 *   GET  /v1/watch/chunk?device=…&route=…&n=0           → { "route", "n", "count", "data": "<Base64>" }
 * App (mit Anmeldung):
 *   POST   /v1/watch/pair          { "code": "K7Q2PX" }  → { "paired": true }
 *   PUT    /v1/watch/routes/<id>   { name, distanceMeters, bytes, chunks: [Base64 …] }
 *   GET    /v1/watch/routes        → wie /v1/watch/index (was auf der Uhr landet)
 *   DELETE /v1/watch/routes/<id>
 *
 *   DELETE /v1/watch/routes        → alle Routen auf einmal
 *
 * Wer sich erst nach dem Koppeln ein Konto anlegt, behält Uhr und Routen: `watch:alias:<Kennung>` verbindet die
 * frühere Kennung mit dem Konto, gelesen werden beide.
 *
 * Kopplungscodes liegen in D1 (`watch_codes`), weil `hello` ohne Anmeldung kommt und KV nur wenige Schreibvorgänge am
 * Tag erlaubt; ohne D1 in KV. Ablage in KV (`LEAGUE`, Präfix `watch:`): Geräteschlüssel nur als SHA-256, Kopplungscodes 15 Minuten, Routen
 * 60 Tage, höchstens fünf je Person (die älteste fällt weg).
 */

import { ensureSchema, type SqlDatabase } from "./db";
import { rememberOwned } from "./owned";
import { readLimited, singleLine } from "./tasks-util";

export interface WatchStore {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, options?: { expirationTtl?: number }): Promise<void>;
  delete(key: string): Promise<void>;
}

export const CODE_TTL_SECONDS = 15 * 60;
export const DEVICE_TTL_SECONDS = 365 * 24 * 60 * 60;
export const ROUTE_TTL_SECONDS = 60 * 24 * 60 * 60;
export const MAX_ROUTES = 5;
export const MAX_CHUNKS = 40;
/** Base64 eines Teils (6000 Bytes ergeben 8000 Zeichen). */
export const MAX_CHUNK_CHARS = 8200;
export const MAX_PACKAGE_BYTES = 200_000;
const MAX_BODY_CHARS = MAX_CHUNKS * (MAX_CHUNK_CHARS + 4) + 1024;
/** Offene Kopplungscodes je Anschluss in 15 Minuten. */
export const MAX_PENDING_CODES = 10;
/** Ohne verwechselbare Zeichen (0/O, 1/I/L). */
const CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

export interface WatchContext {
  store?: WatchStore;
  /** Angemeldete Person (`principalKey`), `null` ohne Anmeldung. */
  principal: string | null;
  /** Frühere Kennungen derselben Person (`earlierKeys`). */
  earlier?: string[];
  db?: SqlDatabase;
  /** Hash des Anschlusses, begrenzt neue Kopplungscodes. */
  origin?: string;
  now: number;
  /** Zufall für Kopplungscodes (Tests ersetzen ihn). */
  random?: () => number;
}

export interface WatchRouteInfo {
  id: string;
  name: string;
  distanceMeters: number;
  bytes: number;
  chunks: number;
  updatedAt: string;
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

function validDevice(value: unknown): value is string {
  return typeof value === "string" && value.length >= 16 && value.length <= 128 && /^[\w-]+$/.test(value);
}

function validRouteID(value: string): boolean {
  return /^[A-Za-z0-9-]{1,64}$/.test(value);
}

async function readJson(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const parsed: unknown = JSON.parse((await readLimited(request, MAX_BODY_CHARS)) ?? "");
    return typeof parsed === "object" && parsed !== null && !Array.isArray(parsed)
      ? (parsed as Record<string, unknown>)
      : null;
  } catch {
    return null;
  }
}

async function readIndex(store: WatchStore, principal: string): Promise<WatchRouteInfo[]> {
  const raw = await store.get(`watch:index:${principal}`);
  if (!raw) return [];
  try {
    const list: unknown = JSON.parse(raw);
    return Array.isArray(list) ? (list as WatchRouteInfo[]) : [];
  } catch {
    return [];
  }
}

type OwnedRoute = WatchRouteInfo & { owner: string };

/** Kennungen, die zur selben Person gehören: die eigene und die verbundene von vor bzw. nach dem Anlegen des Kontos. */
async function groupOf(store: WatchStore, key: string): Promise<string[]> {
  const partner = await store.get(`watch:alias:${key}`);
  return partner && partner !== key ? [key, partner] : [key];
}

/** Verbindet Konto und frühere Kennung; die erste Verbindung gilt. */
async function linkEarlier(store: WatchStore, principal: string, earlier: string[]): Promise<void> {
  if (earlier.length === 0 || (await store.get(`watch:alias:${principal}`))) return;
  for (const key of earlier) {
    if (await store.get(`watch:alias:${key}`)) continue;
    await store.put(`watch:alias:${key}`, principal);
    await store.put(`watch:alias:${principal}`, key);
    return;
  }
}

/** Alle gültigen Routen der Person, neueste zuerst, höchstens [MAX_ROUTES]. */
async function routesOf(store: WatchStore, owners: string[], now: number): Promise<OwnedRoute[]> {
  const all: OwnedRoute[] = [];
  for (const owner of owners)
    for (const info of await readIndex(store, owner)) {
      // Das Verzeichnis wird bei jeder Änderung verlängert, die einzelne Route nicht.
      if (Date.parse(info.updatedAt) + ROUTE_TTL_SECONDS * 1000 > now) all.push({ ...info, owner });
    }
  all.sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt));
  const seen = new Set<string>();
  return all.filter((route) => !seen.has(route.id) && seen.add(route.id)).slice(0, MAX_ROUTES);
}

const publicRoutes = (routes: OwnedRoute[]): WatchRouteInfo[] => routes.map(({ owner: _, ...info }) => info);

/** Uhr-Routen und Verbindung eines gelöschten Kontos entfernen. Verzeichnis zuerst, wie überall. */
export async function removeWatchData(store: WatchStore, principal: string): Promise<void> {
  const index = await readIndex(store, principal);
  await store.delete(`watch:index:${principal}`);
  for (const route of index) await store.delete(`watch:route:${principal}:${route.id}`);
  const partner = await store.get(`watch:alias:${principal}`);
  if (partner) {
    await store.delete(`watch:alias:${partner}`);
    await store.delete(`watch:alias:${principal}`);
  }
}

/** Kopplungscode für ein Gerät: der noch gültige oder ein neuer; `null`, wenn zu viele offen sind. */
async function pendingCode(
  store: WatchStore,
  context: WatchContext,
  hash: string,
  random: () => number,
): Promise<string | null> {
  const { db, now } = context;
  if (!db) {
    const known = await store.get(`watch:pending:${hash}`);
    if (known) return known;
    const code = newCode(random);
    await store.put(`watch:code:${code}`, hash, { expirationTtl: CODE_TTL_SECONDS });
    await store.put(`watch:pending:${hash}`, code, { expirationTtl: CODE_TTL_SECONDS });
    return code;
  }
  await ensureSchema(db);
  const known = await db
    .prepare("SELECT code FROM watch_codes WHERE device = ? AND expires_at > ?")
    .bind(hash, now)
    .first<{ code: string }>();
  if (known) return known.code;
  const origin = context.origin ?? "";
  const open = await db
    .prepare("SELECT COUNT(*) AS n FROM watch_codes WHERE origin = ? AND expires_at > ?")
    .bind(origin, now)
    .first<{ n: number }>();
  if ((open?.n ?? 0) >= MAX_PENDING_CODES) return null;
  await db.prepare("DELETE FROM watch_codes WHERE expires_at <= ?").bind(now).run();
  const code = newCode(random);
  await db
    .prepare("INSERT OR REPLACE INTO watch_codes (code, device, origin, expires_at) VALUES (?, ?, ?, ?)")
    .bind(code, hash, origin, now + CODE_TTL_SECONDS * 1000)
    .run();
  return code;
}

async function deviceForCode(store: WatchStore, context: WatchContext, code: string): Promise<string | null> {
  if (context.db) {
    await ensureSchema(context.db);
    const row = await context.db
      .prepare("SELECT device FROM watch_codes WHERE code = ? AND expires_at > ?")
      .bind(code, context.now)
      .first<{ device: string }>();
    if (row) return row.device;
  }
  return store.get(`watch:code:${code}`);
}

/** Person zu einem Geräteschlüssel (`null`: nicht gekoppelt). */
async function ownerOf(store: WatchStore, device: string): Promise<string | null> {
  return store.get(`watch:device:${await sha256(device)}`);
}

/** Zufall in [0, 1) aus der Krypto-Quelle: Kopplungscodes dürfen nicht vorhersehbar sein. */
function secureRandom(): number {
  return (crypto.getRandomValues(new Uint32Array(1))[0] as number) / 2 ** 32;
}

function newCode(random: () => number): string {
  let code = "";
  for (let i = 0; i < 6; i++) code += CODE_ALPHABET[Math.floor(random() * CODE_ALPHABET.length)];
  return code;
}

/** Wird von der Uhr ohne Anmeldung aufgerufen? (`index.ts` prüft sonst das App-Token.) */
export function isWatchDeviceRoute(pathname: string): boolean {
  return pathname === "/v1/watch/hello" || pathname === "/v1/watch/index" || pathname === "/v1/watch/chunk";
}

export async function handleWatch(request: Request, context: WatchContext): Promise<Response | null> {
  const url = new URL(request.url);
  const { pathname } = url;
  if (!pathname.startsWith("/v1/watch/")) return null;
  const store = context.store;
  if (!store) return json(503, { error: "Ablage nicht eingerichtet (KV LEAGUE fehlt)" });
  const random = context.random ?? secureRandom;

  // Uhr
  if (pathname === "/v1/watch/hello") {
    if (request.method !== "POST") return json(405, { error: "Nur POST" });
    const body = await readJson(request);
    const device = body?.device;
    if (!validDevice(device)) return json(400, { error: "Geräteschlüssel fehlt" });
    if (await ownerOf(store, device)) return json(200, { paired: true });
    const hash = await sha256(device);
    const code = await pendingCode(store, context, hash, random);
    if (!code) return json(429, { error: "Zu viele offene Kopplungscodes – in 15 Minuten geht es wieder." });
    return json(200, { paired: false, code });
  }
  if (pathname === "/v1/watch/index" || pathname === "/v1/watch/chunk") {
    if (request.method !== "GET") return json(405, { error: "Nur GET" });
    const device = url.searchParams.get("device");
    if (!validDevice(device)) return json(400, { error: "Geräteschlüssel fehlt" });
    const owner = await ownerOf(store, device);
    if (!owner) return json(403, { error: "Uhr nicht gekoppelt", code: "not_paired" });
    const routes = await routesOf(store, await groupOf(store, owner), context.now);
    if (pathname === "/v1/watch/index") return json(200, { routes: publicRoutes(routes) });
    const route = url.searchParams.get("route") ?? "";
    const n = Number(url.searchParams.get("n"));
    if (!validRouteID(route) || !Number.isInteger(n) || n < 0)
      return json(400, { error: "Route oder Teil fehlt" });
    const holder = routes.find((item) => item.id === route)?.owner ?? owner;
    const raw = await store.get(`watch:route:${holder}:${route}`);
    if (!raw) return json(404, { error: "Route nicht gefunden" });
    const chunks = (JSON.parse(raw) as { chunks: string[] }).chunks;
    if (n >= chunks.length) return json(404, { error: "Teil nicht gefunden" });
    return json(200, { route, n, count: chunks.length, data: chunks[n] });
  }

  // App
  const principal = context.principal;
  if (!principal) return json(401, { error: "Nicht autorisiert", code: "unauthorized" });
  if (pathname === "/v1/watch/pair") {
    if (request.method !== "POST") return json(405, { error: "Nur POST" });
    const body = await readJson(request);
    const code = typeof body?.code === "string" ? body.code.trim().toUpperCase() : "";
    if (!/^[A-Z0-9]{6}$/.test(code)) return json(400, { error: "Code mit sechs Zeichen eingeben" });
    const hash = await deviceForCode(store, context, code);
    if (!hash) return json(404, { error: "Code unbekannt oder abgelaufen", code: "unknown_code" });
    const deviceKey = `watch:device:${hash}`;
    if (context.db)
      await rememberOwned(context.db, deviceKey, principal, context.now + DEVICE_TTL_SECONDS * 1000);
    await store.put(deviceKey, principal, { expirationTtl: DEVICE_TTL_SECONDS });
    if (context.db) await context.db.prepare("DELETE FROM watch_codes WHERE device = ?").bind(hash).run();
    await store.delete(`watch:code:${code}`);
    await store.delete(`watch:pending:${hash}`);
    await linkEarlier(store, principal, context.earlier ?? []);
    return json(200, { paired: true });
  }
  if (pathname === "/v1/watch/routes") {
    if (request.method === "DELETE") {
      // Alle auf einmal: je Verzeichnis ein Schreibvorgang (KV erlaubt nur einen je Sekunde und Schlüssel).
      let removed = 0;
      for (const owner of await groupOf(store, principal)) {
        const index = await readIndex(store, owner);
        if (index.length === 0) continue;
        await store.delete(`watch:index:${owner}`);
        for (const route of index) await store.delete(`watch:route:${owner}:${route.id}`);
        removed += index.length;
      }
      return json(200, { routes: [], removed });
    }
    if (request.method !== "GET") return json(405, { error: "Nur GET oder DELETE" });
    return json(200, {
      routes: publicRoutes(await routesOf(store, await groupOf(store, principal), context.now)),
    });
  }
  const match = /^\/v1\/watch\/routes\/([^/]+)$/.exec(pathname);
  if (!match?.[1] || !validRouteID(match[1])) return json(404, { error: "Nicht gefunden" });
  const id = match[1];
  const key = `watch:route:${principal}:${id}`;
  if (request.method === "DELETE") {
    const owners = await groupOf(store, principal);
    for (const owner of owners) {
      const index = await readIndex(store, owner);
      if (!index.some((item) => item.id === id)) continue;
      // Verzeichnis zuerst: Scheitert das Schreiben, zeigt es nie auf ein gelöschtes Paket.
      await store.put(`watch:index:${owner}`, JSON.stringify(index.filter((item) => item.id !== id)), {
        expirationTtl: ROUTE_TTL_SECONDS,
      });
      await store.delete(`watch:route:${owner}:${id}`);
    }
    return json(200, { routes: publicRoutes(await routesOf(store, owners, context.now)) });
  }
  if (request.method !== "PUT") return json(405, { error: "Nur PUT oder DELETE" });
  const body = await readJson(request);
  const chunks = body?.chunks;
  const name = singleLine(body?.name, 60);
  const distance = typeof body?.distanceMeters === "number" ? Math.round(body.distanceMeters) : 0;
  const bytes = typeof body?.bytes === "number" ? Math.round(body.bytes) : 0;
  if (
    !Array.isArray(chunks) ||
    chunks.length === 0 ||
    chunks.length > MAX_CHUNKS ||
    !chunks.every((chunk) => typeof chunk === "string" && chunk.length > 0 && chunk.length <= MAX_CHUNK_CHARS)
  ) {
    return json(400, { error: "Teile fehlen oder sind zu groß" });
  }
  if (bytes <= 0 || bytes > MAX_PACKAGE_BYTES) return json(413, { error: "Paket zu groß für die Uhr" });
  await linkEarlier(store, principal, context.earlier ?? []);
  const updatedAt = new Date(context.now).toISOString();
  await store.put(key, JSON.stringify({ chunks }), { expirationTtl: ROUTE_TTL_SECONDS });
  const info: WatchRouteInfo = {
    id,
    name,
    distanceMeters: distance,
    bytes,
    chunks: chunks.length,
    updatedAt,
  };
  const previous = (await readIndex(store, principal)).filter((item) => item.id !== id);
  const index = [info, ...previous];
  const dropped = index.splice(MAX_ROUTES);
  await store.put(`watch:index:${principal}`, JSON.stringify(index), { expirationTtl: ROUTE_TTL_SECONDS });
  for (const route of dropped) await store.delete(`watch:route:${principal}:${route.id}`);
  return json(200, { routes: index });
}
