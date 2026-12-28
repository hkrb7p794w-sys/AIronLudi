# Einrichtung: KI-Worker, Garmin und WHOOP (Betreiber:in)

Einmalig für die Person, die den Worker betreibt (du). Alle anderen brauchen nur Links von dir
(siehe [`anleitung.md`](anleitung.md)). Keys und Tokens **nie** in Chats, Issues oder Dateien im Repo kopieren –
nur in die genannten Felder. Der Worker liegt seit dem 16.11.2026 in **diesem Repo** (`worker/`); das Repo
Coach-App wird dafür nicht mehr verwendet.

## 1. Umzug des Workers von Coach-App (einmalig, falls er dort schon lief)

Der Worker heißt weiter `coach-ai` und behält Adresse, Daten (Konten, Ranglisten, KV) und Secrets bei Cloudflare.
Neu ist nur, von wo er bereitgestellt wird.

1. **Secrets kopieren:** Alle Secrets aus *Coach-App › Settings › Secrets and variables › Actions* auch in
   *AIronLudi › Settings › Secrets and variables › Actions* anlegen (GitHub zeigt Secret-Werte nicht an – die Werte
   aus deinen Notizen bzw. neu erzeugen, siehe Abschnitt 3):
   `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`, `COACH_APP_TOKEN`, die KI-Keys (`GEMINI_API_KEY`,
   `GROQ_API_KEY`, `CEREBRAS_API_KEY`, `MISTRAL_API_KEY`, `GH_MODELS_TOKEN`) und ggf. `WHOOP_CLIENT_ID`,
   `WHOOP_CLIENT_SECRET`. **`COACH_APP_TOKEN` muss derselbe Wert sein**, sonst passen App-Token, Gastzugänge und die
   Links der SideStore-Quelle nicht mehr.
2. **Doppelte Bereitstellung verhindern:** In Cloudflare unter *Workers & Pages* prüfen, ob ein Worker mit
   Git-Anbindung an Coach-App existiert („Workers Builds“, Check „Workers Builds: ironludi“ in den Coach-App-PRs).
   Falls ja: dort *Settings › Build* die Git-Verbindung trennen. In Coach-App den Ordner `worker/` nicht mehr
   ändern – sonst stellt dessen Workflow `worker.yml` die alte Fassung bereit.
3. **Bereitstellen aus AIronLudi:** *Actions › Worker › Run workflow* (Branch `main`). Danach meldet die
   Zusammenfassung des Laufs die Adresse und den Health-Check.

## 2. KI-Keys

Alle optional – der Worker nutzt, was eingerichtet ist. Mindestens einer ist nötig.

| Anbieter | Wofür | Key holen |
|---|---|---|
| **Gemini** (Google) | Fotos, Gespräche, Auswertungen, Angebote der Woche (Google-Suche, im kostenlosen Kontingent mit Gemini 2.5) | <https://aistudio.google.com> › Get API key › Create API key |
| **Cerebras** | Pläne und Rezepte (lange Antworten) | <https://cloud.cerebras.ai> › API Keys › Generate (verlangt Kreditkarte) |
| **Groq** | kurze Hinweise, Ausweichstufe | <https://console.groq.com/keys> › Create API Key |
| **Mistral** | zweites Bildmodell, sehr gutes Deutsch | <https://console.mistral.ai> › Plan „Experiment“ › API Keys |
| **GitHub Models** (GPT-4.1) | auch Fotos, knappe Tageslimits | GitHub › Settings › Developer settings › Fine-grained token, nur „Models: Read-only“ |
| Workers AI | ohne Key, über Cloudflare | – |

Datenschutz: Im kostenlosen Gemini- und Mistral-Kontingent dürfen die Anbieter Eingaben auswerten. Die App schickt
deshalb standardmäßig nur Einordnungen („HRV ausgeglichen“), keine Rohwerte; „Datenschutz zuerst“ in der App
schließt beide aus.

## 3. Cloudflare und App-Token (nur bei Neueinrichtung)

1. Konto: <https://dash.cloudflare.com/sign-up>, unter *Workers & Pages* eine `workers.dev`-Subdomain wählen.
2. **Account ID** kopieren (*Workers & Pages* › Account details).
3. **API-Token:** Profil › API Tokens › Create Token › Vorlage **Edit Cloudflare Workers** › nur dein Konto ›
   Create Token.
4. **App-Token** (langes Zufallspasswort für die App), am PC in PowerShell:

   ```powershell
   $b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); ([BitConverter]::ToString($b) -replace '-','').ToLower()
   ```

## 4. GitHub-Secrets (AIronLudi)

*Settings › Secrets and variables › Actions › New repository secret*:

| Name | Wert |
|---|---|
| `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID` | aus Abschnitt 3 – auch für SideStore-Quelle und Android-Download |
| `COACH_APP_TOKEN` | App-Token |
| `GEMINI_API_KEY`, `GROQ_API_KEY`, `CEREBRAS_API_KEY`, `MISTRAL_API_KEY`, `GH_MODELS_TOKEN` | KI-Keys (Abschnitt 2) |
| `WHOOP_CLIENT_ID`, `WHOOP_CLIENT_SECRET` | optional, Abschnitt 6 |
| `OPERATOR_EMAIL`, `OPERATOR_NAME`, `OPERATOR_ADDRESS`, `OPERATOR_EXTRA` | nur für den Verkauf: Kontakt für den Wetterdienst und die öffentlichen Seiten (Abschnitt 10) |
| `ORS_API_KEY`, `MAPTILER_API_KEY` | optional, Kartendienste für den Routenplaner (Abschnitt 8) |
| `RELEASES_TOKEN`, `RELEASES_READ_TOKEN` | Android-Download über das private Repo (Abschnitt unten) |
| `ANDROID_KEYSTORE_B64`, `ANDROID_KEYSTORE_PASSWORD` | Signaturschlüssel der Android-App (Keystore vom 16.11.2026, Alias `aironludi`). **Nicht mehr wechseln:** Jede spätere Version muss mit genau diesem Schlüssel signiert sein, sonst lässt sie sich nicht als Update installieren. Datei und Passwort sicher aufbewahren |

Danach *Actions › Worker › Run workflow*. Fehlt ein Secret, endet der Lauf grün mit „Deploy übersprungen – fehlende
Secrets: …“.

### Android-Download über ein privates Repo

Die Android-APK (für alle Prozessortypen, über 100 MB) ist zu groß für Workers KV (höchstens 25 MiB je Datei). Sie
liegt deshalb als Release in einem **privaten** Repo; die Download-Seite des Workers holt sie von dort und reicht
sie durch. Für die Leute ändert sich nichts (gleicher Link, keine GitHub-Anmeldung). Die iPhone-IPA (rund 16 MB)
bleibt in KV.

1. Neues **privates** Repo `aironludi-releases` anlegen. Ist es leer, legt der Android-Workflow beim ersten Mal
   selbst eine README an (Releases brauchen mindestens einen Commit). Anderer Name: Repo-Variable
   `RELEASES_REPO` = `<owner>/<name>` setzen.
2. Zwei Fine-grained Tokens (*GitHub › Settings › Developer settings › Fine-grained tokens › Generate new token*),
   beide mit *Repository access: Only select repositories* › nur `aironludi-releases`:
   - `RELEASES_TOKEN`: *Permissions › Contents: Read and write* → als Secret in **AIronLudi** (lädt hoch).
   - `RELEASES_READ_TOKEN`: *Permissions › Contents: Read-only* → als Secret in **AIronLudi** (der Worker-Lauf
     überträgt es an den Worker).
3. *Actions › Worker › Run workflow*, danach beim nächsten Android-Build auf `main` (mit `DEPLOY_ANDROID=true`)
   landet die APK im privaten Repo. Es bleiben die letzten drei Versionen.

## 5. App mit dem Worker verbinden (dein Gerät)

1. AIronLudi › **Ich › Technik › KI-Worker**: Adresse (`https://coach-ai.<subdomain>.workers.dev`, steht in
   der Zusammenfassung des Worker-Laufs) und App-Token eintragen.
2. **Speichern und testen** – darunter erscheint ein Gruß der KI mit Anbieter und Modell. Ab dann gibt es dort auch
   „SideStore-Quelle teilen“ und „Android-Link erstellen“ für andere.

Andere Personen tragen nichts von Hand ein: Sie bekommen einen Einladungslink mit eigenem Gastzugang
(*Ich › Begleiter & Rangliste › Einladungslink erstellen*) bzw. den Android-Link.

## 6. WHOOP (optional, einmal zentral)

**Einmal für alle, von dir als Betreiber:in.** WHOOP verlangt für die Anmeldung ein Client-Secret, das nicht in die
App gehört; deshalb tauscht der Worker die Anmeldung. Du legst **eine** Developer-App an und hinterlegst sie im
Worker. Jede Person, die WHOOP nutzt, verbindet danach in der App nur **ihr eigenes WHOOP-Konto** („Mit WHOOP
verbinden“) – sie braucht kein Developer-Konto, und jede sieht nur ihre eigenen Daten (eigene Tokens, im sicheren
Speicher ihres Geräts bzw. ihres Benutzers in der App).

1. <https://developer-dashboard.whoop.com> mit deinem WHOOP-Konto öffnen (beim ersten Mal ein „Team“ anlegen).
2. **Create App**: Name z. B. `AIronLudi`; Scopes **`offline`**, `read:recovery`, `read:cycles`, `read:workout`,
   `read:sleep`, `read:profile`, `read:body_measurement`; **Redirect URL**
   `https://coach-ai.<subdomain>.workers.dev/w/whoop`. Fehlt ein Scope (häufig `offline`, das die dauerhafte
   Anmeldung ermöglicht), bricht WHOOP mit `invalid_scope` ab – die App und die Rücksprung-Seite nennen dann die
   fehlenden Berechtigungen.
3. **Client ID** und **Client Secret** als Secrets `WHOOP_CLIENT_ID`, `WHOOP_CLIENT_SECRET` anlegen, Worker
   bereitstellen. Der Health-Check (`/v1/health`) zeigt dann `"whoop": true`.
4. In der App: *Ich › Training und Fitness › WHOOP › Mit WHOOP verbinden*.

Grenzen der WHOOP-API gelten je Developer-App, also für alle zusammen: 100 Anfragen je Minute, 10 000 je Tag – ein
Abruf braucht wenige Anfragen, für eine Familie oder einen Freundeskreis reicht das. Ob WHOOP neue Apps auf eine
Zahl von Nutzer:innen begrenzt, bis sie freigegeben sind, zeigt das Developer-Dashboard.

## 7. Garmin (je Person, auf dem eigenen Gerät)

Garmin hat keinen zentralen Zugang – jede Person meldet sich selbst an:

- **Garmin-Konto** (empfohlen, mehr Werte): *Ich › Training und Fitness › Garmin-Konto* › E-Mail und
  Passwort, ggf. Bestätigungscode. Gespeichert wird nur das Anmelde-Token.
- **Personal API Key** (offizieller Rückfall): in Safari <https://connect.garmin.com/app/settings/personalApiToken> ›
  Create › 1 Jahr › Key kopieren (nur einmal sichtbar) › *Ich › Technik › Garmin Personal API (Rückfall)* ›
  einfügen › **Speichern und verbinden**. Garmin und die App warnen vor dem Ablauf.

Probleme: *Ich › Technik › Diagnose › Garmin-Diagnose*.

## 8. Kartendienste für den Routenplaner (optional, einmal zentral)

Ohne diese Schlüssel plant die App mit Valhalla und BRouter (FOSSGIS) und zeigt OSM-Kacheln – alles funktioniert. Mit
ihnen kommen über den Worker hinzu (die Schlüssel bleiben dort, nie in der App):

- **`ORS_API_KEY` – openrouteservice:** Ausweich für Rundwege, wenn Valhalla und BRouter gestört sind. Kostenloses
  Konto unter <https://openrouteservice.org/dev/#/signup>, dort *Dashboard › Tokens* einen Token (Standard) anlegen.
  Der Worker begrenzt Rundwege auf 200 je Person und Tag (Variable `MAPS_DAILY_LIMIT`, 0 = unbegrenzt) und hält
  Antworten einen Tag im Cloudflare-Cache.
- **`MAPTILER_API_KEY` – MapTiler:** Kartenkacheln mit dunklem Stil im Dunkelmodus. Kostenloses Konto unter
  <https://cloud.maptiler.com/account/keys/>, den Standard-Key kopieren und unter *Allowed HTTP origins* nichts
  eintragen (der Worker ruft ohne Origin auf). Kacheln liegen 7 Tage im Cloudflare-Cache.

Beide als GitHub-Secret (Abschnitt 4) eintragen und *Actions › Worker › Run workflow* starten. Ob sie greifen, zeigt
`https://<worker>/v1/health` unter `maps` (`roundTrip`, `tiles`). Die App fragt das beim Öffnen der Karte ab.

### Store-Ausgabe: nur Dienste mit gewerblicher Erlaubnis

Die Store-Ausgabe nutzt Kartendienste nur über den Worker und nur, was hier eingerichtet ist. Ohne Einrichtung fehlt der Routenplaner;
Karte, GPX, Zeichnen und „Route folgen“ gehen trotzdem. Ortssuche (Photon) und Wegdaten (Overpass) sind voreingestellt und laufen, sobald
`OPERATOR_EMAIL` gesetzt ist. **Vorher klären:** Der Anbieter muss gewerbliche Nutzung, Weiterleiten über den eigenen Server und
Zwischenspeichern erlauben. Bei Stadia Maps steht das nur in einer Enterprise-Vereinbarung.

| GitHub-Variable (Schlüssel als Secret) | Wert |
|---|---|
| `MAPS_ROUTE_URL`, `MAPS_HEIGHT_URL`, `MAPS_SURFACE_URL`, `MAPS_DIRECTIONS_URL` | Adressen im Valhalla-Format: `route`, `height`, `trace_attributes`, `trace_route` |
| `MAPS_ROUTING_KEY` (Secret), `MAPS_KEY_HEADER` | Schlüssel und Kopfzeile, z. B. `Authorization: Bearer {key}`; oder `{key}` in den Adressen |
| `MAPS_ROUTING_NAME` | Name des Anbieters für die Datenschutzerklärung |
| `MAPS_PLACES_URL`, `MAPS_PLACES_KEY`, `MAPS_FEATURES_URL`, `MAPS_FEATURES_KEY` | nur für andere Anbieter als Photon und Overpass |
| `MAPS_ROUTING_DAILY_LIMIT`, `MAPS_PLACES_DAILY_LIMIT`, `MAPS_FEATURES_DAILY_LIMIT` | Anfragen am Tag für alle: 5000, 2000, 2000 |
| `MAPS_NETWORK_SHARE_PERCENT` | Anteil je Anschluss am Tagesdeckel, Standard 10 |
| `MAPS_CACHE` | `off` schaltet den Zwischenspeicher ab |
| `MAPS_STORE_RELEASED` | `tiles` (MapTiler) und `roundtrip` (openrouteservice), nur mit bezahltem Tarif |

**Abschalten:** Eine gelöschte Variable ändert nichts, der Worker behält den alten Wert. Setze den Deckel auf `0`, die Adresse auf `off` oder
`MAPS_STORE_RELEASED` auf `none`.

## 9. Garmin-Karte (optional, AIronLudi-Datenfeld)

Das Datenfeld `garmin/` zeigt die Route mit Wegenetz auf der Uhr (Forerunner 265/265S), unterwegs ohne Handy. Es holt
die Routen über deinen Worker (dort ist nichts einzurichten – die Ablage nutzt das KV `LEAGUE`).

GitHub › AIronLudi › *Settings › Secrets and variables › Actions*: **Variables** sind sichtbar, **Secrets** sind
verschlüsselt (niemand kann sie wieder lesen, in Protokollen erscheinen sie als `***`).

**Stufe 1 – Testversion ohne Garmin-Zugang (zum Ausprobieren):**

1. *Variable* `WATCH_WORKER_URL`: die Worker-Adresse, wie in der App (z. B. `https://coach-ai.<konto>.workers.dev`).
2. *Actions › Garmin › Run workflow*. Am fertigen Lauf liegt unten das Artefakt **aironludi-karte-test** (ZIP mit
   `AIronLudiKarte-fr265.prg` und `-fr265s.prg`).

Die Testversion ist mit einer selbst geschriebenen Gerätebeschreibung gebaut, nicht mit Garmins Gerätedatei. Sie
sollte laufen; zeigt die Uhr beim Datenfeld nur ein Fehlersymbol (`IQ!`), Stufe 2 nehmen.

**Stufe 2 – mit Garmins offiziellen Gerätedateien:**

1. **Eigenes Garmin-Konto nur dafür** anlegen (kostenlos auf garmin.com, eine zweite E-Mail-Adresse), **ohne**
   Zwei-Faktor-Anmeldung. Bitte nicht das Konto deiner Uhr nehmen: Das Passwort liegt dann bei GitHub, und Konten mit
   Zwei-Faktor-Anmeldung kann das Werkzeug ohnehin nicht anmelden.
2. *Secrets* `GARMIN_USERNAME` (E-Mail dieses Kontos) und `GARMIN_PASSWORD` (sein Passwort).
3. **Lizenz:** Garmin gibt Gerätedateien nur heraus, wenn die *Connect IQ SDK License Agreement* bestätigt ist (das,
   was man im SDK-Manager von Garmin beim ersten Start mit „Accept“ bestätigt). Starte *Actions › Garmin › Run
   workflow*; in der Zusammenfassung des Laufs steht der Link zur Lizenz und ein Hash (Prüfsumme der aktuellen
   Fassung). Lies die Lizenz; bist du einverstanden, trag den Hash als *Variable* `CIQ_AGREEMENT_HASH` ein. Ändert
   Garmin die Lizenz, schlägt der Lauf fehl und zeigt den neuen Hash.
4. Erneut *Run workflow* → Artefakt **aironludi-karte**.

**Optional – eigener Entwicklerschlüssel** (Secret `CIQ_DEVELOPER_KEY`): Ohne ihn signiert jeder Lauf mit einem neuen
Schlüssel; zum Kopieren per USB reicht das. Für eine Veröffentlichung im Connect-IQ-Store braucht es einen festen
Schlüssel – einmal erzeugen (z. B. in Git Bash), **nie ins Repo**:
```sh
openssl genrsa -out developer.pem 4096
openssl pkcs8 -topk8 -inform PEM -outform DER -in developer.pem -out developer.der -nocrypt
base64 -w0 developer.der   # Ausgabe als Secret eintragen; Datei sicher aufbewahren
```

**Auf die Uhr:** ZIP entpacken, Uhr per USB an den PC, `AIronLudiKarte-fr265.prg` in den Ordner `GARMIN/APPS`
kopieren, Uhr trennen. Dann auf der Uhr *Laufen* › **UP** halten › *Laufen-Einstellungen* › *Datenseiten* › *Neu
hinzufügen* › Layout mit **einem** Feld › Feld *Connect IQ* › *AIronLudi-Karte*.

**Koppeln:** Laufen öffnen, zur Karte blättern (Handy in der Nähe) – sie zeigt einen Code. In AIronLudi: Route ›
*An Uhr senden* › *Uhr koppeln*, Code eingeben. Danach *Karte auf die Uhr* tippen; beim nächsten Öffnen von Laufen
mit Handy in der Nähe lädt die Uhr die Route. Sie gilt für einen Lauf: Danach vergisst die Uhr sie (für dieselbe
Route noch einmal senden). *Von der Uhr nehmen* löscht sie schon vorher.

**AIronLudi-Watt (virtueller Wattmesser, Edge 540, Edge Explore 2, FR 265):** kommt aus demselben Lauf, im selben
Artefakt (`AIronLudiWatt-edge540.prg`, `-edgeexplore2.prg`, `-fr265.prg`); nichts weiter einzurichten. Gerät per USB
an den PC, Datei nach `GARMIN/APPS`, dann im Rad- bzw. Laufprofil auf einer Datenseite ein Feld › *Connect IQ* ›
*AIronLudi-Watt*. Gewicht, Rad, Untergrund und Fahrposition in der Garmin-Connect-App › Gerät › *Connect IQ-Apps* ›
*AIronLudi-Watt* › *Einstellungen*. Für den Wind braucht es die Variable `WATCH_WORKER_URL` (wie bei der Karte)
und den Worker ab Version 0.6.0; vor der Fahrt das Radprofil öffnen, solange das Handy verbunden ist. Der CdA lernt
sich mit Trittfrequenzsensor beim Rollenlassen selbst. Formeln, Simulator und Kalibrieren: `garmin/power/README.md`.

## 10. Abo der Store-Ausgabe (nur für den Verkauf)

1. In App Store Connect und in der Play Console zwei Abos anlegen, mit genau diesen Kennungen: `plus_yearly` und
   `plus_monthly`. Sieben Tage kostenlose Testphase nur beim Jahresabo. Den Preis legst du dort fest, nicht im Code.
2. **Name und Adressen stehen nur in `store/store.json`:**
   - `APP_NAME`: der Name. Mehr ist dafür nicht zu ändern; Symbolname, Texte in beiden Sprachen, Widgets, Siri und Dateinamen
     folgen daraus.
   - `APP_ID`: Kennung im Store, leer = `app.<name>.coach`. **Nach der ersten Veröffentlichung nie mehr ändern.**
   - `APP_STORE_ID`: Nummer der App bei Apple (App Store Connect › App-Informationen › Apple-ID), sobald der Eintrag angelegt
     ist. Damit erscheint „App bewerten“ auch auf dem iPhone.
   - `TERMS_URL`, `PRIVACY_URL`: AGB und Datenschutz. **Beide Stores verlangen sie**; ohne sie, den Namen und `SSO_SERVER` bricht das Hochladen ab.
   - `SSO_…`: Anmeldung mit Apple und Google (Punkt 4). `SSO_APPLE` auf `true` setzt auch die nötige Berechtigung.

   Danach unter *Actions › Store › Run workflow* bauen: Das Artefakt enthält das Bundle für die Play Console. Ohne Namen baut der
   Lauf mit „Testname“, nur zum Prüfen. Signiert wird mit einem eigenen Schlüssel (Alias `aironludi`, nach außen nicht
   sichtbar): Secrets `STORE_KEYSTORE_B64`, `STORE_KEYSTORE_PASSWORD`. Das Symbol liegt in `store/icon/icon.svg`; nach
   einer Änderung `node store/icon/render.mjs`.
3. Damit der Worker Käufe prüfen kann, in GitHub (*Settings › Secrets and variables › Actions*) anlegen:
   - **Apple:** App Store Connect › *Benutzer und Zugriff › Integrationen › In-App-Kauf*, Schlüssel erstellen. Secrets
     `APPLE_IAP_KEY` (ganzer Inhalt der `.p8`-Datei), `APPLE_IAP_KEY_ID`, `APPLE_IAP_ISSUER_ID`; Variable `STORE_BUNDLE_ID`.
   - **Google:** Dienstkonto in der Google Cloud mit JSON-Schlüssel, in der Play Console eingeladen mit den Rechten zum
     Ansehen von Finanzdaten und zum Verwalten von Bestellungen und Abos. Secret `GOOGLE_PLAY_KEY` (ganzes JSON);
     Variable `STORE_PACKAGE_NAME`.
   - **Beide Stores vor dem Verkauf einrichten.** Schon mit einem gelten die Grenzen der kostenlosen Fassung für alle offenen
     Konten, und Käufe aus dem anderen Store ließen sich nicht prüfen.
4. **Mit Apple anmelden:** Im Entwicklerkonto unter *Certificates, Identifiers & Profiles › Keys* einen Schlüssel mit „Sign in
   with Apple“ erstellen. Secrets `APPLE_SIGNIN_KEY` (ganzer Inhalt der `.p8`-Datei), `APPLE_SIGNIN_KEY_ID` und
   `APPLE_TEAM_ID`. Damit widerruft der Worker die Anmeldung, wenn jemand sein Konto löscht; Apple verlangt das. Fehlen sie,
   wird das Konto trotzdem gelöscht, die Anmeldung aber nicht widerrufen.
5. **Wetter:** Secret `OPERATOR_EMAIL` (Kontaktadresse) anlegen. MET Norway verlangt sie bei jeder Anfrage; ohne sie zeigt
   die Store-Ausgabe keine Vorhersage. Open-Meteo ist kostenlos nur für nicht kommerzielle Nutzung erlaubt.
6. **Öffentliche Seiten:** Mit `OPERATOR_NAME`, `OPERATOR_ADDRESS` (Zeilen mit `\n` trennen) und `OPERATOR_EMAIL` als Secrets und dem
   Namen in `store/store.json` zeigt der Worker `/privacy`, `/health-privacy`, `/terms`, `/imprint`, `/support` und `/delete-account` auf Deutsch und
   Englisch. In `OPERATOR_EXTRA` gehört, was du davon hast oder brauchst: Telefon, USt-IdNr., Register, Vertretung. Diese Adressen in beiden Stores und bei `PRIVACY_URL` eintragen; eine eigene Domain ist nicht nötig. **Den Text
   vorher rechtlich prüfen lassen.** `TERMS_URL` ist die Adresse mit `/terms`.
7. **Texte, Bilder und Antworten auf die Fragebögen** der Stores liegen auf Deutsch und Englisch in `store/listing/`; die Bilder
   erzeugt `store/listing/render.sh`. Hinweise für die Prüfer und die Prüfliste: `store/listing/angaben.md`.
8. KI-Anbieter mit bezahltem Zugang als `AI_PAID_PROVIDERS` unter `vars` in `worker/wrangler.jsonc` eintragen (z. B. `gemini`), erst wenn die
   Abrechnung dort wirklich läuft. Ohne Eintrag bekommen Store-Konten kein Gemini und kein Mistral, weil deren kostenlose
   Zugänge Eingaben zum Training nutzen dürfen.
9. **Hochladen:** *Actions › Store › Run workflow* mit Haken bei „Hochladen“ schickt den Stand von `main` zu TestFlight und als Entwurf in
   den internen Test der Play Console. Veröffentlicht wird nichts. Secrets:
   - **Apple:** App Store Connect › *Benutzer und Zugriff › Integrationen › App Store Connect API*, Schlüssel mit der Rolle
     „App-Manager“: `ASC_KEY` (Inhalt der `.p8`-Datei), `ASC_KEY_ID`, `ASC_ISSUER_ID`; dazu `APPLE_TEAM_ID`.
   - **Google:** `GOOGLE_PLAY_KEY` aus Punkt 3, das Dienstkonto braucht zusätzlich das Recht zum Veröffentlichen in Testspuren.
     Das allererste Bundle lädst du von Hand in der Play Console hoch, erst danach nimmt Google Uploads per Schnittstelle an.
10. **Betrieb, Notschalter und Datenpannen:** `docs/betrieb.md`. Der ganze Weg bis zum Start: `docs/release-roadmap.md`.

## 11. Store-Ausgabe vorab in SideStore testen (optional)

1. *Actions › iOS Build › Run workflow* auf `main`, bei „Ausgabe“ **store** wählen. Voraussetzung ist wie bei der privaten App die
   Variable `DEPLOY_SIDESTORE` = `true`, dazu der Worker ab Version 0.26.0.
2. In SideStore dieselbe Quelle öffnen und die zweite App **installieren**. AIronLudi bleibt daneben erhalten, Daten teilen sich die
   beiden nicht.
3. In der Testversion mit Benutzername anmelden (*Ich › Konto*) oder unter *Ich › Technik* Adresse und App-Token eintragen. Das Abo
   schaltest du unter *Ich › Allgemein* › **Testversion: Abo aktiv** ein und aus.

**Grenzen:** Apple Health (mit kostenloser Apple-ID), Kauf und Anmeldung mit Apple oder Google gehen erst mit TestFlight. Eine
kostenlose Apple-ID erlaubt höchstens drei Apps, SideStore zählt mit. Beide Apps melden dieselben Link-Schemata an; welche einen
Link öffnet, entscheidet iOS. Mehr dazu: `store/README.md`.
