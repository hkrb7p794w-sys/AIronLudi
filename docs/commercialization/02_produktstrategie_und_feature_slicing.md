# 02 – Produktstrategie, Feature-Slicing und Monetarisierung

Stand 19.12.2026. Baut auf dem Inventar in `01_repo_audit_und_ip_check.md` auf. Preise sind Endkundenpreise inkl.
USt; Netto-Rechnung in `04_finanzplan_und_realitaetscheck.md`.

---

## 1. Positionierung für den Massenmarkt

### 1.1 Das Problem in einem Satz

Heute ist die App ein Cockpit für einen Triathleten mit Garmin, WHOOP, Smart-Trainer und Saisonplan. Der
Massenmarkt sind Menschen mit **Apple Watch oder günstiger Garmin/Fitbit/Galaxy Watch**, die 2–4 Mal pro Woche
trainieren, abnehmen oder fitter werden wollen – und **eine** Frage beantwortet haben wollen:

> **„Was soll ich heute essen und wie hart soll ich heute trainieren?“**

### 1.2 Zielgruppen (priorisiert)

| Segment | Größe | Zahlungsbereitschaft | Was sie wollen | Was wir bieten |
|---|---|---|---|---|
| **A: Gym + Ernährung** (25–45, Ziel Abnehmen/Muskelaufbau, Apple Watch/Android-Uhr) | sehr groß | mittel (Yazio/MyFitnessPal-Niveau ≈ 40–80 €/Jahr) | schnell Essen erfassen, wissen wie viel, Fortschritt im Gym | KI-Foto, trainingsabhängige Ziele, Gym-Progression |
| **B: Erholungs-Tracker ohne WHOOP** (Health-Tracker-Nutzer, die Schlaf/HRV verstehen wollen) | groß | niedrig–mittel (Athlytic/Bevel-Niveau ≈ 30–60 €/Jahr) | „Bin ich heute erholt?“ | Tagesampel + Morgenbericht aus Apple Health / Health Connect |
| **C: Ambitionierte Ausdauersportler** (Lauf, Rad, Triathlon, Garmin) | klein | hoch (Runna/TrainingPeaks-Niveau ≈ 100–150 €/Jahr) | Plan zum Wettkampf, Verpflegung, Garmin-Sync | Pro: adaptiver Plan, Fuel Planner, Garmin-Direktanbindung, Indoor-Rad |

Die Vergleichspreise sind Größenordnungen aus öffentlichen Store-Einträgen und nicht tagesaktuell geprüft; vor der
Preisentscheidung erneut abgleichen.

**Strategie:** Mit A + B starten (Masse, Health-APIs kostenlos), C als Pro-Upsell (kleiner, aber zahlungskräftig;
passt zur bestehenden Tiefe). Nicht umgekehrt: Wer mit C startet, baut eine Nischen-App mit teurer Garmin-Abhängigkeit.

### 1.3 Leitprinzipien für die Vereinfachung

1. **Ein Reiter = eine Frage.** Heute (Was jetzt?), Essen (Was esse ich?), Training (Was trainiere ich?),
   Fortschritt (Werde ich besser?), Ich. Der heutige Reiter „Verlauf“ mit 11 Auswertungen wird „Fortschritt“ mit drei
   Karten; alles andere hinter „Mehr Details“.
2. **Progressive Offenlegung.** Fachbegriffe (HRV, RIR, CTL, FTP) nur in Detailansichten, immer mit Ein-Satz-Erklärung.
   Standard-Ansicht spricht in Handlungen: „Heute locker – du hast 5 h geschlafen.“
3. **Null-Konfiguration beim Start.** Onboarding: Ziel (abnehmen / Muskeln / fitter / Wettkampf), Gewicht/Größe,
   Health-Freigabe, fertig. Datenquellen-Vorrang, Dashboard-Anpassung, KI-Anbieter: weg oder tief in „Ich“.
4. **Erklärbare Empfehlungen.** Die deterministischen Regeln („Regeln entscheiden, KI formuliert“) sind ein
   Vertrauensargument – im Marketing nutzen („keine Blackbox“), aber **ohne** medizinische Begriffe.
5. **Deutsch zuerst, Englisch zum Launch in DACH+EU.** EN ist Pflicht für internationale Sichtbarkeit; Prompts und
   UI müssen beide Sprachen sprechen (Aufwand in Dokument 03).

### 1.4 Drei Namensvorschläge mit Tagline

Kriterien: kurz, in DE und EN aussprechbar, kein „Iron“, kein „Coach“ (überlaufen, schwach unterscheidungskräftig),
kein „AI“ (beschreibend, veraltet schnell), keine medizinische Anmutung („Health“, „Sana“, „Med“), Domain und
Store-Name plausibel frei.

| Name | Herleitung | Tagline DE | Tagline EN | Schnellcheck 19.12.2026 |
|---|---|---|---|---|
| **Ludora** | Fortführung von „Ludi“ (lat. *ludus*: Spiel/Übung), weich, international | „Essen, Training, Erholung – an einem Ort, klar erklärt.“ | „Eat, train, recover. One clear plan.“ | Keine App gleichen Namens in der Websuche gefunden (nur „Ludorati“, ein Spiel) |
| **Tagvia** | „Tag“ + „via“ (Weg): der Weg durch den Tag | „Dein Tag. Dein Plan. Jeden Morgen neu.“ | „Your day, planned around you.“ | Keine Treffer in der Websuche |
| **Pulvio** | von „Puls“, dynamisch | „Hör auf deinen Körper – wir übersetzen.“ | „Listen to your body. We translate.“ | Keine App gefunden; ähnliche Marke „PULVO“ (USPTO) existiert → Verwechslungsgefahr prüfen |

**Empfehlung:** *Ludora* (Kontinuität zum bisherigen Namen, keine sichtbare Kollision). **Vor jeder Investition in
Logo/Domain verpflichtend:** Recherche in DPMAregister, EUIPO eSearch/TMview und USPTO in den Nizza-Klassen **9**
(Software), **41** (Training/Coaching), **42** (SaaS), **44** (Ernährungs-/Gesundheitsberatung); Domain-Check
(.app, .de, .com); App-Store- und Play-Suche; danach Unionsmarke anmelden (≈ 850 € für eine Klasse, je weitere 50 €
bzw. 150 €; DPMA ≈ 290 € für drei Klassen). Die Websuche oben ist **keine** Markenrecherche.

### 1.5 Store-Botschaft (Entwurf)

- **Untertitel DE:** „Kalorien, Training & Erholung“ – **EN:** „Calories, workouts & recovery“
- **Drei Screenshot-Aussagen:** (1) „Foto machen – fertig. Kalorien und Makros in Sekunden.“ (2) „Deine Ziele passen
  sich deinem Training an.“ (3) „Jeden Morgen: trainieren oder erholen?“
- **Nicht** werben mit: „WHOOP-Alternative“, „Zwift ohne Abo“, „Garmin-Werte wie Body Battery“, medizinischen
  Wirkversprechen („senkt Verletzungsrisiko“, „verbessert HRV“).

---

## 2. Feature-Slicing (Phasenplan)

Bewertungslogik: **Nutzerwert** (Massenmarkt) × **technisches Risiko** × **laufende API-Kosten** ×
**Rechts-/Freigaberisiko**. Phase 1 nimmt nur, was ohne Fremdfreigabe, mit Apple Health / Health Connect und mit
kalkulierbaren KI-Kosten läuft.

### 2.1 Phase 1 – MVP-Launch (Ziel: stabil, verständlich, freigabefrei)

| Bereich | Enthalten | Bewusst **nicht** enthalten |
|---|---|---|
| Onboarding | Ziel, Körperdaten, Health-Freigabe, Altersbestätigung 18+, KI-Einwilligung (Art. 9 + Apple 5.1.2(i)), Paywall-Vorschau | Saisonmodus, Tracker-Matrix, Wochenplan-Editor im Onboarding |
| Heute | Tagesampel (deterministisch), neue Belastungsskala 0–100, Erholung, Schlaf, „Jetzt dran“, Ernährung heute; KI-Tagesnotiz (Plus) | Drei-Ringe-Layout im WHOOP-Stil, Dashboard-Konfigurator |
| Ernährung | Tagebuch, BLS + Open Food Facts + Barcode, Text/Diktat, **KI-Foto** (Free: Kontingent; Plus: Fair Use), trainingsabhängige Tagesziele mit `GoalRules`, Gewicht mit Prognose, Wasser | Angebote der Woche, Prospekt-Scan, gemeinsam kochen, Vorrat/Kühlschrank-Foto |
| Training | **Gym-Logging mit Live-Einheit**, Übungsbibliothek, Routinen, Progression, Muskel-Heatmap; KI-Gym-Plan (Plus); einfacher Wochenplan mit Einheiten aus Health | Adaptiver Ausdauerplan, Fuel Planner, Indoor-Rad (AIronQuads), Routenplaner, Garmin-Workout-Export |
| Fortschritt | Aktivitäten aus Apple Health / Health Connect + Gym, Wochenbericht, Trends Gewicht/Schlaf/Ruhepuls/HRV | Fitness & Form (CTL/ATL), Laufdynamik, aerobe Entkopplung, Disziplinseiten |
| Ich | Profil, Ziele, Abo verwalten, Datenexport (DSGVO Art. 20), Konto löschen (Apple-Pflicht), Lizenzen, Datenschutz-Einstellungen | Prompt-Bibliothek, Coach-Export/Import, KI-Anbieterwahl, eigener Claude-Key, Diagnose-Rohantworten, Mehrbenutzer |
| Plattform | Widgets (Heute, Gym), Live-Aktivität der Gym-Einheit, Erinnerungen, DE + EN | Kurzbefehl-Engine, Connect-IQ-Felder, SideStore/Android-Download |
| Datenquellen | **Apple Health, Health Connect**, manuelle Eingabe | Garmin (alle Wege), WHOOP, intervals.icu |
| Social | – (kommt in Phase 2, braucht Moderation) | Freunde, Feed, Liga, Squads, Events, geteilte Strecken |

**Warum so schlank:** Jede weggelassene Funktion ist eine Funktion weniger, die Apple prüft, die übersetzt, getestet,
supportet und rechtlich abgesichert werden muss. Der Code bleibt im Repo (hinter Feature-Flags), geht aber nicht live.

Geschätzter Umbauaufwand Phase 1 (Details Dokument 03/05): **10–14 Wochen** bei 15–20 h/Woche Gründerzeit plus
Claude-Code-Sessions.

### 2.2 Phase 2 – Fast-Follow (Monat 1–4 nach Launch, Retention)

| Feature | Warum jetzt | Voraussetzung |
|---|---|---|
| Rezepte & Wochenmenü (KI, `weekly_recipes`, `meal_now`) | starker Wiederkehr-Grund, Plus-Wert | KI-Kontingent je Abo |
| Gamification: Serie mit Joker, Abzeichen, Begleiter (umbenannt), Wochen-Challenges | belegter Retention-Hebel | – |
| Freunde & Liga (privat, nur mit Einladungslink), Mahlzeit teilen | virale Schleife, Referral-Basis | Melde-/Blockierfunktion (Apple 1.2), Moderations-Workflow, AGB-Regeln für Inhalte |
| Coach-Chat (begrenzt) | hohe wahrgenommene Wertigkeit | harte Token-Grenzen, Disclaimer |
| Optionales verschlüsseltes Cloud-Backup / Gerätewechsel | reduziert Support | Supabase Storage, clientseitige Verschlüsselung |
| Schlaf-Coach, Morgenbericht ausführlich, Mobility | Segment B vertiefen | – |
| Weitere Sprachen nur nach Daten (z. B. ES/FR/NL, wenn > 15 % Traffic) | – | l10n-Infrastruktur aus Phase 1 |

### 2.3 Phase 3 – Premium/Pro (ab Monat 4–6, wenn > 300 zahlende Nutzer)

| Feature | Warum Pro | Kosten-/Risikotreiber |
|---|---|---|
| **Garmin-Direktanbindung** (offizielles Developer Program, Starter → Enterprise) | Garmin-Nutzer zahlen für Tiefe; Workouts an die Uhr | ab > 1 000 verbundenen Nutzern Enterprise (1 000 $ Einstieg + Gebühr je aktivem Nutzer), Attributionspflicht, KI-Klausel (Dokument 03) |
| **WHOOP-Anbindung** | kleine, zahlungskräftige Gruppe | WHOOP-Freigabe (Start 10 Nutzer, Stufen bis unbegrenzt), Wartezeiten laut Community oft Monate |
| **Adaptiver Ausdauerplan** (Lauf/Rad/Schwimmen/Triathlon) + **Fuel Planner** | Segment C, Runna-Preisniveau | Haftung bei Überlastung → Disclaimer, `GoalRules`-artige Schutzgrenzen |
| **Indoor-Rad** (FTMS/ERG, Strecken aus eigenem GPX, Workouts, `.zwo`-Import) – **ohne** Zwift-Click-Umgehung und Ironman-Katalog | Nische, aber Alleinstellung „ohne Zwift-Abo“ (nicht so bewerben!) | Bluetooth-Support-Aufwand (Gerätevielfalt!), Kartenkosten |
| Coach-Chat mit höherem Kontingent, Wochenanalyse (`ai_insights`) | KI-intensiv | Tokenkosten |
| Squads/Events, Bestzeiten mit Ghost | Community für Pro | Moderation, Server-Last |
| intervals.icu-/FIT-Export, Connect-IQ-Datenfeld | Power-User | gering |

**Bewusst gestrichen (auch später nicht):** Zwift-Click-Freischalt-Umgehung, inoffizieller Garmin-Login,
Ironman-/Challenge-Rennkatalog, „Angebote der Woche“ per Google-Suche (Kosten 14 $/1 000 Anfragen nach Freikontingent,
Prospekt-Urheberrecht), Saisonmodus mit persönlichem Plan, eigener Claude-Key.

---

## 3. Monetarisierungsmodell

### 3.1 Vergleich

| Modell | Pro | Contra | Passt zu uns? |
|---|---|---|---|
| **Einmalkauf** (z. B. 9,99 €) | einfach, keine Abo-Skepsis | **laufende KI- und Serverkosten pro Nutzer ohne laufende Einnahmen** → jeder aktive Nutzer kostet Jahr für Jahr Geld; kaum Reichweite, weil Paid-Apps im Store schlecht konvertieren; keine Testphase möglich | **Nein** – bei KI-Kosten von ≈ 0,20–1,00 € pro aktivem Nutzer und Monat wirtschaftlich unmöglich |
| **Freemium + Abo (Monat/Jahr)** | Kategorie-Standard (Yazio, Hevy, Athlytic, Bevel, Runna), deckt laufende Kosten, Testphase, Jahresabo bringt Vorkasse und weniger Churn | Paywall muss gut sein; Abo-Müdigkeit; Churn im Monatsabo | **Ja – Empfehlung** |
| **Lifetime** (z. B. 149 €) | Liquidität früh, Fans zahlen gern | KI-Kosten laufen unbegrenzt weiter, Einnahme nur einmal; kannibalisiert Jahresabo | **Nur eingeschränkt**, frühestens nach 6 Monaten Daten, mit hartem KI-Kontingent, limitierter Stückzahl |
| Werbung | Free-Nutzer monetarisieren | Gesundheitsdaten + Werbung = HealthKit-Verbot (Apple 5.1.3), Vertrauensverlust, DSGVO-Einwilligungen | **Nein** |

### 3.2 Empfehlung: Freemium mit zwei Stufen, Jahresabo im Fokus

| | **Free** | **Plus** (Core-Abo, MVP) | **Pro** (ab Phase 3) |
|---|---|---|---|
| Preis DE/EU | 0 € | **7,99 €/Monat** oder **49,99 €/Jahr** (≈ 4,17 €/Monat) | **12,99 €/Monat** oder **89,99 €/Jahr** |
| Preis USD | 0 $ | 7,99 $ / 49,99 $ | 12,99 $ / 89,99 $ |
| Testphase | – | 7 Tage gratis, **nur beim Jahresabo** | 7 Tage gratis (Jahr) |
| Ernährung manuell, Barcode, BLS | ✓ | ✓ | ✓ |
| KI-Foto-Erfassung | 3 pro Woche | Fair Use (max. 15/Tag) | Fair Use (max. 25/Tag) |
| Trainingsabhängige Ziele | Basis (fixes Ziel) | ✓ dynamisch | ✓ |
| Gym-Logging, Bibliothek | ✓ (max. 3 eigene Routinen) | ✓ unbegrenzt, Progression, Heatmap | ✓ |
| KI-Gym-Plan | – | 2 pro Monat | 6 pro Monat |
| Tagesampel | ✓ (nur Ampel) | ✓ + KI-Tagesnotiz, Morgenbericht | ✓ |
| Trends/Fortschritt | 7 Tage | unbegrenzt | unbegrenzt |
| Rezepte/Wochenmenü (Phase 2) | – | 4 pro Monat | 12 pro Monat |
| Coach-Chat (Phase 2) | – | 30 Nachrichten/Monat | 150 Nachrichten/Monat |
| Garmin/WHOOP direkt, Ausdauerplan, Fuel Planner, Indoor-Rad | – | – | ✓ |

**Begründung der Preise:**

- 49,99 €/Jahr liegt zwischen Ernährungs-Apps (Yazio-Niveau) und Recovery-Apps (Athlytic/Bevel-Niveau) und deutlich
  unter WHOOP – plausibel für „Ernährung + Gym + Erholung in einer App“. Der Monatspreis ist bewusst unattraktiv
  (7,99 € × 12 = 95,88 €), damit ≈ 60–70 % das Jahresabo wählen (Vorkasse, geringerer Churn).
- Pro bei 89,99 €/Jahr bleibt unter Runna/TrainingPeaks-Premium und deckt Garmin-Enterprise-Gebühren pro Nutzer ab
  (Annahme bis 1 $/Monat und Nutzer; Garmin veröffentlicht keine Preise – Dokument 03).
- Endpreise auf Store-Preisstufen runden; Apple/Google ziehen USt selbst ab (Dokument 04).

### 3.3 Paywall-Logik

1. **Weiche Paywall im Onboarding** (nach Zielwahl, vor dem Heute-Screen): Nutzen in drei Zeilen, Jahresabo mit
   7-Tage-Test vorausgewählt, deutlich sichtbares „Später“ (Apple 3.1.2, keine Dark Patterns).
2. **Kontext-Paywalls** an Wertmomenten: 4. KI-Foto der Woche, Antippen der KI-Tagesnotiz, Trends > 7 Tage,
   4. eigene Routine, KI-Gym-Plan.
3. **Nie hinter der Paywall:** Datenexport, Konto löschen, manuelles Erfassen, Notfall-Information „keine
   medizinische Beratung“, bereits erfasste Daten (kein Daten-Geiselnehmen beim Abo-Ende).
4. **Abo-Ende:** Plus-Funktionen werden schreibgeschützt (Daten sichtbar, keine neuen KI-Aufrufe).
5. **Technik:** RevenueCat (bis 2 500 $ Monatsumsatz kostenlos, danach 1 %) für Entitlements, Paywall-A/B-Tests und
   Store-Server-Notifications; Entitlement wird **serverseitig** geprüft, bevor der KI-Proxy eine Anfrage annimmt
   (Dokument 03).
6. **Win-back:** Kündigungsumfrage, nach 30 Tagen Rabattangebot (Apple „Win-back offers“, Google „Developer
   determined offers“) – automatisiert, kein manueller Aufwand.

### 3.4 Lifetime-Option (nur unter Bedingungen)

- Frühestens **6 Monate nach Launch**, wenn Jahres-Verlängerungsquote und KI-Kosten pro Nutzer gemessen sind.
- Preis ≥ 2,5 × Jahrespreis (**129–149 €**), nur Plus (nicht Pro), KI weiter mit Fair-Use-Grenze, limitiert
  (z. B. 300 Stück als „Gründer-Edition“), in AGB als „Lebensdauer des Produkts“ definiert.
- Rechenbeispiel: 149 € brutto → ≈ 106 € netto nach USt und 15 % Provision. Bei 0,60 € KI-Kosten/Monat ist das nach
  ≈ 15 Jahren aufgezehrt – ok, **aber** nur, solange die KI-Preise nicht steigen (Gemini 3.6 Flash verdoppelt sich am
  01.01.2027 – siehe Dokument 03). Daher Kontingent zwingend.
