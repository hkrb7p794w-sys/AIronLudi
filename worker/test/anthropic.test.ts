import { describe, expect, it } from "vitest";
import {
  ANTHROPIC_MESSAGES_URL,
  ANTHROPIC_VERSION,
  anthropicBody,
  claudePriceUsd,
  effortFor,
  FALLBACK_BETA,
  generateWithOwnKey,
  looksLikeApiKey,
  maxTokensFor,
  type OwnKey,
  OwnKeyError,
  parseOwnKey,
} from "../src/anthropic";
import { guestToken } from "../src/auth";
import { handle } from "../src/index";
import type { Env, GenerateRequest } from "../src/types";
import { recordUsage, type UsageStore } from "../src/usage";
import { env, fakeDeps, jsonResponse, textResponse } from "./helpers";

/** Testwert in der Form eines Anthropic-Keys (kein echter Key). */
const KEY = "sk-ant-api03-TESTKEY_nicht_echt_0123456789abcdef";
const opus: OwnKey = { provider: "anthropic", apiKey: KEY, model: "claude-opus-5-5" };
const haiku: OwnKey = { provider: "anthropic", apiKey: KEY, model: "claude-haiku-5-5" };
const request = (extra: Partial<GenerateRequest> = {}): GenerateRequest => ({
  prompt: "p",
  system: "s",
  json: true,
  images: [],
  ...extra,
});

const claudeText = (text: string, extra: Record<string, unknown> = {}) =>
  jsonResponse(200, {
    id: "msg_1",
    type: "message",
    role: "assistant",
    model: "claude-opus-5-5",
    content: [
      { type: "thinking", thinking: "" },
      { type: "text", text },
    ],
    stop_reason: "end_turn",
    usage: { input_tokens: 1000, output_tokens: 200 },
    ...extra,
  });

const claudeError = (
  status: number,
  type: string,
  errorCode?: string,
  headers: Record<string, string> = {},
) =>
  new Response(
    JSON.stringify({
      type: "error",
      error: {
        type,
        message: "Text der API, den die App nie sieht",
        ...(errorCode ? { details: { error_code: errorCode } } : {}),
      },
      request_id: "req_test",
    }),
    { status, headers: { "content-type": "application/json", ...headers } },
  );

async function ownKeyError(promise: Promise<unknown>): Promise<OwnKeyError> {
  try {
    await promise;
  } catch (error) {
    if (error instanceof OwnKeyError) return error;
    throw error;
  }
  throw new Error("kein Fehler");
}

describe("eigener Claude-Key: Eingabe", () => {
  it("liest ownKey aus der Anfrage", () => {
    expect(parseOwnKey(undefined)).toBeUndefined();
    expect(parseOwnKey(null)).toBeUndefined();
    expect(parseOwnKey({ provider: "anthropic", apiKey: KEY, model: "claude-haiku-5-5" })).toEqual(haiku);
  });

  it("lehnt falsche Anbieter, Keys und Modelle mit 400 ab", () => {
    const cases: [unknown, string][] = [
      ["sk-ant-x", "claude_key_format"],
      [{ provider: "openai", apiKey: KEY, model: "claude-haiku-5-5" }, "claude_key_format"],
      [{ provider: "anthropic", apiKey: "sk-falsch", model: "claude-haiku-5-5" }, "claude_key_format"],
      [{ provider: "anthropic", apiKey: `${KEY} `, model: "claude-haiku-5-5" }, "claude_key_format"],
      [{ provider: "anthropic", apiKey: KEY, model: "gpt-4.1" }, "claude_model_unknown"],
    ];
    for (const [value, code] of cases) {
      try {
        parseOwnKey(value);
        throw new Error("kein Fehler");
      } catch (error) {
        expect(error).toBeInstanceOf(OwnKeyError);
        expect((error as OwnKeyError).status).toBe(400);
        expect((error as OwnKeyError).code).toBe(code);
        expect((error as OwnKeyError).message).not.toContain(KEY);
      }
    }
  });

  it("erkennt die Form eines API-Keys, aber keine Admin-Keys", () => {
    expect(looksLikeApiKey(KEY)).toBe(true);
    expect(looksLikeApiKey("sk-ant-admin01-abcdefghijklmnopqrstuvwxyz")).toBe(false);
    expect(looksLikeApiKey("sk-ant-api03-zu\nkurz-abcdefghijklmnopqrstuvwxyz")).toBe(false);
    expect(looksLikeApiKey("")).toBe(false);
  });
});

describe("eigener Claude-Key: Anfrage", () => {
  it("baut eine Messages-Anfrage ohne Sampling-Parameter mit JSON-Regel", () => {
    const body = anthropicBody("claude-opus-5-5", request({ maxOutputTokens: 6000 }));
    expect(body).toEqual({
      model: "claude-opus-5-5",
      max_tokens: 6000 + 4096,
      system: expect.stringContaining("Antworte ausschließlich mit gültigem JSON"),
      messages: [{ role: "user", content: "p" }],
      output_config: { effort: "medium" },
      fallbacks: "default",
    });
    expect(body.system).toMatch(/^s\n\n/);
    expect(body).not.toHaveProperty("temperature");
    expect(body).not.toHaveProperty("thinking");
  });

  it("denkt bei Haiku und großen JSON-Antworten knapp und ohne Ausweichmodell bei Haiku", () => {
    expect(effortFor("claude-haiku-5-5", request())).toBe("low");
    expect(effortFor("claude-opus-5-5", request({ lowThinking: true }))).toBe("low");
    expect(effortFor("claude-sonnet-5-5", request())).toBe("medium");
    expect(maxTokensFor("claude-opus-5-5", request({ maxOutputTokens: 16000, lowThinking: true }))).toBe(
      17024,
    );
    expect(maxTokensFor("claude-opus-5-5", request({ maxOutputTokens: 18000 }))).toBe(20000);
    expect(anthropicBody("claude-haiku-5-5", request())).not.toHaveProperty("fallbacks");
  });

  it("schickt Bilder vor dem Text und lehnt HEIC ab", () => {
    const body = anthropicBody(
      "claude-haiku-5-5",
      request({ images: [{ mimeType: "image/jpeg", data: "QUJD" }] }),
    ) as { messages: { content: unknown }[] };
    expect(body.messages[0]?.content).toEqual([
      { type: "image", source: { type: "base64", media_type: "image/jpeg", data: "QUJD" } },
      { type: "text", text: "p" },
    ]);
    expect(() =>
      anthropicBody("claude-haiku-5-5", request({ images: [{ mimeType: "image/heic", data: "QUJD" }] })),
    ).toThrow(OwnKeyError);
  });

  it("ruft die Messages API mit dem Key der Person auf und liest Text, Modell und Verbrauch", async () => {
    const deps = fakeDeps([() => claudeText('{"ok":true}')]);
    const result = await generateWithOwnKey(opus, request(), deps);
    expect(result).toEqual({
      text: '{"ok":true}',
      model: "claude-opus-5-5",
      provider: "anthropic",
      usage: { inputTokens: 1000, outputTokens: 200 },
    });
    const call = deps.calls[0];
    expect(call?.url).toBe(ANTHROPIC_MESSAGES_URL);
    expect(call?.init?.headers).toMatchObject({
      "x-api-key": KEY,
      "anthropic-version": ANTHROPIC_VERSION,
      "anthropic-beta": FALLBACK_BETA,
    });
    expect(JSON.stringify(call?.body)).not.toContain(KEY);
  });

  it("schickt für Haiku keinen Beta-Header", async () => {
    const deps = fakeDeps([() => claudeText("ok", { model: "claude-haiku-5-5" })]);
    await generateWithOwnKey(haiku, request({ json: false }), deps);
    expect(deps.calls[0]?.init?.headers).not.toHaveProperty("anthropic-beta");
  });

  it("meldet das Ausweichmodell, wenn es geantwortet hat", async () => {
    const deps = fakeDeps([() => claudeText("{}", { model: "claude-opus-4-8" })]);
    const result = await generateWithOwnKey(opus, request(), deps);
    expect(result.model).toBe("claude-opus-4-8");
    expect(claudePriceUsd(result.model, result.usage)).toBe(0.01);
  });

  it("berechnet den Listenpreis je Modell", () => {
    const usage = { inputTokens: 1_000_000, outputTokens: 1_000_000 };
    expect(claudePriceUsd("claude-haiku-5-5", usage)).toBe(0.6);
    expect(claudePriceUsd("claude-sonnet-5-5", usage)).toBe(12);
    expect(claudePriceUsd("claude-opus-5-5", usage)).toBe(24);
    expect(claudePriceUsd("unbekannt", usage)).toBeUndefined();
    expect(claudePriceUsd("claude-opus-5-5", undefined)).toBeUndefined();
  });
});

describe("eigener Claude-Key: Fehler", () => {
  const cases: [Response, number, string][] = [
    [claudeError(401, "authentication_error"), 422, "claude_key_invalid"],
    [claudeError(402, "billing_error"), 422, "claude_billing"],
    [claudeError(403, "permission_error"), 422, "claude_forbidden"],
    [claudeError(404, "not_found_error"), 422, "claude_model_unavailable"],
    [claudeError(400, "invalid_request_error"), 422, "claude_rejected"],
    [claudeError(413, "request_too_large"), 422, "claude_too_large"],
    [claudeError(429, "rate_limit_error", "enforced_spend_limit_reached"), 429, "claude_spend_limit"],
    [
      claudeError(429, "rate_limit_error", undefined, { "x-should-retry": "true" }),
      429,
      "claude_rate_limited",
    ],
  ];
  for (const [response, status, code] of cases) {
    it(`${response.status} → ${code} ohne Wiederholung und ohne Key im Protokoll`, async () => {
      const deps = fakeDeps([() => response]);
      const error = await ownKeyError(generateWithOwnKey(opus, request(), deps));
      expect({ status: error.status, code: error.code }).toEqual({ status, code });
      expect(deps.calls).toHaveLength(1);
      expect(error.message).not.toContain("Text der API");
      expect(deps.logs.join("\n")).not.toContain(KEY);
      expect(deps.logs.join("\n")).toContain("req_test");
    });
  }

  it("wiederholt Überlastung und gibt danach auf", async () => {
    const deps = fakeDeps([
      () => claudeError(529, "overloaded_error"),
      () => claudeError(500, "api_error"),
      () => claudeError(529, "overloaded_error"),
    ]);
    const error = await ownKeyError(generateWithOwnKey(opus, request({ deadline: 1_100_000 }), deps));
    expect(error.code).toBe("claude_unavailable");
    expect(error.status).toBe(502);
    expect(deps.calls).toHaveLength(3);
  });

  it("wiederholt nach Überlastung erfolgreich", async () => {
    const deps = fakeDeps([() => claudeError(529, "overloaded_error"), () => claudeText("{}")]);
    expect((await generateWithOwnKey(opus, request(), deps)).text).toBe("{}");
  });

  it("folgt x-should-retry: false", async () => {
    const deps = fakeDeps([() => claudeError(500, "api_error", undefined, { "x-should-retry": "false" })]);
    await ownKeyError(generateWithOwnKey(opus, request(), deps));
    expect(deps.calls).toHaveLength(1);
  });

  it("meldet Netzwerkfehler und Fehlerseiten ohne JSON", async () => {
    const network = fakeDeps([
      () => {
        throw new TypeError("fetch failed");
      },
      () => textResponse(502, "<html>Bad Gateway</html>"),
      () => textResponse(502, "<html>Bad Gateway</html>"),
    ]);
    const error = await ownKeyError(generateWithOwnKey(opus, request(), network));
    expect(error.code).toBe("claude_unavailable");
    expect(network.calls).toHaveLength(3);
  });

  it("meldet Ablehnung, abgeschnittenes JSON und leere Antworten", async () => {
    const refused = fakeDeps([
      () =>
        jsonResponse(200, {
          model: "claude-opus-5-5",
          content: [],
          stop_reason: "refusal",
          stop_details: { type: "refusal", category: "cyber" },
        }),
    ]);
    expect((await ownKeyError(generateWithOwnKey(opus, request(), refused))).code).toBe("claude_refused");
    const truncated = fakeDeps([() => claudeText('{"a":', { stop_reason: "max_tokens" })]);
    expect((await ownKeyError(generateWithOwnKey(opus, request(), truncated))).code).toBe("claude_truncated");
    const empty = fakeDeps([
      () => jsonResponse(200, { content: [{ type: "thinking" }], stop_reason: "end_turn" }),
    ]);
    expect((await ownKeyError(generateWithOwnKey(opus, request(), empty))).code).toBe("ai_invalid");
  });

  it("versucht nichts mehr, wenn die App nicht mehr wartet", async () => {
    const deps = fakeDeps([]);
    const error = await ownKeyError(generateWithOwnKey(opus, request({ deadline: 1_000_000 }), deps));
    expect(error.code).toBe("claude_timeout");
    expect(deps.calls).toHaveLength(0);
  });
});

describe("eigener Claude-Key im Worker", () => {
  const post = (body: unknown, token = "app-token-123") =>
    new Request("https://coach-ai.example.workers.dev/v1/ai/generate", {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      body: JSON.stringify(body),
    });

  function memoryStore(): UsageStore & { data: Map<string, string> } {
    const data = new Map<string, string>();
    return {
      data,
      get: async (key) => data.get(key) ?? null,
      put: async (key, value) => {
        data.set(key, value);
      },
      list: async () => ({ keys: [], list_complete: true }),
    };
  }

  it("leitet die Aufgabe nur an Claude weiter und gibt den Key nicht zurück", async () => {
    const deps = fakeDeps([() => claudeText('{"ok": true, "gruss": "Hallo"}')]);
    const response = await handle(post({ task: "ping", ownKey: opus }), env, deps);
    expect(response.status).toBe(200);
    const text = await response.text();
    expect(JSON.parse(text)).toEqual({
      output: { ok: true, gruss: "Hallo" },
      model: "claude-opus-5-5",
      provider: "anthropic",
      usage: { inputTokens: 1000, outputTokens: 200, listPriceUsd: 0.008 },
    });
    expect(text).not.toContain(KEY);
    expect(deps.calls.map((call) => call.url)).toEqual([ANTHROPIC_MESSAGES_URL]);
    expect(deps.logs.join("\n")).not.toContain(KEY);
  });

  it("weicht bei Fehlern nicht auf die Anbieter des Workers aus", async () => {
    const deps = fakeDeps([() => claudeError(401, "authentication_error")]);
    const response = await handle(post({ task: "ping", ownKey: opus }), env, deps);
    expect(response.status).toBe(422);
    expect(await response.json()).toEqual({
      error: expect.stringContaining("Claude-API-Key abgelehnt"),
      code: "claude_key_invalid",
    });
    expect(deps.calls).toHaveLength(1);
  });

  it("prüft den Key vor jedem Aufruf", async () => {
    const deps = fakeDeps([]);
    const response = await handle(post({ task: "ping", ownKey: { ...opus, apiKey: "falsch" } }), env, deps);
    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ code: "claude_key_format" });
    expect(deps.calls).toHaveLength(0);
  });

  it("verlangt weiter die Anmeldung am Worker", async () => {
    const deps = fakeDeps([]);
    expect((await handle(post({ task: "ping", ownKey: opus }, "falsch"), env, deps)).status).toBe(401);
    expect(deps.calls).toHaveLength(0);
  });

  it("zählt nicht zum Tageslimit des Workers", async () => {
    const NOW = Date.UTC(2026, 10, 11, 12);
    const store = memoryStore();
    const id = "abcdefghjkmn";
    await recordUsage(store, { kind: "guest", id }, NOW, "daily_note", "gemini", 0);
    const limited = { ...env, LEAGUE: store, AI_GUEST_DAILY_LIMIT: "1" } as unknown as Env;
    const token = await guestToken(env.COACH_APP_TOKEN ?? "", id);
    const shared = await handle(post({ task: "daily_note", input: {} }, token), limited, fakeDeps([], NOW));
    expect(shared.status).toBe(429);
    const before = [...store.data.values()];
    const own = fakeDeps([() => claudeText('{"ok": true}')], NOW);
    const response = await handle(post({ task: "ping", ownKey: haiku }, token), limited, own);
    expect(response.status).toBe(200);
    expect([...store.data.values()]).toEqual(before);
  });

  it("meldet unbrauchbare Antworten als ai_invalid", async () => {
    const deps = fakeDeps([() => claudeText("kein json")]);
    const response = await handle(post({ task: "ping", ownKey: haiku }), env, deps);
    expect(response.status).toBe(502);
    expect(await response.json()).toMatchObject({ code: "ai_invalid" });
  });

  it("nennt die erlaubten Claude-Modelle in /v1/health", async () => {
    const response = await handle(new Request("https://x/v1/health"), env, fakeDeps([]));
    expect(await response.json()).toMatchObject({
      ownKeys: { anthropic: ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5"] },
    });
  });
});
