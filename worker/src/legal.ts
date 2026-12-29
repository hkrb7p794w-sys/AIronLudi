/**
 * Öffentliche Seiten, die beide Stores verlangen: Datenschutz, Impressum, Hilfe und Löschen des Kontos.
 *
 *   GET /privacy, /health-privacy, /terms, /imprint, /support, /delete-account   (deutsch oder englisch nach Browser, sonst `?lang=en`)
 *
 * Sichtbar erst, wenn `OPERATOR_NAME`, `OPERATOR_ADDRESS` und `OPERATOR_EMAIL` als Secrets gesetzt sind und die Store-Ausgabe einen
 * Namen hat. Das Repo ist öffentlich, die Angaben gehören deshalb nicht hierher. Der Text folgt
 * `docs/commercialization/06_datenschutz_entwurf.md` und ist vor der Veröffentlichung rechtlich zu prüfen; beides gemeinsam ändern.
 */

import store from "../../store/store.json";
import { storeMapsInfo } from "./maps";
import { escapeHtml, type PageLanguage, page } from "./pages";
import { providerNames } from "./routing";
import type { Env } from "./types";

/** Stand des Textes; bei jeder inhaltlichen Änderung anpassen. */
// Wesentliche Änderung der Nutzungsbedingungen: auch `ConsentKind.terms` in `coach_core/src/app/consents.dart` erhöhen,
// dann fragt die App alle erneut.
export const LEGAL_VERSION = "2026-12-28";

interface Operator {
  app: string;
  name: string;
  address: string;
  email: string;
  /** Weitere Pflichtangaben, soweit vorhanden: Telefon, USt-IdNr., Register, Vertretung. */
  extra: string;
}

const PATHS = ["/privacy", "/health-privacy", "/terms", "/imprint", "/support", "/delete-account"] as const;
type LegalPath = (typeof PATHS)[number];

const TITLES: Record<LegalPath, [string, string]> = {
  "/privacy": ["Datenschutz", "Privacy"],
  "/health-privacy": ["Gesundheitsdaten in den USA", "Consumer health data privacy policy"],
  "/terms": ["Nutzungsbedingungen", "Terms of use"],
  "/imprint": ["Impressum", "Legal notice"],
  "/support": ["Hilfe und Kontakt", "Help and contact"],
  "/delete-account": ["Konto löschen", "Delete your account"],
};

const lines = (text: string) => text.replace(/\r?\n|\\n/g, "<br>");

export function operatorOf(env: Env, app: string = store.APP_NAME): Operator | null {
  const [name, address, email] = [env.OPERATOR_NAME, env.OPERATOR_ADDRESS, env.OPERATOR_EMAIL].map((value) =>
    escapeHtml(value?.trim() ?? ""),
  ) as [string, string, string];
  if (!app.trim() || !name || !address || !email) return null;
  return {
    app: escapeHtml(app.trim()),
    name,
    address: lines(address),
    email,
    extra: lines(escapeHtml(env.OPERATOR_EXTRA?.trim() ?? "")),
  };
}

const list = (items: string[]) => `<ul>${items.map((item) => `<li>${item}</li>`).join("")}</ul>`;
const section = (title: string, ...parts: string[]) =>
  `</p><h2>${title}</h2>${parts.map((part) => (part.startsWith("<ul>") ? part : `<p>${part}</p>`)).join("")}<p>`;

function mapRecipients(env: Env, german: boolean): string[] {
  const { roundTrip, tiles } = storeMapsInfo(env);
  const services = [
    ...providerNames(env),
    ...(roundTrip ? ["openrouteservice"] : []),
    ...(tiles ? ["MapTiler"] : []),
  ];
  const names = escapeHtml(services.join(", "));
  const viaServer = german
    ? `Kartendienste über unseren Server (${names}): Suchwort, Kartenausschnitt, Start, Ziel und Punkte der Strecke, ohne Konto und ohne deine IP-Adresse.`
    : `Map services via our server (${names}): search term, map area, start, destination and points of the route, without your account or IP address.`;
  return [
    ...(services.length > 0 ? [viaServer] : []),
    ...(german
      ? [
          "OpenFreeMap: Kartenausschnitt und IP-Adresse, direkt von deinem Gerät.",
          "Amazon Web Services: Kartenausschnitt und IP-Adresse für die Geländedaten der 3D-Karte, direkt von deinem Gerät.",
        ]
      : [
          "OpenFreeMap: map area and IP address, directly from your device.",
          "Amazon Web Services: map area and IP address for the terrain data of the 3D map, directly from your device.",
        ]),
  ];
}

function contact({ name, address, email }: Operator): string {
  return `${name}<br>${address}<br><a href="mailto:${email}">${email}</a>`;
}

function privacy(operator: Operator, german: boolean, env: Env): string[] {
  const { app } = operator;
  if (german) {
    return [
      `Diese Erklärung gilt für die App ${app}. Stand: ${LEGAL_VERSION}.`,
      section("Verantwortlich", contact(operator)),
      section(
        "Das Wichtigste",
        list([
          "Deine Daten liegen zuerst auf deinem Gerät. Ein Konto ist freiwillig.",
          "Keine Werbung, kein Tracking, kein Verkauf deiner Daten.",
          "KI-Funktionen und die Verarbeitung von Gesundheitsdaten nur mit deiner Einwilligung, jederzeit widerrufbar.",
          "Eine anonyme Statistik nur, wenn du sie einschaltest.",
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
          "Zähler für Nutzungsgrenzen ohne Inhalte; die Netzadresse nur für etwa eine Minute im Arbeitsspeicher. Für Kartendienste zählen wir je Tag mit einem Prüfwert deines Anschlusses statt der Adresse; er wechselt täglich und ist nach höchstens zwei Tagen gelöscht.",
        ]),
        "KI-Anfragen und Fotos speichern wir nicht. Protokolle enthalten Fehler, keine Inhalte.",
      ),
      section(
        "Anonyme Statistik (freiwillig)",
        "Sie ist aus, bis du sie einschaltest. Dann schickt die App höchstens einmal im Monat grobe Angaben, ohne Name, Konto, Gerätekennung oder genaue Werte:",
        list([
          "Gerätetyp (iPhone oder Android), Sprache, kostenlos oder Abo, ob du ein Konto, KI oder einen Fitness-Tracker nutzt, seit wann du die App nutzt",
          "Altersgruppe, Geschlecht, Hauptziel, Sportarten, Trainingstage je Woche, Ernährungsform",
          "wie oft du Tagebuch, Gym, Aufzeichnen und Indoor-Fahrten genutzt hast und wie viele Fehler die App hatte, jeweils in groben Stufen",
        ]),
        "Der Server erhöht damit nur Zähler und speichert keine Zeile je Person. Antworten lassen sich nicht verknüpfen. Nach Monatsende löschen wir Monate mit weniger als 20 Teilnehmenden und Antworten, die weniger als 5 Personen gegeben haben.",
        "Wir nutzen die Summen vor allem, um die App zu verbessern. Die Gesamtzahlen dürfen wir auch veröffentlichen oder weitergeben, etwa an einen Käufer der App. Werte aus Apple Health, Health Connect oder verbundenen Diensten, Gewicht und Angaben zu Erkrankungen gehen nie ein. Schaltest du die Statistik aus, kommt nichts mehr dazu; schon gezählte Antworten können wir dir nicht mehr zuordnen und deshalb nicht einzeln löschen.",
      ),
      section(
        "Wenn die App den Betreiber wechselt",
        "Übernimmt jemand anderes die App, sagen wir dir vorher Bescheid. Du kannst dein Konto vorher löschen. Gesundheitsdaten verarbeitet ein neuer Betreiber nur mit deiner Einwilligung.",
      ),
      section(
        "Wer Daten bekommt",
        list([
          "Cloudflare: betreibt unseren Server.",
          "KI-Anbieter (Groq, Cerebras, GitHub Models, Cloudflare, Google, Mistral): deine Eingabe, Fotos und passende Angaben zu Training, Ernährung und Erholung, nur nach Einwilligung.",
          "Apple und Google: Anmeldung und Abo.",
          "Open Food Facts: Suchwort oder Barcode.",
          ...mapRecipients(env, true),
          "MET Norway: der auf etwa 1 km gerundete Ort für das Wetter, über unseren Server.",
          "Freunde und andere Nutzer: nur, was du teilst.",
        ]),
        "Einige Anbieter sitzen außerhalb der EU, vor allem in den USA. Die Übermittlung stützt sich auf einen Angemessenheitsbeschluss der EU (Data Privacy Framework) oder auf Standardvertragsklauseln. Was für welchen Anbieter gilt, nennen wir dir auf Anfrage.",
      ),
      section(
        "Rechtsgrundlagen",
        list([
          "Gesundheitsdaten, KI und Statistik: deine ausdrückliche Einwilligung (Art. 6 Abs. 1 lit. a, Art. 9 Abs. 2 lit. a DSGVO). Widerruf unter Ich › Allgemein; er wirkt für die Zukunft.",
          "Konto, Teilen und Abo: Vertrag (Art. 6 Abs. 1 lit. b DSGVO).",
          "Schutz vor Missbrauch: berechtigtes Interesse (Art. 6 Abs. 1 lit. f DSGVO).",
          "Was die App auf deinem Gerät speichert und liest, ist für ihre Funktionen nötig (§ 25 Abs. 2 TDDDG). Die Statistik braucht deine Einwilligung (§ 25 Abs. 1 TDDDG).",
        ]),
        "Du musst keine Angaben machen. Ohne die Einwilligung in die Verarbeitung von Gesundheitsdaten kann die App aber nicht arbeiten, ohne Konto fehlen Teilen und KI. Entscheidungen mit rechtlicher Wirkung trifft die App nie automatisch.",
        "Daten aus Apple Health und Health Connect nutzen wir nur für die Funktionen der App, nie für Werbung.",
      ),
      section(
        "Deine Rechte",
        `Auskunft, Berichtigung, Löschung, Einschränkung, Widerspruch und Mitnahme deiner Daten. Die Datensicherung in der App enthält alle deine Daten, das <a href="/delete-account">Konto löschst</a> du selbst. Für alles andere schreib uns. Außerdem kannst du dich bei einer Datenschutzbehörde beschweren, zum Beispiel bei der deines Bundeslandes.`,
      ),
      section(
        "Alter",
        "Die App ist für Erwachsene ab 18 Jahren. Daten von Kindern verarbeiten wir nicht wissentlich.",
      ),
      section(
        "USA",
        `Wohnst du in den USA, gilt zusätzlich unsere <a href="/health-privacy">Seite zu Gesundheitsdaten</a>. Wir verkaufen keine personenbezogenen Daten und geben sie nicht für Werbung weiter.`,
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
        "No advertising, no tracking, no selling of your data.",
        "AI features and processing of health data only with your consent, which you can withdraw at any time.",
        "Anonymous statistics only if you turn them on.",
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
        "Counters for usage limits without content; the network address only for about a minute in memory. For map services we count per day using a hashed value of your connection that changes daily and is deleted after two days at most.",
      ]),
      "We don’t store AI requests or photos. Logs contain errors, not content.",
    ),
    section(
      "Anonymous statistics (optional)",
      "They are off until you turn them on. The app then sends rough details at most once a month, without name, account, device identifier or exact values:",
      list([
        "device type (iPhone or Android), language, free or subscription, whether you use an account, AI or a fitness tracker, and how long you have used the app",
        "age group, sex, main goal, sports, training days per week, diet",
        "how often you used the diary, gym, recording and indoor rides, and how many errors the app had, each in rough steps",
      ]),
      "Our server only increases counters and stores no row per person. Answers can’t be linked to each other. After the end of a month, we delete months with fewer than 20 participants and answers given by fewer than 5 people.",
      "We use the totals mainly to improve the app. We may also publish the overall figures or pass them on, for example to a buyer of the app. Values from Apple Health, Health Connect or connected services, weight and details about medical conditions are never included. If you turn the statistics off, nothing more is added; answers already counted can’t be traced back to you, so we can’t delete them individually.",
    ),
    section(
      "If the app changes hands",
      "If someone else takes over the app, we’ll tell you beforehand. You can delete your account before that. A new operator processes health data only with your consent.",
    ),
    section(
      "Who receives data",
      list([
        "Cloudflare: runs our server.",
        "AI providers (Groq, Cerebras, GitHub Models, Cloudflare, Google, Mistral): your input, photos and relevant details about training, nutrition and recovery, only with your consent.",
        "Apple and Google: sign-in and subscription.",
        "Open Food Facts: search term or barcode.",
        ...mapRecipients(env, false),
        "MET Norway: your location rounded to about 1 km for the weather, via our server.",
        "Friends and other users: only what you share.",
      ]),
      "Some providers are based outside the EU, mainly in the United States. Transfers rely on an EU adequacy decision (Data Privacy Framework) or on standard contractual clauses. Ask us and we’ll tell you which applies to which provider.",
    ),
    section(
      "Legal bases",
      list([
        "Health data, AI and statistics: your explicit consent (Art. 6(1)(a) and Art. 9(2)(a) GDPR). Withdraw it under Me › General; this applies to the future.",
        "Account, sharing and subscription: contract (Art. 6(1)(b) GDPR).",
        "Protection against abuse: legitimate interest (Art. 6(1)(f) GDPR).",
        "What the app stores and reads on your device is necessary for its features (section 25(2) TDDDG). The statistics need your consent (section 25(1) TDDDG).",
      ]),
      "You don’t have to provide any data. But without consent to processing health data the app can’t work, and without an account there is no sharing or AI. The app never makes automated decisions with legal effect.",
      "We use data from Apple Health and Health Connect only for the app’s features, never for advertising.",
    ),
    section(
      "Your rights",
      `Access, rectification, erasure, restriction, objection and portability. The backup in the app contains all your data, and you can <a href="/delete-account">delete your account</a> yourself. For anything else, write to us. You can also lodge a complaint with a data protection authority, for example the one where you live.`,
    ),
    section("Age", "The app is for adults aged 18 or over. We don’t knowingly process children’s data."),
    section(
      "United States",
      `If you live in the United States, also read our <a href="/health-privacy">consumer health data privacy policy</a>. We don’t sell personal data, and we don’t share it for advertising.`,
    ),
  ];
}

/**
 * Eigene Seite für Gesundheitsdaten nach dem Recht von Washington (My Health My Data Act, RCW 19.373) und Nevada (SB 370):
 * welche Daten, woher, wozu, an wen, Rechte und Beschwerde. Beide Gesetze verlangen sie getrennt von der Datenschutzerklärung.
 */
function healthPrivacy(operator: Operator, german: boolean): string[] {
  const { app, email } = operator;
  if (german) {
    return [
      `Diese Seite gilt zusätzlich zur <a href="/privacy">Datenschutzerklärung</a> für Menschen in den USA, vor allem in Washington und Nevada. App: ${app}. Stand: ${LEGAL_VERSION}. Maßgeblich ist die englische Fassung.`,
      section(
        "Welche Gesundheitsdaten",
        list([
          "Gewicht, Größe, Alter, Geschlecht, Ziele, Ernährungsform",
          "Ernährungstagebuch, Wasser und Koffein",
          "Training, Puls, Herzfrequenzvariabilität, Schlaf, Erholung und Belastung",
          "Eingaben im KI-Chat und Fotos von Mahlzeiten",
        ]),
      ),
      section(
        "Woher",
        "Von dir selbst, aus Apple Health oder Health Connect, von Geräten und Diensten, die du verbindest.",
      ),
      section(
        "Wozu",
        "Nur für die Funktionen der App: Tagebuch, Auswertungen, Empfehlungen, Pläne und das, was du selbst teilst. Nicht für Werbung.",
      ),
      section(
        "Mit wem wir sie teilen",
        list([
          "KI-Anbieter (Groq, Cerebras, GitHub Models, Cloudflare, Google, Mistral): deine Eingaben und dafür nötige Angaben, nur mit deiner eigenen Einwilligung",
          "Cloudflare: betreibt unseren Server",
          "Freunde: nur, was du teilst",
        ]),
        "Wir haben keine verbundenen Unternehmen, die sie bekommen. Wir verkaufen keine Gesundheitsdaten. Andere erheben über die App keine Gesundheitsdaten von dir über längere Zeit und verschiedene Websites hinweg.",
      ),
      section(
        "Deine Rechte",
        `Du kannst erfahren, ob und welche Gesundheitsdaten wir haben, eine Kopie und die Liste der Empfänger bekommen, deine Einwilligung zurückziehen und alles löschen lassen. In der App: Ich › Allgemein, die Datensicherung und <a href="/delete-account">Konto löschen</a>. Oder schreib an <a href="mailto:${email}">${email}</a>. Wir antworten innerhalb von 45 Tagen. Lehnen wir ab, kannst du unter derselben Adresse widersprechen; darüber entscheiden wir ebenfalls innerhalb von 45 Tagen. Danach kannst du dich an den Attorney General deines Bundesstaats wenden.`,
      ),
      section(
        "Änderungen",
        "Neue Arten von Daten oder neue Zwecke gibt es nur, wenn wir hier darüber informieren und du vorher zustimmst.",
      ),
      section("Kontakt", contact(operator)),
    ];
  }
  return [
    `This policy adds to our <a href="/privacy">privacy notice</a> for people in the United States, in particular in Washington and Nevada. App: ${app}. Version: ${LEGAL_VERSION}.`,
    section(
      "Consumer health data we collect",
      list([
        "Weight, height, age, sex, goals and diet",
        "Food diary, water and caffeine",
        "Workouts, heart rate, heart rate variability, sleep, recovery and training load",
        "What you enter in the AI chat, and photos of meals",
      ]),
    ),
    section(
      "Where it comes from",
      "From you, from Apple Health or Health Connect, and from devices and services you connect.",
    ),
    section(
      "Why we collect and use it",
      "Only to provide the app’s features: the diary, insights, recommendations, plans and whatever you choose to share. Never for advertising.",
    ),
    section(
      "What we share, and with whom",
      list([
        "AI providers (Groq, Cerebras, GitHub Models, Cloudflare, Google, Mistral): what you enter and the details needed to answer it, only with your separate consent",
        "Cloudflare: runs our server",
        "Friends: only what you share",
      ]),
      "We have no affiliates that receive this data. We do not sell consumer health data. No third party collects your health data through the app over time and across different websites.",
    ),
    section(
      "Your rights",
      `You can ask whether we have your consumer health data, get a copy and a list of everyone we shared it with, withdraw your consent, and have the data deleted. In the app: Me › General, the backup, and <a href="/delete-account">deleting your account</a>. Or write to <a href="mailto:${email}">${email}</a>. We respond within 45 days. If we refuse, you can appeal by writing to the same address; we decide on appeals within 45 days as well. If the appeal fails, you can contact your state’s attorney general, in Washington at <a href="https://www.atg.wa.gov/file-complaint">atg.wa.gov/file-complaint</a>.`,
    ),
    section(
      "Changes",
      "We will not collect new categories of data or use data for new purposes without telling you here and asking for your consent first.",
    ),
    section("Contact", contact(operator)),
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
        "Beim Training und unterwegs",
        "Pläne, Gewichte und Watt sind Vorschläge. Hör bei Schmerzen, Schwindel, Atemnot oder Druck in der Brust sofort auf und wähle im Notfall 112. Karten, Strecken und Ansagen können Fehler haben. Es gelten die Verkehrsregeln und die Lage vor Ort.",
      ),
      section(
        "Lebensmittel und Allergien",
        "Nährwerte, Zutaten und Rezepte stammen auch von anderen Nutzern, aus offenen Datenbanken oder von der KI und können falsch oder unvollständig sein. Verlass dich bei Allergien und Unverträglichkeiten nur auf die Angaben auf der Packung.",
      ),
      section(
        "Kostenlos und mit Abo",
        "Was ohne Abo geht und was das Abo zusätzlich enthält, steht vor dem Kauf in der App. Verkauf, Zahlung, Verlängerung, Kündigung und Erstattung laufen über den App Store oder Google Play. Das Abo verlängert sich, bis du es dort kündigst; bezahlte Zeit bleibt dir erhalten. Für Mängel der App gelten die gesetzlichen Rechte.",
      ),
      section(
        "Widerrufsrecht",
        "Als Verbraucher in der EU kannst du einen Kauf binnen 14 Tagen ab Vertragsschluss ohne Angabe von Gründen widerrufen. Es genügt eine eindeutige Erklärung vor Ablauf der Frist. Weil Apple oder Google den Kauf abwickelt, geht es dort am schnellsten:",
        list([
          `App Store: <a href="https://reportaproblem.apple.com">reportaproblem.apple.com</a>`,
          `Google Play: <a href="https://support.google.com/googleplay/answer/2479637">Hilfe zu Erstattungen</a>`,
          `Oder schreib uns an <a href="mailto:${email}">${email}</a>, etwa so: „Hiermit widerrufe ich den am … geschlossenen Vertrag über das Abo der App ${app}. Name, Anschrift, Datum.“`,
        ]),
        "Nach einem wirksamen Widerruf bekommst du das Geld spätestens nach 14 Tagen zurück, über denselben Zahlungsweg und ohne Kosten.",
      ),
      section(
        "KI",
        "KI-Antworten entstehen automatisch, können falsch sein und sind Schätzungen. Prüfe Kalorien, Nährwerte und Pläne, bevor du dich darauf verlässt. Wie viele Anfragen möglich sind, zeigt die App.",
      ),
      section(
        "Konto und Inhalte",
        list([
          "Halte deine Zugangsdaten geheim und gib nichts unter fremdem Namen aus.",
          "Was du teilst, gehört weiter dir. Du erlaubst uns nur, es zu speichern und den Personen zu zeigen, für die du es freigibst, bis du es löschst.",
          "Teile nur, was du teilen darfst. Verboten sind Beleidigungen, Hass, Belästigung, sexuelle Inhalte, Werbung und alles Rechtswidrige.",
          "Beiträge lassen sich in der App melden, Personen blockieren. Ein Mensch prüft Meldungen. Wir entfernen verbotene Inhalte und können Konten bei schweren oder wiederholten Verstößen sperren.",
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
        `Du kannst dein Konto jederzeit <a href="/delete-account">löschen</a>. Ändern wir diese Bedingungen wesentlich, sagen wir es dir in der App und fragen dich erneut nach deiner Zustimmung. Es gilt deutsches Recht; zwingender Verbraucherschutz deines Wohnsitzlandes bleibt bestehen.`,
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
      "Training and being on the road",
      "Plans, weights and power targets are suggestions. Stop immediately if you feel pain, dizziness, shortness of breath or pressure in your chest, and call 112 or your local emergency number in an emergency. Maps, routes and announcements can contain errors. Traffic rules and the situation on the spot always come first.",
    ),
    section(
      "Food and allergies",
      "Nutrition values, ingredients and recipes also come from other users, open databases or AI and can be wrong or incomplete. With allergies and intolerances, only trust the information on the packaging.",
    ),
    section(
      "Free and with a subscription",
      "The app shows what is free and what the subscription adds before you buy. Sale, payment, renewal, cancellation and refunds are handled by the App Store or Google Play. The subscription renews until you cancel it there; you keep the time you have paid for. Your statutory rights apply if the app is defective.",
    ),
    section(
      "Right of withdrawal",
      "As a consumer in the EU you can withdraw from a purchase within 14 days of the contract without giving a reason. A clear statement before the period ends is enough. Because Apple or Google handles the purchase, the quickest way is there:",
      list([
        `App Store: <a href="https://reportaproblem.apple.com">reportaproblem.apple.com</a>`,
        `Google Play: <a href="https://support.google.com/googleplay/answer/2479637">refund help</a>`,
        `Or write to us at <a href="mailto:${email}">${email}</a>, for example: “I hereby withdraw from the contract for the ${app} subscription concluded on … . Name, address, date.”`,
      ]),
      "After a valid withdrawal you get your money back within 14 days at the latest, by the same means of payment and free of charge.",
    ),
    section(
      "AI",
      "AI answers are generated automatically, can be wrong and are estimates. Check calories, nutrition and plans before relying on them. The app shows how many requests are available.",
    ),
    section(
      "Account and content",
      list([
        "Keep your sign-in details secret and don’t impersonate anyone.",
        "What you share remains yours. You only allow us to store it and show it to the people you share it with, until you delete it.",
        "Only share what you’re allowed to share. Insults, hate, harassment, sexual content, advertising and anything unlawful are forbidden.",
        "You can report posts and block people in the app. A person reviews reports. We remove forbidden content and may suspend accounts for serious or repeated violations.",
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
      `You can <a href="/delete-account">delete your account</a> at any time. If we change these terms significantly, we’ll tell you in the app and ask for your agreement again. German law applies; mandatory consumer protection in your country of residence remains in force.`,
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

/** § 5 DDG, Kontaktstelle nach Art. 11 und 12 der EU-Verordnung 2022/2065 (DSA) und § 36 VSBG. */
function imprint(operator: Operator, german: boolean): string[] {
  const { email, extra } = operator;
  const parts = [contact(operator), ...(extra ? [extra] : [])];
  const mail = `<a href="mailto:${email}">${email}</a>`;
  return german
    ? [
        section("Angaben nach § 5 DDG", ...parts),
        section(
          "Kontaktstelle nach dem Gesetz über digitale Dienste",
          `Für Behörden und Nutzer: ${mail}, auf Deutsch oder Englisch. Beiträge anderer meldest du am schnellsten in der App.`,
        ),
        section(
          "Streitbeilegung",
          "Wir sind nicht bereit und nicht verpflichtet, an Streitbeilegungsverfahren vor einer Verbraucherschlichtungsstelle teilzunehmen.",
        ),
      ]
    : [
        section("Information under section 5 DDG (Germany)", ...parts),
        section(
          "Point of contact under the Digital Services Act",
          `For authorities and users: ${mail}, in German or English. The quickest way to report other people’s posts is in the app.`,
        ),
        section(
          "Dispute resolution",
          "We are neither willing nor obliged to take part in dispute resolution proceedings before a consumer arbitration board.",
        ),
      ];
}

/** Seite zu [pathname]; `null`, wenn es keine ist oder die Angaben noch fehlen. */
export function legalPage(pathname: string, language: PageLanguage, env: Env, app?: string): Response | null {
  const path = PATHS.find((candidate) => candidate === pathname);
  const operator = path && operatorOf(env, app);
  if (!path || !operator) return null;
  const german = language === "de";
  const before = {
    "/privacy": () => privacy(operator, german, env),
    "/health-privacy": () => healthPrivacy(operator, german),
    "/terms": () => terms(operator, german),
    "/imprint": () => imprint(operator, german),
    "/support": () => support(operator, german),
    "/delete-account": () => deletion(operator, german),
  }[path]();
  return page(language, { title: TITLES[path][german ? 0 : 1], before, links: [] });
}
