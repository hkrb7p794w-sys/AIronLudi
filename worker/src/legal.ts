/**
 * Öffentliche Seiten, die beide Stores verlangen: Datenschutz, Impressum, Hilfe und Löschen des Kontos.
 *
 *   GET /privacy, /terms, /imprint, /support, /delete-account   (deutsch oder englisch nach Browser, sonst `?lang=en`)
 *
 * Sichtbar erst, wenn `OPERATOR_NAME`, `OPERATOR_ADDRESS` und `OPERATOR_EMAIL` als Secrets gesetzt sind und die Store-Ausgabe einen
 * Namen hat. Das Repo ist öffentlich, die Angaben gehören deshalb nicht hierher. Der Text folgt
 * `docs/commercialization/06_datenschutz_entwurf.md` und ist vor der Veröffentlichung rechtlich zu prüfen; beides gemeinsam ändern.
 */

import store from "../../store/store.json";
import { escapeHtml, type PageLanguage, page } from "./pages";
import type { Env } from "./types";

/** Stand des Textes; bei jeder inhaltlichen Änderung anpassen. */
export const LEGAL_VERSION = "2026-12-26";

interface Operator {
  app: string;
  name: string;
  address: string;
  email: string;
}

const PATHS = ["/privacy", "/terms", "/imprint", "/support", "/delete-account"] as const;
type LegalPath = (typeof PATHS)[number];

const TITLES: Record<LegalPath, [string, string]> = {
  "/privacy": ["Datenschutz", "Privacy"],
  "/terms": ["Nutzungsbedingungen", "Terms of use"],
  "/imprint": ["Impressum", "Legal notice"],
  "/support": ["Hilfe und Kontakt", "Help and contact"],
  "/delete-account": ["Konto löschen", "Delete your account"],
};

export function operatorOf(env: Env, app: string = store.APP_NAME): Operator | null {
  const [name, address, email] = [env.OPERATOR_NAME, env.OPERATOR_ADDRESS, env.OPERATOR_EMAIL].map((value) =>
    escapeHtml(value?.trim() ?? ""),
  ) as [string, string, string];
  if (!app.trim() || !name || !address || !email) return null;
  return { app: escapeHtml(app.trim()), name, address: address.replace(/\r?\n|\\n/g, "<br>"), email };
}

const list = (items: string[]) => `<ul>${items.map((item) => `<li>${item}</li>`).join("")}</ul>`;
const section = (title: string, ...parts: string[]) =>
  `</p><h2>${title}</h2>${parts.map((part) => (part.startsWith("<ul>") ? part : `<p>${part}</p>`)).join("")}<p>`;

function contact({ name, address, email }: Operator): string {
  return `${name}<br>${address}<br><a href="mailto:${email}">${email}</a>`;
}

function privacy(operator: Operator, german: boolean): string[] {
  const { app } = operator;
  if (german) {
    return [
      `Diese Erklärung gilt für die App ${app}. Stand: ${LEGAL_VERSION}.`,
      section("Verantwortlich", contact(operator)),
      section(
        "Das Wichtigste",
        list([
          "Deine Daten liegen zuerst auf deinem Gerät. Ein Konto ist freiwillig.",
          "Keine Werbung, kein Tracking, kein Verkauf von Daten.",
          "KI-Funktionen und die Verarbeitung von Gesundheitsdaten nur mit deiner Einwilligung, jederzeit widerrufbar.",
        ]),
      ),
      section(
        "Auf deinem Gerät",
        "Profil, Körperdaten, Ernährungstagebuch, Training, Schlaf, Puls, Strecken und Werte aus Diensten, die du verbindest. Zugangsdaten liegen im sicheren Speicher des Geräts. Sicherungen legst du selbst an; Android kann App-Daten zusätzlich verschlüsselt in deinem Google-Konto sichern.",
      ),
      section(
        "Auf unserem Server",
        "Nur mit Konto oder wenn du die Funktion nutzt:",
        list([
          "Konto (Name, Kennung von Apple oder Google, Passwort nur als Hash): bis du das Konto löschst.",
          "Sitzungen mit Gerätename: 180 Tage ohne Nutzung, sonst bis zum Löschen.",
          "Abo (Kaufkennung, Ablaufdatum): bis zum Löschen des Kontos.",
          "Freunde, Beiträge, Kommentare, Punkte, Trophäen, geteilte Strecken und Workouts: bis zum Löschen des Kontos.",
          "Geteilte Mahlzeiten: 7 Tage. Kochpläne: 90 Tage. Mit dem Konto verschwinden sie sofort.",
          "Meldungen von Beiträgen: bis zur Entscheidung, danach 90 Tage.",
          "Zähler für Nutzungsgrenzen ohne Inhalte; die Netzadresse nur für etwa eine Minute im Arbeitsspeicher.",
        ]),
        "KI-Anfragen und Fotos speichern wir nicht. Protokolle enthalten Fehler, keine Inhalte.",
      ),
      section(
        "Wer Daten bekommt",
        list([
          "Cloudflare: betreibt unseren Server.",
          "KI-Anbieter (Groq, Cerebras, GitHub Models, Cloudflare, Google, Mistral): deine Eingabe, Fotos und passende Angaben zu Training, Ernährung und Erholung, nur nach Einwilligung.",
          "Apple und Google: Anmeldung und Abo.",
          "Open Food Facts: Suchwort oder Barcode.",
          "Kartendienste (OpenFreeMap, MapTiler, OpenRouteService, Valhalla, BRouter, Photon, Nominatim, Overpass): Kartenausschnitt, Suchwort, Start, Ziel und Wegpunkte.",
          "MET Norway: der auf etwa 1 km gerundete Ort für das Wetter, über unseren Server.",
          "Polar und intervals.icu: nur wenn du sie verbindest.",
          "Freunde und andere Nutzer: nur, was du teilst.",
        ]),
        "Einige Anbieter sitzen außerhalb der EU, vor allem in den USA.",
      ),
      section(
        "Rechtsgrundlagen",
        list([
          "Gesundheitsdaten und KI: deine ausdrückliche Einwilligung (Art. 6 Abs. 1 lit. a, Art. 9 Abs. 2 lit. a DSGVO). Widerruf unter Ich › Allgemein; er wirkt für die Zukunft.",
          "Konto, Teilen und Abo: Vertrag (Art. 6 Abs. 1 lit. b DSGVO).",
          "Schutz vor Missbrauch: berechtigtes Interesse (Art. 6 Abs. 1 lit. f DSGVO).",
        ]),
        "Daten aus Apple Health und Health Connect nutzen wir nur für die Funktionen der App, nie für Werbung.",
      ),
      section(
        "Deine Rechte",
        `Auskunft, Berichtigung, Löschung, Einschränkung, Widerspruch und Mitnahme deiner Daten. Die Datensicherung in der App enthält alle deine Daten, das <a href="/delete-account">Konto löschst</a> du selbst. Für alles andere schreib uns. Außerdem kannst du dich bei einer Datenschutzbehörde beschweren.`,
      ),
    ];
  }
  return [
    `This notice covers the app ${app}. Version: ${LEGAL_VERSION}.`,
    section("Controller", contact(operator)),
    section(
      "In short",
      list([
        "Your data stays on your device first. An account is optional.",
        "No advertising, no tracking, no selling of data.",
        "AI features and processing of health data only with your consent, which you can withdraw at any time.",
      ]),
    ),
    section(
      "On your device",
      "Profile, body data, food diary, training, sleep, heart rate, routes and values from services you connect. Credentials are kept in the device’s secure storage. You create backups yourself; Android can also back up app data, encrypted, to your Google account.",
    ),
    section(
      "On our server",
      "Only with an account or when you use the feature:",
      list([
        "Account (name, Apple or Google identifier, password only as a hash): until you delete the account.",
        "Sessions with device name: 180 days without use, otherwise until deletion.",
        "Subscription (purchase identifier, expiry date): until you delete the account.",
        "Friends, posts, comments, points, trophies, shared routes and workouts: until you delete the account.",
        "Shared meals: 7 days. Cooking plans: 90 days. They disappear immediately with the account.",
        "Reports of posts: until a decision is made, then 90 days.",
        "Counters for usage limits without content; the network address only for about a minute in memory.",
      ]),
      "We don’t store AI requests or photos. Logs contain errors, not content.",
    ),
    section(
      "Who receives data",
      list([
        "Cloudflare: runs our server.",
        "AI providers (Groq, Cerebras, GitHub Models, Cloudflare, Google, Mistral): your input, photos and relevant details about training, nutrition and recovery, only with your consent.",
        "Apple and Google: sign-in and subscription.",
        "Open Food Facts: search term or barcode.",
        "Map services (OpenFreeMap, MapTiler, OpenRouteService, Valhalla, BRouter, Photon, Nominatim, Overpass): map area, search term, start, destination and waypoints.",
        "MET Norway: your location rounded to about 1 km for the weather, via our server.",
        "Polar and intervals.icu: only if you connect them.",
        "Friends and other users: only what you share.",
      ]),
      "Some providers are based outside the EU, mainly in the United States.",
    ),
    section(
      "Legal bases",
      list([
        "Health data and AI: your explicit consent (Art. 6(1)(a) and Art. 9(2)(a) GDPR). Withdraw it under Me › General; this applies to the future.",
        "Account, sharing and subscription: contract (Art. 6(1)(b) GDPR).",
        "Protection against abuse: legitimate interest (Art. 6(1)(f) GDPR).",
      ]),
      "We use data from Apple Health and Health Connect only for the app’s features, never for advertising.",
    ),
    section(
      "Your rights",
      `Access, rectification, erasure, restriction, objection and portability. The backup in the app contains all your data, and you can <a href="/delete-account">delete your account</a> yourself. For anything else, write to us. You can also lodge a complaint with a data protection authority.`,
    ),
  ];
}

function terms(operator: Operator, german: boolean): string[] {
  const { app, email } = operator;
  if (german) {
    return [
      `Diese Bedingungen gelten für die App ${app} und das zugehörige Konto. Stand: ${LEGAL_VERSION}.`,
      section("Anbieter", contact(operator)),
      section(
        "Wofür die App da ist",
        `${app} ist ein Tagebuch für Training und Ernährung mit Empfehlungen für gesunde Erwachsene ab 18 Jahren. Die App ist kein Medizinprodukt, stellt keine Diagnosen und ersetzt keinen ärztlichen Rat. Frag bei Beschwerden, Vorerkrankungen, Schwangerschaft oder einer Essstörung zuerst ärztlich nach und brich ein Training ab, wenn es dir nicht gut geht.`,
      ),
      section(
        "Kostenlos und mit Abo",
        "Was ohne Abo geht und was das Abo zusätzlich enthält, steht vor dem Kauf in der App. Verkauf, Zahlung, Verlängerung, Kündigung und Erstattung laufen über den App Store oder Google Play. Das Abo verlängert sich, bis du es dort kündigst; bezahlte Zeit bleibt dir erhalten. Deine gesetzlichen Rechte bleiben unberührt.",
      ),
      section(
        "KI",
        "KI-Antworten entstehen automatisch, können falsch sein und sind Schätzungen. Prüfe Kalorien, Nährwerte und Pläne, bevor du dich darauf verlässt. Wie viele Anfragen möglich sind, zeigt die App.",
      ),
      section(
        "Konto und Inhalte",
        list([
          "Halte deine Zugangsdaten geheim und gib nichts unter fremdem Namen aus.",
          "Teile nur, was du teilen darfst. Verboten sind Beleidigungen, Hass, Belästigung, sexuelle Inhalte, Werbung und alles Rechtswidrige.",
          "Beiträge lassen sich in der App melden, Personen blockieren. Wir prüfen Meldungen, entfernen verbotene Inhalte und können Konten bei schweren oder wiederholten Verstößen sperren.",
          `Bist du mit einer Entscheidung nicht einverstanden, schreib an <a href="mailto:${email}">${email}</a>. Ein Mensch prüft sie erneut.`,
        ]),
      ),
      section(
        "Verfügbarkeit",
        "Wir geben uns Mühe, können aber nicht zusagen, dass Server, Karten, Wetter und KI jederzeit erreichbar sind. Tagebuch, Gym und Aufzeichnen funktionieren auch ohne Netz.",
      ),
      section(
        "Haftung",
        "Wir haften unbeschränkt bei Vorsatz und grober Fahrlässigkeit, bei Schäden an Leben, Körper und Gesundheit und nach dem Produkthaftungsgesetz. Bei leichter Fahrlässigkeit haften wir nur für die Verletzung wesentlicher Vertragspflichten, begrenzt auf den typischen, vorhersehbaren Schaden.",
      ),
      section(
        "Ende und Änderungen",
        `Du kannst dein Konto jederzeit <a href="/delete-account">löschen</a>. Ändern wir diese Bedingungen wesentlich, sagen wir es dir vorher in der App. Es gilt deutsches Recht; zwingender Verbraucherschutz deines Wohnsitzlandes bleibt bestehen.`,
      ),
    ];
  }
  return [
    `These terms cover the app ${app} and its account. Version: ${LEGAL_VERSION}.`,
    section("Provider", contact(operator)),
    section(
      "What the app is for",
      `${app} is a training and food diary with recommendations for healthy adults aged 18 or over. It is not a medical device, makes no diagnoses and does not replace medical advice. If you have symptoms, a pre-existing condition, an eating disorder or are pregnant, ask a doctor first, and stop a workout if you feel unwell.`,
    ),
    section(
      "Free and with a subscription",
      "The app shows what is free and what the subscription adds before you buy. Sale, payment, renewal, cancellation and refunds are handled by the App Store or Google Play. The subscription renews until you cancel it there; you keep the time you have paid for. Your statutory rights are not affected.",
    ),
    section(
      "AI",
      "AI answers are generated automatically, can be wrong and are estimates. Check calories, nutrition and plans before relying on them. The app shows how many requests are available.",
    ),
    section(
      "Account and content",
      list([
        "Keep your sign-in details secret and don’t impersonate anyone.",
        "Only share what you’re allowed to share. Insults, hate, harassment, sexual content, advertising and anything unlawful are forbidden.",
        "You can report posts and block people in the app. We review reports, remove forbidden content and may suspend accounts for serious or repeated violations.",
        `If you disagree with a decision, write to <a href="mailto:${email}">${email}</a>. A person will review it again.`,
      ]),
    ),
    section(
      "Availability",
      "We do our best but can’t promise that the server, maps, weather and AI are always available. The diary, gym and recording also work offline.",
    ),
    section(
      "Liability",
      "We are fully liable for intent and gross negligence, for injury to life, body or health, and under product liability law. For slight negligence we are liable only for breach of essential contractual duties, limited to typical, foreseeable damage.",
    ),
    section(
      "Ending and changes",
      `You can <a href="/delete-account">delete your account</a> at any time. If we change these terms significantly, we’ll tell you in the app beforehand. German law applies; mandatory consumer protection in your country of residence remains in force.`,
    ),
  ];
}

function deletion({ app, email }: Operator, german: boolean): string[] {
  return german
    ? [
        `So löschst du dein Konto bei ${app}:`,
        "<strong>In der App:</strong> Ich › Konto › „Konto löschen“. Das wirkt sofort und lässt sich nicht rückgängig machen.",
        `<strong>Ohne App:</strong> Schreib an <a href="mailto:${email}">${email}</a> mit deinem Benutzernamen. Wir fragen nach, ob das Konto dir gehört, und löschen es dann.`,
        "Gelöscht werden Konto, Sitzungen, Freunde, Beiträge, Kommentare, Punkte, Trophäen, geteilte Strecken, Workouts und Mahlzeiten. Daten auf deinem Gerät bleiben, bis du die App entfernst.",
        "Ein Abo endet dadurch nicht. Kündige es im App Store oder bei Google Play.",
      ]
    : [
        `How to delete your ${app} account:`,
        "<strong>In the app:</strong> Me › Account › “Delete account”. This takes effect immediately and can’t be undone.",
        `<strong>Without the app:</strong> Write to <a href="mailto:${email}">${email}</a> with your username. We’ll check that the account is yours and then delete it.`,
        "This deletes the account, sessions, friends, posts, comments, points, trophies, and shared routes, workouts and meals. Data on your device stays until you remove the app.",
        "It does not end a subscription. Cancel that in the App Store or on Google Play.",
      ];
}

function support({ app, email }: Operator, german: boolean): string[] {
  return german
    ? [
        `Fragen zu ${app}, ein Fehler oder eine Idee? Schreib an <a href="mailto:${email}">${email}</a>. Nenne am besten dein Gerät und die Version der App.`,
        `Bitte schick keine Passwörter und keine Gesundheitsdaten.`,
        `<a href="/delete-account">Konto löschen</a> · <a href="/privacy">Datenschutz</a> · <a href="/terms">Nutzungsbedingungen</a> · <a href="/imprint">Impressum</a>`,
      ]
    : [
        `Questions about ${app}, a bug or an idea? Write to <a href="mailto:${email}">${email}</a>. It helps to mention your device and app version.`,
        "Please don’t send passwords or health data.",
        `<a href="/delete-account">Delete your account</a> · <a href="/privacy">Privacy</a> · <a href="/terms">Terms of use</a> · <a href="/imprint">Legal notice</a>`,
      ];
}

/** Seite zu [pathname]; `null`, wenn es keine ist oder die Angaben noch fehlen. */
export function legalPage(pathname: string, language: PageLanguage, env: Env, app?: string): Response | null {
  const path = PATHS.find((candidate) => candidate === pathname);
  const operator = path && operatorOf(env, app);
  if (!path || !operator) return null;
  const german = language === "de";
  const before = {
    "/privacy": () => privacy(operator, german),
    "/terms": () => terms(operator, german),
    "/imprint": () => [contact(operator)],
    "/support": () => support(operator, german),
    "/delete-account": () => deletion(operator, german),
  }[path]();
  return page(language, { title: TITLES[path][german ? 0 : 1], before, links: [] });
}
