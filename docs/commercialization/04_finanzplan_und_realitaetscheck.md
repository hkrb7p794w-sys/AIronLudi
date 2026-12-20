# 04 – Finanzplan und Realitätscheck

Stand 19.12.2026. Alle Beträge in Euro, gerundet; Dollar-Preise mit 1 $ ≈ 0,92 € umgerechnet. Preise und Tiers aus
`02_produktstrategie_und_feature_slicing.md`, KI-Kosten aus `03_technik_architektur_und_apis.md`.

> **Kein Steuerrat.** Steuerliche Punkte sind als Fragen an die Steuerberatung formuliert.

---

## 0. Kurzfazit

- **Erlös je zahlendem Nutzer** nach USt und 15 % Store-Provision: Jahresabo 35,71 €/Jahr (2,98 €/Monat),
  Monatsabo 5,71 €/Monat; bei 65 % Jahresabos **≈ 3,94 €/Monat**, nach KI-Kosten ≈ **3,30 € Deckungsbeitrag**.
- **Fixkosten-Break-even:** ≈ **70 zahlende Abonnenten** (Lean, ≈ 190 €/Monat Fixkosten + Free-Nutzer-KI) bzw.
  ≈ **100** (Solider Start, ≈ 300 €/Monat). **Mit** einem kalkulatorischen Unternehmerlohn von 25 €/h für 10 h/Woche
  braucht es ≈ **400 zahlende Abonnenten**.
- **Realistisches Szenario (≈ 4 200 Downloads im ersten Jahr, 2,5 % Conversion):** operativ ab Monat 7–8 knapp im
  Plus, **nach 12 Monaten kumuliert noch ≈ −650 €** (inkl. Startkosten), ≈ 80 zahlende Nutzer, ≈ 300 €
  Monatsumsatz (MRR-Äquivalent). Das ist ein Nebenverdienst-Projekt, kein Gehaltsersatz – und genau so sollte es
  geplant werden.
- **Der größte Hebel ist nicht der Preis, sondern Reichweite** (Downloads) und **Conversion im Onboarding**. Ohne
  funktionierende ASO und organische Kanäle (Dokument 05) bleibt man im pessimistischen Szenario.

---

## 1. Startbudget bis zum Launch (CapEx)

| Posten | Lean Minimum | Solider Start | Anmerkung |
|---|---:|---:|---|
| Apple Developer Program (1. Jahr) | 92 | 92 | 99 $/Jahr, danach laufend |
| Google Play Developer | 23 | 23 | 25 $ einmalig |
| D-U-N-S-Nummer | 0 | 0 | kostenlos, für Google-Organisationskonto (spart 12-Tester-Test) |
| Domain (.app/.de/.com) | 20 | 45 | 1–3 Domains, 1. Jahr |
| Landingpage | 0 | 0 | statisch auf Cloudflare Pages (bereits vorhandenes Konto) |
| Rechtstexte (Datenschutzerklärung, AGB, Impressum, App-spezifisch) | 60 | 60 | Generator-/Kanzlei-Abo, z. B. 3 Monate vor Launch à ≈ 15–20 € |
| Anwaltliche Prüfung Art. 9 / KI / AGB / DSFA-Vorlage | 0 | 1 200 | Lean ist ein **bewusstes Risiko**: Generatoren decken Gesundheitsdaten + KI oft nicht vollständig ab |
| Markenanmeldung | 290 | 1 050 | Lean: DPMA (3 Klassen, online 290 €); Solide: Unionsmarke EUIPO (Klasse 9 + 42 + 44: 850 + 50 + 150 €) |
| Markenrecherche durch Anwalt/Dienst | 0 | 300 | Lean: Eigenrecherche DPMA/TMview |
| Testgeräte | 120 | 600 | Lean: gebrauchtes Android-Mittelklassegerät; Solide: + gebrauchter Mac mini für Xcode-Fehlersuche (≈ 450 €) |
| Icon, Screenshots, Store-Grafik | 0 | 400 | Lean: selbst (Figma/Canva); Solide: Freelancer für Icon + Screenshot-Vorlagen |
| Puffer (≈ 15 %) | 295 | 230 | Unvorhergesehenes, z. B. Zertifikate, Testabos |
| **Summe** | **≈ 900** | **≈ 4 000** | Im Optimistisch-Szenario mit 3 500 € gerechnet (ohne Puffer) |

**Nicht enthalten (bewusst):** bezahlte Werbung (Dokument 05 setzt auf organische Kanäle), eigene Arbeitszeit,
Steuerberatung für die Gründung (oft im laufenden Mandat).

---

## 2. Laufende Kosten (OpEx)

### 2.1 Fixkosten pro Monat

| Posten | Lean | Solide | Anmerkung |
|---|---:|---:|---|
| Apple Developer (99 $/12) | 8 | 8 | |
| Supabase Pro | 23 | 23 | 25 $; Free-Plan pausiert nach 1 Woche Inaktivität → für Produktion nicht geeignet |
| Cloudflare Workers Paid | 5 | 5 | 5 $; KV/D1/Queues im Kontingent |
| E-Mail-Postfach + Domain anteilig | 5 | 8 | |
| Rechtstexte-Abo mit Aktualisierungsservice | 15 | 20 | Abmahnschutz durch laufende Aktualisierung |
| **Ladungsfähige Geschäftsadresse** | 15 | 25 | Apple zeigt als „Trader“ (EU-DSA) Anschrift und Telefon öffentlich; Impressum braucht ladungsfähige Anschrift. Wer die Privatadresse nicht veröffentlichen will, braucht eine Geschäftsadresse |
| Buchhaltungssoftware | 10 | 10 | z. B. für EÜR, Belegerfassung |
| Steuerberatung (EÜR, Steuererklärungen anteilig) | 50 | 90 | Lean: nur Jahresabschluss; Solide: laufend |
| GitHub (privates Repo, macOS-Minuten für iOS-Builds) | 10 | 10 | Free: 2 000 Min. privat, macOS zählt 10× → ≈ 13 iOS-Builds; ggf. GitHub Pro |
| Berufs-/IT-Haftpflicht inkl. Cyber | 0 | 30 | Lean ohne Versicherung = Risiko bei Datenpanne |
| Kleine Tools (Canva, Sentry-Free, Uptime) | 5 | 15 | |
| MapTiler/Karten | 0 | 0 | erst mit Pro (Phase 3) ≈ 25 $/Monat |
| Puffer | 44 | 56 | |
| **Summe Fixkosten** | **≈ 190** | **≈ 300** | |

### 2.2 Variable Kosten

| Posten | Satz | Quelle |
|---|---|---|
| Store-Provision | 15 % vom Nettopreis (Apple Small Business Program, Google bis 1 Mio. $/Abos) | Dokument 03, Abschnitt 5 |
| Umsatzsteuer gegenüber Endkunden | führen Apple/Google ab (Kommissionsmodell); gerechnet mit 19 % | |
| KI (Gemini bezahlt) | 0,60 € je zahlendem Nutzer/Monat, 0,03–0,04 € je aktivem Free-Nutzer | Dokument 03, 4.2 |
| RevenueCat | 0 € bis 2 500 $ Monatsumsatz, danach 1 % | |
| Supabase MAU | 100 000 inklusive, danach 0,00325 $/MAU | in allen Szenarien 0 |
| Garmin Enterprise (nur Pro, > 1 000 Garmin-Nutzer) | 1 000 $ Einstieg + unbekannter Betrag je aktivem Nutzer | nicht im 12-Monats-Plan |

### 2.3 Steuern und Rücklagen (Fragen an die Steuerberatung)

- **Einkommensteuer:** Gewinn aus dem Nebengewerbe wird zum Gehalt addiert → Grenzsteuersatz meist 30–42 % plus
  Soli/Kirchensteuer. **Rücklage: 35–40 % des Gewinns** monatlich auf ein separates Konto.
- **Gewerbesteuer:** Freibetrag 24 500 € Gewinn für Einzelunternehmer → in allen Szenarien 0.
- **Umsatzsteuer/Kleinunternehmer:** Seit 2025 gelten 25 000 € (Vorjahr) / 100 000 € (laufendes Jahr). Die Stores
  verkaufen im eigenen Namen an Endkunden; Ihre Leistung geht an Apple (Irland) bzw. Google (Irland) → in der Regel
  nicht in Deutschland steuerbar (B2B, § 3a Abs. 2 UStG). **Zu klären:** USt-IdNr. nötig? Zusammenfassende Meldung?
  Lohnt der Verzicht auf die Kleinunternehmerregelung wegen Vorsteuer (Mac, Anwalt, Software)?
- **Auszahlungsrhythmus:** Apple zahlt ≈ 33 Tage nach Ende des Apple-Geschäftsmonats, Google monatlich – im Plan
  vernachlässigt, für die Liquidität aber 1–2 Monate Verzögerung einplanen.

---

## 3. Unit Economics

| Größe | Jahresabo | Monatsabo |
|---|---:|---:|
| Endpreis | 49,99 € | 7,99 € |
| − USt (19 %) | 42,01 € | 6,71 € |
| − Store-Provision 15 % | **35,71 €/Jahr** | **5,71 €/Monat** |
| je Monat | 2,98 € | 5,71 € |
| Mischung 65 % Jahr / 35 % Monat | **3,94 €/Monat** | |
| − KI (0,60 €) − RevenueCat (≈ 0,04 €) | **≈ 3,30 € Deckungsbeitrag/Monat** | |

**Break-even (zahlende Abonnenten):**

| Fixkostenbasis | Formel | Ergebnis |
|---|---|---:|
| Lean 190 € + KI für ≈ 1 000 aktive Free-Nutzer (30 €) | 220 / 3,30 | **≈ 67** |
| Solide 300 € + 30 € | 330 / 3,30 | **≈ 100** |
| Lean + Unternehmerlohn 10 h/Woche × 25 €/h (≈ 1 080 €) | 1 300 / 3,30 | **≈ 395** |
| Lean + Unternehmerlohn 20 h/Woche × 25 €/h (≈ 2 165 €) | 2 385 / 3,30 | **≈ 720** |

**Kundenwert (LTV, grob):** Monatsabo mit 13 % Churn → Ø 7,7 Monate × 5,71 € ≈ 44 €; Jahresabo mit 35 %
Verlängerungsquote → 35,71 € × (1 + 0,35 + 0,35² …) ≈ 55 €. Bei Ø ≈ 50 € LTV darf ein zahlender Kunde **höchstens
≈ 15–20 € Akquisekosten (CAC)** verursachen, sonst lohnt Werbung nicht. Bei 2,5 % Conversion entspricht das
**≤ 0,40–0,50 € je Installation** – mit bezahlter Werbung im Health-&-Fitness-Segment (Installationskosten oft
deutlich über 1 €) kaum erreichbar. Daher: organisches Wachstum zuerst (Dokument 05).

---

## 4. Szenarien über 12 Monate nach Launch

### 4.1 Annahmen

| Annahme | Pessimistisch | Realistisch | Optimistisch |
|---|---|---|---|
| Downloads Jahr 1 | ≈ 1 600 (Launch-Spitze 400, dann ≈ 100/Monat) | ≈ 4 200 (700, dann 250 → 410/Monat durch ASO) | ≈ 12 500 (1 800, dann 800 → 1 200/Monat, Creator-Kooperationen greifen) |
| Conversion Download → zahlend (innerhalb 30 Tagen) | 1,5 % | 2,5 % | 4,5 % |
| Anteil Jahresabo | 60 % | 65 % | 70 % |
| Churn Monatsabo / Monat | 18 % | 13 % | 10 % |
| Erstattungen/Kündigung im Test (Jahresabo) | 8 % | 8 % | 8 % |
| KI je zahlendem Nutzer/Monat | 0,80 € | 0,60 € | 0,55 € |
| Fixkosten/Monat | 190 € | 190 € | 300 € |
| Startkosten | 900 € | 900 € | 3 500 € |

Einordnung: Die Conversion-Spanne 1,5–4,5 % entspricht dem in der Aufgabe gesetzten Rahmen (2–5 % Freemium →
Paid), mit einem bewusst schwächeren unteren Ende, weil eine neue App ohne Bewertungen und Marke schlechter
konvertiert. Jahresabos verlängern sich innerhalb der 12 Monate nicht – der Churn-Test kommt erst in Jahr 2.

Rechenweise: **Zahlungsfluss** (Jahresabo wird bei Abschluss voll vereinnahmt). Das schmeichelt Jahr 1; der
„MRR-Äquivalent“-Wert zeigt den laufenden Wert.

### 4.2 Ergebnisse (gerundet)

**Pessimistisch**

| Monat | Downloads | zahlend | Einnahmen | Kosten | Ergebnis | kumuliert (inkl. Start) |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 400 | 6 | 132 | 204 | −72 | −972 |
| 3 | 120 | 9 | 53 | 209 | −156 | −1 275 |
| 6 | 110 | 12 | 52 | 212 | −160 | −1 751 |
| 9 | 100 | 14 | 49 | 214 | −165 | −2 244 |
| 12 | 100 | 17 | 49 | 216 | −167 | **−2 743** |

Jahr 1: Einnahmen ≈ 700 €, Kosten ≈ 2 540 € + 900 € Start → **Verlust ≈ 2 740 €**. **Kein Break-even.**
Handlungsregel: Wenn nach 6 Monaten < 20 zahlende Nutzer, Kosten auf Minimum (Supabase/Workers lassen sich auf
≈ 30 €/Monat drücken) und Produkt/Positionierung neu bewerten.

**Realistisch**

| Monat | Downloads | zahlend | Einnahmen | Kosten | Ergebnis | kumuliert (inkl. Start) |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 700 | 17 | 409 | 213 | 196 | −704 |
| 3 | 250 | 28 | 185 | 224 | −38 | −756 |
| 6 | 290 | 43 | 225 | 236 | −12 | −828 |
| 7 | 310 | 49 | 242 | 241 | 0 | −827 |
| 9 | 350 | 61 | 276 | 252 | 24 | −791 |
| 12 | 410 | 82 | 329 | 270 | 60 | **−647** |

Jahr 1: Einnahmen ≈ 3 140 €, Kosten ≈ 2 880 € + 900 € Start → **≈ −650 €**. **Operativer Break-even (Monat
ausgeglichen): Monat 7.** Kumulierter Break-even inkl. Startkosten: voraussichtlich Monat 16–18, sofern das Wachstum
anhält und Jahresabos zu ≥ 35 % verlängern. Stand Monat 12: ≈ 82 zahlende Nutzer, MRR-Äquivalent ≈ 300 €.

**Optimistisch**

| Monat | Downloads | zahlend | Einnahmen | Kosten | Ergebnis | kumuliert (inkl. Start) |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 1 800 | 76 | 2 001 | 402 | 1 599 | −1 901 |
| 3 | 800 | 143 | 1 064 | 427 | 638 | −542 |
| 4 | 800 | 173 | 1 102 | 448 | 654 | **+112** |
| 6 | 900 | 237 | 1 282 | 492 | 789 | 1 624 |
| 9 | 1 050 | 344 | 1 552 | 565 | 986 | 4 388 |
| 12 | 1 200 | 464 | 1 822 | 670 | 1 151 | **7 679** |

Jahr 1: Einnahmen ≈ 17 350 €, Kosten ≈ 6 170 € + 3 500 € Start → **Gewinn vor Steuern ≈ 7 680 €**, nach
≈ 38 % Einkommensteuer ≈ 4 800 €. **Kumulierter Break-even: Monat 4.** Stand Monat 12: ≈ 460 zahlende Nutzer,
MRR-Äquivalent ≈ 1 660 €. Ab hier wird der Pro-Tier mit Garmin-Anbindung wirtschaftlich interessant.

### 4.3 Sensitivitäten (was das Ergebnis am stärksten bewegt)

| Stellschraube | Wirkung im realistischen Szenario |
|---|---|
| Conversion 2,5 % → 3,5 % (bessere Paywall/Onboarding) | Jahr 1 von −650 € auf ≈ +400 €; ≈ 115 statt 82 zahlende |
| Downloads +50 % (ASO greift) | ≈ +700 € im Jahr 1 |
| KI-Kosten 0,60 € → 1,50 € (alles auf Flash zum Preis 2027, keine Grenzen) | ≈ −450 € im Jahr 1; bei Vielnutzern deutlich mehr |
| Apple-EU-Provision 15 % → 20 % (falls Zusatzgebühr anfällt) | ≈ −180 € im Jahr 1 |
| Preis 49,99 € → 39,99 € | −20 % Erlös je Abo; nur sinnvoll, wenn Conversion um > 25 % steigt |
| Jahresabo-Verlängerung in Jahr 2: 35 % statt 50 % | entscheidet über Jahr 2 – realistisch für Health & Fitness eher 30–45 % |

---

## 5. Zeitaufwand

### 5.1 Bis zum Launch (einmalig)

| Block | Wochen bei 15–20 h/Woche | Davon kann Claude Code übernehmen |
|---|---:|---|
| Rechtliches, Konten, Marke, Adresse | 2–3 (parallel) | Entwürfe von Checklisten, Texten, DSFA-Gliederung |
| Code-Umbau Phase 1 (Dokument 05, Roadmap) | 10–14 | ≈ 70–80 % der Implementierung; Gründer prüft, testet auf Geräten, entscheidet |
| Store-Einträge, Screenshots, Landingpage | 2 | Texte, Screenshot-Prüfstand (`test/screenshots`), Landingpage-Code |
| Beta (TestFlight/Closed Test) | 3–4 | Fehlerbehebung |
| **Gesamt** | **≈ 4–5 Monate** bis zum ersten Euro | |

### 5.2 Nach dem Launch (wöchentlich, realistisch)

| Tätigkeit | Monat 1–3 | ab Monat 4 (eingeschwungen) |
|---|---:|---:|
| Bugfixes, Crash-Triage, Hotfixes | 4–6 h | 1–2 h |
| Updates/Features (Phase 2) | 4–8 h | 3–5 h |
| Support (E-Mail, Store-Bewertungen beantworten) | 2–3 h | 1 h |
| Marketing (Content planen, Creator-Kontakte, ASO-Tests) | 3–5 h | 2–3 h |
| Betrieb (Kosten, Abhängigkeiten, Store-Richtlinien-Änderungen, Steuer/Belege) | 1 h | 1 h |
| **Summe** | **14–23 h/Woche** | **8–12 h/Woche** |

„Minimaler Wartungsaufwand“ heißt realistisch **≈ 1 Arbeitstag pro Woche** – weniger nur, wenn keine neuen Features
kommen, und dann sinken Rankings und Conversion. Plattform-Pflichtarbeiten (jährliche iOS-/Android-Versionen,
neue Store-Richtlinien, Flutter-Updates, Health-Connect-Änderungen) fallen **immer** an: ≈ 3–5 Tage pro Jahr.

---

## 6. Ehrlicher Realitätscheck

1. **Markt:** Ernährung, Gym und Recovery sind die drei umkämpftesten Health-&-Fitness-Kategorien. Ohne
   Werbebudget entscheiden ASO, Bewertungen und eine klare Nische über Sichtbarkeit.
2. **Breite ist kein Vorteil im Store.** Nutzer kaufen eine Lösung für ein Problem. Die Breite der heutigen App
   ist intern wertvoll (Pro-Tier, Retention), außen muss sie wie **eine** einfache App wirken.
3. **Die teuerste Ressource ist Ihre Zeit**, nicht Server oder KI. Mit Unternehmerlohn gerechnet trägt sich das
   Projekt erst ab ≈ 400 zahlenden Nutzern.
4. **Abhängigkeiten:** Gemini-Preise verdoppeln sich am 01.01.2027; Garmin verlangt ab 1 000 Nutzern Gebühren; WHOOP
   kann Grenzen setzen und kündigen; Apple/Google ändern Provisionen und Richtlinien. Deshalb: Kern ohne
   Drittanbieter-Wearable-APIs, KI mit Grenzen und billigem Standardmodell.
5. **Datenschutzbeauftragter:** Ist eine Datenschutz-Folgenabschätzung Pflicht (wahrscheinlich, Dokument 05),
   muss nach § 38 Abs. 1 S. 2 BDSG ein DSB benannt werden. Extern ≈ 50–150 €/Monat – in den Szenarien **nicht**
   enthalten; Break-even steigt dann um ≈ 20–45 zahlende Nutzer.
6. **Abbruchkriterien vorab festlegen:** z. B. „Nach 9 Monaten < 40 zahlende Nutzer und kein Kanal mit
   CAC < 15 € → Fixkosten minimieren, nur noch Wartung“.

---

## Anhang: Rechenmodell (reproduzierbar)

```python
VAT, FEE = 1.19, 0.85
ANNUAL, MONTHLY = 49.99 / VAT * FEE, 7.99 / VAT * FEE   # 35,71 €/Jahr, 5,71 €/Monat netto
SC = {
  "Pessimistisch": dict(dl=[400,150,120,120,110,110,100,100,100,100,100,100], conv=0.015, share_a=0.60,
                        churn_m=0.18, ai_paid=0.80, ai_free=0.04, fixed=190, capex=900),
  "Realistisch":   dict(dl=[700,300,250,250,270,290,310,330,350,370,390,410], conv=0.025, share_a=0.65,
                        churn_m=0.13, ai_paid=0.60, ai_free=0.03, fixed=190, capex=900),
  "Optimistisch":  dict(dl=[1800,900,800,800,850,900,950,1000,1050,1100,1150,1200], conv=0.045, share_a=0.70,
                        churn_m=0.10, ai_paid=0.55, ai_free=0.03, fixed=300, capex=3500),
}
for name, s in SC.items():
    m_subs = a_subs = free = 0.0
    cum = -s["capex"]
    for month, d in enumerate(s["dl"], 1):
        free = free * 0.80 + d * 0.6                 # aktive Free-Nutzer (einfache Rückhaltekurve)
        new = d * s["conv"]
        new_a = new * s["share_a"] * 0.92            # 8 % Erstattung im Test
        m_subs = m_subs * (1 - s["churn_m"]) + new * (1 - s["share_a"])
        a_subs += new_a
        revenue = new_a * ANNUAL + m_subs * MONTHLY  # Zahlungsfluss
        gross_usd = revenue * VAT / FEE * 1.05
        revenuecat = 0.01 * gross_usd / 1.05 if gross_usd >= 2500 else 0
        cost = s["fixed"] + (m_subs + a_subs) * s["ai_paid"] + free * s["ai_free"] + revenuecat
        cum += revenue - cost
        print(name, month, round(m_subs + a_subs), round(revenue), round(cost), round(cum))
```
