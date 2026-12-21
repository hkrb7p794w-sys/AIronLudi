# 03 – Technik, Architektur und API-Strategie

Stand 19.12.2026. Fremdbedingungen mit Quelle und Abrufdatum am Ende (Abschnitt 7). Alle Preise in US-Dollar sind
Listenpreise der Anbieter; Umrechnung grob 1 $ ≈ 0,92 €.

---

## 1. Ausgangslage (Ist-Architektur)

```
┌──────────── Flutter-App (je Gerät, je lokalem Benutzer) ────────────┐
│ drift-DB + Einstellungen + Dateien (Gesundheitsdaten, Mahlzeiten)   │
│ flutter_secure_storage: Garmin-Key/-Token, WHOOP-Token, Worker-Token │
│ direkt: Garmin Personal API, Garmin Connect (inoffiziell), WHOOP API,│
│         Apple Health / Health Connect, Open Food Facts, OSM-Kacheln  │
└───────────────┬─────────────────────────────────────────────────────┘
                │ Bearer COACH_APP_TOKEN | Gast-Token g1.… | Sitzung s1.…
┌───────────────▼──────────── Cloudflare Worker „coach-ai“ ────────────┐
│ KI-Weiterleitung (Gemini, Groq, Cerebras, Mistral, GitHub Models,    │
│ Workers AI, eigener Claude-Key), Konten (D1), Social/Liga/Squads,    │
│ WHOOP-Token-Tausch, Karten (ORS, MapTiler), Uhr-Pakete, Wind,        │
│ SideStore-/Android-Verteilung; KV für Nutzung und Ranglisten         │
└──────────────────────────────────────────────────────────────────────┘
```

Stärken: **local-first** (Gesundheitsdaten nie auf dem Server), KI-Keys nur im Worker, getestete Logik in
`coach_core`. Schwächen: Ein-Betreiber-Auth, keine Abo-Prüfung, Gratis-KI, keine RLS (Details
`01_repo_audit_und_ip_check.md`, Abschnitt 3).

---

## 2. Zielarchitektur: Mandantentrennung mit minimalem Wartungsaufwand

### 2.1 Leitentscheidungen

1. **Local-first bleibt.** Mahlzeiten, Gym-Einheiten, Tageswerte aus Health bleiben auf dem Gerät. Der Server kennt
   nur Konto, Abo-Status, Einwilligungen, KI-Kontingente und (ab Phase 2) Social-Daten. Das reduziert
   DSGVO-Art.-9-Umfang, Serverkosten, Datenpannen-Fallhöhe und ist ein Marketingargument.
2. **Managed Services statt eigener Server.** Kein VPS, kein Kubernetes, keine Datenbank-Updates von Hand.
3. **Ein Auth-System, eine Datenbank mit RLS, ein Gateway.** Nicht mehr Anbieter als nötig.
4. **Keine Fremd-Keys im Client.** Gemini, Garmin-Consumer-Secret, WHOOP-Client-Secret, MapTiler, ORS nur serverseitig.

### 2.2 Optionen

| Kriterium | **A: Supabase (Auth + Postgres/RLS) + Cloudflare Worker (Gateway)** | B: Alles Cloudflare (Worker + D1 + eigene Auth) | C: Firebase (Auth + Firestore + Functions) |
|---|---|---|---|
| Apple-/Google-Sign-In | fertig (Supabase Auth, native ID-Token-Flow) | selbst bauen (ID-Token-Prüfung gegen JWKS, Sitzungen) | fertig |
| Mandantentrennung | **Postgres Row-Level Security** – Datenbank erzwingt Trennung | nur Anwendungslogik (D1 hat keine RLS) | Security Rules (gut, aber eigene Sprache) |
| Wiederverwendung Bestand | Worker-Gateway, KI-Logik, Prompts, Tests bleiben | maximal | Worker müsste umziehen oder bleiben → zwei Welten |
| EU-Datenhaltung | Region Frankfurt wählbar, DPA verfügbar | D1-Jurisdiktion EU wählbar, DPA | Region EU wählbar, DPA |
| Kosten am Start | Free → Pro 25 $/Monat (nicht pausierend) + Workers Paid 5 $/Monat | 5 $/Monat | Spark kostenlos, Blaze nutzungsbasiert |
| Wartung | gering | mittel (Auth selbst gepflegt = Sicherheitsrisiko) | gering, aber Vendor-Lock-in, NoSQL-Umbau |
| Lock-in | gering (Postgres-Standard) | mittel | hoch |

**Empfehlung: Option A.** Supabase übernimmt das, was man als Solo-Gründer nicht selbst bauen sollte (Auth, Passwort-
Reset, Token-Rotation, RLS); der vorhandene Cloudflare Worker bleibt als **schlankes API-Gateway** für KI, Garmin,
WHOOP und Karten und prüft das Supabase-JWT. Die selbstgebaute Konto-/Gast-Token-Logik (`worker/src/auth.ts`,
`accounts.ts`) wird abgelöst.

Hinweis zum Free-Plan: Supabase pausiert Free-Projekte nach einer Woche Inaktivität – für Produktion **Pro-Plan**
(25 $/Monat, 100 000 MAU inklusive, danach 0,00325 $/MAU, Ausgabenlimit standardmäßig an).

### 2.3 Zielbild

```
┌──────────────────────────── Flutter-App ────────────────────────────┐
│ local-first: drift (Gesundheitsdaten), secure storage (nur Sitzung)  │
│ supabase_flutter: Sign in with Apple / Google → JWT                  │
│ purchases_flutter (RevenueCat): Kauf, Wiederherstellen               │
│ health: Apple Health / Health Connect (lesen, Gym-Einheiten schreiben)│
└───────┬────────────────────────────┬────────────────────────────────┘
        │ JWT (RLS)                   │ JWT
┌───────▼─────────────┐   ┌──────────▼───────────── Cloudflare Worker ─┐
│ Supabase (EU, FRA)  │   │ prüft JWT (JWKS), liest Entitlement +      │
│ Auth, Postgres+RLS: │◄──┤ Kontingent atomar aus Postgres (service    │
│ profiles, consents, │   │ role, nur serverseitig)                    │
│ entitlements,       │   │ /v1/ai/generate → Gemini (bezahlt)         │
│ ai_usage, social…   │   │ /v1/garmin/* OAuth + Push-Empfang (Pro)    │
│ Edge Function:      │   │ /v1/whoop/*  Token-Tausch (Pro)            │
│ RevenueCat-Webhook  │   │ /v1/maps/*   MapTiler/ORS (Pro)            │
└─────────────────────┘   └────────────────────────────────────────────┘
        ▲ Webhook
┌───────┴──────┐
│  RevenueCat  │◄── App Store Server Notifications / Google RTDN
└──────────────┘
```

### 2.4 Datenbank-Schema mit RLS (Entwurf, Postgres)

Nur Daten, die **wirklich** auf den Server müssen. Keine Gesundheitsrohdaten.

```sql
-- Profil: 1:1 zu auth.users, nur Anzeige- und Steuerdaten
create table public.profiles (
  id            uuid primary key references auth.users(id) on delete cascade,
  display_name  text check (char_length(display_name) <= 40),
  locale        text not null default 'de' check (locale in ('de','en')),
  birth_year    smallint check (birth_year between 1900 and extract(year from now())::int - 18),
  created_at    timestamptz not null default now()
);

-- Einwilligungen (Art. 7 Abs. 1 DSGVO: Nachweis), versioniert, widerrufbar
create table public.consents (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users(id) on delete cascade,
  kind        text not null check (kind in ('health_processing','ai_processing','ai_third_party','analytics','marketing')),
  version     text not null,           -- Version des Einwilligungstextes
  granted     boolean not null,
  created_at  timestamptz not null default now()
);

-- Abo-Status, geschrieben NUR vom RevenueCat-Webhook (service role)
create table public.entitlements (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  tier        text not null default 'free' check (tier in ('free','plus','pro')),
  expires_at  timestamptz,
  store       text check (store in ('app_store','play_store','promo')),
  updated_at  timestamptz not null default now()
);

-- KI-Kontingente je Monat und Aufgabe; Verbrauch atomar per Funktion
create table public.ai_usage (
  user_id     uuid not null references auth.users(id) on delete cascade,
  period      date not null,           -- erster Tag des Monats (UTC)
  task        text not null,
  used        integer not null default 0,
  tokens_in   bigint not null default 0,
  tokens_out  bigint not null default 0,
  primary key (user_id, period, task)
);

alter table public.profiles     enable row level security;
alter table public.consents     enable row level security;
alter table public.entitlements enable row level security;
alter table public.ai_usage     enable row level security;

-- Jede Person sieht und ändert nur sich selbst
create policy "own profile"   on public.profiles     for all    using (id = auth.uid()) with check (id = auth.uid());
create policy "own consents"  on public.consents     for select using (user_id = auth.uid());
create policy "add consent"   on public.consents     for insert with check (user_id = auth.uid());
create policy "read own tier" on public.entitlements for select using (user_id = auth.uid());
create policy "read own usage" on public.ai_usage    for select using (user_id = auth.uid());
-- entitlements/ai_usage: KEINE insert/update-Policy für Clients → nur service role (Webhook, Worker)

-- Atomarer Verbrauch: gibt false zurück, wenn das Kontingent erschöpft ist
create function public.consume_ai(p_user uuid, p_task text, p_limit int)
returns boolean language sql security definer set search_path = public as $$
  insert into ai_usage (user_id, period, task, used)
  values (p_user, date_trunc('month', now())::date, p_task, 1)
  on conflict (user_id, period, task)
  do update set used = ai_usage.used + 1 where ai_usage.used < p_limit
  returning true;
$$;
revoke execute on function public.consume_ai from anon, authenticated;  -- nur Worker (service role)
```

Phase 2 (Social): `friendships`, `posts`, `reactions`, `comments`, `reports`, `blocks` mit Policies der Form
„sichtbar für Autor und bestätigte Freunde“ (`exists (select 1 from friendships f where …)`); `shared_routes` mit
`visibility in ('private','friends')`, Standard `private`. Migration der heutigen D1-Tabellen ist **nicht** nötig: Die
Store-Version startet mit leeren Social-Daten, die Privat-Installation läuft separat weiter.

### 2.5 Ablösung im Code (was Claude Code umsetzen kann)

| Heute | Neu | Aufwand |
|---|---|---|
| `worker/src/auth.ts` (Master-/Gast-Token), `accounts.ts` (Passwörter, Einladungen) | Supabase-JWT-Prüfung im Worker (`jose`, JWKS-Cache), Konten in Supabase | 3–5 Tage |
| `worker/src/usage.ts` (weiche KV-Zähler) | `consume_ai` in Postgres, Grenzen je Tier aus Konfiguration | 2–3 Tage |
| Worker-URL/Token im Onboarding (`account_views.dart`, `settings_screen.dart`) | feste URL per `--dart-define`, Login-Screen mit Apple/Google | 3–4 Tage |
| keine Abo-Logik | `purchases_flutter`, Paywall-Screens, Entitlement-Provider, Webhook | 5–8 Tage |
| `providers.ts` mit 7 Anbietern | 1 Hauptanbieter (Gemini bezahlt) + 1 bezahlter Fallback, Rest entfernen | 1–2 Tage |
| Garmin Personal API + inoffizieller Login | entfernen; Pro: OAuth 2.0 Starter + Push-Empfang | Entfernen 1–2 Tage; Pro-Anbindung 8–12 Tage |
| Feature-Flags fehlen | `FeatureFlags` je Tier/Phase in `coach_core` | 2 Tage |
| nur Deutsch | `flutter_localizations` + ARB (DE/EN), Texte aus `coach_core` als Schlüssel, Prompts mit Sprachparameter | **3–5 Wochen** (über 1 300 `Text`-Literale in `lib/features`, dazu erzeugte Texte in `coach_core` und `worker/src/tasks.ts`) |

---

## 3. Wearable- und Gesundheitsdaten-Strategie

### 3.1 Ist-Integrationen gegen kommerzielle Bedingungen

| Integration im Code | Bedingung (Stand Dez. 2026) | Bewertung |
|---|---|---|
| **Garmin Personal API** (`lib/services/garmin/garmin_client.dart`, Key aus Garmin Connect, Bearer-Tausch) | „Personal“-Stufe: kostenlos, für Einzelpersonen und **ihre eigenen** Daten, nur Lesen; nicht für Anwendungen mit mehreren Endnutzern | **Nicht kommerziell nutzbar.** Jeder Nutzer müsste selbst einen Key erzeugen und eintippen – unzumutbar und gegen den Zweck der Stufe |
| **Garmin Connect inoffiziell** (`garmin_connect_session.dart`, Login mit E-Mail/Passwort, MFA, Cookie-/Token-Erneuerung, Kennung der Garmin-App, Zufallspausen gegen Cloudflare-429) | verstößt gegen Garmins Nutzungsbedingungen; jederzeit blockierbar | **Ausschlussgrund.** Entfernen |
| **Garmin Workouts an die Uhr / FIT-Upload** (über den inoffiziellen Zugang) | offiziell nur über Training-/Courses-API (ab Starter) | im Pro-Tier neu über offizielle API |
| **WHOOP API v2** (`lib/services/whoop/whoop_service.dart`, `worker/src/whoop.ts`, OAuth mit Secret im Worker) | technisch sauber (offizielle API, Secret serverseitig). Bedingungen: neue Apps starten mit **10 Mitgliedern** (Sandbox), Stufen 100 → 1 000 → 5 000 → unbegrenzt, nächste Stufe erst bei 50 % Auslastung; Freigabe über Dashboard mit Datenschutzerklärung; **KI-/ML-Training mit WHOOP-Daten verboten**; keine dauerhaften Kopien/Datenbanken; keine Nutzung „um mit WHOOP zu konkurrieren“; Markennutzung nur mit Erlaubnis; derzeit kostenlos, Gebühren angekündigt möglich | **Pro-Feature mit Vorbehalt.** Community berichtet über monatelange Freigabezeiten. Unsere WHOOP-ähnliche Strain-/Recovery-Darstellung kann als „Konkurrenz“ ausgelegt werden → Darstellung eigenständig machen (Dokument 01, M5) |
| **Apple Health** (`health`-Paket, lesen + Gym-Einheiten schreiben) | kostenlos; App Review 5.1.3: keine Werbung/Data-Mining mit Health-Daten, Datenschutzerklärung Pflicht, keine Health-Daten in iCloud; 5.1.2(i): Weitergabe an Dritt-KI nur mit Offenlegung und Zustimmung | **Primärer Datenpfad iOS** |
| **Health Connect** (Android) | kostenlos; Google verlangt Deklaration der Health-Berechtigungen in der Play Console und eine Datenschutzerklärung; Prüfung kann dauern | **Primärer Datenpfad Android** |
| **intervals.icu** (Personal API Key) | persönlicher Schlüssel | Pro, optional, Nutzer gibt eigenen Key ein (vertretbar, da Daten des Nutzers zu seinem Konto) |

### 3.2 Garmin offiziell: Starter vs. Enterprise

Garmin hat das Connect Developer Program am **21.10.2026** neu geöffnet (laut DC Rainmaker und Fachblogs; Garmin
selbst veröffentlicht keine Preise):

| | Personal | **Starter/Startup** | Enterprise |
|---|---|---|---|
| Zweck | eigene Daten | Organisationen, **bis ca. 1 000 Nutzer** | > 1 000 Nutzer |
| Kosten | 0 | 0 | **1 000 $ Einstieg** (verrechnet), danach Gebühr **je aktivem Nutzer/Monat** – individuell, nicht veröffentlicht; Abrechnung ab 01.04.2027 |
| APIs | Lesen (JSON, FIT) | Activity, Health, Courses, Training, Women's Health; **nur Push** | + Golf, Ping/Pull |
| **Historische Daten** | – | **keine** (Daten erst ab Verbindung) | Backfill ≥ 1 Monat |
| Support | – | – | ja |

Kommerziell relevante Folgen:

1. **Kein Backfill im Starter:** Ein neuer Nutzer sieht am ersten Tag leere Trends. Unsere Tagesampel braucht
   ≈ 7–14 Tage Basiswerte (Ruhepuls, HRV, Schlaf). Lösung: Historie zusätzlich aus Apple Health / Health Connect lesen
   (Garmin Connect schreibt einen Teil seiner Daten dorthin; Umfang je Plattform vor Launch testen) und das
   Onboarding ehrlich formulieren („In 7 Tagen kennt die App deinen Normalwert“).
2. **Nur Push:** Garmin schickt Daten an **unseren Server**. Damit verarbeiten wir Gesundheitsdaten serverseitig
   (Art. 9, AVV, TOMs). Architektur: Worker nimmt Push an, legt verschlüsselt in einer Warteschlange je Nutzer ab
   (max. 7 Tage, Cloudflare Queue/R2 oder Postgres), App holt ab und löscht. Kein dauerhafter Server-Speicher.
3. **Attribution:** Garmins API Brand Guidelines verlangen Garmin-Nennung überall, wo Garmin-Daten angezeigt werden.
4. **KI-Klausel (Risiko!):** In den Kommentaren zur Programmankündigung wird eine Entwicklerklausel zitiert, die
   verbietet, aus Garmin-Gerätedaten „ein KI-Modell, KI-System oder eine KI-generierte Wissensbasis zu erstellen oder
   zu pflegen“. Ob das **Inferenz** (Garmin-Werte im Prompt für eine Tagesnotiz) erfasst, ist unklar. **Vor dem
   Pro-Launch schriftlich bei Garmin klären.** Bis dahin: Garmin-Werte nur in die deterministische Tagesampel, nicht
   in KI-Prompts.
5. **Kostenrisiko ab 1 000 Nutzern:** Unbekannte Gebühr je aktivem Nutzer. Planungsannahme 0,50–1,00 $/Monat → daher
   nur im Pro-Tier (89,99 €/Jahr).

### 3.3 Apple Health und Health Connect als Primärbrücke

**Warum das für ≈ 80–90 % der Zielgruppe reicht:**

- Apple Watch, Oura, Fitbit (Android), Samsung, Polar, Withings, Coros und auch Garmin schreiben Kernwerte (Schritte,
  Puls, Ruhepuls, Schlaf, Workouts; HRV je nach Gerät) in Apple Health bzw. Health Connect. Segment A und B
  brauchen keine Garmin-Spezialwerte.
- **0 € API-Kosten, keine Freigabewartezeit, Daten bleiben auf dem Gerät** (keine Server-Verarbeitung von
  Wearable-Daten → weniger DSGVO-Aufwand).
- Historie ist sofort da (kein Backfill-Problem).
- Ein Integrationspfad je Plattform statt fünf Hersteller-APIs → weniger Wartung.

**Grenzen (ehrlich):** Keine Garmin-eigenen Werte (Body Battery, Training Readiness, Trainingsstatus), keine
WHOOP-Recovery, HRV auf Android oft lückenhaft, keine Workouts an die Uhr senden, Health Connect-Daten je Hersteller
unterschiedlich vollständig. Genau diese Lücken sind der **Pro-Upsell**.

**Fazit:** MVP nur mit Health/Health Connect. Garmin (Starter) und WHOOP im Pro-Tier, sobald > 300 zahlende Nutzer
und Garmins KI-Klausel geklärt ist.

---

## 4. KI-Strategie: Kosten, Schutz, Recht

### 4.1 Aktuelle Preise (Gemini Developer API, bezahlt, je 1 Mio. Tokens)

| Modell | Eingabe | Ausgabe | Batch (−50 %) | Bemerkung |
|---|---|---|---|---|
| Gemini 3.6 / 3.8 Flash (heute im Worker: `gemini-3.6-flash`) | 0,75 $ (**ab 01.01.2027: 1,50 $**) | 3,75 $ (**ab 01.01.2027: 7,50 $**) | 0,375 / 1,875 $ | Preis verdoppelt sich in 13 Tagen |
| Gemini 3.5 Flash-Lite | 0,30 $ | 2,50 $ | 0,15 / 1,25 $ | |
| Gemini 3.1 Flash-Lite | 0,25 $ | 1,50 $ | 0,125 / 0,75 $ | gutes Preis-Leistungs-Verhältnis |
| Gemini 2.5 Flash-Lite | 0,10 $ | 0,40 $ | 0,05 / 0,20 $ | billigste Stufe, für Texte |
| Google-Suche (Grounding) | 5 000 Anfragen/Monat frei (Gemini 3+), danach **14 $ / 1 000** | | | „Angebote der Woche“ deshalb gestrichen |

Wichtig aus den Gemini-Zusatzbedingungen: **Für Nutzer im EWR, in der Schweiz und im UK dürfen nur „Paid Services“
genutzt werden**; im Gratis-Kontingent werden Eingaben zur Produktverbesserung genutzt und von Menschen gelesen;
Nutzer der API müssen **18+** sein; keine medizinische Beratung. Der heutige Gratis-Betrieb ist für das Produkt
also ausgeschlossen. Alternative mit stärkerer EU-Zusage: **Vertex AI** mit EU-Datenresidenz (gleiche Modelle,
Google-Cloud-DPA) – vor Launch Preis und Region vergleichen.

### 4.2 Kosten pro aktivem Nutzer und Monat

Annahmen je Aufruf (Tokens inkl. System-Prompt; ein Foto ≈ 1 100 Tokens). Die Mengen sind Schätzungen für einen
**typischen zahlenden Nutzer**; „Vielnutzer“ = Kontingent voll ausgeschöpft.

| Aufgabe (`worker/src/tasks.ts`) | Aufrufe/Monat | Eingabe | Ausgabe |
|---|---|---|---|
| `daily_note` | 30 | 2 000 | 300 |
| `meal_analyze`/`meal_amend` (Foto) | 60 | 2 500 | 600 |
| `coach_chat` (Phase 2) | 20 | 4 000 | 600 |
| `ai_insights` (Wochenanalyse) | 4 | 6 000 | 1 500 |
| `gym_plan`, `weekly_recipes` | 4 | 2 000 | 3 000 |
| **Summe** | 118 | **≈ 322 000** | **≈ 75 000** |

| Modellwahl | typischer Nutzer | Vielnutzer (≈ 3×) |
|---|---|---|
| alles Gemini 3.6 Flash, Preis bis 31.12.2026 | 0,52 $ | 1,57 $ |
| alles Gemini 3.6 Flash, **Preis ab 2027** | **1,05 $** | **3,14 $** |
| **Empfohlen: Fotos mit 3.1 Flash-Lite, Texte mit 2.5 Flash-Lite** | **≈ 0,13 $** | ≈ 0,40 $ |
| Fotos mit 3.6 Flash (2027), Texte mit 2.5 Flash-Lite | ≈ 0,54 $ | ≈ 1,61 $ |

Rechenweg Empfehlung: Fotos 60 × (2 500 × 0,25 $ + 600 × 1,50 $)/10⁶ = 0,092 $; Rest 262 000 Tokens Eingabe ×
0,10 $ + 39 000 Tokens Ausgabe × 0,40 $ je Mio. = 0,042 $ → ≈ 0,13 $.

**Planungswert im Finanzplan:** 0,60 € pro zahlendem Nutzer und Monat (Puffer für Qualitäts-Upgrades auf Flash bei
Fotos, Preissteigerungen, Wiederholungen bei JSON-Fehlern), 0,03 € pro aktivem Free-Nutzer (3 Fotos/Woche,
Flash-Lite). Gegenüber ≈ 3,94 € Nettoerlös je zahlendem Nutzer und Monat ist KI damit beherrschbar – **wenn** die
Schutzmechanismen greifen. Ohne Grenzen kann ein einzelner Missbrauchsfall (Skript gegen den Endpunkt) dreistellige
Beträge pro Tag kosten.

### 4.3 Schutzmechanismen (Pflicht vor Launch)

1. **Harte Kontingente je Tier und Aufgabe** (Tabelle in Dokument 02, `consume_ai` atomar in Postgres). Der Worker
   ruft das Modell erst nach erfolgreichem Verbrauch auf; bei Fehler des Modells wird der Verbrauch zurückgebucht.
2. **Rate-Limit je Nutzer** (z. B. max. 10 Anfragen/Minute) und **je IP** für unangemeldete Endpunkte (Cloudflare Rate
   Limiting Rules bzw. Durable Object).
3. **Globaler Tages-Budgetdeckel** im Worker (Summe geschätzter Kosten aus `usageMetadata`; bei Überschreiten nur
   noch Plus/Pro bedienen, Free pausiert) plus **Budget-Alarm** in Google Cloud. Achtung: Google-Budgets alarmieren
   nur, sie deckeln nicht – der Deckel muss im eigenen Code sitzen.
4. **`maxOutputTokens` senken:** heute `meal_analyze` 12 000, `meal_amend` 6 000 (`worker/src/tasks.ts`). Ein
   Ausreißer kostet mit 3.6 Flash (2027) bis zu 0,09 $ je Aufruf. Ziel: 2 000–3 000, mehrere Mahlzeiten in einer
   Eingabe als getrennte Aufrufe.
5. **Caching:** Tagesnotiz einmal je Tag und Eingabe-Hash (Wiederholung aus Cache, Worker KV); Barcode/BLS vor der KI
   (kein KI-Aufruf, wenn der Barcode bekannt ist); identische Fotos per Hash; Gemini **implizites Prompt-Caching**
   nutzen, indem feste System-Prompts vorne stehen; Wochenanalyse per **Batch-API** (−50 %, Antwort binnen 24 h ist
   ausreichend).
6. **Modell-Routing nach Wert:** Flash-Lite als Standard, größeres Modell nur für Fotos mit niedriger Konfidenz (zweiter
   Versuch) und nur für Plus/Pro.
7. **Bildgröße clientseitig begrenzen** (z. B. 1 024 px lange Kante, JPEG 80 %) – spart Upload und Tokens.
8. **Kill-Switch je Aufgabe** über eine Worker-Variable (ohne App-Update abschaltbar).
9. **Kein Fallback auf Gratis-Anbieter.** Fallback nur auf einen zweiten **bezahlten** Anbieter mit EU-tauglichem DPA
   (z. B. Mistral bezahlt, Sitz in Frankreich), sonst sauberer Fehler „KI gerade nicht verfügbar“.

### 4.4 Datenschutz in der KI-Pipeline

- Datenschutzmodus „reduziert“ (Einordnungen statt Rohwerte) wird **verpflichtend**, Rohdatenmodus entfällt.
- Pseudonymisierung: Der Worker schickt keine Nutzer-ID, keinen Namen, kein Geburtsdatum (nur Altersgruppe) an Google.
- Einwilligung vor dem ersten KI-Aufruf (Art. 9 Abs. 2 lit. a DSGVO + Apple 5.1.2(i)), gespeichert in `consents`.
- Kein Logging von Prompts/Antworten im Worker; nur Aufgabe, Tokenzahl, Dauer, Fehlercode.

---

## 5. Plattformwahl: iOS oder Android zuerst?

| Kriterium | Apple App Store | Google Play |
|---|---|---|
| Gebühr | 99 $/Jahr | 25 $ einmalig |
| Provision | 15 % im Small Business Program (< 1 Mio. $/Jahr); in der EU seit 01.10.2026 neue Struktur (26 % Standard, **15 % für Small-Business-Teilnehmer**, Abos nach dem 1. Jahr 15 %) – Zusatz „Core Technology Commission“ für App-Store-Apps vor Launch in den EU-Bedingungen prüfen | 15 % auf die erste 1 Mio. $/Jahr und auf alle Abos |
| Zahlungsbereitschaft | deutlich höher (in DACH erzielen iOS-Nutzer den Großteil der Abo-Umsätze in Health & Fitness) | geringer, mehr Free-Nutzer |
| Gesundheitsdaten | HealthKit ausgereift, Apple Watch = Kern von Segment B | Health Connect jünger, Datenqualität je Hersteller schwankend |
| Review | streng (5.1.1–5.1.3, 3.1.2 Abos, 1.4.1 Gesundheit), meist 24–48 h | automatisiert, Health-Connect-Deklaration, **neue private Einzelkonten: geschlossener Test mit mind. 12 Testern über 14 Tage** vor der Produktion |
| Konto | Einzelunternehmer melden sich als **Individual** an (Organisation erfordert juristische Person); Händlerstatus nach EU-DSA → **Anschrift und Telefon werden im Store öffentlich angezeigt** | Organisationskonto mit **D-U-N-S-Nummer** auch für Einzelunternehmer möglich → **keine 12-Tester-Pflicht**; Adresse wird bei Monetarisierung ebenfalls angezeigt |
| Technik | Kein Mac vorhanden: Builds laufen schon in GitHub Actions (`ios-build.yml`); für den Store zusätzlich Signierung mit Distribution-Zertifikat und Upload per App-Store-Connect-API (fastlane) in CI – machbar, aber Fehlersuche ohne Mac ist mühsam | Build unter Windows/CI problemlos; Gerätevielfalt → mehr Bluetooth-/Health-Connect-Fehler |

**Empfehlung: iOS zuerst, Android 4–8 Wochen später – aber das Google-Konto sofort anlegen.**

1. iOS bringt in DACH den Großteil des Abo-Umsatzes, HealthKit ist die bessere Primärbrücke, und die Kernzielgruppe
   B (Apple Watch) sitzt dort.
2. Das Google-Konto **gleich als Organisationskonto mit D-U-N-S** beantragen (D-U-N-S kostenlos, Vergabe dauert bis zu
   ca. 30 Tage) – das spart den 14-Tage-Test mit 12 Testern. Falls doch privates Konto: den geschlossenen Test
   **parallel** zur iOS-Beta starten (Freunde, Lauftreff, Gym), damit Android ohne Wartezeit nachziehen kann.
3. Ohne Mac: Für den „Soliden Start“ einen gebrauchten Mac mini (≈ 400–500 €) einplanen – nicht für Builds, sondern
   für Xcode-Fehlersuche, Simulator-Screenshots und Notfälle bei der Signierung.

---

## 6. Betrieb mit minimalem Aufwand

| Thema | Lösung | Aufwand/Woche |
|---|---|---|
| Fehler | Sentry (EU-Region, Free-Plan) oder Firebase Crashlytics – nur mit Einwilligung, keine Gesundheitsdaten in Breadcrumbs | 30 min Triage |
| Uptime | Cloudflare Health Checks/Better Stack Free auf `/v1/health` | 0 |
| Kosten | Tages-Report aus `ai_usage` per Cron-Worker an eigene E-Mail | 5 min |
| Support | FAQ in der App, Kontaktformular mit Kategorie → E-Mail; Antwortvorlagen; KI-Entwürfe für Antworten | 1–2 h |
| Releases | CI baut und lädt hoch (fastlane), Release Notes aus Conventional Commits | 1 h pro Release |
| Abhängigkeiten | Renovate/Dependabot, monatlich bündeln | 30 min |

---

## 7. Quellen (abgerufen 19.12.2026)

- Garmin-Programm neu, Stufen und Preise: [DC Rainmaker, 21.10.2026](https://www.dcrainmaker.com/2026/10/garmin-connect-api-revamps-connect-developer.html),
  [aifitnessapi.com – Garmin API Pricing](https://aifitnessapi.com/pricing/garmin-api-pricing),
  [Stridee – Garmin tiers](https://stridee.com/blog/garmin-connect-developer-program-tiers) (Wettbewerber, nicht neutral)
- WHOOP: [API Terms of Use (gültig ab 06.10.2026)](https://developer.whoop.com/api-terms-of-use/),
  [Terra – WHOOP limits 2026](https://tryterra.co/blog/whoop-api-data-access-permissions-limitations-2026),
  [WHOOP-Community: 10-Nutzer-Grenze ohne Antwort](https://www.community.whoop.com/t/no-response-on-api-app-approval-to-raise-the-10-user-limit/15246?page=2)
- Gemini: [Preise](https://aistudio.google.com/docs/pricing),
  [Gemini API Additional Terms (EWR nur Paid Services, 18+)](https://ai.google.dev/gemini-api/terms-archive/terms_11_20_25?authuser=0)
- Supabase: [Preise](https://supabase.com/pricing.md); RevenueCat: [Preise](https://www.revenuecat.com/pricing.md)
- Apple EU-Gebühren ab 01.10.2026: [MacRumors, 18.08.2026](https://macrumors.com/2026/08/18/eu-app-store-fee-change);
  Apple 5.1.2(i) Dritt-KI: [Apple Developer News, Nov. 2025](https://developer.apple.com/news/?id=ey6d8onl),
  [TechCrunch](https://techcrunch.com/2025/11/13/apples-new-app-review-guidelines-clamp-down-on-apps-sharing-personal-data-with-third-party-ai)
- Google Play Testpflicht: [Play Console Hilfe](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en)
