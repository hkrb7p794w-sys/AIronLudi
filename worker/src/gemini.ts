/**
 * Robuster Gemini-Aufruf – übernommen aus dem Altbestand (garmin_ai_coach/ai_coach.py):
 * - 404 „nicht mehr verfügbar“: das in der Meldung genannte Nachfolgemodell nehmen.
 * - 429/5xx: mit Pause wiederholen, danach auf ein anderes Flash-Modell aus der Modellliste
 *   der API ausweichen („lite“ zuerst) und das Hauptmodell 30 Minuten meiden.
 * Pausen kürzer als im Add-on, weil die App auf die Antwort wartet.
 */
import {
  attemptSignal,
  type Deps,
  type Env,
  type GenerateRequest,
  type GenerateResult,
  isTimeout,
  ProviderError,
  UPSTREAM_TIMEOUT_MS,
  type Usage,
} from "./types";

const BASE = "https://generativelanguage.googleapis.com/v1beta";
/**
 * Neuestes Flash-Modell im kostenlosen Kontingent (Preisseite von Google, Stand 21.12.2026). Stärker, ebenfalls
 * kostenlos: `gemini-4-hydrogen` – per Variable `GEMINI_MODEL` wählbar.
 */
export const DEFAULT_MODEL = "gemini-3.8-flash";

/** Gemini 3 und neuer (Gemini 4, „helium“ …): JSON-Modus auch mit Suche, Denkstufe einstellbar. */
export function isModernGemini(model: string): boolean {
  return !/^gemini-[12]\./.test(model);
}
/**
 * Websuche (Google-Suche): Im kostenlosen Kontingent bietet Google sie nur für die 2.5-Modelle an (500 Anfragen am Tag),
 * für Gemini 3 erst im bezahlten Kontingent. Deshalb zuerst dieses Modell, danach das Hauptmodell.
 */
export const DEFAULT_SEARCH_MODEL = "gemini-2.5-flash";
export const RETRYABLE_STATUS = new Set([429, 500, 502, 503, 504]);
export const RETRY_DELAYS_MS = [0, 1500, 4000];
export const PRIMARY_COOLDOWN_MS = 30 * 60 * 1000;
const MAX_SUCCESSOR_HOPS = 2;

/** Zustand je Worker-Instanz (überlebt mehrere Anfragen, aber keinen Neustart). */
const state: { fallbackModel?: string; primaryDownUntil: number } = { primaryDownUntil: 0 };

export function resetGeminiState(): void {
  state.fallbackModel = undefined;
  state.primaryDownUntil = 0;
}

/** Nachfolgemodell aus einer 404-Meldung, z. B. „… please use models/gemini-3.6-flash …“. */
export function modelFrom404(message: string, tried: string): string | undefined {
  for (const match of message.matchAll(/models\/([A-Za-z0-9.-]+)/g)) {
    // Satzzeichen am Ende gehören nicht zum Namen („… use models/gemini-3.6-flash.“).
    const name = match[1]?.replace(/[.-]+$/, "");
    if (name && name !== tried) return name;
  }
  return undefined;
}

/** Ausweichkandidaten: „lite“ zuerst, Vorschauversionen zuletzt. */
export function rankFallbacks(names: string[], current: string): string[] {
  return names
    .filter((name) => name !== current)
    .sort((a, b) => {
      const key = (n: string) => [n.includes("lite") ? 0 : 1, n.includes("preview") ? 1 : 0] as const;
      const [la, pa] = key(a);
      const [lb, pb] = key(b);
      return la - lb || pa - pb || a.localeCompare(b);
    });
}

async function listFlashModels(env: Env, deps: Deps): Promise<string[]> {
  try {
    const response = await deps.fetch(`${BASE}/models?pageSize=200`, {
      headers: { "x-goog-api-key": env.GEMINI_API_KEY ?? "" },
      signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
    });
    if (!response.ok) return [];
    const body = (await response.json()) as {
      models?: { name?: string; supportedGenerationMethods?: string[] }[];
    };
    return (body.models ?? [])
      .filter((m) => m.supportedGenerationMethods?.includes("generateContent"))
      .map((m) => (m.name ?? "").replace("models/", ""))
      .filter((name) => name.includes("flash"))
      .filter((name) => !/(image|tts|audio|live|embedding|exp)/.test(name));
  } catch (error) {
    deps.log(`[gemini] Modellliste nicht abrufbar: ${String(error)}`);
    return [];
  }
}

async function pickFallback(current: string, env: Env, deps: Deps): Promise<string | undefined> {
  const configured = env.GEMINI_FALLBACK_MODEL?.trim();
  if (configured && configured !== current) return configured;
  if (state.fallbackModel && state.fallbackModel !== current) return state.fallbackModel;
  state.fallbackModel = rankFallbacks(await listFlashModels(env, deps), current)[0];
  return state.fallbackModel;
}

function requestBody(request: GenerateRequest, model: string): unknown {
  const parts: unknown[] = [{ text: request.prompt }];
  for (const image of request.images) {
    parts.push({ inlineData: { mimeType: image.mimeType, data: image.data } });
  }
  // JSON-Modus zusammen mit der Google-Suche können erst die Gemini-3-Modelle; ältere Ausweichmodelle liefern das
  // JSON dann als Text (parseJsonOutput liest es trotzdem).
  const jsonMode = request.json && (!request.search || isModernGemini(model));
  return {
    contents: [{ role: "user", parts }],
    ...(request.system ? { systemInstruction: { parts: [{ text: request.system }] } } : {}),
    ...(request.search ? { tools: [{ google_search: {} }] } : {}),
    // Thinking-Modelle zählen Denk-Tokens mit; ein knappes Budget liefert sonst leere Antworten.
    generationConfig: {
      maxOutputTokens: request.maxOutputTokens ?? 4096,
      ...(request.temperature === undefined ? {} : { temperature: request.temperature }),
      ...(jsonMode ? { responseMimeType: "application/json" } : {}),
      // Nur Gemini 3 kennt die Stufe; ältere Ausweichmodelle würden die Anfrage ablehnen.
      ...(request.lowThinking && isModernGemini(model) ? { thinkingConfig: { thinkingLevel: "low" } } : {}),
    },
  };
}

/** Tokens aus `usageMetadata` (Denk-Tokens zählen zur Ausgabe). */
export function geminiUsage(body: unknown): Usage | undefined {
  const meta = (body as { usageMetadata?: Record<string, number> }).usageMetadata;
  if (!meta) return undefined;
  return {
    inputTokens: meta.promptTokenCount ?? 0,
    outputTokens: (meta.candidatesTokenCount ?? 0) + (meta.thoughtsTokenCount ?? 0),
  };
}

/** Websuche: gestellte Suchanfragen und Zahl der Webseiten aus `groundingMetadata` (fehlt ohne Suche). */
export function geminiSearch(body: unknown): { searchQueries: string[]; searchSources: number } | undefined {
  const meta = (
    body as {
      candidates?: { groundingMetadata?: { webSearchQueries?: unknown; groundingChunks?: unknown } }[];
    }
  ).candidates?.[0]?.groundingMetadata;
  if (!meta) return undefined;
  const queries = Array.isArray(meta.webSearchQueries)
    ? meta.webSearchQueries.filter(
        (query): query is string => typeof query === "string" && query.trim() !== "",
      )
    : [];
  const sources = Array.isArray(meta.groundingChunks) ? meta.groundingChunks.length : 0;
  return { searchQueries: queries, searchSources: sources };
}

/** `json`: Eine abgeschnittene JSON-Antwort (Budget aufgebraucht, Denk-Tokens zählen mit) ist unbrauchbar. */
export function extractText(body: unknown, model: string, json = false): string {
  const typed = body as {
    candidates?: { content?: { parts?: { text?: string }[] }; finishReason?: string }[];
    promptFeedback?: { blockReason?: string };
  };
  const candidate = typed.candidates?.[0];
  if (!candidate) {
    const reason = typed.promptFeedback?.blockReason ?? "unbekannt";
    throw new ProviderError(
      `Gemini (${model}) hat keinen Kandidaten geliefert (blockReason: ${reason})`,
      false,
    );
  }
  const text = (candidate.content?.parts ?? [])
    .map((part) => part.text ?? "")
    .join("")
    .trim();
  if (!text) {
    throw new ProviderError(
      `Gemini (${model}) hat leeren Text geliefert (finishReason: ${candidate.finishReason})`,
      true,
    );
  }
  if (json && candidate.finishReason === "MAX_TOKENS") {
    throw new ProviderError(`Gemini (${model}): Antwort abgeschnitten (zu lang)`, false);
  }
  return text;
}

async function tryModel(
  model: string,
  request: GenerateRequest,
  env: Env,
  deps: Deps,
  hops = 0,
): Promise<GenerateResult> {
  let lastError: ProviderError | undefined;
  for (const [attempt, delay] of RETRY_DELAYS_MS.entries()) {
    if (delay) await deps.sleep(delay);
    if (request.deadline !== undefined && deps.now() >= request.deadline) {
      throw lastError ?? new ProviderError(`Gemini (${model}): Zeitlimit erreicht`, true);
    }
    let response: Response;
    try {
      response = await deps.fetch(`${BASE}/models/${model}:generateContent`, {
        method: "POST",
        headers: { "x-goog-api-key": env.GEMINI_API_KEY ?? "", "content-type": "application/json" },
        body: JSON.stringify(requestBody(request, model)),
        signal: attemptSignal(request, deps),
      });
    } catch (error) {
      // Zeitüberschreitung: Ein weiterer Versuch würde die Zeit der übrigen Anbieter verbrauchen.
      if (isTimeout(error)) throw new ProviderError(`Gemini (${model}): Zeitüberschreitung`, false);
      lastError = new ProviderError(`Netzwerkfehler (${model}): ${String(error)}`, true);
      continue;
    }
    if (response.status === 404 && hops < MAX_SUCCESSOR_HOPS) {
      const successor = modelFrom404(await response.text(), model);
      if (successor) {
        deps.log(`[gemini] Modell ${model} nicht verfügbar, wechsle auf ${successor}`);
        return tryModel(successor, request, env, deps, hops + 1);
      }
      throw new ProviderError(`Gemini-Modell ${model} nicht gefunden`, true, 404);
    }
    if (RETRYABLE_STATUS.has(response.status)) {
      lastError = new ProviderError(`Gemini HTTP ${response.status} (${model})`, true, response.status);
      deps.log(
        `[gemini] Versuch ${attempt + 1}/${RETRY_DELAYS_MS.length} mit ${model}: HTTP ${response.status}`,
      );
      continue;
    }
    if (!response.ok) {
      // Kein Antworttext: Er kann Eingaben enthalten und landet sonst im Protokoll.
      throw new ProviderError(`Gemini HTTP ${response.status} (${model})`, false, response.status);
    }
    try {
      const body = await response.json().catch((error) => {
        if (error instanceof SyntaxError)
          throw new ProviderError(`Gemini (${model}): Antwort ist kein JSON`, false);
        throw error;
      });
      return {
        text: extractText(body, model, request.json),
        model,
        provider: "gemini",
        usage: geminiUsage(body),
        ...(request.search ? geminiSearch(body) : {}),
      };
    } catch (error) {
      if (error instanceof ProviderError && error.retryable) {
        lastError = error;
        continue;
      }
      throw error;
    }
  }
  throw lastError ?? new ProviderError(`Gemini (${model}) ohne Ergebnis`, true);
}

export async function generateWithGemini(
  request: GenerateRequest,
  env: Env,
  deps: Deps,
): Promise<GenerateResult> {
  if (!env.GEMINI_API_KEY) throw new ProviderError("GEMINI_API_KEY ist nicht gesetzt", false);
  const primary = env.GEMINI_MODEL?.trim() || DEFAULT_MODEL;
  if (request.search) return generateSearch(primary, request, env, deps);

  if (deps.now() < state.primaryDownUntil) {
    const fallback = await pickFallback(primary, env, deps);
    if (fallback) {
      try {
        return await tryModel(fallback, request, env, deps);
      } catch (error) {
        deps.log(
          `[gemini] Ausweichmodell ${fallback} fehlgeschlagen (${String(error)}), versuche Hauptmodell`,
        );
      }
    }
  }

  try {
    const result = await tryModel(primary, request, env, deps);
    state.primaryDownUntil = 0;
    return result;
  } catch (error) {
    if (!(error instanceof ProviderError) || !error.retryable) throw error;
    const fallback = await pickFallback(primary, env, deps);
    if (!fallback) throw error;
    deps.log(`[gemini] ${primary} dauerhaft gestört, versuche ${fallback}`);
    state.primaryDownUntil = deps.now() + PRIMARY_COOLDOWN_MS;
    return tryModel(fallback, request, env, deps);
  }
}

/**
 * Websuche: zuerst das Suchmodell (auch kostenlos nutzbar), dann das Hauptmodell (Gemini 3, nur mit bezahltem
 * Kontingent). Ohne den Ausweichzustand der übrigen Aufgaben, damit eine fehlende Suche dort nichts umstellt.
 */
async function generateSearch(
  primary: string,
  request: GenerateRequest,
  env: Env,
  deps: Deps,
): Promise<GenerateResult> {
  const models = [...new Set([env.GEMINI_SEARCH_MODEL?.trim() || DEFAULT_SEARCH_MODEL, primary])];
  let lastError: unknown;
  for (const model of models) {
    try {
      return await tryModel(model, request, env, deps);
    } catch (error) {
      lastError = error;
      deps.log(`[gemini] Suche mit ${model} fehlgeschlagen: ${String(error)}`);
    }
  }
  throw lastError;
}
