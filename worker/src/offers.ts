/**
 * Angebote der Woche für die Rezeptideen (docs/decisions.md, „Angebote der Woche“):
 * - `offer_scan`: aus einem Prospekt, den die Person mitbringt (Fotos, Screenshots, PDF oder eingefügter Text).
 * - `offer_search`: ohne Zutun über die Google-Suche von Gemini (Grounding). Der Worker ruft selbst keine Seiten oder
 *   Schnittstellen von Supermärkten ab; ohne echte Websuche gilt die Antwort als unbrauchbar (index.ts).
 * Die KI liest nur ab, was im Prospekt bzw. in den Suchergebnissen steht; Preise, Gültigkeit, Ernährungsweise und
 * Allergene prüft die App (`GroceryOffers` in coach_core).
 */
import { GroundingError } from "./grounding";
import { text, userText } from "./tasks-util";

export const MAX_OFFERS = 150;

const GROUPS =
  "gemuese, obst, vollkorn, getreide, kartoffel, huelsenfruechte, nuesse, milch, fisch_fett, fisch, ei, fleisch, " +
  "fett, suess, getraenk, alkohol oder sonstiges";

const SHAPE = `Antwortformat (JSON):
{"markt": str, "gueltig_von": "JJJJ-MM-TT" oder "", "gueltig_bis": "JJJJ-MM-TT" oder "",
"angebote": [{"name": str, "marke": str, "preis": number oder null, "preis_vorher": number oder null,
"menge": str, "gruppe": str, "bedingung": str}]}`;

/** Feldregeln für beide Aufgaben. */
const FIELD_RULES = [
  "- Nur Lebensmittel und Getränke. Keine Haushaltswaren, Drogerie, Kleidung, Technik, Tierfutter oder Pflanzen.",
  "- name: allgemeine Bezeichnung auf Deutsch ohne Marke, so wie sie in einem Rezept als Zutat stünde " +
    "(z. B. „Hähnchenbrustfilet“, „Rispentomaten“, „Speisequark“, „Basmatireis“), höchstens 60 Zeichen.",
  "- marke: Marke bzw. Eigenmarke, sonst leer.",
  "- preis: Angebotspreis in Euro als Zahl (z. B. 1.99). preis_vorher: durchgestrichener bzw. bisheriger Preis " +
    "oder UVP als Zahl, sonst null.",
  "- menge: Packungsgröße wie angegeben (z. B. „500 g“, „1 kg“, „6 Stück“, „1 l“), sonst leer.",
  `- gruppe: ${GROUPS}.`,
  "- bedingung: z. B. „mit App“, „ab 2 Stück“, „nur Freitag und Samstag“, sonst leer.",
];

/** Höchstens so viele Angebote aus der Websuche (Suchergebnisse zeigen selten den ganzen Prospekt). */
export const MAX_SEARCH_OFFERS = 80;

export function offerSearchPrompt(input: Record<string, unknown>): string {
  const today = text(input.heute, 10);
  const store = text(input.markt, 40);
  return [
    "Suche mit der Google-Suche die aktuellen Angebote eines Supermarkts in Deutschland, damit daraus Rezepte für " +
      "die Woche entstehen.",
    `Markt laut Person: ${userText(store)}.`,
    today ? `Heute ist ${today}.` : "",
    "",
    "Vorgehen:",
    "- Suche nach den Angeboten dieses Markts für die laufende Woche und, falls schon veröffentlicht, die " +
      "kommende Woche (z. B. „<Markt> Angebote diese Woche“, „<Markt> Prospekt“, Angebotsseite des Markts, " +
      "Prospekt-Portale). Nennt die Person eine Region oder Stadt, suche die Angebote dieser Region.",
    "- Nimm nur Angebote auf, die in den Suchergebnissen mit Gültigkeit für heute oder die nächsten 7 Tage stehen. " +
      "Ältere Wochen und Angebote anderer Märkte weglassen.",
    "- Erfinde nichts und schätze keine Preise: Steht kein Preis in den Suchergebnissen, setze preis auf null. " +
      "Findest du keine aktuellen Angebote, antworte mit einer leeren Liste.",
    ...FIELD_RULES,
    "- markt: Name des Markts wie gesucht.",
    "- gueltig_von/gueltig_bis: Zeitraum der gefundenen Angebote als Datum; ohne Jahresangabe das Jahr passend zu " +
      "heute. Sonst leer.",
    `- Höchstens ${MAX_SEARCH_OFFERS} Angebote, Eiweißquellen, Gemüse, Obst und Grundnahrungsmittel zuerst; ` +
      "gleiche Angebote nur einmal.",
    `Antworte ausschließlich mit JSON, ohne Text davor oder danach. ${SHAPE}`,
    "Schreibe durchgängig in korrektem Deutsch mit echten Umlauten (ä, ö, ü, ß).",
  ]
    .filter((line) => line !== "")
    .join("\n");
}

export function offerScanPrompt(input: Record<string, unknown>, files: number): string {
  const today = text(input.heute, 10);
  const store = text(input.markt, 40);
  const pasted = text(input.text, 12_000);
  return [
    "Du liest die Angebote aus einem Supermarkt-Prospekt ab, damit daraus Rezepte für die Woche entstehen.",
    files > 0
      ? "Die angehängten Bilder bzw. das PDF sind Seiten des Prospekts (Fotos, Screenshots aus der App des Markts " +
        "oder das PDF von der Website)."
      : "",
    pasted ? `Text des Prospekts: ${userText(pasted)}` : "",
    store ? `Markt laut Person: ${userText(store)}.` : "",
    today ? `Heute ist ${today}.` : "",
    "",
    "Regeln:",
    "- Erfinde nichts: Nimm nur auf, was im Prospekt lesbar steht. Ist ein Preis nicht lesbar, setze preis auf null.",
    ...FIELD_RULES,
    "- markt: Name des Supermarkts, wenn im Prospekt erkennbar, sonst leer.",
    "- gueltig_von/gueltig_bis: Gültigkeit des Prospekts bzw. der Angebote als Datum, wenn angegeben; ohne " +
      "Jahresangabe das Jahr passend zu heute. Sonst leer.",
    `- Höchstens ${MAX_OFFERS} Angebote; gleiche Angebote nur einmal.`,
    `Antworte ausschließlich mit JSON. ${SHAPE}`,
    "Schreibe durchgängig in korrektem Deutsch mit echten Umlauten (ä, ö, ü, ß).",
  ]
    .filter((line) => line !== "")
    .join("\n");
}

/** Form prüfen: Liste begrenzen, Einträge ohne Namen weg. Preise und Gültigkeit prüft die App. */
export function checkOfferScan(output: unknown): unknown {
  return checkOffers(output, MAX_OFFERS);
}

function checkOffers(output: unknown, max: number): unknown {
  const record = (typeof output === "object" && output !== null ? output : {}) as Record<string, unknown>;
  const angebote = (Array.isArray(record.angebote) ? record.angebote : [])
    .filter((item) => {
      const name = (item as Record<string, unknown> | null)?.name;
      return typeof name === "string" && name.trim() !== "";
    })
    .slice(0, max);
  if (angebote.length === 0) throw new GroundingError("KI-Antwort enthielt keine Angebote");
  return {
    markt: text(record.markt, 40),
    gueltig_von: text(record.gueltig_von, 10),
    gueltig_bis: text(record.gueltig_bis, 10),
    angebote,
  };
}

/** Wie beim Prospekt, nur kürzer; ob wirklich gesucht wurde, prüft index.ts anhand der Suchanfragen. */
export function checkOfferSearch(output: unknown): unknown {
  return checkOffers(output, MAX_SEARCH_OFFERS);
}
