import { type Preference, providerOrder, trainsOnInputs } from "./providers";
import { type Deps, type Env, type GenerateRequest, type GenerateResult, PDF_TYPE } from "./types";

export class AllProvidersFailed extends Error {
  constructor(
    readonly attempts: string[],
    /** `ai_invalid`: Mindestens ein Anbieter hat geantwortet, aber unbrauchbar; `ai_unavailable`: keiner erreichbar. */
    readonly code: "ai_unavailable" | "ai_invalid" = "ai_unavailable",
  ) {
    super(`Alle KI-Anbieter fehlgeschlagen: ${attempts.join(" | ")}`);
    this.name = "AllProvidersFailed";
  }
}

export interface AcceptedResult extends GenerateResult {
  /** Ergebnis von `accept`; ohne `accept` der Text. */
  output: unknown;
}

/**
 * Anbieter der Reihe nach (siehe providers.ts), bis einer brauchbar antwortet. `accept` prüft die Antwort und wirft,
 * wenn sie nicht zu gebrauchen ist; dann kommt der nächste Anbieter dran. Die Pausen und Wiederholungen liegen in
 * den Anbietern, hier wird nur weitergereicht und auf die Frist geachtet.
 */
export async function generate(
  request: GenerateRequest,
  env: Env,
  deps: Deps,
  preference: Preference = "auto",
  /** Bekommt auch das Ergebnis (z. B. Suchanfragen der Websuche). */
  accept: (text: string, result: GenerateResult) => unknown = (text) => text,
): Promise<AcceptedResult> {
  const attempts: string[] = [];
  let invalid = false;
  const providers = providerOrder(
    env,
    preference,
    request.images.length > 0,
    request.task,
    request.images.some((image) => image.mimeType === PDF_TYPE),
    request.search === true,
  ).filter((provider) => !request.noTraining || !trainsOnInputs(provider, env));
  for (const provider of providers) {
    if (!provider.enabled(env)) {
      attempts.push(`${provider.label}: nicht eingerichtet`);
      continue;
    }
    if (request.deadline !== undefined && deps.now() >= request.deadline) {
      attempts.push(`${provider.label}: Zeitlimit erreicht`);
      continue;
    }
    let result: GenerateResult;
    try {
      result = await provider.run(request, env, deps);
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      deps.log(`[ai] ${provider.label} fehlgeschlagen: ${message}`);
      attempts.push(`${provider.label}: ${message}`);
      continue;
    }
    try {
      return { ...result, output: accept(result.text, result) };
    } catch (error) {
      invalid = true;
      const message = error instanceof Error ? error.message : String(error);
      deps.log(`[ai] ${provider.label} (${result.model}): Antwort unbrauchbar: ${message}`);
      attempts.push(`${provider.label}: Antwort unbrauchbar (${message})`);
    }
  }
  if (providers.length === 0) attempts.push("kein passender Anbieter für diese Einstellung");
  throw new AllProvidersFailed(attempts, invalid ? "ai_invalid" : "ai_unavailable");
}

/** JSON aus einer Modellantwort, auch wenn sie in ```json … ``` eingepackt ist. */
export function parseJsonOutput(text: string): unknown {
  try {
    return parseJsonValues(text);
  } catch {
    throw new SyntaxError("Antwort ist kein gültiges JSON");
  }
}

function parseJsonValues(text: string): unknown {
  const fenced = text.match(/```(?:json)?\s*([\s\S]*?)```/);
  const body = (fenced?.[1] ?? text).trim();
  try {
    return JSON.parse(body);
  } catch (error) {
    // Manche Modelle liefern mehrere Objekte hintereinander („{…}\n{…}“), z. B. je Mahlzeit eines.
    const values = topLevelValues(body);
    if (values.length > 1) return values.map((value) => JSON.parse(value));
    throw error;
  }
}

/** Zerlegt Text in die obersten JSON-Objekte bzw. -Listen (Klammern außerhalb von Zeichenketten zählen). */
function topLevelValues(text: string): string[] {
  const values: string[] = [];
  let depth = 0;
  let start = -1;
  let inString = false;
  let escaped = false;
  for (let i = 0; i < text.length; i++) {
    const char = text[i];
    if (inString) {
      if (escaped) escaped = false;
      else if (char === "\\") escaped = true;
      else if (char === '"') inString = false;
      continue;
    }
    if (char === '"') inString = true;
    else if (char === "{" || char === "[") {
      if (depth === 0) start = i;
      depth++;
    } else if ((char === "}" || char === "]") && depth > 0) {
      depth--;
      if (depth === 0 && start >= 0) values.push(text.slice(start, i + 1));
    }
  }
  return depth === 0 ? values : [];
}
