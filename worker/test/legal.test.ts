import { describe, expect, it } from "vitest";
import { handle } from "../src/index";
import { legalPage } from "../src/legal";
import type { Env } from "../src/types";
import { env, fakeDeps } from "./helpers";

const operator = {
  ...env,
  OPERATOR_NAME: "Erika Muster <script>",
  OPERATOR_ADDRESS: "Musterweg 1\n12345 Musterstadt",
  OPERATOR_EMAIL: "kontakt@example.com",
};
const PATHS = ["/privacy", "/health-privacy", "/terms", "/imprint", "/support", "/delete-account"];

describe("öffentliche Seiten für die Stores", () => {
  it("bleiben ohne Angaben oder ohne Namen der App unsichtbar", async () => {
    for (const path of PATHS) {
      expect(legalPage(path, "de", env, "Probe")).toBeNull();
      expect(legalPage(path, "de", { ...operator, OPERATOR_ADDRESS: " " }, "Probe")).toBeNull();
      expect(legalPage(path, "de", operator, "")).toBeNull();
      expect((await handle(new Request(`https://x${path}`), env, fakeDeps([]))).status).not.toBe(200);
    }
    expect(legalPage("/privacy/x", "de", operator, "Probe")).toBeNull();
  });

  it("nennen Kontakt und App in beiden Sprachen, ohne fremdes HTML", async () => {
    for (const path of PATHS) {
      for (const language of ["de", "en"] as const) {
        const html = (await legalPage(path, language, operator, "Probe")?.text()) ?? "";
        expect(html).toContain(`<html lang="${language}">`);
        expect(html).toContain("kontakt@example.com");
        expect(html).not.toContain("<script>");
        expect(html).not.toMatch(/undefined|IronLudi/);
      }
    }
    expect(await legalPage("/imprint", "de", operator, "Probe")?.text()).toContain(
      "Musterweg 1<br>12345 Musterstadt",
    );
  });

  it("sagen beim Löschen, was mit dem Abo passiert", async () => {
    expect(await legalPage("/delete-account", "en", operator, "Probe")?.text()).toContain(
      "does not end a subscription",
    );
  });

  it("Nutzungsbedingungen: ab 18, kein Medizinprodukt, KI kann irren, Melden und Widerspruch", async () => {
    const german = (await legalPage("/terms", "de", operator, "Probe")?.text()) ?? "";
    for (const part of [
      "ab 18 Jahren",
      "kein Medizinprodukt",
      "können falsch sein",
      "melden",
      "Ein Mensch prüft",
    ]) {
      expect(german).toContain(part);
    }
    expect(await legalPage("/terms", "en", operator, "Probe")?.text()).toContain("not a medical device");
    for (const [language, words] of [
      ["de", ["Widerrufsrecht", "14 Tagen", "Allergien", "Verkehrsregeln", "112"]],
      ["en", ["Right of withdrawal", "14 days", "allergies", "Traffic rules", "112"]],
    ] as const) {
      const html = (await legalPage("/terms", language, operator, "Probe")?.text()) ?? "";
      for (const word of words) expect(html).toContain(word);
    }
  });

  it("Impressum: Kontaktstelle, Streitbeilegung und weitere Angaben nur, wenn hinterlegt", async () => {
    const plain = (await legalPage("/imprint", "de", operator, "Probe")?.text()) ?? "";
    for (const part of ["§ 5 DDG", "Kontaktstelle", "Verbraucherschlichtungsstelle"])
      expect(plain).toContain(part);
    expect(plain).not.toContain("USt-IdNr.");
    const full = { ...operator, OPERATOR_EXTRA: "Telefon 0123\\nUSt-IdNr. <DE1>" };
    expect(await legalPage("/imprint", "de", full, "Probe")?.text()).toContain(
      "Telefon 0123<br>USt-IdNr. &#60;DE1&#62;",
    );
  });

  it("Gesundheitsdaten in den USA: eigene Seite mit allen Pflichtangaben, verlinkt aus dem Datenschutz", async () => {
    const html = (await legalPage("/health-privacy", "en", operator, "Probe")?.text()) ?? "";
    for (const part of [
      "we collect",
      "comes from",
      "share",
      "do not sell",
      "45 days",
      "appeal",
      "attorney general",
    ]) {
      expect(html).toContain(part);
    }
    for (const language of ["de", "en"] as const) {
      expect(await legalPage("/privacy", language, operator, "Probe")?.text()).toContain(
        'href="/health-privacy"',
      );
    }
  });

  it("Datenschutz: Drittländer, freiwillige Angaben, keine automatische Entscheidung, Statistik", async () => {
    const html = (await legalPage("/privacy", "de", operator, "Probe")?.text()) ?? "";
    for (const part of [
      "Standardvertragsklauseln",
      "Du musst keine Angaben machen",
      "nie automatisch",
      "Anonyme Statistik",
    ]) {
      expect(html).toContain(part);
    }
  });

  it("Datenschutz: nennt genau die Kartendienste der Store-Ausgabe", async () => {
    const DB = {} as NonNullable<Env["DB"]>;
    const recipients = async (language: "de" | "en", extra: Partial<Env>) =>
      (await legalPage("/privacy", language, { ...operator, DB, ...extra }, "Probe")?.text()) ?? "";
    for (const [language, viaServer] of [
      ["de", "Kartendienste über unseren Server"],
      ["en", "Map services via our server"],
    ] as const) {
      const plain = await recipients(language, { MAPTILER_API_KEY: "x", ORS_API_KEY: "x" });
      expect(plain).toContain(`${viaServer} (Photon (komoot), Overpass (FOSSGIS))`);
      expect(plain).toContain("OpenFreeMap");
      expect(plain).toContain("Amazon Web Services");
      expect(plain).not.toMatch(/Polar|intervals\.icu|Nominatim|BRouter|Valhalla|MapTiler|openrouteservice/i);

      const full = await recipients(language, {
        MAPTILER_API_KEY: "x",
        MAPS_STORE_RELEASED: "tiles",
        MAPS_ROUTE_URL: "https://maps.example/route",
        MAPS_ROUTING_NAME: "Stadia <Maps>",
      });
      expect(full).toContain("Stadia &#60;Maps&#62;, Photon (komoot), Overpass (FOSSGIS), MapTiler)");

      const off = await recipients(language, {
        MAPS_PLACES_DAILY_LIMIT: "0",
        MAPS_FEATURES_DAILY_LIMIT: "0",
      });
      expect(off).not.toContain(viaServer);
    }
  });
});
