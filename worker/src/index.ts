/**
 * Cloudflare Worker „coach-ai“: nimmt Aufgaben der Coach-App entgegen und reicht sie an Gemini bzw.
 * Groq weiter. Die KI-Keys liegen nur hier (Worker-Secrets), nie in der App.
 *
 * GET  /sidestore/<key>/… – private SideStore-Quelle (siehe sidestore.ts)
 * GET  /android/<key>/…  – private Download-Seite der Android-App (siehe android.ts)
 * GET  /v1/app/android   – neueste Android-Version für den Update-Hinweis (siehe android.ts), mit Anmeldung
 * GET  /v1/app/store     – ohne Anmeldung, älteste noch passende Version der Store-Ausgabe
 * GET  /v1/health        – ohne Anmeldung, zeigt Version und welche Anbieter konfiguriert sind
 * /v1/league/…          – Rangliste (siehe league.ts), Authorization: Bearer <COACH_APP_TOKEN>
 * POST /v1/ai/generate   – Authorization: Bearer <COACH_APP_TOKEN> oder Gast-Token (siehe auth.ts); optional
 *                          `ownKey` mit dem eigenen Claude-Key der Person (nur für diese Anfrage, siehe anthropic.ts)
 * POST /v1/invite        – nur Haupt-Token: Gast-Token für eine Einladung
 * GET  /v1/usage         – eigene KI-Nutzung heute (mit Limit) und letzte Tage (siehe usage.ts)
 * GET  /v1/usage/all     – nur Haupt-Token: Nutzung und geschätzte Kosten je Person
 * /v1/game/…            – Rangliste und Challenges unter Freunden (siehe game.ts), nur mit Sitzung
 * /v1/social/…          – Freunde und Feed zwischen Konten (siehe social.ts), nur mit Sitzung
 * /v1/whoop/…          – WHOOP-Anmeldung: Code bzw. Refresh-Token tauschen (siehe whoop.ts); GET /w/whoop ohne
 *                         Anmeldung leitet nach der Freigabe bei WHOOP in die App zurück
 * /v1/watch/…           – Karte auf der Garmin-Uhr: Kopplung, Uhr-Pakete hochladen und abrufen (siehe watch.ts);
 *                         die Uhr selbst meldet sich mit ihrem Geräteschlüssel
 * /v1/maps/…            – Rundwege (openrouteservice) und Kartenkacheln (MapTiler) mit Schlüssel im Worker (siehe
 *                         maps.ts), mit Anmeldung
 * /privacy, /health-privacy, /imprint, /support, /delete-account – öffentliche Seiten für die Stores (siehe legal.ts)
 * /v1/weather/forecast  – stündliche Vorhersage für die Store-Ausgabe (siehe forecast.ts); ohne Anmeldung
 * /v1/weather/wind      – Windvorhersage für das Garmin-Datenfeld AIronLudi-Watt (siehe weather.ts); ohne Anmeldung
 *                         (das Datenfeld hat kein Token, nur öffentliche Wetterdaten, Ort auf 0,1° gerundet)
 * /v1/account/…         – Konten: Registrieren mit Einladung, Anmelden, Sitzungen (siehe accounts.ts). Überall, wo ein
 *                         Gast-Token gilt, gilt auch das Sitzungs-Token eines Kontos.
 *      { "task": "ping", "input": { … }, "images": [{ "mimeType": "image/jpeg", "data": "<base64>" }] }
 */

import { handleAccount, invitePage, isSessionToken } from "./accounts";
import { AllProvidersFailed, generate, parseJsonOutput } from "./ai";
import { androidUpdateInfo, handleAndroid } from "./android";
import {
  CLAUDE_MODELS,
  claudePriceUsd,
  generateWithOwnKey,
  type OwnKey,
  OwnKeyError,
  parseOwnKey,
} from "./anthropic";
import {
  authenticate,
  bearerToken,
  earlierKeys,
  guestToken,
  newGuestID,
  originHash,
  principalKey,
  tokensMatch,
} from "./auth";
import type { SqlDatabase } from "./db";
import { handleForecast } from "./forecast";
import { handleGame } from "./game";
import { GroundingError } from "./grounding";
import { limitRequest, withSecurityHeaders } from "./guard";
import { inLanguage, type Language, parseLanguage } from "./language";
import { handleLeague, type LeagueStore, removeLeagueEntries } from "./league";
import { legalPage } from "./legal";
import { cleanUp } from "./maintenance";
import { type CounterStore, handleMaps, type MapsCache, mapsInfo, storeMapsInfo } from "./maps";
import { type OwnedStore, removeOwned } from "./owned";
import { pageLanguage } from "./pages";
import { listPriceUsd, parsePreference, providerInfo } from "./providers";
import { hasPlans, linkPurchase, type Plan, planOf } from "./purchases";
import { openIdentity, openLimits, openUsed, reserveOpen } from "./quota";
import { handleReports } from "./reports";
import { handleRouting, routingInfo } from "./routing";
import { handleShare, type ShareStore, sharePage } from "./share";
import { handleSharedRoutes } from "./shared-routes";
import { handleSharedWorkouts } from "./shared-workouts";
import { handleSideStore } from "./sidestore";
import { handleSocial } from "./social";
import { handleSquads, squadPage } from "./squads";
import { appleRevoker, ssoVerifier } from "./sso";
import { readStatistics, submitStatistics } from "./statistics";
import { findTask, type TaskDefinition } from "./tasks";
import { readLimited } from "./tasks-util";
import { type Deps, defaultDeps, type Env, type GenerateResult, type ImageInput, PDF_TYPE } from "./types";
import {
  checkQuota,
  nextReset,
  ownerOverview,
  ownSummary,
  quotaMessage,
  recordUsage,
  type UsageStore,
} from "./usage";
import { handleWatch, isWatchDeviceRoute, removeWatchData, type WatchStore } from "./watch";
import { handleWeather } from "./weather";
import { handleWhoop, whoopCallbackPage, whoopConfigured } from "./whoop";

export const VERSION = "0.27.0";
export const MAX_BODY_BYTES = 8 * 1024 * 1024;
export const MAX_IMAGES = 4;
/** Die App wartet 120 s; vorher soll eine verständliche Antwort kommen statt eines Abbruchs. */
export const AI_DEADLINE_MS = 105_000;
const IMAGE_TYPES = new Set(["image/jpeg", "image/png", "image/heic", "image/webp"]);

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

/** Bilder bzw. bei Aufgaben mit `allowPdf` auch ein PDF (Prospekt). */
function parseImages(value: unknown, allowPdf = false): ImageInput[] | string {
  if (value === undefined) return [];
  if (!Array.isArray(value)) return "images muss eine Liste sein";
  if (value.length > MAX_IMAGES) return `höchstens ${MAX_IMAGES} Bilder`;
  const images: ImageInput[] = [];
  for (const item of value) {
    const { mimeType, data } = (item ?? {}) as Record<string, unknown>;
    const allowed =
      typeof mimeType === "string" && (IMAGE_TYPES.has(mimeType) || (allowPdf && mimeType === PDF_TYPE));
    if (typeof mimeType !== "string" || !allowed) return "ungültiger Bildtyp";
    if (typeof data !== "string" || data.length === 0) return "Bilddaten fehlen";
    images.push({ mimeType, data });
  }
  return images;
}

export { tokensMatch };

/** Cloudflare-Cache, falls vorhanden (in Tests und lokal ohne Cache). */
function defaultCache(): MapsCache | undefined {
  const storage = (globalThis as { caches?: { default?: MapsCache } }).caches;
  return storage?.default;
}

/**
 * Wie `handle`, aber mit lesbarer Antwort, wenn die Ablage ausfällt (z. B. Tageskontingent von KV oder D1 erschöpft):
 * Ohne das bekäme die App nur eine Fehlerseite von Cloudflare.
 */
export async function handleSafely(
  request: Request,
  env: Env,
  deps: Deps = defaultDeps,
  cache?: MapsCache,
): Promise<Response> {
  const { pathname } = new URL(request.url);
  try {
    const response = (await limitRequest(request, env)) ?? (await handle(request, env, deps, cache));
    return withSecurityHeaders(response, pathname);
  } catch (error) {
    deps.log(`[worker] ${pathname.split("/").slice(0, 3).join("/")}: ${String(error)}`);
    const response = json(503, {
      error: "Der Speicher des Servers ist gerade nicht verfügbar. Bitte später erneut versuchen.",
      code: "storage_unavailable",
    });
    return withSecurityHeaders(response, pathname);
  }
}

export async function handle(
  request: Request,
  env: Env,
  deps: Deps = defaultDeps,
  cache?: MapsCache,
): Promise<Response> {
  const { pathname } = new URL(request.url);

  const sidestore = await handleSideStore(request, env.COACH_APP_TOKEN, env.RELEASES);
  if (sidestore) return sidestore;
  const android = await handleAndroid(request, env.COACH_APP_TOKEN, env.RELEASES, {
    token: env.RELEASES_READ_TOKEN,
    fetch: deps.fetch,
  });
  if (android) return android;

  // Für die Store-Ausgabe: Bitte um ein Update, wenn eine Version nicht mehr zum Server passt.
  if (request.method === "GET" && pathname === "/v1/app/store") {
    const minBuild = Number(env.STORE_MIN_BUILD);
    return json(200, {
      minBuild: Number.isSafeInteger(minBuild) && minBuild > 0 ? minBuild : 0,
      ios: env.STORE_URL_IOS ?? "",
      android: env.STORE_URL_ANDROID ?? "",
    });
  }

  if (request.method === "GET" && pathname === "/v1/health") {
    return json(200, {
      status: "ok",
      version: VERSION,
      providers: {
        gemini: Boolean(env.GEMINI_API_KEY),
        cerebras: Boolean(env.CEREBRAS_API_KEY),
        groq: Boolean(env.GROQ_API_KEY),
        mistral: Boolean(env.MISTRAL_API_KEY),
        github: Boolean(env.GH_MODELS_TOKEN),
      },
      providerList: providerInfo(env),
      // Eigene Keys, die die App pro Anfrage mitschicken darf (anthropic.ts); ältere Worker kennen das Feld nicht.
      ownKeys: { anthropic: Object.keys(CLAUDE_MODELS) },
      configured: Boolean(env.COACH_APP_TOKEN),
      whoop: whoopConfigured(env),
      maps: { ...mapsInfo(env), store: { ...routingInfo(env), ...storeMapsInfo(env) } },
    });
  }

  if (request.method === "GET") {
    const url = new URL(request.url);
    const language = pageLanguage(request);
    const page =
      sharePage(pathname, language) ??
      invitePage(pathname, url.origin, language) ??
      squadPage(pathname, url.origin, language) ??
      whoopCallbackPage(pathname, url.searchParams, language) ??
      legalPage(pathname, language, env);
    if (page) return page;
  }

  if (pathname.startsWith("/v1/whoop/")) {
    if (!env.COACH_APP_TOKEN)
      return json(503, { error: "Worker ist nicht konfiguriert (COACH_APP_TOKEN fehlt)" });
    // Wer die App nutzen darf (Haupt-, Gast- oder Sitzungs-Token), darf auch WHOOP verbinden.
    const principal = await authenticate(request.headers.get("authorization") ?? "", env, deps.now());
    if (!principal) return json(401, { error: "Nicht autorisiert", code: "unauthorized" });
    return (await handleWhoop(request, env, deps)) ?? json(404, { error: "Nicht gefunden" });
  }

  if (pathname.startsWith("/v1/maps/")) {
    if (!env.COACH_APP_TOKEN)
      return json(503, { error: "Worker ist nicht konfiguriert (COACH_APP_TOKEN fehlt)" });
    const principal = await authenticate(request.headers.get("authorization") ?? "", env, deps.now());
    if (!principal) return json(401, { error: "Nicht autorisiert", code: "unauthorized" });
    return (
      (await handleMaps(request, {
        env,
        deps,
        principal: principalKey(principal),
        fromStore: openIdentity(principal) !== null,
        cache: cache ?? defaultCache(),
        counters: env.LEAGUE as unknown as CounterStore | undefined,
      })) ?? json(404, { error: "Nicht gefunden" })
    );
  }

  if (pathname.startsWith("/v1/routing/")) {
    return handleRouting(request, { env, deps, version: VERSION, cache: cache ?? defaultCache() });
  }

  if (pathname === "/v1/weather/forecast") {
    return handleForecast(request, { deps, env, cache: cache ?? defaultCache() });
  }

  if (pathname.startsWith("/v1/weather/")) {
    // Ohne Anmeldung (Begründung in weather.ts): Das Datenfeld hat kein Token.
    return (
      (await handleWeather(request, { deps, cache: cache ?? defaultCache() })) ??
      json(404, { error: "Nicht gefunden" })
    );
  }

  if (pathname.startsWith("/v1/watch/")) {
    if (!env.COACH_APP_TOKEN)
      return json(503, { error: "Worker ist nicht konfiguriert (COACH_APP_TOKEN fehlt)" });
    // Die Uhr meldet sich mit ihrem Geräteschlüssel (kein App-Token); alles andere nur mit Anmeldung.
    let principal: string | null = null;
    let earlier: string[] = [];
    let origin: string | undefined;
    if (!isWatchDeviceRoute(pathname)) {
      const signedIn = await authenticate(request.headers.get("authorization") ?? "", env, deps.now());
      if (!signedIn) return json(401, { error: "Nicht autorisiert", code: "unauthorized" });
      principal = principalKey(signedIn);
      earlier = earlierKeys(signedIn);
    } else if (pathname === "/v1/watch/hello") {
      origin = await originHash(env.COACH_APP_TOKEN, request.headers.get("cf-connecting-ip") ?? "");
    }
    return (
      (await handleWatch(request, {
        store: env.LEAGUE as unknown as WatchStore | undefined,
        principal,
        earlier,
        now: deps.now(),
        ...(env.DB ? { db: env.DB as unknown as SqlDatabase } : {}),
        ...(origin ? { origin } : {}),
      })) ?? json(404, { error: "Nicht gefunden" })
    );
  }

  if (pathname === "/v1/statistics") {
    const db = env.DB as unknown as SqlDatabase | undefined;
    // Ohne Anmeldung (Begründung in statistics.ts): Der Worker soll nicht wissen, wer antwortet.
    if (request.method === "POST") return submitStatistics(request, db, deps.now());
    if (request.method !== "GET") return json(405, { error: "Methode nicht erlaubt" });
    const principal = await authenticate(request.headers.get("authorization") ?? "", env, deps.now());
    if (!principal) return json(401, { error: "Nicht autorisiert", code: "unauthorized" });
    return readStatistics(db, principal.kind === "account" && principal.admin);
  }

  if (pathname === "/v1/app/android") {
    if (request.method !== "GET") return json(405, { error: "Nur GET" });
    if (!env.COACH_APP_TOKEN)
      return json(503, { error: "Worker ist nicht konfiguriert (COACH_APP_TOKEN fehlt)" });
    const principal = await authenticate(request.headers.get("authorization") ?? "", env, deps.now());
    if (!principal) return json(401, { error: "Nicht autorisiert", code: "unauthorized" });
    const info = await androidUpdateInfo(new URL(request.url).origin, env.COACH_APP_TOKEN, env.RELEASES);
    return info ? json(200, info) : json(404, { error: "Noch keine Android-Version hochgeladen" });
  }

  if (pathname.startsWith("/v1/account/")) {
    if (!env.COACH_APP_TOKEN)
      return json(503, { error: "Worker ist nicht konfiguriert (COACH_APP_TOKEN fehlt)" });
    const header = request.headers.get("authorization") ?? "";
    const token = bearerToken(header);
    const accountPrincipal = token ? await authenticate(header, env, deps.now()) : null;
    // Ein abgelaufenes Token darf Anmelden und Registrieren nicht verhindern; alles andere prüft accounts.ts.
    const open = /^\/v1\/account\/(login|register|recover|sso)$/.test(pathname);
    if (token && !accountPrincipal && !open)
      return json(401, { error: "Nicht autorisiert", code: "unauthorized" });
    return (
      (await handleAccount(request, {
        db: env.DB as unknown as SqlDatabase | undefined,
        now: deps.now(),
        principal: accountPrincipal,
        sessionToken: isSessionToken(token) ? token : undefined,
        verifySso: ssoVerifier(env, deps),
        revokeApple: appleRevoker(env, deps),
        linkPurchase: (accountId, body) =>
          linkPurchase(env, env.DB as unknown as SqlDatabase, accountId, body, deps),
        cleanup: async () => {
          if (!env.LEAGUE || accountPrincipal?.kind !== "account") return;
          // Einträge unter dem Haupt-Token bleiben: Es kann auf weiteren Geräten in Gebrauch sein.
          const keys = [principalKey(accountPrincipal), ...earlierKeys(accountPrincipal)];
          for (const key of keys.filter((item) => item !== "owner")) {
            await removeOwned(env.DB as unknown as SqlDatabase, env.LEAGUE as unknown as OwnedStore, key);
            await removeWatchData(env.LEAGUE as unknown as WatchStore, key);
            await removeLeagueEntries(env.LEAGUE as unknown as LeagueStore, key);
          }
        },
      })) ?? json(404, { error: "Nicht gefunden" })
    );
  }

  if (
    pathname.startsWith("/v1/social/") ||
    pathname.startsWith("/v1/game/") ||
    pathname === "/v1/squads" ||
    pathname.startsWith("/v1/squads/") ||
    pathname === "/v1/reports" ||
    pathname.startsWith("/v1/reports/") ||
    pathname === "/v1/routes" ||
    pathname.startsWith("/v1/routes/") ||
    pathname === "/v1/workouts" ||
    pathname.startsWith("/v1/workouts/")
  ) {
    if (!env.COACH_APP_TOKEN)
      return json(503, { error: "Worker ist nicht konfiguriert (COACH_APP_TOKEN fehlt)" });
    const principal = await authenticate(request.headers.get("authorization") ?? "", env, deps.now());
    if (!principal) return json(401, { error: "Nicht autorisiert", code: "unauthorized" });
    const me =
      principal.kind === "account"
        ? { id: principal.id, username: principal.username, admin: principal.admin }
        : null;
    return (
      (await handleReports(request, env.DB as unknown as SqlDatabase | undefined, me, deps.now())) ??
      (await handleSocial(request, env.DB as unknown as SqlDatabase | undefined, me, deps.now())) ??
      (await handleGame(request, env.DB as unknown as SqlDatabase | undefined, me, deps.now())) ??
      (await handleSquads(request, env.DB as unknown as SqlDatabase | undefined, me, deps.now())) ??
      (await handleSharedRoutes(request, env.DB as unknown as SqlDatabase | undefined, me, deps.now())) ??
      (await handleSharedWorkouts(request, env.DB as unknown as SqlDatabase | undefined, me, deps.now())) ??
      json(404, { error: "Nicht gefunden" })
    );
  }

  const isLeague = pathname.startsWith("/v1/league/");
  const isShare = pathname.startsWith("/v1/share/");
  const isInvite = pathname === "/v1/invite";
  const isUsage = pathname === "/v1/usage" || pathname === "/v1/usage/all";
  if (pathname !== "/v1/ai/generate" && !isLeague && !isShare && !isInvite && !isUsage)
    return json(404, { error: "Nicht gefunden" });
  if (isUsage && request.method !== "GET") return json(405, { error: "Nur GET" });
  if (!isLeague && !isShare && !isUsage && request.method !== "POST") return json(405, { error: "Nur POST" });

  if (!env.COACH_APP_TOKEN)
    return json(503, { error: "Worker ist nicht konfiguriert (COACH_APP_TOKEN fehlt)" });
  const principal = await authenticate(request.headers.get("authorization") ?? "", env, deps.now());
  if (!principal) return json(401, { error: "Nicht autorisiert" });

  if (isInvite) {
    // Nur wer den Worker betreibt, lädt ein; Gäste geben den Ranglisten-Code weiter.
    if (principal.kind !== "owner") return json(403, { error: "Nur mit dem Haupt-Token" });
    const id = newGuestID();
    return json(200, { id, token: await guestToken(env.COACH_APP_TOKEN, id) });
  }

  if (isUsage) {
    const usageStore = env.LEAGUE as unknown as UsageStore | undefined;
    if (pathname === "/v1/usage/all") {
      if (principal.kind !== "owner") return json(403, { error: "Nur mit dem Haupt-Token" });
      return json(200, await ownerOverview(usageStore, deps.now()));
    }
    const summary = await ownSummary(env, usageStore, principal, deps.now());
    const open = openIdentity(principal);
    if (!open) return json(200, summary);
    // Offene Konten: der harte Zähler gilt, nicht die Statistik im KV.
    const used = await openUsed(env.DB as unknown as SqlDatabase, open, deps.now());
    return json(200, { ...(summary as object), used, limit: openLimits(env).day });
  }

  const callers: [string, ...string[]] = [principalKey(principal), ...earlierKeys(principal)];
  if (isShare) {
    const store = env.LEAGUE as unknown as ShareStore | undefined;
    return (
      (await handleShare(
        request,
        store,
        new Date(deps.now()),
        callers,
        undefined,
        env.DB as unknown as SqlDatabase | undefined,
      )) ?? json(404, { error: "Nicht gefunden" })
    );
  }

  if (isLeague) {
    const store = env.LEAGUE as unknown as LeagueStore | undefined;
    return (
      (await handleLeague(request, store, new Date(deps.now()), callers)) ??
      json(404, { error: "Nicht gefunden" })
    );
  }

  const raw = await readLimited(request, MAX_BODY_BYTES);
  if (raw === null) return json(413, { error: "Anfrage zu groß" });

  let body: Record<string, unknown>;
  try {
    const parsed: unknown = JSON.parse(raw);
    if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed))
      throw new Error("kein Objekt");
    body = parsed as Record<string, unknown>;
  } catch {
    return json(400, { error: "Ungültiges JSON" });
  }

  const task = findTask(body.task);
  if (!task) return json(400, { error: "Unbekannte Aufgabe" });
  const input = body.input ?? {};
  if (typeof input !== "object" || input === null || Array.isArray(input)) {
    return json(400, { error: "input muss ein Objekt sein" });
  }
  const images = parseImages(body.images, task.allowPdf === true);
  if (typeof images === "string") return json(400, { error: images });
  if (images.length > 0 && !task.allowImages)
    return json(400, { error: "Diese Aufgabe nimmt keine Bilder an" });

  // Eigener Claude-Key der Person (anthropic.ts): nur für diese Anfrage, ohne Tageslimit und ohne Ausweichen.
  // Aufgaben mit Websuche laufen immer über die Anbieter des Workers (Claude sucht hier nicht).
  let ownKey: OwnKey | undefined;
  try {
    ownKey = parseOwnKey(body.ownKey);
  } catch (error) {
    if (error instanceof OwnKeyError) return json(error.status, { error: error.message, code: error.code });
    throw error;
  }
  if (ownKey && !task.search)
    return generateOwnKey(ownKey, body, task, input as Record<string, unknown>, images, deps);

  // Tageslimit je Person (Gäste); der Verbindungstest „ping“ zählt nicht.
  const usageStore = env.LEAGUE as unknown as UsageStore | undefined;
  const counted = body.task !== "ping";
  // Offene Konten: hart und vorab, auch für „ping“ (quota.ts).
  const open = openIdentity(principal);
  // Ohne eingerichtetes Abo gibt es keinen Unterschied zwischen den Konten.
  const plan: Plan =
    open && principal.kind === "account" && hasPlans(env)
      ? await planOf(env, env.DB as unknown as SqlDatabase, principal.id, deps)
      : "plus";
  const reservation = open
    ? await reserveOpen(env, env.DB as unknown as SqlDatabase, open, String(body.task), deps.now(), plan)
    : null;
  if (reservation && !reservation.ok) return json(reservation.status, reservation.body);
  const quota = reservation
    ? { allowed: true, used: reservation.used - 1, limit: reservation.limit, usd: 0, budget: 0 }
    : await checkQuota(env, counted ? usageStore : undefined, principal, deps.now());
  if (!quota.allowed) {
    return json(429, {
      error: quotaMessage(quota),
      code: "quota_exceeded",
      used: quota.used,
      limit: quota.limit,
      resetsAt: nextReset(deps.now()),
    });
  }

  const language = parseLanguage(body.language);
  const { system, prompt } = inLanguage(
    task.build(input as Record<string, unknown>, images.length),
    language,
    String(body.task),
  );
  // Unbrauchbare Antworten (kein JSON, nichts belegt) gelten als Ausfall des Anbieters: Der nächste kommt dran.
  const accept = acceptFor(task, system, prompt, input as Record<string, unknown>, language);
  try {
    const result = await generate(
      {
        system,
        prompt,
        json: task.json,
        images,
        temperature: task.temperature,
        maxOutputTokens: task.maxOutputTokens,
        lowThinking: task.lowThinking,
        deadline: deps.now() + AI_DEADLINE_MS,
        task: String(body.task),
        ...(task.search ? { search: true } : {}),
        // Gesundheitsdaten Fremder: nie an Anbieter, die damit trainieren dürfen.
        ...(open ? { noTraining: true } : {}),
      },
      env,
      deps,
      parsePreference(body.provider),
      accept,
    );
    const priceUsd = listPriceUsd(result.provider, result.model, result.usage) ?? 0;
    if (usageStore && counted) {
      try {
        await recordUsage(usageStore, principal, deps.now(), String(body.task), result.provider, priceUsd);
      } catch (error) {
        // Zähler nie zur Fehlerquelle machen (z. B. KV-Schreibgrenze).
        deps.log(`[usage] Zählen fehlgeschlagen: ${String(error)}`);
      }
    }
    return json(200, {
      output: result.output,
      model: result.model,
      provider: result.provider,
      ...(quota.limit > 0 && (reservation || (counted && usageStore))
        ? { quota: { used: quota.used + 1, limit: quota.limit } }
        : {}),
      ...(result.usage
        ? {
            usage: {
              ...result.usage,
              listPriceUsd: listPriceUsd(result.provider, result.model, result.usage),
            },
          }
        : {}),
    });
  } catch (error) {
    try {
      await reservation?.refund();
    } catch (refundError) {
      deps.log(`[quota] Rückbuchung fehlgeschlagen: ${String(refundError)}`);
    }
    if (error instanceof AllProvidersFailed) {
      // Einzelheiten nur ins Protokoll: Antworttexte der Anbieter gehören nicht in die App.
      deps.log(`[worker] ${String(body.task)}: ${error.message}`);
      return json(502, {
        error:
          error.code === "ai_invalid" ? "KI-Antwort war nicht brauchbar" : "KI-Anbieter nicht erreichbar",
        code: error.code,
      });
    }
    deps.log(`[worker] Unerwarteter Fehler: ${String(error)}`);
    return json(500, { error: "Interner Fehler" });
  }
}

/** Höchstens so viele Suchanfragen gehen als Suchvorschläge an die App. */
export const MAX_SEARCH_QUERIES = 5;

/**
 * Prüft eine Modellantwort: JSON lesen und, wo vorgesehen, gegen die Anfrage belegen (grounding.ts). Aufgaben mit
 * Websuche: ohne gestellte Suchanfrage hat das Modell aus dem Gedächtnis geantwortet – unbrauchbar für aktuelle
 * Angebote. Die Suchanfragen gehen als `suchanfragen` mit (Suchvorschläge, Bedingung der Google-Suche).
 */
function acceptFor(
  task: TaskDefinition,
  system: string | undefined,
  prompt: string,
  input: Record<string, unknown>,
  language: Language,
): (text: string, result?: GenerateResult) => unknown {
  return (text, result) => {
    const output: unknown = task.json ? parseJsonOutput(text) : text;
    const grounded = task.ground
      ? task.ground(output, `${system ?? ""}\n${prompt}`, input, language)
      : output;
    if (!task.search) return grounded;
    // Ohne Suchanfrage oder ohne gefundene Webseite hat das Modell nichts nachgeschlagen.
    const queries = result?.searchQueries ?? [];
    if (queries.length === 0 || (result?.searchSources ?? 0) === 0) {
      throw new GroundingError("ohne Websuche beantwortet");
    }
    return {
      ...(typeof grounded === "object" && grounded !== null ? grounded : {}),
      suchanfragen: queries.slice(0, MAX_SEARCH_QUERIES).map((query) => query.slice(0, 120)),
    };
  };
}

/**
 * KI-Aufgabe mit dem eigenen Claude-Key der Person. Gleiche Prompts und Prüfungen wie sonst, aber nur Claude: kein
 * Ausweichen auf die Anbieter des Workers, kein Tageslimit, keine Zählung in der Nutzung des Workers (bezahlt wird
 * über das eigene Anthropic-Konto). Der Key steht nur in `ownKey` und verlässt diese Funktion nicht.
 */
async function generateOwnKey(
  ownKey: OwnKey,
  body: Record<string, unknown>,
  task: TaskDefinition,
  input: Record<string, unknown>,
  images: ImageInput[],
  deps: Deps,
): Promise<Response> {
  const name = String(body.task);
  const language = parseLanguage(body.language);
  const { system, prompt } = inLanguage(task.build(input, images.length), language, name);
  const accept = acceptFor(task, system, prompt, input, language);
  try {
    const result = await generateWithOwnKey(
      ownKey,
      {
        system,
        prompt,
        json: task.json,
        images,
        maxOutputTokens: task.maxOutputTokens,
        lowThinking: task.lowThinking,
        deadline: deps.now() + AI_DEADLINE_MS,
        task: name,
      },
      deps,
    );
    let output: unknown;
    try {
      output = accept(result.text);
    } catch (error) {
      deps.log(
        `[claude] ${name} (${result.model}): Antwort unbrauchbar: ${error instanceof Error ? error.name : "?"}`,
      );
      return json(502, { error: "Die Antwort von Claude war nicht brauchbar.", code: "ai_invalid" });
    }
    return json(200, {
      output,
      model: result.model,
      provider: result.provider,
      ...(result.usage
        ? { usage: { ...result.usage, listPriceUsd: claudePriceUsd(result.model, result.usage) } }
        : {}),
    });
  } catch (error) {
    if (error instanceof OwnKeyError) return json(error.status, { error: error.message, code: error.code });
    deps.log(`[claude] ${name}: unerwarteter Fehler (${error instanceof Error ? error.name : "?"})`);
    return json(500, { error: "Interner Fehler" });
  }
}

export default {
  fetch: (request, env) => handleSafely(request, env),
  scheduled: async (_event, env) => {
    if (env.DB) await cleanUp(env.DB as unknown as SqlDatabase, Date.now());
  },
} satisfies ExportedHandler<Env>;
