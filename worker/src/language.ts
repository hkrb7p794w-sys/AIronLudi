/**
 * Sprache der Antworten: Die Prompts bleiben deutsch (eine Fassung, geprüft an echten Antworten), am Ende steht für
 * englische Nutzer eine Sprachregel. Felder, mit denen die App rechnet oder abgleicht (IDs, feste Werte,
 * `suchbegriff`, `betreff`), bleiben deutsch.
 */
export type Language = "de" | "en";

export function parseLanguage(value: unknown): Language {
  return value === "en" ? "en" : "de";
}

const GERMAN_RULE =
  /(?:Schreibe (?:durchgängig )?in korrektem Deutsch|Hinweise auf Deutsch) mit echten Umlauten(?: \(ä, ö, ü, ß\))?\./g;

/** Angebote stammen aus deutschen Prospekten: Ihre Namen bleiben, wie sie im Markt stehen. */
const GERMAN_ONLY = new Set(["offer_scan", "offer_search", "nutrition_label"]);

const INGREDIENTS =
  "- Zutaten: name auf Englisch, einheitlich geschrieben. Ergänze JEDE Zutat um das Feld suchbegriff mit dem deutschen " +
  "Namen (die App prüft damit Allergene und Nährwerte). Nutzt eine Zutat ein Angebot, behält name den deutschen " +
  "Namen des Angebots. titel, zubereitung und menge_text auf Englisch (z. B. „2 pieces“, „1 tbsp“, „1 pinch“).";
const MEAL =
  "- suchbegriff bleibt deutsch (BLS). name, titel, menge_text (z. B. „2 slices“), hinweis und vielleicht_vergessen " +
  "auf Englisch; eigene Lebensmittel des Nutzers behalten ihren Namen.";

const TASK_RULES: Record<string, string> = {
  meal_analyze: MEAL,
  meal_amend: MEAL,
  weekly_recipes: INGREDIENTS,
  meal_now: INGREDIENTS,
  cook_plan: INGREDIENTS,
  pantry_recipes:
    `${INGREDIENTS}\n- erkannt und fehlt auf Englisch; fehlt genau so geschrieben wie name der Zutat. Lebensmittel aus ` +
    "der Anfrage behalten ihre Schreibweise.",
  weekly_menu:
    "- titel auf Englisch. hauptzutaten auf Englisch; nutzt eine Zutat ein Angebot, mit dem deutschen Namen des Angebots.",
  ai_insights:
    "- betreff: Gibt es das Thema schon in den Regeln, genau deren Betreff, sonst ein deutsches Wort („schlaf“). titel " +
    "und text auf Englisch.",
};

/** Ergänzt die Sprachregel; auf Deutsch bleibt der Prompt Zeichen für Zeichen gleich. */
export function inLanguage(
  request: { system?: string; prompt: string },
  language: Language,
  task: string,
): { system?: string; prompt: string } {
  if (language === "de" || GERMAN_ONLY.has(task)) return request;
  const clean = (value: string) => value.replace(GERMAN_RULE, "");
  const rule = [
    "",
    "Sprache (geht allen anderen Sprachangaben vor):",
    "- Die Person liest Englisch. Schreibe alle Texte für sie in natürlichem britischem Englisch, auch wenn diese Anfrage " +
      "und ihre Fakten deutsch sind. Übersetze deutsche Begriffe, lass keine deutschen Wörter stehen.",
    "- JSON-Schlüssel, IDs, Datumsangaben und die vorgegebenen Werte fester Felder bleiben genau wie oben.",
    "- Zahlen in englischer Schreibweise (4.8 statt 4,8 und 1,200 statt 1.200), Einheiten unverändert (kg, km, kcal, h).",
    ...(TASK_RULES[task] ? [TASK_RULES[task]] : []),
  ].join("\n");
  return {
    ...(request.system === undefined ? {} : { system: clean(request.system) }),
    prompt: `${clean(request.prompt)}\n${rule}`,
  };
}
