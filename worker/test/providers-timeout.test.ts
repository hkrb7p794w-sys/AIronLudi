import { expect, it } from "vitest";
import { handle } from "../src/index";
import { groundMeal } from "../src/nutrition";
import type { Deps, Env } from "../src/types";
import { env, fakeDeps, geminiText } from "./helpers";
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
