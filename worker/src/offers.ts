/**
 * Angebote aus einem Supermarkt-Prospekt lesen (Fotos, Screenshots, PDF oder eingefügter Text). Die Person bringt
 * den Prospekt selbst mit; der Worker ruft keine Seiten von Supermärkten ab (docs/decisions.md, „Angebote der
 * Woche“). Die KI liest nur ab, was im Prospekt steht; Preise, Gültigkeit, Ernährungsweise und Allergene prüft die
 * App (`GroceryOffers` in coach_core).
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
    "- Nur Lebensmittel und Getränke. Keine Haushaltswaren, Drogerie, Kleidung, Technik, Tierfutter oder Pflanzen.",
    "- Erfinde nichts: Nimm nur auf, was im Prospekt lesbar steht. Ist ein Preis nicht lesbar, setze preis auf null.",
    "- name: allgemeine Bezeichnung auf Deutsch ohne Marke, so wie sie in einem Rezept als Zutat stünde " +
      "(z. B. „Hähnchenbrustfilet“, „Rispentomaten“, „Speisequark“, „Basmatireis“), höchstens 60 Zeichen.",
    "- marke: Marke bzw. Eigenmarke, sonst leer.",
    "- preis: Angebotspreis in Euro als Zahl (z. B. 1.99). preis_vorher: durchgestrichener bzw. bisheriger Preis " +
      "oder UVP als Zahl, sonst null.",
    "- menge: Packungsgröße wie angegeben (z. B. „500 g“, „1 kg“, „6 Stück“, „1 l“), sonst leer.",
    `- gruppe: ${GROUPS}.`,
    "- bedingung: z. B. „mit App“, „ab 2 Stück“, „nur Freitag und Samstag“, sonst leer.",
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
  const record = (typeof output === "object" && output !== null ? output : {}) as Record<string, unknown>;
  const angebote = (Array.isArray(record.angebote) ? record.angebote : [])
    .filter((item) => {
      const name = (item as Record<string, unknown> | null)?.name;
      return typeof name === "string" && name.trim() !== "";
    })
    .slice(0, MAX_OFFERS);
  if (angebote.length === 0) throw new GroundingError("KI-Antwort enthielt keine Angebote");
  return {
    markt: text(record.markt, 40),
    gueltig_von: text(record.gueltig_von, 10),
    gueltig_bis: text(record.gueltig_bis, 10),
    angebote,
  };
}
