import { describe, expect, it } from "vitest";
import { groundChat } from "../src/chat";
import { contradictsRestriction, countsIn, groundPoints, measuresIn, numbersIn } from "../src/grounding";
import { groundInsights } from "../src/insights";
import { inLanguage, parseLanguage } from "../src/language";
import { groundMeal } from "../src/nutrition";
import { TASKS } from "../src/tasks";

const GERMAN = "korrektem Deutsch";

describe("Sprache der Antworten", () => {
  it("kennt nur Englisch, alles andere bleibt Deutsch", () => {
    expect(parseLanguage("en")).toBe("en");
    expect(parseLanguage("fr")).toBe("de");
    expect(parseLanguage(undefined)).toBe("de");
  });

  it("lässt deutsche Prompts unverändert", () => {
    for (const [name, task] of Object.entries(TASKS)) {
      const request = task.build({}, 0);
      expect(inLanguage(request, "de", name)).toBe(request);
    }
  });

  it("bittet jede Aufgabe um Englisch, außer beim Ablesen deutscher Prospekte und Etiketten", () => {
    for (const [name, task] of Object.entries(TASKS)) {
      const { system, prompt } = inLanguage(task.build({}, 0), "en", name);
      if (["offer_scan", "offer_search", "nutrition_label"].includes(name)) {
        expect(prompt).not.toContain("britischem Englisch");
        continue;
      }
      expect(prompt, name).toContain("britischem Englisch");
      expect(`${system ?? ""}${prompt}`, name).not.toContain(GERMAN);
      expect(prompt, name).not.toContain("echten Umlauten");
    }
  });

  it("verlangt bei Rezepten den deutschen Namen für die Allergieprüfung", () => {
    for (const name of ["weekly_recipes", "meal_now", "cook_plan", "pantry_recipes"])
      expect(inLanguage({ prompt: "x" }, "en", name).prompt).toContain("suchbegriff");
  });
});

describe("Prüfung englischer Antworten", () => {
  it("liest Zahlen in englischer Schreibweise", () => {
    expect([...numbersIn("1,200 kcal, 4.8 km and 12.0", "en")]).toEqual(["1200", "4.8", "12"]);
    expect(measuresIn("90 minutes, 7.5 hours, 1,850 kcal, 5 percent", "en")).toEqual([
      { value: 90, unit: "min" },
      { value: 7.5, unit: "h" },
      { value: 1850, unit: "kcal" },
      { value: 5, unit: "%" },
    ]);
    expect([...countsIn("8 to 12 reps on 4 days", "en")]).toEqual(["8", "12", "4"]);
  });

  it("belegt deutsche Fakten in englischer Schreibweise und verwirft Erfundenes", () => {
    const output = { punkte: ["You have 1,850 kcal left.", "Run 7.5 km easy.", "Aim for 2,400 kcal."] };
    const result = groundPoints(output, "Rest: 1.850 kcal, Lauf 7,5 km", [], false, "en");
    expect(result.punkte).toEqual(["You have 1,850 kcal left.", "Run 7.5 km easy."]);
    expect(result.verworfen).toBe(1);
  });

  it("hält die Tagesampel auch auf Englisch ein", () => {
    expect(contradictsRestriction("Do your threshold intervals today.", "en")).toBe(true);
    expect(contradictsRestriction("Skip the intervals and ride easy.", "en")).toBe(false);
    expect(contradictsRestriction("Don't train hard today.", "en")).toBe(false);
    expect(contradictsRestriction("Add two hard-boiled eggs.", "en")).toBe(false);
    const input = { facts: ["Tagesampel heute: Ruhetag"] };
    expect(() => groundChat({ antwort: "Go hard today!" }, "", input, "en")).toThrow();
  });

  it("prüft Einheiten im Chat", () => {
    const facts = "Protein heute: 95 g von 140 g";
    expect(groundChat({ antwort: "You still need 45 g of protein." }, facts, {}, "en")).toMatchObject({
      antwort: "You still need 45 g of protein.",
    });
    expect(() => groundChat({ antwort: "You weigh 95 kg." }, facts, {}, "en")).toThrow();
  });

  it("erkennt Widersprüche zu Regeln mit englischem Betreff", () => {
    const input = {
      fakten: [{ id: "f1", text: "Schlaf 6 h" }],
      regeln: [{ betreff: "schlaf", richtung: "mehr" }],
    };
    const item = { thema: "erholung", titel: "Sleep", text: "Sleep less.", belege: ["f1"] };
    expect(() =>
      groundInsights({ empfehlungen: [{ ...item, betreff: "sleep", richtung: "weniger" }] }, "", input, "en"),
    ).toThrow();
  });

  it("meldet unmögliche Werte auf Englisch", () => {
    const items = [
      { name: "rice", menge_g: 200 },
      { name: "oil", menge_g: 90000 },
    ];
    expect(groundMeal({ items, hinweis: "" }, "", {}, "en")).toMatchObject({
      hinweis: "One item had impossible values and was left out.",
    });
  });
});
