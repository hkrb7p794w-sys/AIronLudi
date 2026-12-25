/**
 * Schutz gegen erfundene Inhalte: Die KI formuliert nur, was die App als Fakten schickt.
 *
 * 1. Systemanweisung: nur Fakten aus der Anfrage, keine neuen Zahlen, Einheiten oder Quellen.
 * 2. Prüfung der Antwort: Jede Zahl in einem Punkt muss in der Anfrage vorkommen (0–3 sind als
 *    Zählwörter frei), genannte Quellen müssen zu den mitgeschickten Regeln gehören. Unbelegte
 *    Punkte werden verworfen; bleibt keiner übrig, gilt die Antwort als unbelegt und die App
 *    zeigt die regelbasierte Notiz.
 */
import type { Language } from "./language";
import { list, text, USER_TEXT_RULE, withoutUserText } from "./tasks-util";

export const GROUNDING_SYSTEM = [
  "Du bist ein sachlicher Ausdauer- und Ernährungscoach. Du FORMULIERST nur – entschieden haben feste Regeln.",
  "Verbindlich:",
  "- Verwende ausschließlich Fakten, Zahlen und Einheiten aus der Anfrage. Erfinde keine Werte, Paces, Wattzahlen, " +
    "Zeiten, Studien oder Quellen.",
  "- Begründungen nur mit den mitgeschickten belegten Regeln (Abschnitt „Belegte Regeln“). Wenn etwas dort nicht " +
    "steht, lass es weg statt zu spekulieren.",
  "- Keine Diagnosen, keine Medikamente, keine Nahrungsergänzung ohne Anlass in den Fakten.",
  "- Nie mehr Training oder zusätzliche Einheiten fordern; verpasste Einheiten nicht vorwerfen.",
  "- Keine eigenen Gewichtsprognosen („in 30 Tagen 5 kg weniger“): Ein einzelner Tag sagt nichts über das Gewicht. " +
    "Nenne eine Gewichtsänderung nur, wenn die Anfrage eine Prognose der App enthält, und dann genau diese.",
  "- Lieber kurz und richtig als ausführlich.",
  `- ${USER_TEXT_RULE}`,
].join("\n");

export interface EvidenceItem {
  id: string;
  statement: string;
}

/** Belegte Regeln aus der App-Eingabe (`evidence: [{id, statement}]`). */
export function evidenceFrom(input: Record<string, unknown>): EvidenceItem[] {
  if (!Array.isArray(input.evidence)) return [];
  return input.evidence.slice(0, 20).flatMap((item) => {
    const record = (typeof item === "object" && item !== null ? item : {}) as Record<string, unknown>;
    const id = text(record.id, 60);
    const statement = text(record.statement, 400);
    return id && statement ? [{ id, statement }] : [];
  });
}

export function evidenceBlock(items: EvidenceItem[]): string {
  if (items.length === 0) return "";
  return ["Belegte Regeln (id: Aussage):", ...items.map((item) => `- ${item.id}: ${item.statement}`)].join(
    "\n",
  );
}

export const POINTS_WITH_SOURCES =
  'Antworte AUSSCHLIESSLICH mit JSON der Form {"punkte": ["...", "..."], "quellen": ["<id>", ...]}. ' +
  '"quellen" enthält nur ids aus „Belegte Regeln“, auf die sich deine Punkte stützen (oder eine leere Liste).';

export class GroundingError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "GroundingError";
  }
}

/** Liest eine Zahl in deutscher („4,8“, „1.200“) oder englischer Schreibweise („4.8“, „1,200“). */
function parseNumber(value: string, language: Language = "de"): number {
  if (language === "en")
    return /^\d{1,3}(,\d{3})+(\.\d+)?$/.test(value)
      ? Number(value.replace(/,/g, ""))
      : Number(value.replace(",", "."));
  return /^\d{1,3}(\.\d{3})+$/.test(value)
    ? Number(value.replace(/\./g, ""))
    : Number(value.replace(",", "."));
}

const GERMAN_NUMBER = /\d{1,3}(?:\.\d{3})+(?!\d)|\d+(?:[.,]\d+)?/g;
const ENGLISH_NUMBER = /\d{1,3}(?:,\d{3})+(?!\d)(?:\.\d+)?|\d+(?:[.,]\d+)?/g;

/** Zahlen eines Textes, normalisiert („4,8“ → „4.8“, „12,0“ → „12“). */
export function numbersIn(value: string, language: Language = "de"): Set<string> {
  const result = new Set<string>();
  for (const match of value.matchAll(language === "en" ? ENGLISH_NUMBER : GERMAN_NUMBER)) {
    const normalized = parseNumber(match[0], language);
    if (Number.isFinite(normalized)) result.add(String(normalized));
  }
  return result;
}

/** Belegte Zahlen der Anfrage: Bei englischen Nutzern kann sie Texte in beiden Schreibweisen enthalten. */
export function knownNumbers(request: string, language: Language): Set<string> {
  const german = numbersIn(request);
  return language === "en" ? new Set([...german, ...numbersIn(request, "en")]) : german;
}

export interface Measure {
  value: number;
  unit: string;
}

const UNITS: Record<string, string> = {
  minuten: "min",
  stunden: "h",
  std: "h",
  prozent: "%",
  minutes: "min",
  minute: "min",
  mins: "min",
  hours: "h",
  hour: "h",
  hrs: "h",
  percent: "%",
};
const MEASURE =
  /(\d+(?:[.,]\d+)?)\s*(kg|kcal|km|minuten|min|stunden|std|prozent|%|bpm|ms|g|h)(?![a-zäöüß])/gi;

const ENGLISH_MEASURE =
  /(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:[.,]\d+)?)[\s-]*(kg|kcal|km|minutes|minute|mins|min|hours|hour|hrs|percent|%|bpm|ms|g|h)(?![a-z])/gi;

/** Zahlen mit Einheit: Nur gleiche Einheiten dürfen miteinander verrechnet werden. */
export function measuresIn(value: string, language: Language = "de"): Measure[] {
  return [...value.matchAll(language === "en" ? ENGLISH_MEASURE : MEASURE)].map((match) => {
    const unit = (match[2] ?? "").toLowerCase();
    return { value: parseNumber(match[1] ?? "", language), unit: UNITS[unit] ?? unit };
  });
}

/** Wie [knownNumbers], mit Einheiten. */
export function knownMeasures(request: string, language: Language): Measure[] {
  const german = measuresIn(request);
  return language === "en" ? [...german, ...measuresIn(request, "en")] : german;
}

/** Steht genau dieser Wert mit dieser Einheit in den belegten Angaben? */
export function hasMeasure(claim: Measure, known: Measure[]): boolean {
  return known.some((item) => item.unit === claim.unit && item.value === claim.value);
}

/** Ist die Zahl das Ergebnis einer einfachen Rechnung aus belegten Werten derselben Einheit? */
export function isDerived(claim: Measure, known: Measure[]): boolean {
  const close = (a: number, b: number) => Math.abs(a - b) < 0.051;
  if (claim.unit === "%") {
    return known.some((a) =>
      known.some(
        (b) =>
          a.unit === b.unit &&
          b.value > 0 &&
          (Math.round((a.value / b.value) * 100) === claim.value ||
            Math.round((Math.abs(a.value - b.value) / b.value) * 100) === claim.value),
      ),
    );
  }
  const same = known.filter((item) => item.unit === claim.unit);
  return same.some((a) =>
    same.some(
      (b) => close(Math.abs(a.value - b.value), claim.value) || close(a.value + b.value, claim.value),
    ),
  );
}

const COUNTED =
  /(\d{1,2})(?:\s*(?:-|–|bis)\s*(\d{1,2}))?\s*(?:sätze|satz|wiederholungen|wdh|tage|tagen|wochen|einheiten|mahlzeiten|portionen|nächte|nächten|monate|monaten|mal)(?![a-zäöüß])/gi;

const ENGLISH_COUNTED =
  /(\d{1,2})(?:\s*(?:-|–|to)\s*(\d{1,2}))?[\s-]*(?:sets?|reps?|repetitions?|days?|weeks?|sessions?|workouts?|meals?|servings?|portions?|nights?|months?|times)(?![a-z])/gi;

/** Kleine Mengen vor einer Zählgröße („8–12 Wiederholungen“) sind Empfehlungen, keine Messwerte. */
export function countsIn(value: string, language: Language = "de"): Set<string> {
  const result = new Set<string>();
  for (const match of value.matchAll(language === "en" ? ENGLISH_COUNTED : COUNTED)) {
    for (const part of [match[1], match[2]]) {
      if (part && Number(part) <= 20) result.add(String(Number(part)));
    }
  }
  return result;
}

const HARD_EFFORT = /\b(hart(e[nrsm]?)?|intervall\w*|schwelle\w*|tempo\w*|durchziehen|vollgas)\b/i;
const NOT_TODAY =
  /\b(nicht|kein\w*|statt|anstatt|ohne|lieber|verzicht\w*|vermeide\w*|weniger|nein|verschieb\w*|morgen|nächste\w*|später|wenn|falls|locker\w*)\b/i;

const ENGLISH_HARD =
  /\b(hard(er)?(?![- ]boiled)|intense|intervals?|threshold|tempo|vo2 ?max|high[- ]intensity|all[- ]out|full gas|push yourself)\b/i;
const ENGLISH_NOT_TODAY =
  /\b(no|not|\w+n['’]t|never|avoid\w*|skip\w*|instead|without|rather|less|later|tomorrow|next|when|once|if|until|eas(y|ier|ily)|light(er)?|gentle|postpone\w*|mov(e|ing)|swap\w*|replace\w*|save)\b/i;

/** Hat die Tagesampel heute nur lockeres Training oder Ruhe erlaubt? */
export function restrictedToday(input: Record<string, unknown>): boolean {
  const decision = input.decision;
  const label =
    typeof decision === "object" && decision !== null
      ? text((decision as Record<string, unknown>).label, 80)
      : text(decision, 80);
  const line = list(input.facts, 60, 300).find((fact) => /Tagesampel heute/i.test(fact)) ?? "";
  return [label, text(input.recovery, 120), line].some((value) => /ruhetag|locker/i.test(value));
}

/** Fordert ein Satz hartes Training für heute, obwohl die Regel das ausschließt? Verneinungen zählen nicht. */
export function contradictsRestriction(value: string, language: Language = "de"): boolean {
  const [hard, negated] = language === "en" ? [ENGLISH_HARD, ENGLISH_NOT_TODAY] : [HARD_EFFORT, NOT_TODAY];
  return value.split(/[.!?]+/).some((sentence) => hard.test(sentence) && !negated.test(sentence));
}

const FREE_NUMBERS = new Set(["0", "1", "2", "3"]);

export interface GroundedPoints {
  punkte: string[];
  quellen: string[];
  verworfen: number;
}

/** Prüft `{"punkte": [...], "quellen": [...]}` gegen den Anfragetext und die erlaubten Quellen. */
export function groundPoints(
  output: unknown,
  promptText: string,
  allowedSources: string[],
  restricted = false,
  language: Language = "de",
): GroundedPoints {
  const record = (typeof output === "object" && output !== null ? output : {}) as Record<string, unknown>;
  const raw = list(Array.isArray(record.punkte) ? record.punkte : output, 6, 600);
  const known = knownNumbers(withoutUserText(promptText), language);
  const punkte = raw.filter(
    (point) =>
      [...numbersIn(point, language)].every((n) => known.has(n) || FREE_NUMBERS.has(n)) &&
      !(restricted && contradictsRestriction(point, language)),
  );
  if (punkte.length === 0) throw new GroundingError("KI-Antwort enthielt nur unbelegte Aussagen");
  const allowed = new Set(allowedSources);
  const quellen = [...new Set(list(record.quellen, 10, 60))].filter((id) => allowed.has(id));
  return { punkte, quellen, verworfen: raw.length - punkte.length };
}
