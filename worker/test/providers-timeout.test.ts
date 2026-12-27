import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { generate } from "../src/ai";
import { resetGeminiState } from "../src/gemini";
import { resetGroqState } from "../src/groq";
import { handle } from "../src/index";
import { groundMeal } from "../src/nutrition";
import type { Deps, Env } from "../src/types";
import { handleWhoop } from "../src/whoop";
import { type Call, env, fakeDeps, geminiText, groqText } from "./helpers";
import { memoryDatabase } from "./sqlite";

const ask = (body: unknown) =>
  new Request("https://x/v1/ai/generate", {
    method: "POST",
    headers: { authorization: "Bearer app-token-123" },
    body: JSON.stringify(body),
  });

it("hängt Gemini, antwortet der nächste Anbieter rechtzeitig", async () => {
  let clock = 1_000_000;
  const deps = {
    ...fakeDeps([]),
    now: () => clock,
    sleep: async (ms: number) => {
      clock += ms;
    },
    log: () => {},
    fetch: async (url: string | URL | Request) => {
      if (String(url).includes("googleapis")) {
        clock += 75_000;
        throw new DOMException("timeout", "TimeoutError");
      }
      const content = JSON.stringify({ titel: "Apfel", items: [{ name: "Apfel", portion_g: 150 }] });
      return new Response(JSON.stringify({ choices: [{ message: { content } }] }));
    },
  } as unknown as Deps;
  const image = { mimeType: "image/jpeg", data: "AAAA" };
  const request = ask({ task: "meal_analyze", input: { text: "Apfel" }, images: [image] });
  const response = await handle(request, { ...env, DB: memoryDatabase() } as unknown as Env, deps);
  expect(response.status).toBe(200);
  expect(((await response.json()) as { provider: string }).provider).toBe("groq");
  expect(clock - 1_000_000).toBeLessThan(105_000);
});

it("Werte aus verworfenen Chat-Antworten stehen nicht im Protokoll", async () => {
  const deps = fakeDeps([
    () => geminiText('{"antwort":"Mit deinem Gewicht von 83,7 kg passt das.","quellen":[]}'),
    () => new Response("{}", { status: 500 }),
  ]);
  await handle(ask({ task: "coach_chat", provider: "gemini", input: { frage: "Wie geht es?" } }), env, deps);
  expect(deps.logs.join("\n")).toContain("unbelegten Zahlen");
  expect(deps.logs.join("\n")).not.toContain("83");
});

it("„vielleicht vergessen“ bleibt bei mehreren Mahlzeiten erhalten", () => {
  const meal = groundMeal([
    { titel: "A", items: [{ name: "x" }], vielleicht_vergessen: ["Öl"] },
    { titel: "B", items: [], vielleicht_vergessen: ["Soße"] },
  ]) as Record<string, unknown>;
  expect(meal.vielleicht_vergessen).toEqual(["Öl", "Soße"]);
});

describe("hängende Anbieter", () => {
  let limits: number[] = [];

  beforeEach(() => {
    limits = [];
    resetGeminiState();
    resetGroqState();
    vi.spyOn(AbortSignal, "timeout").mockImplementation((milliseconds) => {
      limits.push(milliseconds);
      const controller = new AbortController();
      setTimeout(() => controller.abort(new DOMException("timeout", "TimeoutError")), 0);
      return controller.signal;
    });
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  const hang = ({ init }: Call) =>
    new Promise<Response>((_, reject) => {
      init?.signal?.addEventListener("abort", () => reject(init.signal?.reason));
    });

  const get = (path: string) => new Request(`https://x${path}`);

  it.each([
    ["MET Norway", "/v1/weather/forecast?lat=50&lon=8"],
    ["Open-Meteo", "/v1/weather/wind?lat=50&lon=8"],
  ])("%s bricht nach höchstens 10 Sekunden mit 502 ab", async (_, path) => {
    const response = await handle(get(path), { ...env, OPERATOR_EMAIL: "a@b.de" }, fakeDeps([hang]));
    expect(response.status).toBe(502);
    expect(Math.max(...limits)).toBeLessThanOrEqual(10_000);
  });

  it.each([
    ["ohne Antwort", hang],
    [
      "mit hängendem Antworttext",
      (call: Call) => {
        const body = new ReadableStream({
          start: (stream) => {
            call.init?.signal?.addEventListener("abort", () => stream.error(call.init?.signal?.reason));
          },
        });
        return new Response(body);
      },
    ],
  ])("WHOOP %s: whoop_unreachable nach höchstens 10 Sekunden", async (_, responder) => {
    const request = new Request("https://x/v1/whoop/token", {
      method: "POST",
      body: JSON.stringify({ grant_type: "authorization_code", code: "abc" }),
    });
    const whoop = { ...env, WHOOP_CLIENT_ID: "id", WHOOP_CLIENT_SECRET: "secret" };
    const fetch = async (_: unknown, init?: RequestInit) => responder({ url: "", init });
    const response = await handleWhoop(request, whoop, { ...fakeDeps([]), fetch } as Deps);
    expect(response?.status).toBe(502);
    expect(await response?.json()).toMatchObject({ code: "whoop_unreachable" });
    expect(Math.max(...limits)).toBeLessThanOrEqual(10_000);
  });

  const request = {
    system: "s",
    prompt: "p",
    json: false,
    images: [],
    deadline: 1_000_000 + 105_000,
    task: "daily_note",
  };

  it("hängt Geminis Modellliste, antwortet der Ersatzanbieter", async () => {
    const busy = () => new Response("{}", { status: 503 });
    const deps = fakeDeps([busy, busy, busy, hang, () => groqText("Ruhetag.")]);
    const result = await generate(request, env, deps, "gemini");
    expect(result.provider).toBe("groq");
    expect(limits.filter((ms) => ms <= 10_000)).toHaveLength(1);
  });

  it("hängt Groqs Modellliste, antwortet der Ersatzanbieter", async () => {
    const gone = () => new Response("{}", { status: 404 });
    const deps = fakeDeps([gone, hang, () => geminiText("Ruhetag.")]);
    const result = await generate({ ...request, task: "gym_hints" }, env, deps);
    expect(result.provider).toBe("gemini");
    expect(limits.filter((ms) => ms <= 10_000)).toHaveLength(1);
  });
});
