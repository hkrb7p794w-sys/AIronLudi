/** Rate-Limit-Binding von Cloudflare, so weit der Worker es nutzt. */
export interface RateLimiter {
  limit(options: { key: string }): Promise<{ success: boolean }>;
}

export interface Env {
  /** Secrets (per Deploy-Workflow aus GitHub-Secrets gesetzt). */
  GEMINI_API_KEY?: string;
  GROQ_API_KEY?: string;
  CEREBRAS_API_KEY?: string;
  MISTRAL_API_KEY?: string;
  /** Fine-grained Token mit „Models: Read-only“ für GitHub Models. */
  GH_MODELS_TOKEN?: string;
  COACH_APP_TOKEN?: string;
  /** Fine-grained Token mit „Contents: Read-only“ nur für das private Repo mit der Android-APK (android.ts). */
  RELEASES_READ_TOKEN?: string;
  /** Gesperrte Gast-IDs (siehe auth.ts), durch Komma getrennt. */
  REVOKED_GUESTS?: string;
  /** Workers KV „coach-releases“: IPA und Versionsangaben für die private SideStore-Quelle. */
  RELEASES?: KVNamespace;
  /** Workers KV „coach-league“: Ranglisten (nur Namen und Punkte). */
  LEAGUE?: KVNamespace;
  /** Mengengrenzen je Minute (Rate-Limit-Bindings, siehe guard.ts); ohne Binding keine Grenze. */
  LIMIT_ALL?: RateLimiter;
  LIMIT_LOGIN?: RateLimiter;
  LIMIT_WRITE?: RateLimiter;
  LIMIT_MAPS?: RateLimiter;
  /** D1 „coach-social“: Konten, Sitzungen, Einladungen (siehe db.ts, accounts.ts). */
  DB?: D1Database;
  /**
   * Anmelden mit Apple bzw. Google (sso.ts): eigene App-Kennungen, durch Komma getrennt (Apple: Bundle-ID, Google:
   * Web-Client-ID). Leer = aus, dann gibt es Konten nur mit Einladung.
   */
  SSO_APPLE_AUDIENCES?: string;
  SSO_GOOGLE_AUDIENCES?: string;
  /**
   * Widerruf der Apple-Anmeldung beim Löschen eines Kontos (sso.ts): Schlüssel „Sign in with Apple“ (.p8) aus dem
   * Entwicklerkonto, seine Kennung und die Team-ID. Leer = kein Widerruf, das Konto wird trotzdem gelöscht.
   */
  APPLE_SIGNIN_KEY?: string;
  APPLE_SIGNIN_KEY_ID?: string;
  APPLE_TEAM_ID?: string;
  /**
   * Abo-Prüfung (purchases.ts). Apple: „In-App-Kauf“-Schlüssel (.p8) aus App Store Connect mit Kennungen; Google:
   * JSON eines Dienstkontos mit Zugriff auf Käufe. Leer = kein Abo, alle offenen Konten haben dieselben Grenzen.
   */
  APPLE_IAP_KEY?: string;
  APPLE_IAP_KEY_ID?: string;
  APPLE_IAP_ISSUER_ID?: string;
  STORE_BUNDLE_ID?: string;
  GOOGLE_PLAY_KEY?: string;
  STORE_PACKAGE_NAME?: string;
  /** Variablen aus wrangler.jsonc. */
  GEMINI_MODEL?: string;
  GEMINI_FALLBACK_MODEL?: string;
  /** Modell für Aufgaben mit Websuche (Google-Suche); Standard siehe gemini.ts `DEFAULT_SEARCH_MODEL`. */
  GEMINI_SEARCH_MODEL?: string;
  GROQ_MODEL?: string;
  GROQ_VISION_MODEL?: string;
  CEREBRAS_MODEL?: string;
  MISTRAL_MODEL?: string;
  MISTRAL_VISION_MODEL?: string;
  GITHUB_MODEL?: string;
  /** Workers AI (Binding „AI“ in wrangler.jsonc): offene Modelle bei Cloudflare, kein eigener Key nötig. */
  AI?: WorkersAiBinding;
  WORKERS_AI_MODEL?: string;
  /** Eigener OpenAI-kompatibler Server (z. B. Ollama/LM Studio per Tunnel, OpenRouter, Mistral). */
  OPENAI_COMPAT_URL?: string;
  OPENAI_COMPAT_KEY?: string;
  OPENAI_COMPAT_MODEL?: string;
  /** Reihenfolge der Anbieter bei „Automatisch“, z. B. "gemini,workers_ai,groq". */
  AI_PROVIDER_ORDER?: string;
  /**
   * Reihenfolge je Aufgabe als JSON, z. B. {"weekly_recipes": "gemini,cerebras"}. Ergänzt bzw. ersetzt die
   * Standardzuordnung in providers.ts (TASK_ROUTES); nicht genannte Anbieter folgen danach.
   */
  AI_TASK_ORDER?: string;
  /** KI-Tageslimit je Gast (Anfragen, Standard 60, 0 = unbegrenzt) und für den Betreiber (Standard 0). */
  AI_GUEST_DAILY_LIMIT?: string;
  AI_OWNER_DAILY_LIMIT?: string;
  /**
   * Harte KI-Grenzen für offene Konten (quota.ts): je Person am Tag (Standard 20) und in der Minute (10), alle zusammen am
   * Tag (500). 0 schaltet die KI für offene Konten ab.
   */
  AI_OPEN_DAILY_LIMIT?: string;
  AI_OPEN_MINUTE_LIMIT?: string;
  AI_OPEN_TOTAL_DAILY_LIMIT?: string;
  /**
   * Anbieter mit bezahltem Zugang (z. B. `gemini`, mit Komma getrennt): Dort dürfen Eingaben laut Vertrag nicht zum
   * Training dienen. Ohne Eintrag bekommen offene Konten diese Anbieter nicht.
   */
  AI_PAID_PROVIDERS?: string;
  /** Optionales Tagesbudget je Gast in US-Dollar (Listenpreis, 0 = aus). */
  AI_GUEST_DAILY_BUDGET_USD?: string;
  /** WHOOP-App aus dem Developer-Dashboard (siehe whoop.ts); das Secret bleibt im Worker. */
  WHOOP_CLIENT_ID?: string;
  WHOOP_CLIENT_SECRET?: string;
  /** Kartendienste für den Routenplaner (siehe maps.ts): openrouteservice (Rundwege) und MapTiler (Kacheln). */
  ORS_API_KEY?: string;
  MAPTILER_API_KEY?: string;
  /** Betreiber der Store-Ausgabe: öffentliche Seiten (legal.ts); die Adresse verlangt auch MET Norway (forecast.ts). */
  OPERATOR_NAME?: string;
  OPERATOR_ADDRESS?: string;
  OPERATOR_EMAIL?: string;
  OPERATOR_EXTRA?: string;
  /** Älteste Build-Nummer der Store-Ausgabe, die noch zu diesem Server passt; ältere bitten um ein Update. */
  STORE_MIN_BUILD?: string;
  /** Seiten der App in den Stores, dorthin führt die Bitte um ein Update. */
  STORE_URL_IOS?: string;
  STORE_URL_ANDROID?: string;
  /** Rundwege je Person und Tag (Standard 200, 0 = unbegrenzt). */
  MAPS_DAILY_LIMIT?: string;
  MAPS_ROUTE_URL?: string;
  MAPS_HEIGHT_URL?: string;
  MAPS_SURFACE_URL?: string;
  MAPS_DIRECTIONS_URL?: string;
  MAPS_PLACES_URL?: string;
  MAPS_FEATURES_URL?: string;
  MAPS_ROUTING_KEY?: string;
  MAPS_PLACES_KEY?: string;
  MAPS_FEATURES_KEY?: string;
  MAPS_KEY_HEADER?: string;
  MAPS_ROUTING_NAME?: string;
  MAPS_ROUTING_DAILY_LIMIT?: string;
  MAPS_PLACES_DAILY_LIMIT?: string;
  MAPS_FEATURES_DAILY_LIMIT?: string;
  MAPS_NETWORK_SHARE_PERCENT?: string;
  MAPS_CACHE?: string;
  MAPS_STORE_RELEASED?: string;
}

/** Ausschnitt des Workers-AI-Bindings, den der Worker nutzt (Tests ersetzen ihn). */
export interface WorkersAiBinding {
  run(model: string, input: unknown, options?: unknown): Promise<unknown>;
}

/** Prospekt als PDF (nur Aufgaben mit `allowPdf`, nur Anbieter mit PDF-Eingabe). */
export const PDF_TYPE = "application/pdf";

export interface ImageInput {
  mimeType: string;
  /** Base64 ohne `data:`-Präfix. */
  data: string;
}

export interface GenerateRequest {
  system?: string;
  prompt: string;
  json: boolean;
  images: ImageInput[];
  temperature?: number;
  /** Längere Antworten (z. B. Wochenrezepte); Standard 4096. */
  maxOutputTokens?: number;
  /** Wenig Denk-Tokens: Sie zählen zum Antwortlimit und sind bei großen JSON-Antworten sonst das Problem. */
  lowThinking?: boolean;
  /** Zeitpunkt (ms), bis zu dem die Antwort da sein muss; die App wartet nicht länger. */
  deadline?: number;
  /** Aufgabe (z. B. `meal_analyze`): bestimmt die Reihenfolge der Anbieter. */
  task?: string;
  /** Websuche nötig (aktuelle Angebote): nur Anbieter mit Suche, z. B. Gemini mit der Google-Suche. */
  search?: boolean;
  /** Nur Anbieter, die Eingaben nicht zum Training nutzen (offene Konten). */
  noTraining?: boolean;
}

export type ProviderId =
  | "gemini"
  | "cerebras"
  | "groq"
  | "mistral"
  | "github"
  | "workers_ai"
  | "openai_compat"
  /** Nur mit eigenem Claude-Key der Person (anthropic.ts), nie aus den Worker-Secrets. */
  | "anthropic";

/** Verbrauch einer Anfrage, so wie der Anbieter ihn meldet (fehlt, wenn er nichts meldet). */
export interface Usage {
  inputTokens: number;
  outputTokens: number;
}

export interface GenerateResult {
  text: string;
  model: string;
  provider: ProviderId;
  usage?: Usage;
  /** Nur bei `search`: Suchanfragen, die das Modell gestellt hat, und Zahl der gefundenen Webseiten. */
  searchQueries?: string[];
  searchSources?: number;
}

/** Abhängigkeiten, die Tests ersetzen. */
export interface Deps {
  fetch: typeof fetch;
  sleep: (ms: number) => Promise<void>;
  now: () => number;
  log: (message: string) => void;
}

export const defaultDeps: Deps = {
  fetch: (input, init) => fetch(input, init),
  sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
  now: () => Date.now(),
  log: (message) => console.log(message),
};

export class ProviderError extends Error {
  constructor(
    message: string,
    /** true: ein anderes Modell oder ein späterer Versuch kann helfen. */
    readonly retryable: boolean,
    readonly status?: number,
  ) {
    super(message);
    this.name = "ProviderError";
  }
}

const ATTEMPT_MS = 75_000;
export const UPSTREAM_TIMEOUT_MS = 10_000;

/** Abbruch durch `attemptSignal` (der Anbieter hat nicht rechtzeitig geantwortet). */
export function isTimeout(error: unknown): boolean {
  return error instanceof Error && (error.name === "TimeoutError" || error.name === "AbortError");
}

/** Zeit für einen einzelnen Versuch: begrenzt, und nie länger als die App noch wartet. */
export function attemptMilliseconds(request: GenerateRequest, deps: Deps): number {
  if (request.deadline === undefined) return ATTEMPT_MS;
  return Math.min(ATTEMPT_MS, Math.max(request.deadline - deps.now(), 1_000));
}

export function attemptSignal(request: GenerateRequest, deps: Deps): AbortSignal {
  return AbortSignal.timeout(attemptMilliseconds(request, deps));
}
