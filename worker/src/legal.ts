/**
 * Öffentliche Seiten, die beide Stores verlangen: Datenschutz, Impressum, Hilfe und Löschen des Kontos.
 *
 *   GET /privacy, /imprint, /support, /delete-account   (deutsch oder englisch nach Browser, sonst `?lang=en`)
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

const PATHS = ["/privacy", "/imprint", "/support", "/delete-account"] as const;
type LegalPath = (typeof PATHS)[number];

const TITLES: Record<LegalPath, [string, string]> = {
  "/privacy": ["Datenschutz", "Privacy"],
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
        `<a href="/delete-account">Konto löschen</a> · <a href="/privacy">Datenschutz</a> · <a href="/imprint">Impressum</a>`,
      ]
    : [
        `Questions about ${app}, a bug or an idea? Write to <a href="mailto:${email}">${email}</a>. It helps to mention your device and app version.`,
        "Please don’t send passwords or health data.",
        `<a href="/delete-account">Delete your account</a> · <a href="/privacy">Privacy</a> · <a href="/imprint">Legal notice</a>`,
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
    "/imprint": () => [contact(operator)],
    "/support": () => support(operator, german),
    "/delete-account": () => deletion(operator, german),
  }[path]();
  return page(language, { title: TITLES[path][german ? 0 : 1], before, links: [] });
}
