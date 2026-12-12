/**
 * Eigener Claude-Key („Bring Your Own Key“): Die App schickt den Anthropic-API-Key der Person **pro Anfrage** im
 * JSON-Körper (`ownKey`). Der Worker nutzt ihn nur für genau diese Anfrage an die Anthropic Messages API und vergisst
 * ihn danach: Er wird nicht gespeichert, nicht protokolliert, nicht in Antworten zurückgegeben und nie für eine andere
 * Person verwendet. Bewusst im Körper statt in einem Header: Den Körper erfasst die Cloudflare-Protokollierung nicht.
 *
 * Mit eigenem Key gibt es kein Ausweichen auf die Anbieter des Workers (Kosten und Fehler bleiben nachvollziehbar),
 * und das Tageslimit des Workers zählt nicht – bezahlt wird über das eigene Anthropic-Konto.
 *
 * Fehler kommen als verständliche deutsche Meldung mit Code `claude_*` in der App an. Unterschieden wird nur nach
 * HTTP-Status, `error.type` und `error.details.error_code` der API, nie nach dem Meldungstext.
 */
import { type Deps, type GenerateRequest, type GenerateResult, PDF_TYPE, type Usage } from "./types";

export const ANTHROPIC_MESSAGES_URL = "https://api.anthropic.com/v1/messages";
export const ANTHROPIC_VERSION = "2026-10-21";
/** Bei einer Ablehnung durch die Sicherheitsprüfung übernimmt serverseitig das empfohlene Ausweichmodell. */
export const FALLBACK_BETA = "server-side-fallback-2026-07-01";

/** Modelle, die die App anbietet, mit Listenpreis in US-Dollar je Million Tokens (Eingabe, Ausgabe). */
export const CLAUDE_MODELS: Record<string, { price: [number, number]; fallbacks: boolean }> = {
  "claude-haiku-5-5": { price: [0.1, 0.5], fallbacks: false },
  "claude-sonnet-5-5": { price: [2, 10], fallbacks: true },
  "claude-opus-5-5": { price: [4, 20], fallbacks: true },
};

/** Preise der möglichen Ausweichmodelle (antworten nur nach einer Ablehnung des gewählten Modells). */
const FALLBACK_PRICES: Record<string, [number, number]> = {
  "claude-opus-5": [5, 25],
  "claude-opus-4-8": [5, 25],
  "claude-sonnet-5": [2, 10],
};

/** Bildformate der Messages API; HEIC muss die App vorher umwandeln. */
const IMAGE_TYPES = new Set(["image/jpeg", "image/png", "image/gif", "image/webp"]);
const RETRY_DELAYS_MS = [0, 1500, 4000];
const RETRYABLE_STATUS = new Set([408, 409, 500, 502, 503, 504, 529]);
/** Antwortlimit ohne Streaming: lange Antworten würden die Wartezeit der App (120 s) ohnehin sprengen. */
const MAX_TOKENS_CAP = 20_000;
/** Denken zählt zum Antwortlimit; so bleibt Platz für die eigentliche Antwort. */
const THINKING_ROOM = 4096;
const LOW_THINKING_ROOM = 1024;

export interface OwnKey {
  provider: "anthropic";
  apiKey: string;
  model: string;
}

/** Fehler mit eigenem Key: Status und Code für die App, Meldung auf Deutsch (ohne Key, ohne Antworttext). */
export class OwnKeyError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
    this.name = "OwnKeyError";
  }
}

/** Liest `ownKey` aus dem Anfragekörper: fehlt → `undefined`, ungültig → `OwnKeyError` (400). */
export function parseOwnKey(value: unknown): OwnKey | undefined {
  if (value === undefined || value === null) return undefined;
  if (typeof value !== "object" || Array.isArray(value)) {
    throw new OwnKeyError(400, "claude_key_format", "Eigener KI-Key: ungültige Angaben.");
  }
  const { provider, apiKey, model } = value as Record<string, unknown>;
  if (provider !== "anthropic") {
    throw new OwnKeyError(
      400,
      "claude_key_format",
      "Eigener KI-Key: nur Anthropic (Claude) wird unterstützt.",
    );
  }
  if (typeof apiKey !== "string" || !looksLikeApiKey(apiKey)) {
    throw new OwnKeyError(
      400,
      "claude_key_format",
      "Das sieht nicht wie ein Anthropic-API-Key aus (beginnt mit „sk-ant-“). Bitte den Key aus der Claude Console " +
        "vollständig einfügen.",
    );
  }
  if (typeof model !== "string" || !(model in CLAUDE_MODELS)) {
    throw new OwnKeyError(
      400,
      "claude_model_unknown",
      "Dieses Claude-Modell kennt der Worker nicht. Bitte in den Einstellungen ein anderes Modell wählen.",
    );
  }
  return { provider, apiKey, model };
}

/** Grobe Formprüfung ohne Inhalt preiszugeben: `sk-ant-…`, kein Admin-Key, keine Leer- oder Steuerzeichen. */
export function looksLikeApiKey(key: string): boolean {
  return /^sk-ant-[A-Za-z0-9_-]{20,250}$/.test(key) && !key.startsWith("sk-ant-admin");
}

/** Denktiefe: Haiku und große JSON-Antworten knapp, sonst die Standardstufe der Modelle. */
export function effortFor(model: string, request: GenerateRequest): "low" | "medium" {
  return request.lowThinking || model.startsWith("claude-haiku") ? "low" : "medium";
}

export function maxTokensFor(model: string, request: GenerateRequest): number {
  const room = effortFor(model, request) === "low" ? LOW_THINKING_ROOM : THINKING_ROOM;
  return Math.min(MAX_TOKENS_CAP, (request.maxOutputTokens ?? 4096) + room);
}

const JSON_RULE =
  "Antworte ausschließlich mit gültigem JSON – ohne Markdown-Codeblock und ohne Text davor oder danach.";

/** Anfragekörper der Messages API. Keine `temperature`: API-Version 2026-10-21 lehnt Sampling-Parameter ab. */
export function anthropicBody(model: string, request: GenerateRequest): Record<string, unknown> {
  for (const image of request.images) {
    if (!IMAGE_TYPES.has(image.mimeType) && image.mimeType !== PDF_TYPE) {
      throw new OwnKeyError(
        422,
        "claude_image_type",
        "Claude kann dieses Bildformat nicht lesen (nur JPEG, PNG, GIF, WebP).",
      );
    }
  }
  const system = [request.system, request.json ? JSON_RULE : undefined].filter(Boolean).join("\n\n");
  const content =
    request.images.length === 0
      ? request.prompt
      : [
          // Bilder vor dem Text: So liest Claude sie am zuverlässigsten.
          ...request.images.map((image) => ({
            // PDF (Prospekt) als Dokument, sonst als Bild.
            type: image.mimeType === PDF_TYPE ? "document" : "image",
            source: { type: "base64", media_type: image.mimeType, data: image.data },
          })),
          { type: "text", text: request.prompt },
        ];
  return {
    model,
    max_tokens: maxTokensFor(model, request),
    ...(system ? { system } : {}),
    messages: [{ role: "user", content }],
    output_config: { effort: effortFor(model, request) },
    ...(CLAUDE_MODELS[model]?.fallbacks ? { fallbacks: "default" } : {}),
  };
}

interface AnthropicMessage {
  model?: string;
  content?: { type?: string; text?: string }[];
  stop_reason?: string;
  usage?: { input_tokens?: number; output_tokens?: number; cache_read_input_tokens?: number };
}

interface AnthropicErrorBody {
  error?: { type?: string; details?: { error_code?: string } };
  request_id?: string;
}

/** Verständliche Meldung je Fehlerart der Anthropic-API (Status, `error.type`, `error.details.error_code`). */
export function errorFor(
  status: number,
  type: string | undefined,
  errorCode: string | undefined,
): OwnKeyError {
  if (status === 401 || type === "authentication_error") {
    return new OwnKeyError(
      422,
      "claude_key_invalid",
      "Anthropic hat deinen Claude-API-Key abgelehnt (ungültig, widerrufen oder abgelaufen). Bitte unter Einstellungen " +
        "› KI › Eigener Claude-Key einen gültigen Key hinterlegen.",
    );
  }
  if (status === 402 || type === "billing_error") {
    return new OwnKeyError(
      422,
      "claude_billing",
      "Dein Anthropic-Guthaben ist aufgebraucht oder es gibt ein Zahlungsproblem. Lade in der Claude Console unter " +
        "„Billing“ Guthaben auf.",
    );
  }
  if (status === 403 || type === "permission_error") {
    return new OwnKeyError(
      422,
      "claude_forbidden",
      "Dieser Claude-Key darf diese Anfrage nicht stellen (Rechte des Workspaces in der Claude Console prüfen).",
    );
  }
  if (status === 404 || type === "not_found_error") {
    return new OwnKeyError(
      422,
      "claude_model_unavailable",
      "Das gewählte Claude-Modell ist für deinen Key nicht verfügbar. Bitte ein anderes Modell wählen.",
    );
  }
  if (status === 413 || type === "request_too_large") {
    return new OwnKeyError(
      422,
      "claude_too_large",
      "Die Anfrage ist für Claude zu groß (z. B. zu große Fotos).",
    );
  }
  if (status === 429 && errorCode === "enforced_spend_limit_reached") {
    return new OwnKeyError(
      429,
      "claude_spend_limit",
      "Das monatliche Ausgabenlimit deines Anthropic-Kontos ist erreicht. Bis es wieder freigegeben ist, nutzt du " +
        "besser den Standardweg (eigenen Claude-Key ausschalten).",
    );
  }
  if (status === 429 || type === "rate_limit_error") {
    return new OwnKeyError(
      429,
      "claude_rate_limited",
      "Zu viele Anfragen an Claude in kurzer Zeit (Rate-Limit deines Anthropic-Kontos). Bitte in einer Minute erneut " +
        "versuchen.",
    );
  }
  if (status === 400 || type === "invalid_request_error") {
    // Auch ein selbst gesetztes Ausgabenlimit oder fehlendes Guthaben kann als 400 kommen; der Text der API wird
    // bewusst nicht ausgewertet.
    return new OwnKeyError(
      422,
      "claude_rejected",
      "Claude hat die Anfrage abgelehnt. Häufige Ursachen: kein Guthaben mehr oder ein selbst gesetztes " +
        "Ausgabenlimit in der Claude Console.",
    );
  }
  return new OwnKeyError(
    502,
    "claude_unavailable",
    `Claude ist gerade überlastet oder nicht erreichbar (Fehlercode ${status}). Bitte gleich noch einmal versuchen.`,
  );
}

function usageOf(body: AnthropicMessage): Usage | undefined {
  const usage = body.usage;
  if (!usage) return undefined;
  return { inputTokens: usage.input_tokens ?? 0, outputTokens: usage.output_tokens ?? 0 };
}

/** Listenpreis einer Anfrage in US-Dollar (Modell, das tatsächlich geantwortet hat). */
export function claudePriceUsd(model: string, usage: Usage | undefined): number | undefined {
  if (!usage) return undefined;
  const price = CLAUDE_MODELS[model]?.price ?? FALLBACK_PRICES[model];
  if (!price) return undefined;
  const [input, output] = price;
  return Math.round(((usage.inputTokens * input + usage.outputTokens * output) / 1_000_000) * 1e6) / 1e6;
}

/** Text aus der Antwort; Ablehnung, abgeschnittene oder leere Antworten sind Fehler mit eigener Meldung. */
export function textOf(body: AnthropicMessage, json: boolean): string {
  if (body.stop_reason === "refusal") {
    throw new OwnKeyError(
      422,
      "claude_refused",
      "Claude hat diese Anfrage aus Sicherheitsgründen abgelehnt. Bitte anders formulieren.",
    );
  }
  const text = (body.content ?? [])
    .filter((block) => block.type === "text")
    .map((block) => block.text ?? "")
    .join("")
    .trim();
  if (json && body.stop_reason === "max_tokens") {
    throw new OwnKeyError(
      422,
      "claude_truncated",
      "Die Antwort von Claude war zu lang und wurde abgeschnitten. Bitte erneut versuchen oder für diese Aufgabe ein " +
        "schnelleres Modell wählen.",
    );
  }
  if (!text) throw new OwnKeyError(502, "ai_invalid", "Claude hat keine Antwort geliefert.");
  return text;
}

/**
 * Ein Aufruf der Messages API mit dem Key der Person. Wiederholt nur vorübergehende Fehler (Überlastung, 5xx) und
 * nur, solange die App noch wartet; Rate-Limits und Key-Fehler gehen sofort mit Meldung zurück.
 */
export async function generateWithOwnKey(
  ownKey: OwnKey,
  request: GenerateRequest,
  deps: Deps,
): Promise<GenerateResult> {
  const { apiKey, model } = ownKey;
  const body = JSON.stringify(anthropicBody(model, request));
  const headers: Record<string, string> = {
    "content-type": "application/json",
    "x-api-key": apiKey,
    "anthropic-version": ANTHROPIC_VERSION,
    ...(CLAUDE_MODELS[model]?.fallbacks ? { "anthropic-beta": FALLBACK_BETA } : {}),
  };
  let lastError: OwnKeyError | undefined;
  for (const [attempt, delay] of RETRY_DELAYS_MS.entries()) {
    if (delay) await deps.sleep(delay);
    const remaining = request.deadline === undefined ? 100_000 : request.deadline - deps.now();
    if (remaining <= 1_000) break;
    let response: Response;
    try {
      response = await deps.fetch(ANTHROPIC_MESSAGES_URL, {
        method: "POST",
        headers,
        body,
        signal: AbortSignal.timeout(remaining),
      });
    } catch (error) {
      // Nur die Art des Fehlers protokollieren; die Anfrage (mit Key) nie.
      const name = error instanceof Error ? error.name : "Fehler";
      deps.log(`[claude] ${model}: nicht erreichbar (${name}), Versuch ${attempt + 1}`);
      lastError =
        name === "TimeoutError"
          ? new OwnKeyError(
              504,
              "claude_timeout",
              "Claude hat nicht rechtzeitig geantwortet. Für lange Aufgaben ein schnelleres Modell wählen oder erneut " +
                "versuchen.",
            )
          : new OwnKeyError(502, "claude_unreachable", "Die Anthropic-API ist gerade nicht erreichbar.");
      if (name === "TimeoutError") break;
      continue;
    }
    const raw = await response.text();
    if (!response.ok) {
      let parsed: AnthropicErrorBody = {};
      try {
        parsed = JSON.parse(raw) as AnthropicErrorBody;
      } catch {
        // Kein JSON (z. B. Fehlerseite eines Proxys): nur der Status zählt.
      }
      const type = parsed.error?.type;
      // Status, Art und Request-ID helfen bei der Fehlersuche; Meldungstext und Key bleiben draußen.
      deps.log(
        `[claude] ${model}: HTTP ${response.status} ${type ?? ""} ${parsed.request_id ?? ""}`.trimEnd(),
      );
      lastError = errorFor(response.status, type, parsed.error?.details?.error_code);
      const hint = response.headers.get("x-should-retry");
      const retryable = hint === null ? RETRYABLE_STATUS.has(response.status) : hint === "true";
      if (!retryable || response.status === 429) break;
      continue;
    }
    let message: AnthropicMessage;
    try {
      message = JSON.parse(raw) as AnthropicMessage;
    } catch {
      lastError = new OwnKeyError(502, "ai_invalid", "Claude hat keine lesbare Antwort geliefert.");
      continue;
    }
    const servedModel = typeof message.model === "string" && message.model ? message.model : model;
    return {
      text: textOf(message, request.json),
      model: servedModel,
      provider: "anthropic",
      usage: usageOf(message),
    };
  }
  throw (
    lastError ??
    new OwnKeyError(
      504,
      "claude_timeout",
      "Claude hat nicht rechtzeitig geantwortet. Bitte erneut versuchen oder ein schnelleres Modell wählen.",
    )
  );
}
