# 05 – Recht, Marketing und Roadmap

Stand 20.12.2026. Ergänzt die Dokumente 01–04. Die Roadmap rechnet ab Montag, 21.12.2026, mit 15–20 Stunden
Gründerzeit pro Woche plus Claude-Code-Sessions. **Den aktuellen Stand und die Reihenfolge bis zum Start zeigt
`docs/release-roadmap.md`** (26.12.2026); Abschnitt 3 hier ist überholt.

> **Kein Rechtsrat.** Die Checkliste zeigt, was zu regeln ist und wo die Fallstricke liegen. Für Gesundheitsdaten +
> KI + Abos ist mindestens eine einmalige anwaltliche Prüfung (IT-/Datenschutzrecht) dringend empfohlen
> (Budget „Solider Start“, Dokument 04).

---

## 1. Recht und Compliance (Deutschland, Nebengewerbe)

### 1.1 Unternehmen und Pflichtangaben

| ✓ | Pflicht | Was konkret zu tun ist |
|---|---|---|
| ☐ | **Gewerbeanmeldung prüfen** | Deckt der Gegenstand „Entwicklung und Vertrieb von Software/Apps“ ab? Sonst Ummeldung beim Gewerbeamt (≈ 20–40 €) |
| ☐ | **Nebentätigkeit beim Arbeitgeber** | je nach Arbeitsvertrag anzeigen/genehmigen lassen (Wettbewerbsverbot prüfen) |
| ☐ | **Impressum** (§ 5 DDG) | Name, **ladungsfähige Anschrift**, E-Mail, schneller zweiter Kontaktweg (Telefon/Formular), ggf. USt-IdNr. – auf Landingpage, in der App („Ich › Rechtliches“) und im Store verlinkt |
| ☐ | **Händlerstatus (EU-DSA)** | Apple und Google verlangen die Angabe, ob man „Trader“ ist; bei Abo-Verkauf: ja → Anschrift, Telefon, E-Mail werden **öffentlich im Store** angezeigt. Entscheidung: Geschäftsadresse (Dokument 04) statt Privatadresse |
| ☐ | **Steuern** | Fragen aus Dokument 04, Abschnitt 2.3 mit der Steuerberatung klären; W-8BEN (Apple/Google, US-Quellensteuer auf US-Umsätze vermeiden) |
| ☐ | **Konten** | Apple Developer als *Individual* (Einzelunternehmer), Google Play als *Organisation* mit D-U-N-S; Geschäftskonto für Auszahlungen (getrennt vom Privatkonto) |
| ☐ | **Marke** | Recherche + Anmeldung (Dokument 02, 1.4) **vor** Logo, Domain-Kampagnen und Store-Eintrag |

### 1.2 DSGVO – Gesundheitsdaten (Art. 9)

Die Architektur „local-first“ (Dokument 03) ist der wichtigste Datenschutz-Baustein: Was nie auf dem Server liegt,
kann dort nicht abfließen. Trotzdem verarbeitet das Produkt Gesundheitsdaten (KI-Aufrufe mit abgeleiteten Werten,
ab Pro Garmin-Push-Daten, Social-Funktionen).

| ✓ | Pflicht | Umsetzung |
|---|---|---|
| ☐ | **Rechtsgrundlage Art. 9 Abs. 2 lit. a: ausdrückliche Einwilligung** | eigener Einwilligungsschritt im Onboarding, getrennt nach (1) Verarbeitung von Gesundheitsdaten in der App, (2) Übermittlung abgeleiteter Werte an die KI (Google), (3) ab Pro: Garmin/WHOOP. Nicht vorausgewählt, einzeln widerrufbar, versioniert gespeichert (`consents`, Dokument 03). Ohne Einwilligung (2) läuft die App ohne KI weiter |
| ☐ | **Datenschutzerklärung** (Art. 13) | app-spezifisch: Datenkategorien je Funktion, Empfänger (Supabase, Cloudflare, Google, RevenueCat, Sentry, Apple/Google), Drittlandübermittlung, Speicherdauer, Rechte, Widerruf. Generator nur als Basis |
| ☐ | **Verzeichnis von Verarbeitungstätigkeiten** (Art. 30) | Pflicht trotz < 250 Beschäftigten, weil Art.-9-Daten nicht nur gelegentlich verarbeitet werden. Claude Code kann den Entwurf aus der Architektur erzeugen |
| ☐ | **Datenschutz-Folgenabschätzung** (Art. 35) | sehr wahrscheinlich nötig (Gesundheitsdaten + KI + neue Technologie, DSK-Muss-Liste prüfen). Vorlage + eigene Bewertung; Anwalt prüft |
| ☐ | **Datenschutzbeauftragter** (§ 38 Abs. 1 S. 2 BDSG) | **Achtung:** Ist eine DSFA Pflicht, muss **unabhängig von der Mitarbeiterzahl** ein DSB benannt werden. Externer DSB ≈ 50–150 €/Monat – im Finanzplan (Dokument 04) noch **nicht** enthalten; bei Pflicht steigen die Fixkosten auf ≈ 250–450 €/Monat und der Break-even um ≈ 20–45 zahlende Nutzer |
| ☐ | **Auftragsverarbeitungsverträge** (Art. 28) | Supabase (DPA, Region Frankfurt), Cloudflare (DPA), Google Cloud/Gemini **bezahlt** (Cloud Data Processing Addendum; im Gratis-Kontingent nicht möglich), RevenueCat, Sentry, ggf. E-Mail-Anbieter. Alle online abschließbar |
| ☐ | **Drittlandübermittlung** (Art. 44 ff.) | US-Anbieter: EU-US Data Privacy Framework-Zertifizierung prüfen, zusätzlich Standardvertragsklauseln in den DPAs; EU-Regionen wählen, wo möglich (Supabase FRA, Cloudflare EU-Jurisdiktion, Vertex AI EU) |
| ☐ | **Privacy by Default** (Art. 25) | geteilte Strecken/Feed standardmäßig privat (Befund S7), Datenschutzmodus „reduziert“ fest, keine Rohwerte an die KI |
| ☐ | **Betroffenenrechte** | Export (Art. 20) und Konto löschen (Art. 17, zugleich Apple-Pflicht 5.1.1(v)) **in der App**, selbstbedienbar, ohne Support |
| ☐ | **Datenpannen** (Art. 33/34) | Ablaufplan: Meldung an die Aufsichtsbehörde binnen 72 h; Kontakt der zuständigen Landesbehörde notieren |
| ☐ | **TOMs** | Verschlüsselung in Transit/at Rest, RLS, Schlüsselrotation, 2FA auf allen Admin-Konten (Apple, Google, Supabase, Cloudflare, GitHub, Google Cloud), keine Payload-Logs |
| ☐ | **Einwilligung für Telemetrie** (§ 25 TDDDG) | Crash-Reporting/Analytics nur nach Einwilligung oder streng technisch notwendig ohne Gerätezugriff – mit Anwalt klären |
| ☐ | **Store-Datenschutzangaben** | Apple „Privacy Nutrition Label“ und Google „Data Safety“ exakt passend zur Datenschutzerklärung; Health-Connect-Deklaration in der Play Console |

### 1.3 Medizinprodukte-Abgrenzung (MDR) und Gesundheitswerbung

Software ist ein Medizinprodukt, wenn der **Hersteller** ihr eine medizinische Zweckbestimmung gibt (Diagnose,
Überwachung, Behandlung, Vorhersage von Krankheiten; MDR Art. 2 Nr. 1, Regel 11, MDCG 2019-11). Fitness- und
Wellness-Zwecke sind ausgenommen. Entscheidend ist **jeder** Text: App, Store, Website, Social Media.

| ✓ | Maßnahme |
|---|---|
| ☐ | **Zweckbestimmung schriftlich festlegen** (z. B. in `docs/decisions.md`): „Allgemeines Fitness-, Trainings- und Ernährungs-Tagebuch mit Empfehlungen für gesunde Erwachsene. Kein Medizinprodukt, keine Diagnose, keine Therapie.“ |
| ☐ | **Disclaimer** im Onboarding (bestätigen), in KI-Antworten (Fußzeile), in AGB und Store-Beschreibung: „Keine medizinische Beratung. Bei Beschwerden, Vorerkrankungen, Schwangerschaft oder Essstörungen ärztlichen Rat einholen.“ |
| ☐ | **Verbotene Formulierungen** in UI, Prompts und Marketing: „erkennt Krankheiten/Übertraining/Infekte“, „Herzrhythmus“, „Risiko für …“, „Therapie“, „heilt“, „senkt Blutdruck“. Prompts in `worker/src/tasks.ts` um eine Regel „keine Diagnosen, keine Krankheitsbegriffe“ ergänzen und testen |
| ☐ | **Schutzgrenzen sichtbar machen:** `GoalRules` (Mindestkalorien, max. Abnahmetempo) bleiben hart; Hinweis bei BMI < 18,5 oder sehr niedrigen Zielen auf professionelle Hilfe (Essstörungs-Prävention, auch Apple 1.4.1) |
| ☐ | **Heilmittelwerbegesetz/Health-Claims-VO** im Marketing beachten: keine Heilversprechen, keine nicht zugelassenen nährwert-/gesundheitsbezogenen Angaben, keine Vorher-/Nachher-Versprechen mit Zeitangabe |
| ☐ | **Altersgrenze 18+** (Gemini-Bedingungen, Gesundheitsdaten): Altersbestätigung im Onboarding, Store-Altersfreigabe entsprechend |

### 1.4 KI-spezifisch

| ✓ | Pflicht |
|---|---|
| ☐ | **EU AI Act Art. 50 (Transparenz, gilt seit 02.08.2026):** Nutzer müssen erkennen, dass sie mit einer KI interagieren (Coach-Chat) bzw. dass Texte KI-generiert sind (Tagesnotiz, Rezepte). Kennzeichnung „KI-generiert“ an jedem KI-Text. Das Produkt ist bei Wellness-Zweck kein Hochrisiko-System |
| ☐ | **Apple 5.1.2(i):** vor der ersten Übermittlung personenbezogener Daten an eine Dritt-KI offenlegen, an wen, und Zustimmung einholen (deckt sich mit Einwilligung (2) in 1.2) |
| ☐ | **Gemini-Bedingungen:** nur bezahlte Nutzung für EWR/CH/UK; keine medizinische Beratung; Nutzer 18+ |
| ☐ | **Garmin-KI-Klausel** vor Pro-Launch schriftlich klären; WHOOP: kein Training von Modellen mit WHOOP-Daten (wir trainieren nicht – in der Datenschutzerklärung zusagen) |
| ☐ | **Haftung für KI-Fehler** (z. B. falsche Kalorien aus Foto): AGB-Hinweis „Schätzung, bitte prüfen“, Bearbeitbarkeit jeder Position (vorhanden: `meal_amend`, Editor) |

### 1.5 Abos, Widerruf, AGB

| ✓ | Punkt | Umsetzung |
|---|---|---|
| ☐ | **Verkauf über App Store / Play** | Vertragspartner beim Kauf sind Apple bzw. Google (Kommissionsmodell); **Widerruf, Erstattung und Kündigung laufen über die Stores** und deren Bedingungen. In der App: Link „Abo verwalten“ (führt in die Store-Einstellungen), „Käufe wiederherstellen“ |
| ☐ | **Apple 3.1.2 / Google Abo-Richtlinien** | Paywall nennt Preis, Laufzeit, automatische Verlängerung, Testphasen-Ende, Links zu AGB und Datenschutz; kein verstecktes „Schließen“ |
| ☐ | **Eigene AGB/Nutzungsbedingungen** | für die Nutzung der App und des Kontos (nicht für den Kauf): Leistungsbeschreibung je Tier, Fair-Use-Grenzen der KI, Verfügbarkeit, Haftungsbegrenzung (zulässig nur eingeschränkt gegenüber Verbrauchern), Gesundheits-Disclaimer, Altersgrenze, Regeln für nutzergenerierte Inhalte (Phase 2), Kündigung des Kontos |
| ☐ | **Falls später Web-Verkauf** (z. B. über Stripe, um Provision zu sparen) | dann gelten eigene Verbraucherpflichten: Widerrufsbelehrung, Erlöschen des Widerrufsrechts bei digitalen Inhalten nur mit ausdrücklicher Zustimmung + Bestätigung (§ 356 Abs. 5 BGB), **Kündigungsbutton** (§ 312k BGB), Laufzeitregeln (§ 309 Nr. 9 BGB), Bestellbutton „zahlungspflichtig bestellen“. Für den MVP **nicht** empfohlen |
| ☐ | **Barrierefreiheitsstärkungsgesetz** | Kleinstunternehmen (< 10 Beschäftigte, ≤ 2 Mio. € Umsatz) sind für Dienstleistungen ausgenommen; die vorhandenen A11y-Regeln (`AGENTS.md`) trotzdem beibehalten – sie sind ein Qualitätsmerkmal |
| ☐ | **Social (Phase 2), DSA** | Melde- und Abhilfeverfahren für Inhalte (DSA Art. 16, gilt für alle Hosting-Dienste), Blockieren, Moderationsregeln in den AGB; Apple 1.2 verlangt Melden/Blockieren bei nutzergenerierten Inhalten |
| ☐ | **Lizenzen Dritter** | In-App-Seite „Lizenzen“: Flutter-Pakete (automatisch), Incyclist (MIT), Open Food Facts (ODbL), BLS-Quellenangabe, Kartendaten (© OpenStreetMap-Mitwirkende, MapTiler) |

---

## 2. Automatisiertes Low-Touch-Marketing

Ziel: Wachstum ohne Werbebudget und ohne tägliche Handarbeit. Realistische Erwartung: Organische Kanäle brauchen
3–6 Monate, bis sie tragen (Dokument 04, realistisches Szenario).

### 2.1 App Store Optimization (ASO) – der wichtigste Kanal

| Baustein | Umsetzung | Aufwand |
|---|---|---|
| **Name + Untertitel** | „⟨Name⟩: Kalorien & Training“ / Untertitel „Ernährung, Gym & Erholung“ (EN: „Calories, workouts & recovery“). Markennamen der Wettbewerber **nie** in Titel/Keywords | einmalig |
| **Keyword-Feld (Apple, 100 Zeichen je Sprache)** | DE: kalorienzähler,makros,abnehmen,gym,trainingsplan,fitness,ernährung,muskelaufbau,schlaf,erholung; EN entsprechend. Zusätzlich **EN-Keywords im Locale „Englisch (UK)“** für den deutschen Store – Apple indexiert in DE beide Locales | einmalig, dann quartalsweise 30 min |
| **Screenshots** | 3 Kernaussagen (Dokument 02, 1.5) als erste drei Bilder; automatisch erzeugt aus dem vorhandenen Screenshot-Prüfstand (`test/screenshots`, Goldens) mit Rahmen und Text → kein Designer nötig | einmalig, bei UI-Änderung automatisch |
| **Custom Product Pages** (Apple) / **Custom Store Listings** (Google) | je Zielgruppe (Gym, Abnehmen, Erholung) eine Seite; verlinkt aus den jeweiligen Inhalten | einmalig |
| **Bewertungen** | System-Dialog (`SKStoreReviewController`/In-App-Review) nach Erfolgsmomenten (5. KI-Foto, neuer Rekord im Gym, 7-Tage-Serie), nie nach Fehlern; Antworten auf Bewertungen mit KI-Entwurf | 15 min/Woche |
| **In-App-Events** (Apple) | z. B. „Januar-Challenge: 30 Tage Protein-Ziel“ – erscheinen in der Store-Suche | 1 h/Quartal |
| **Lokalisierung** | DE + EN zum Launch; weitere Store-Einträge (nur Text, App bleibt EN) für AT/CH/NL/Nordics günstig | einmalig |

### 2.2 Inhalte mit Vorlagen (TikTok, Reels, Shorts)

- **Formatvorlagen statt Einzelproduktion:** 5 wiederkehrende Formate, z. B. „Was hat mein Mittagessen?“
  (Foto → Ergebnis in 3 Sekunden), „Heute trainieren oder nicht?“ (Morgenbericht), „Gewicht fürs nächste Mal“
  (Progression), „Wochenrückblick“, „Mythos vs. Fakt“ (aus der Evidenz-Datenbank in `coach_core/src/evidence`).
- **Produktion gebündelt:** 1 × im Monat 2–3 h aufnehmen (Bildschirmaufnahmen + Voiceover), mit Vorlagen in
  CapCut/Canva schneiden, über einen Planer (z. B. Buffer, Later, Metricool) für 4 Wochen vorplanen.
- **Automatisierbar mit Claude Code:** Demo-Daten (`lib/services/demo/demo_seed.dart`) und Screenshot-Prüfstand
  erzeugen Bildserien; Skripte für Untertitel/Captions in DE/EN.
- **Keine** Gesundheitsversprechen (1.3), keine Wettbewerber-Vergleiche mit Marken.

### 2.3 Evergreen-SEO: Rechner auf der Landingpage

Die deterministische Logik in `coach_core` ist reines Dart und lässt sich als Web-Rechner kompilieren (Flutter Web
oder `dart compile js`): **Kalorienbedarf/Makro-Rechner** (`NutritionPlanner`), **Verpflegungsrechner für
Wettkämpfe** (Fuel Planner), **Trainingszonen-Rechner**. Solche Rechner ranken dauerhaft bei Google, kosten nach
dem Bau nichts und führen mit einem „In der App weiterrechnen“-Knopf zum Download. Claude Code kann das in 1–2
Sessions bauen.

### 2.4 Creator-Kooperationen auf Provisionsbasis

| Schritt | Low-Touch-Umsetzung |
|---|---|
| Auswahl | 20–40 Micro-Creator (5 000–50 000 Follower) in DACH: Gym, Ernährung, Laufen, Triathlon. Micro-Creator antworten eher und arbeiten häufiger provisionsbasiert |
| Angebot | kostenloses Pro-Abo + **Provision 30–40 % des Netto-Erlöses im ersten Jahr** je über ihren Code gewonnenem Abo; keine Fixhonorare |
| Technik | je Creator ein eigener **Angebotscode** (Apple Offer Codes / Google Promo-Angebote) bzw. Custom Product Page mit Kampagnen-Link; Zuordnung über RevenueCat (Attribution) |
| Abrechnung | monatlicher Bericht aus RevenueCat → Gutschrift per Überweisung (1 × im Monat, 30 min). Vertrag als Vorlage (Kennzeichnung „Werbung/Anzeige“ ist Pflicht des Creators – im Vertrag festhalten) |
| Erwartung | Rücklaufquote auf Anfragen oft gering; 2–5 aktive Partner sind ein gutes Ergebnis |

### 2.5 In-App-Referral

- „**Lade einen Freund ein – ihr bekommt beide 1 Monat Plus**“. Umsetzung ohne Store-Grenzen über **RevenueCat
  Promotional Entitlements** (serverseitig per API vergeben, nachdem der Eingeladene das Onboarding abgeschlossen hat).
  Vollautomatisch, kein Support.
- Teilbare Inhalte mit Link zurück in die App (vorhanden: Mahlzeit teilen; neu: Wochenrückblick als Bild).
- Später (Phase 2): Ligen und Challenges mit Freunden – der natürlichste Einladungsgrund.

### 2.6 Weitere Kanäle mit geringem Aufwand

- **Garmin Connect IQ Store:** Das vorhandene Datenfeld (umbenannt, ohne Zwift-/Ironman-Bezug) als kostenloses
  Datenfeld mit Hinweis auf die App – erreicht genau Segment C.
- **Communities:** einmalige, ehrliche Launch-Posts (Reddit r/fitness-DE-Pendants, Lauf-/Triathlon-Foren,
  Product Hunt). Keine Dauerpräsenz nötig.
- **Newsletter/Onboarding-Mails:** automatische 5-Mail-Serie in der Testphase (Tipps je Funktion), z. B. über
  Supabase-Trigger + E-Mail-Dienst; nur mit Einwilligung.
- **Bezahlte Werbung:** erst testen, wenn LTV gemessen ist (Dokument 04: Installationskosten ≤ 0,40–0,50 € nötig).
  Ein kleiner Apple-Search-Ads-Test (≈ 100–200 €) auf die eigenen Marken-Keywords ist ab Monat 3 vertretbar.

---

## 3. Roadmap: von heute bis zum ersten Euro

Legende: **[C]** = Claude Code setzt im Repo um (PR, Tests, Doku); **[A]** = Alex (Konten, Verträge, Geräte-Tests,
Entscheidungen); **[R]** = mit Anwalt/Steuerberatung.

Grundsatz für den Code: Die private App läuft weiter. Alles Neue kommt hinter eine **Edition** (`--dart-define=
EDITION=store|private`, Feature-Flags je Tier/Phase), damit Store-Version und private Version aus demselben Code
entstehen und `main` jederzeit lauffähig bleibt.

### Woche 0 (21.12.2026 – 03.01.2027): Entscheidungen und lange Vorläufe starten

- [A] Konzept lesen, Entscheidungen treffen: Name (Shortlist), Preis, Tiers, iOS zuerst. Abbruchkriterien festlegen
  (Dokument 04, Abschnitt 6).
- [A] D-U-N-S beantragen (dauert bis ≈ 30 Tage), Google-Play-Organisationskonto vorbereiten.
- [A] Apple Developer Program (Individual) beantragen, Bank-/Steuerdaten, W-8BEN.
- [A] Geschäftsadresse buchen; Gewerbeanmeldung/Arbeitgeber prüfen.
- [A] **Repo auf privat stellen** (vorher prüfen: Actions-Minuten für iOS, SideStore-Verteilung läuft weiter).
- [C] `docs/decisions.md`: Abschnitt „Kommerzialisierung: Edition store/private“ und Zweckbestimmung (MDR).
- [C] Grundgerüst `Edition` + `FeatureFlags` in `coach_core` und App, mit Tests.

### Woche 1–2 (04.01. – 17.01.2027): Risiken aus dem Produkt entfernen

- [C] In der Store-Edition abschalten/entfernen: inoffizieller Garmin-Login, Garmin Personal API, Zwift-Click-
  Freischalt-Umgehung, Rennkatalog, OSM-Direktkacheln, Angebote der Woche, Saisonmodus, Mehrbenutzer, Diagnose-Screens,
  Prompt-Bibliothek, eigener Claude-Key, SideStore-/Android-Update-Hinweis.
- [C] Begriffe ersetzen (Dokument 01, 2.2): Belastung 0–100, „Energiereserve“, keine „wie WHOOP/Zwift“-Texte,
  Kommentare neutralisieren.
- [A] Markenrecherche (DPMA/TMview/USPTO) für die Shortlist; Domain sichern.

### Woche 3–4 (18.01. – 31.01.2027): Konten und Mandantentrennung

- [A] Supabase-Projekt (Region Frankfurt, Pro), Apple-/Google-Sign-In-Schlüssel anlegen, DPAs abschließen.
- [C] Schema + RLS-Policies + `consume_ai` als Migration mit Tests; Login-Screen (Apple/Google); Worker prüft
  Supabase-JWT; Abschaltung von Master-/Gast-Token für die Store-Edition.
- [A] Google Cloud Billing für Gemini aktivieren (Paid Tier), Budget-Alarme.
- [C] KI-Anbieter auf Gemini bezahlt + 1 bezahlten Fallback reduzieren; `maxOutputTokens` senken; Modell-Routing
  (Flash-Lite Standard); Tages-Budgetdeckel und Kill-Switch; Tests.

### Woche 5–6 (01.02. – 14.02.2027): Abo und Paywall

- [A] Abo-Produkte in App Store Connect und Play Console anlegen (Plus Monat/Jahr, Testphase), Paid-Apps-Vertrag
  unterschreiben, Small Business Program beantragen.
- [C] RevenueCat (`purchases_flutter`), Paywall-Screens, Entitlement-Provider, Kontingente je Tier,
  RevenueCat-Webhook → `entitlements`, „Käufe wiederherstellen“, „Abo verwalten“; Widget-Tests.

### Woche 7–9 (15.02. – 07.03.2027): Vereinfachung und Einwilligungen

- [C] Neues Onboarding (Ziel → Körperdaten → Health → Altersbestätigung → Einwilligungen → Paywall), fünf Reiter
  nach Dokument 02 (1.3), progressive Offenlegung, Disclaimer, KI-Kennzeichnung, Konto löschen, Datenexport.
- [C] Neues Icon/Name in App, Widgets, Live-Aktivitäten; **neue Bundle-/Application-IDs** für die Store-Edition.
- [A] Tests auf eigenen Geräten (iPhone, Android), Rückmeldungen als Issues.

### Woche 8–11 (22.02. – 28.03.2027, parallel): Englisch

- [C] `flutter_localizations` + ARB, Texte aus `lib/features` und `coach_core` in Schlüssel überführen, Prompts mit
  Sprachparameter, Tests für beide Sprachen (inkl. Überlauf-Tests mit längeren EN-Texten).
- [A] EN-Texte stichprobenartig lesen (oder Muttersprachler aus dem Bekanntenkreis).

### Woche 10–12 (01.03. – 21.03.2027): Recht, Store, Landingpage

- [C] Entwürfe: Verzeichnis von Verarbeitungstätigkeiten, DSFA-Gliederung, TOM-Liste, Text der Einwilligungen,
  Store-Datenschutzangaben (aus dem Code abgeleitet).
- [A][R] Datenschutzerklärung, AGB, Impressum (Generator + Anwaltsprüfung), DSB-Frage klären, ggf. externen DSB
  beauftragen; Marke anmelden.
- [C] Landingpage (Cloudflare Pages) mit Impressum/Datenschutz, Kalorien-/Makro-Rechner aus `coach_core`;
  Store-Texte DE/EN; Screenshots aus dem Prüfstand.

### Woche 13–15 (22.03. – 11.04.2027): Beta

- [A] TestFlight (extern, 20–50 Tester: Gym, Lauftreff, Freunde) und Google geschlossener Test (falls kein
  Organisationskonto: **mind. 12 Tester, 14 Tage am Stück**).
- [C] Crash-Reporting auswerten, Fehler beheben, Paywall-Texte feinschleifen, Performance (Startzeit, KI-Latenz).
- [A] 5–10 Creator anschreiben (Abschnitt 2.4), Content-Vorlagen vorproduzieren.

### Woche 16 (12.04. – 18.04.2027): Einreichen

- [A] iOS zur Prüfung einreichen (realistisch 1–3 Runden wegen Health/KI/Abo; je 1–3 Tage); Antworten auf
  Rückfragen mit Claude-Code-Unterstützung.
- [C] Release-Pipeline (fastlane: Signierung + Upload aus GitHub Actions ohne Mac), Versionsnummern, Release Notes.

### Woche 17 (19.04. – 25.04.2027): Launch iOS – erster Euro

- [A] Veröffentlichung, Launch-Posts, Creator-Codes aktiv. **Erster Euro:** erster Abschluss in der Launch-Woche
  (Testphase 7 Tage → erste Abbuchung ≈ Woche 18); **Auszahlung durch Apple** ≈ 33 Tage nach Ende des
  Apple-Geschäftsmonats, also realistisch **Anfang Juni 2027**.

### Woche 18–24 (Mai – Juni 2027): Android und Phase 2

- [A][C] Android-Produktion (Health-Connect-Deklaration, Data Safety, Organisationskonto).
- [C] Phase 2 nach Daten: Rezepte/Wochenmenü, Gamification, Freunde & Liga mit Melden/Blockieren, Coach-Chat mit
  Kontingent, Referral über RevenueCat.
- [A] Monatlicher Review: zahlende Nutzer, Conversion, KI-Kosten je Nutzer, Bewertungen → Entscheidung über
  Phase 3 (Pro mit Garmin) ab ≈ 300 zahlenden Nutzern; Garmin-KI-Klausel bis dahin schriftlich geklärt.

### Was Claude Code in den nächsten Sessions direkt umsetzen kann (Reihenfolge = PRs)

1. Edition/Feature-Flags + `docs/decisions.md`-Einträge (Woche 0).
2. Store-Edition ohne Risiko-Funktionen und mit neuen Begriffen (Woche 1–2).
3. Supabase-Schema, RLS, Auth, JWT im Worker, `consume_ai` (Woche 3–4).
4. KI-Kostenschutz im Worker (Anbieter, Tokens, Budgetdeckel, Kill-Switch, Caching) (Woche 3–4).
5. RevenueCat, Paywall, Entitlements, Webhook (Woche 5–6).
6. Onboarding, Einwilligungen, Disclaimer, Konto löschen, Export, neue IDs (Woche 7–9).
7. Lokalisierung DE/EN (Woche 8–11).
8. Datenschutz-Entwürfe (VVT, DSFA-Gliederung, TOMs, Store-Labels) als Markdown (Woche 10–12).
9. Landingpage mit Rechnern, Store-Texte, Screenshots (Woche 10–12).
10. fastlane-Upload-Pipeline in GitHub Actions (Woche 16).

Nicht durch Claude Code möglich: Konten und Verträge abschließen, Zahlungen, Markenanmeldung, Tests auf echter
Hardware (Bluetooth, Health), rechtliche Freigabe, Creator-Kommunikation.
