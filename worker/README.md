# coach-ai (Cloudflare Worker)

Reicht KI-Aufgaben der Coach-App an Gemini weiter (mit den Ausweichstufen aus dem Altbestand:
404-Nachfolgemodell, Wiederholung bei 429/5xx, „lite“-Ausweichmodell) und bei Ausfall an Groq.
Die KI-Keys liegen nur hier als Worker-Secrets. Die App meldet sich mit `COACH_APP_TOKEN` an (Haupt-Token) oder mit
einem Gast-Token aus einer Einladung (`src/auth.ts`). Gäste sperrt die Variable `REVOKED_GUESTS` (IDs, durch Komma
getrennt).

| Route | Zweck |
|---|---|
| `GET /v1/health` | Version, konfigurierte Anbieter (ohne Anmeldung, ohne Keys) |
| `POST /v1/invite` | nur Haupt-Token: neues Gast-Token `{id, token}` für einen Einladungslink |
| `POST /v1/ai/generate` | `{ "task": "ping", "input": {…}, "images": [{ "mimeType": "image/jpeg", "data": "<base64>" }] }` |
| `POST /v1/statistics`, `GET /v1/statistics` | freiwillige, anonyme Statistik der Store-Ausgabe: ohne Anmeldung zählen, Summen lesen nur mit dem Konto des Betreibers (`src/statistics.ts`) |
| `POST /v1/reports`, `GET /v1/reports`, `POST /v1/reports/resolve` | nur mit Konto: Inhalte anderer melden; Liste und Entscheidung nur für das Konto des Betreibers (`src/reports.ts`) |
| `GET/PUT/DELETE /v1/routes[/<id>]` | nur mit Konto: geteilte Strecken in AIronQuads, für alle mit Konto sichtbar (`src/shared-routes.ts`) |
| `POST /v1/routing/<route\|height\|surface\|directions\|places\|features>` | ohne Anmeldung: Kartendienste der Store-Ausgabe mit Tagesdeckel; Adressen nur aus der Umgebung (`src/routing.ts`) |
| `GET/PUT/DELETE /v1/game/trophies` | nur mit Konto: Trophäen, sichtbar für Freunde (`src/trophies.ts`) |
| `GET/PUT/DELETE /v1/workouts[/<id>]` | nur mit Konto: Workouts für AIronQuads, sichtbar für Freunde (`src/shared-workouts.ts`) |
| `GET/POST/PUT/DELETE /v1/squads[/<code>…]` | nur mit Konto: Squads und Events in AIronQuads (gemeinsam fahren, Events mit fester Startzeit für alle mit Konto; `src/squads.ts`) |

**Kartendienste ohne Anmeldung:** `/v1/routing/…` verlangt kein Konto, weil es in der Store-Ausgabe freiwillig ist und Routen auch
ohne gehen. Der Schutz hängt deshalb nicht am Konto: Grenze je Anschluss und Minute (`LIMIT_MAPS`), Tagesdeckel je Anschluss (nur
als Hash mit täglich neuem Zufallswert) und für alle zusammen in D1 (ohne D1 aus), feste Liste von Vorgängen, und jede Anfrage
wird aus geprüften Werten neu gebaut. Die Adressen kommen nur aus der Umgebung, Weiterleitungen des Anbieters werden nicht
befolgt. Der Zwischenspeicher kennt nur den Hash der Anfrage, protokolliert werden nur Vorgang und Status.

**Schutz und Aufräumen:** `src/guard.ts` begrenzt Anfragen je Minute (Bindings `LIMIT_ALL`, `LIMIT_LOGIN`, `LIMIT_WRITE`, `LIMIT_MAPS` in
`wrangler.jsonc`; Antwort 429 mit `code: "rate_limited"`) und ergänzt die Sicherheits-Kopfzeilen. `src/owned.ts` führt Buch,
welche KV-Einträge wem gehören, damit sie mit dem Konto verschwinden. `src/maintenance.ts` räumt nachts Abgelaufenes und
Verwaistes weg. Neue Tabelle mit einer Kontospalte: in `ACCOUNT_CLEANUP` und `ACCOUNT_TABLES` eintragen, `guard.test.ts` prüft das.

**Eigener Claude-Key (optional):** Schickt die App zusätzlich `"ownKey": { "provider": "anthropic", "apiKey": "sk-ant-…",
"model": "claude-haiku-5-5" | "claude-sonnet-5-5" | "claude-opus-5-5" }`, läuft die Aufgabe mit genau diesem Key über die
Anthropic Messages API (`src/anthropic.ts`): nur für diese Anfrage, ohne Speichern oder Protokollieren des Keys, ohne
Ausweichen auf die Worker-Anbieter und ohne Tageslimit. Fehler kommen als `{ "error": "…", "code": "claude_…" }`
(422 bleibend, 429 Limit, 502/504 vorübergehend). Der Worker selbst braucht dafür kein Secret.

Die Prompts liegen in `src/tasks.ts`. Eine Prompt-Änderung braucht nur einen Worker-Deploy, keine neue App-Version.

## Entwicklung

```sh
npm ci
npm run lint && npm run typecheck && npm test
npm run format        # Biome formatiert und sortiert Importe
```

Lokal starten (`npm run dev`) braucht eine Datei `.dev.vars` mit `COACH_APP_TOKEN=…` und den KI-Keys.
Sie ist in `.gitignore` und darf nie eingecheckt werden.

## Deploy

Automatisch per `.github/workflows/worker.yml` nach dem Merge auf `main`, oder manuell über
„Actions › Worker › Run workflow“. Voraussetzungen: siehe `docs/einrichtung.md`.
