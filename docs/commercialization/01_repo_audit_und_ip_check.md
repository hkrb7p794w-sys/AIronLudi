# 01 – Repo-Audit, Kopie- und Marken-Check, Sicherheits-Audit

Stand 19.12.2026, Grundlage `main` @ `a1cacd7` (nach PR #255). Phase 1 der Kommerzialisierung: reine Analyse, kein
Produktivcode geändert. Alle Aussagen zum Code sind mit Pfaden belegt; Aussagen zu Fremdbedingungen sind mit Quelle und
Abrufdatum in `03_technik_architektur_und_apis.md` bzw. `05_recht_marketing_und_roadmap.md` belegt.

> **Kein Rechtsrat.** Die Einschätzungen zu Marken, Urheber- und Wettbewerbsrecht sind eine technische Vorprüfung, die
> eine anwaltliche Prüfung (Marken-/IT-Recht) nicht ersetzt. Sie zeigen, *wo* ein Anwalt hinschauen muss.

---

## 0. Kurzfazit (ungeschönt)

1. **Die App ist ein außergewöhnlich breites Privat-Werkzeug, kein Produkt.** Rund 159 000 Zeilen Dart in
   `lib/` + `packages/coach_core/lib`, 146 Screens, 30 Logik-Module, 33 Worker-Module (≈ 8 700 Zeilen TypeScript),
   zwei Connect-IQ-Datenfelder. Für den Massenmarkt ist das **zu viel** – das Problem ist nicht fehlende, sondern
   überschüssige Funktion.
2. **Die wertvollste Substanz ist deterministische, getestete Logik** (`coach_core`: Tagesampel, Schutzgrenzen
   `GoalRules`, Gym-Progression, Fuel Planner, Ernährungsziele) plus KI-Mahlzeitenerkennung. Das ist der Kern eines
   Produkts.
3. **Drei Datenquellen sind in der heutigen Form kommerziell nicht nutzbar:** Garmin Personal API (nur für die eigene
   Person), der **inoffizielle Garmin-Connect-Login** (gibt sich als Garmin-App aus) und die **Freischalt-Umgehung des
   Zwift Click**. Diese drei müssen vor einem Store-Release raus bzw. ersetzt werden.
4. **Markenrechtlich heikel** sind vor allem der Name „AIronLudi“/„AIronQuads“ (Nähe zu IRONMAN®), die Begriffe
   „Body Battery“, „Training Readiness“, „Morning Report“ (Garmin), die WHOOP-Strain-Skala 0–21 samt
   Drei-Ringe-Startseite, die Zwift-Bezüge in UI und Doku sowie der Ironman-/Challenge-Rennkatalog.
5. **Sicherheitsmodell = Ein-Betreiber-Modell.** Ein Master-Token (`COACH_APP_TOKEN`) mit HMAC-Gast-Tokens,
   Registrierung nur mit Einladung, Worker-URL und Token tippt man von Hand ein. Gesundheitsdaten liegen gut getrennt
   **lokal je Benutzer**, aber es gibt keine Cloud-Mandanten, keine Abo-Logik, keine Self-Service-Registrierung und
   mehrere KI-Anbieter im **kostenlosen Kontingent** (für EU-Nutzer laut Gemini-Bedingungen nicht zulässig).
6. **Die App ist nur deutsch.** `supportedLocales: [Locale('de','DE')]` (`lib/app/app.dart:27`), keine ARB-Dateien,
   über 1 300 direkte `Text('…')`-Literale allein in `lib/features`, dazu Prompts in `worker/src/tasks.ts` fest auf
   Deutsch. EN ist ein eigenes Teilprojekt (Schätzung in Dokument 03).

---

## 1. Ist-Zustand und Feature-Inventar

Bewertung je Funktion:

- **USP Massenmarkt:** Was würde ein ambitionierter Alltagssportler im Store-Screenshot verstehen und dafür zahlen?
  (★★★ stark, ★★ mittel, ★ schwach, – keins)
- **Zu nerdig?** Was überfordert normale Nutzer oder ist nur für den Gründer gebaut?
- **API-/Rechtsrisiko:** grün = keine Fremd-API oder offiziell/kostenlos, gelb = Freigabe/Kosten/Prüfung, rot =
  heute nicht kommerziell nutzbar.

### 1.1 Reiter „Heute“ (`lib/features/today`)

| Funktion | USP | Zu nerdig? | Risiko |
|---|---|---|---|
| Drei Ringe Schlaf / Erholung / Belastung | ★★★ (sofort verständlich) | Belastung 0–21 ist WHOOP-Logik, für Laien abstrakt | gelb (Design-/Skalennähe WHOOP, siehe 2.2) |
| **Tagesampel** mit Empfehlung („heute locker“) – deterministisch (`coach_core/src/coach`) | ★★★ Kern-USP: „Die App sagt mir, ob ich heute trainieren soll“ | nein | grün, solange keine medizinischen Aussagen |
| „Jetzt dran“ (nächste Einheit/Mahlzeit) | ★★ | nein | grün |
| KI-Tagesnotiz (`daily_note`, `personal_note`) | ★★ (Mehrwert, aber austauschbar) | nein | gelb (KI-Kosten, Art. 9) |
| Wochenüberblick, anpassbares Dashboard | ★ | Dashboard-Konfiguration ist Power-User | grün |

### 1.2 Reiter „Training“ (`/plan`)

| Funktion | USP | Zu nerdig? | Risiko |
|---|---|---|---|
| Saisonplan (`season-plan.json`, Phasen, Tests, „Almere“) | – (persönlicher Plan des Gründers) | ja, komplett | **muss raus** (persönliche Daten, siehe 1.7) |
| Persönlicher Wochenplan + Plan-Editor, verpasste Einheiten, Nachholen | ★★ | Editor mittel | grün |
| **Adaptiver Ausdauerplan** (Laufen/Rad/Schwimmen auf einen Wettkampf hin, `features/endurance`) | ★★★ (Runna-/TrainingPeaks-Segment, zahlungsbereit) | Phasen/Taper-Begriffe | grün (eigene Logik); gelb bei Export an Garmin/Zwift |
| **Gym-Logging mit Live-Einheit** (Satz-Editor, Pausen, RIR, Supersätze, Doppelprogression, Muskel-Heatmap) | ★★★ (größter Massenmarkt neben Ernährung; Hevy/Strong-Segment) | RIR, Satzarten – optional halten | grün; Übungsliste prüfen (2.4) |
| KI-Gym-Plan mit Fragebogen (`gym_plan`) | ★★★ | nein | gelb (KI-Kosten) |
| GymBook-Import (SQLite-Backup lesen) | ★ (Umsteiger-Feature) | – | grün (Interoperabilität), Name nur beschreibend |
| **AIronQuads** (Smart-Trainer FTMS, ERG, Zwift Click, Strecken, Squads, Events, Ghost, Rennplan, FTP-Test, Sperrbildschirm) | ★★ in Nische (Indoor-Radfahrer), ★ Massenmarkt | **ja** – Spin-Down, Gänge-Härte, Tastenbelegung, .zwo | **rot** (Zwift-Click-Freischaltung umgangen, Zwift-Protokolle, Ironman-Katalog), siehe 2.3 |
| Routenplaner (openrouteservice, MapTiler, OSM-Kacheln) | ★ | mittel | gelb (Kachel-/Routing-Nutzungsbedingungen) |
| Fuel Planner (Verpflegung, `docs/FUEL_PLANNER_SCIENCE.md`) | ★★ (Ausdauer-Nische, sehr gut gemacht) | Kohlenhydrate/h, Fruktose-Verhältnis | grün |
| An Garmin-Uhr senden, FIT-Export, intervals.icu, Zwift-Workouts | ★ | ja | rot/gelb (inoffizieller Garmin-Zugang; intervals.icu Personal Key) |
| Connect-IQ-Datenfelder „AIronLudi-Karte“ und „AIronLudi-Watt“ (`garmin/`) | ★ (Garmin-Nische, aber kostenloser Marketing-Kanal im Connect IQ Store) | ja | gelb (Connect-IQ-Store-Regeln, Name) |

### 1.3 Reiter „Verlauf“ (`features/activities`, `training`, `health`)

| Funktion | USP | Zu nerdig? | Risiko |
|---|---|---|---|
| Aktivitäten aus Garmin, Health, WHOOP, Gym, Nachgetragenem zusammengeführt (Duplikaterkennung) | ★★ (Unsichtbar, aber Basis) | nein | abhängig von Quelle |
| Aktivitätsdetail (Karte, Runden, Splits, Laufdynamik, Schwimmwerte) | ★ (Garmin Connect/Strava zeigen das schon) | ja | grün |
| Fitness & Form (CTL/ATL/TSB), Wochenbericht, Trends mit Zoom | ★★ für Ambitionierte | **ja** (CTL/ATL/TSB) | grün; Begriffe „TSS“ prüfen (2.2) |
| Aerobe Entkopplung, Pace-Check, Disziplinseiten „Almere/Marathon“ | – | ja | persönliche Inhalte raus |
| Schlaf-Coach, Morgenbericht, Body Battery, Herzfrequenz | ★★★ (Schlaf + Erholung ist das Kernthema von WHOOP/Athlytic/Bevel) | nein | gelb (Garmin-Begriffe, Gesundheitsdaten) |
| Mobility mit Selbsttests | ★ | mittel | grün |

### 1.4 Reiter „Ernährung“ (`features/nutrition`, `recipes`)

| Funktion | USP | Zu nerdig? | Risiko |
|---|---|---|---|
| **KI-Foto-Erfassung** (`meal_analyze`, `meal_amend`) | ★★★ stärkstes Massenmarkt-Argument (Cal AI/Yazio-Segment) | nein | gelb (KI-Kosten pro Foto – größter Kostentreiber) |
| Barcode (Open Food Facts), BLS-Suche (7 000 Lebensmittel), Text/Diktat | ★★★ (Erwartung, kein Differenzierer) | nein | grün (BLS seit 2025 kostenfrei; OFF: ODbL-Namensnennung) |
| Tagesziele mit Schutzgrenzen (`NutritionPlanner`, `GoalRules`) – trainingsabhängig | ★★★ **echter Differenzierer**: Kalorien passen sich dem Training an | nein | grün, sofern keine Therapieversprechen |
| Gewichtsverlauf mit Prognose | ★★ | nein | grün |
| Rezepte, Kochplan, gemeinsam kochen, Vorrat, Kühlschrank-Foto (`pantry_recipes`) | ★★ | mittel | gelb (KI-Kosten, lange Ausgaben) |
| **Angebote der Woche** (Prospekt-Scan, Google-Suche `offer_search`) | ★ (DE-spezifisch, nett) | ja | **rot/gelb**: Google-Suche kostet 14 $/1 000 Anfragen nach Freikontingent; Prospekte sind urheberrechtlich geschützt |
| Mahlzeit teilen (Link), „Was esse ich jetzt?“ | ★★ | nein | grün |

### 1.5 Reiter „Ich“ und Querschnitt

| Funktion | USP | Zu nerdig? | Risiko |
|---|---|---|---|
| Profil, Ziele, Zwei Modi (Saison/persönlich) | – | Saisonmodus ja | Saisonmodus raus |
| Datenquellen mit Vorrang je Datenart, Integrationsmatrix | ★ | **ja** | – |
| KI-Einstellungen: Anbieterwahl (Gemini, Groq, Cerebras, Mistral, GitHub Models, Workers AI, eigener Claude-Key) | – | **ja** | rot (Gratis-Kontingente, siehe 3.4) |
| Coach-Export/Import für externe KI, Prompt-Bibliothek | ★ (Power-User) | ja | gelb (Datenabfluss) |
| Konto (Registrieren nur mit Einladung, Wiederherstellungscode) | – | – | muss ersetzt werden (3.2) |
| Freunde, Feed, Reaktionen, Kommentare, Liga, Challenges | ★★ (Retention) | nein | gelb (Moderation, DSA, Meldefunktion Pflicht – Apple 1.2) |
| Begleiter „Daisy“ (gezeichneter Hund des Gründers), Serie, Joker, 18 Abzeichen | ★★ (Gamification wirkt) | nein | grün; „Daisy“ ist persönlich → neutral umbenennen |
| Evidenz-Datenbank (DOI-Belege für die KI, nicht in der UI) | ★ (Vertrauen, Marketing: „wissenschaftlich fundiert“) | nein | grün |
| Widgets, Live-Aktivitäten, Kurzbefehle, Wecker | ★★ | nein | grün |
| Mehrere Benutzer je Gerät (`UserScope`) | – (Massenmarkt: ein Gerät = ein Mensch) | – | für Store-Version verstecken |
| SideStore-Quelle, Android-Download, Update-Hinweis | – | – | entfällt mit Store-Vertrieb |

### 1.6 Die fünf stärksten Verkaufsargumente

1. **„Deine Kalorien und Makros passen sich deinem Training an“** – Ernährung + Training aus einer Hand, mit
   Schutzgrenzen. Yazio/MyFitnessPal können das nicht sauber, WHOOP/Garmin haben keine echte Ernährung.
2. **KI-Foto-Erfassung mit deutscher Lebensmitteldatenbank (BLS)** – schneller als Tippen.
3. **Tagesampel „Trainieren oder erholen?“** auf Basis von Schlaf/HRV/Ruhepuls – das, wofür Leute WHOOP (≈ 200 €/Jahr)
   oder Athlytic kaufen, aber aus der Uhr, die sie schon haben (Apple Watch, Garmin via Health).
4. **Gym-Logging mit automatischer Progression** – „Die App sagt dir, welches Gewicht du nächstes Mal nimmst.“
5. **Adaptiver Lauf-/Triathlon-Plan zum Wettkampf** – ein Pro-Upsell für die zahlungsstärkste Teilgruppe.

### 1.7 Persönliche Inhalte, die nicht ins Produkt gehören

| Fundstelle | Inhalt | Maßnahme |
|---|---|---|
| `packages/coach_core/assets/season-plan.json` | persönlicher Saisonplan (Start 12.10.2026, eigene FTP/Paces als Platzhalter) | aus dem Produkt entfernen; ggf. als generische Plan-Vorlage neu schreiben |
| `lib/features/training/discipline_screens.dart` (`Almere`, „Rad-Schnitt für Almere“, „Zwift ›FTP Ramp Test Lite‹“) | Zielrennen des Gründers | entfernen bzw. „Zielrennen“ generisch |
| `lib/features/motivation/daisy_avatar.dart` | Hund „Daisy“ | Figur behalten, Namen frei wählbar/neutral |
| Bundle-/App-IDs `io.github.hkrb7p794w.coach` (iOS), `io.github.hkrb7p794w.gym` (Android) | GitHub-Pseudonym in der ID | **für den Store neue IDs** unter eigener Domain (z. B. `de.<firma>.<app>`). Die Regel „Bundle-ID nicht ändern“ aus `AGENTS.md` gilt für die private Ablösung, nicht für ein neues Store-Produkt – bewusste Entscheidung nötig (`docs/decisions.md`) |
| `docs/einrichtung.md`, `docs/anleitung.md` | Betreiber-Anleitung für den eigenen Worker | intern behalten, nicht Teil des Produkts |

---

## 2. Kopie-, Marken- und Design-Check

Methode: Volltextsuche in `lib/`, `packages/coach_core/lib`, `worker/src`, `docs/` nach Marken- und Produktnamen
der Wettbewerber, Abgleich der Skalen, Begriffe, Farben und Layouts mit bekannten Apps; Sichtung der Fremdcode-Hinweise
(`THIRD_PARTY_NOTICES.md`) und Entscheidungslogs (`docs/decisions.md`, 203 Abschnitte).

Treffer je Begriff (Dateien in `lib` + `coach_core/lib`): Garmin 176, AIron 107, Zwift 52, Apple 42, WHOOP 37,
Body Battery 19, Readiness 16, Strain 15, GymBook 10, Morning Report 9, Ghost 9, 70.3 7, Ironman/IRONMAN 6,
Ride with GPS 4, Strava/TrainingPeaks/Runna je 1, Athlytic/Bevel/Oura/Hevy/Yazio/MyFitnessPal 0.

### 2.1 Ampel-Übersicht: was geändert werden muss

| # | Fundstelle | Problem | Schwere | Maßnahme |
|---|---|---|---|---|
| M1 | App-Name **„AIronLudi“**, Bereich **„AIronQuads“**, Connect-IQ-Felder „AIronLudi-Karte/-Watt“, Rangliste „AIronLudi-Rangliste“ | „Iron“ im Ausdauer-/Triathlon-Kontext liegt nahe an IRONMAN® (World Triathlon Corporation, bekannt für konsequente Durchsetzung ihrer „IRON“-Marken). Zusammen mit dem Ironman-Rennkatalog verstärkt sich die Nähe. Zudem: „AI“-Präfix ist beschreibend und kaum schützbar | **hoch** | **Neuer Produktname** (Vorschläge in Dokument 02). Alle Vorkommen (107 Dateien, Widgets, Connect IQ, Deep-Link-Texte, `pubspec.yaml description`) umbenennen |
| M2 | Rennkatalog `packages/coach_core/lib/src/trainer/race_courses.dart`, `indoor_race_catalog_screen.dart`, `indoor_routes_screen.dart` („Rennen von Ironman, Ironman 70.3 und Challenge“) | IRONMAN®, 70.3® und CHALLENGE sind eingetragene Marken; ein Katalog mit Markennamen + Streckenverweisen als Produktfeature kann als Anlehnung/Ausnutzung des Rufs gewertet werden. Streckenverläufe von Drittseiten (Ride with GPS) unterliegen deren Nutzungsbedingungen | **hoch** | Katalog im Produkt entfernen oder auf „Strecken der Community“ ohne Veranstaltermarken umbauen; Nutzer laden GPX selbst. Kein Markenname in Screens, Store-Texten, Keywords |
| M3 | **„Body Battery“** (`health/body_battery_screen.dart`, `training_controller.dart`, 19 Dateien) | Von Garmin als Marke geführt („Body Battery™“). Nutzung nur als Anzeige von Garmin-gelieferten Werten **mit** Garmin-Attribution laut API Brand Guidelines vertretbar; als eigener Screen-Titel/Feature-Name nicht | **hoch** | Eigener Begriff (z. B. „Energiereserve“/„Energy level“), Garmin-Wert nur als Quelle „von Garmin“ mit Logo-Regeln |
| M4 | **„Training Readiness“, „Trainingsstatus“, „Morning Report“** (`settings_screen.dart:568`, `morning_report_views.dart`, `training_controller.dart:171`) | Garmin-Feature-Namen; Markenstatus von „Training Readiness“ vor Launch im Register prüfen, als Produktbegriff in jedem Fall meiden. „Morgenbericht“ auf Deutsch ist generisch, „Morning Report“ in der EN-Version nicht verwenden | mittel | DE „Morgenbericht“ behalten; EN „Daily Briefing“; Garmin-Werte nur als Rohquelle mit Attribution, oder weglassen |
| M5 | **Belastung „Skala wie WHOOP-Strain“ 0–21** (`lib/ui/strain_card.dart:219`, `coach_core/src/coach/heart_rate_strain.dart:36,49`, `daily_strain.dart:46`), **Drei-Ringe-Startseite** Schlaf/Erholung/Belastung, Erholung in % | Die 0–21-Skala und die Kombination Recovery-% + Strain + Sleep in drei Ringen ist das Erkennungsmerkmal von WHOOP. Skalen sind nicht urheberrechtlich geschützt, aber „WHOOP-Strain“ im UI-Text ist Markennutzung, und die Nachbildung in Summe ist ein Angriffspunkt (UWG § 4 Nr. 3, vermeidbare Herkunftstäuschung). Kommentare „wie bei WHOOP“ belegen die Vorlage | mittel–hoch | Eigene Skala **0–100**, eigene Visualisierung (z. B. Balken/Tachometer statt drei konzentrischer Ringe), Begriff „Belastung“ behalten, alle „wie WHOOP“-Texte entfernen. WHOOP-Werte nur als Quelle mit Namensnennung |
| M6 | Zwift: UI-Texte („Zwift-Workouts“, „FTP · Zwift-Test“, „Rad/Zwift“, „Zwift ›FTP Ramp Test Lite‹“), `docs/aironquads-konzept.md` „Zwift-Funktionen ohne Abo“, `GearHardness` „100 % wie Zwift“ | Zwift ist eingetragene Marke. Beschreibender Hinweis „Import von .zwo-Dateien“ ist vertretbar; Werbung mit „Zwift ohne Abo“ wäre vergleichende/anlehnende Werbung mit hohem Abmahnrisiko | mittel | Keine Zwift-Nennung im Marketing/Store. In der App nur nüchtern „.zwo-Datei importieren“. Interne Doku umformulieren |
| M7 | **Zwift-Click-Protokoll und Freischalt-Umgehung** (`ZwiftProtocol.restart` `0x18`, `bluetooth.leftKeepAlive`, Abschnitte „linke Hälfte ohne Freischaltung“ in `docs/decisions.md` 15.12.2026) | Die App startet die linke Hälfte neu, um Zwifts Freischaltung (Kopplung an Zwift-Konto) zu umgehen. Das ist bewusstes Aushebeln einer Zugangsbeschränkung des Herstellers – für ein kommerzielles Produkt **nicht vertretbar** (Vertrags-/Wettbewerbsrecht, Store-Review, Abmahnrisiko). Das Protokoll selbst stammt aus Incyclist (MIT, Namensnennung vorhanden) | **hoch** | Für das Produkt **entfernen**. Generische Unterstützung von Standard-Profilen (FTMS, Heart Rate) behalten; herstellereigene Protokolle nur mit Lizenz/Partnerschaft |
| M8 | **Inoffizieller Garmin-Connect-Login** (`lib/services/garmin/garmin_connect_session.dart`, `coach_core/src/garmin/garmin_connect.dart` „Reihenfolge wie im Vorbild, die iOS-Kennung zuerst“) | Die App gibt sich mit der Client-Kennung der Garmin-Connect-App aus, nimmt E-Mail + Passwort entgegen und umgeht Cloudflare-Sperren mit Zufallspausen. Verstößt gegen Garmins Nutzungsbedingungen, ist ein Store-Ablehnungsgrund (Apple 5.2.2 / Google „Deceptive Behavior“) und ein Haftungsrisiko (Fremd-Zugangsdaten) | **kritisch** | Vollständig entfernen. Ersatz: offizielles Garmin Connect Developer Program (Starter) bzw. Health/Health Connect |
| M9 | **Garmin Personal API Key** (`garmin_client.dart`) | Laut Garmin für Einzelpersonen und ihre eigenen Daten; kein Mehrnutzer-Produkt | **kritisch** | Entfernen; durch Starter-Tier mit OAuth 2.0 ersetzen |
| M10 | Gym-Übungen „aus Bildschirmfotos der GymBook-Übungsliste“ (`docs/decisions.md` 14.12.2026, `coach_core/src/gym/exercise_library.dart`, `gym_book_import.dart` `mapping`) | Übungsnamen sind generisch und nicht schutzfähig; eine systematische Übernahme der **Liste** (Auswahl/Anordnung) und etwaiger Anleitungstexte kann Datenbank- (§ 87a UrhG) bzw. Urheberrecht berühren | niedrig–mittel | Sicherstellen, dass `instructions` eigene Texte sind; Liste fachlich eigenständig ordnen; GymBook nur als Import-Quelle nennen |
| M11 | Vergleichskommentare im Code („passt sich an wie Runna“ `run_plan.dart:72`, „wie WHOOP“, „wie im Vorbild“) | Kein Rechtsverstoß an sich, aber Beweismaterial für Anlehnung, und das Repo ist **öffentlich** | niedrig | Kommentare neutralisieren; Repo vor dem Launch auf privat stellen |
| M12 | Designsystem „Clean Liquid Design“ (`lib/ui/liquid.dart`) | Apple nennt sein Designsystem „Liquid Glass“. Nur interner Name, keine Außenwirkung | niedrig | intern egal; in Marketing nicht verwenden |
| M13 | Ghost, Squads, Liga, Challenges, Serie | generische Begriffe | keine | – |
| M14 | Fitness & Form, CTL/ATL/TSB, TSS, Normalized Power | „TSS“, „Normalized Power“, „Intensity Factor“ sind Marken von Peaksware/TrainingPeaks (von TrainingPeaks mit ®/™ gekennzeichnet; Registerstand vor Launch prüfen) | mittel | Eigene Begriffe („Trainingslast“, „Fitness“, „Ermüdung“, „Form“); Formeln dürfen bleiben (Rechenverfahren sind nicht schutzfähig), Namen nicht |
| M15 | Strava/TrainingPeaks in `ride_recording_card.dart:94` („Für Strava, TrainingPeaks und andere Apps“) | Beschreibende Nennung, vertretbar | niedrig | im Produkt „Für andere Apps (FIT-Datei)“ |
| M16 | App-Icon „AL-Flow“ (`docs/branding/`) – Buchstaben A/L mit Schwimm-/Lauf-/Rad-/Hantel-Symbolen | eigenständig, aber an den alten Namen gebunden | – | mit neuem Namen neu gestalten |
| M17 | Farben (`lib/ui/tokens.dart`, `AppColors.good/caution/alert`) | Ampelfarben sind generisch; kein markanter Farbklon von Strava-Orange oder WHOOP-Schwarz/Grün festgestellt | keine | – |

### 2.2 Begriffe: Ersatzvorschläge (DE / EN)

| Heute | Produkt DE | Produkt EN |
|---|---|---|
| Body Battery | Energiereserve | Energy reserve |
| Training Readiness / Trainingsbereitschaft | Trainingsbereitschaft (generisch) | Readiness (generisch, aber nicht „Training Readiness“) |
| Morning Report | Morgenbericht | Daily briefing |
| Strain 0–21 / „WHOOP-Strain“ | Belastung 0–100 | Load 0–100 |
| Erholung % | Erholung | Recovery (generisch – zulässig) |
| TSS / CTL / ATL / TSB | Trainingslast / Fitness / Ermüdung / Form | Training load / Fitness / Fatigue / Form |
| AIronQuads | „Indoor-Rad“ (Pro-Modul) | Indoor ride |
| AIronLudi-Rangliste | Liga | League |
| Daisy | Begleiter (Name wählbar) | Buddy |

### 2.3 Fremdcode und Datenquellen

| Quelle | Lizenz/Bedingung | Status | Maßnahme |
|---|---|---|---|
| incyclist/devices, incyclist/services (`THIRD_PARTY_NOTICES.md`) | MIT | Hinweis vorhanden | im Produkt „Lizenzen“-Screen anzeigen (Flutter `showLicensePage` + eigene Einträge) |
| BLS 4.0 (`packages/coach_core/assets/bls.tsv`) | seit Ende 2025 kostenfrei (MRI/BMLEH, Lizenzgebühren entfallen) | ok | Lizenztext der MRI-Seite vor Launch sichern, Quellenangabe im Impressum/Lizenzen |
| Open Food Facts | Datenbank ODbL, Bilder CC BY-SA | Namensnennung prüfen | Attribution im Erfassen-Screen und in „Lizenzen“; keine eigene abgeleitete Datenbank ohne Share-Alike |
| OSM-Kacheln direkt von `tile.openstreetmap.org` (`lib/ui/route_map.dart:31`, `features/routes/route_parts.dart:62`) | OSMF Tile Usage Policy: keine Grundlast für kommerzielle Apps | **nicht zulässig im Produkt** | nur noch MapTiler (bezahlt) oder anderer Anbieter über den Worker |
| openrouteservice, MapTiler (Worker) | Free-Pläne mit Limits; kommerzielle Nutzung je Plan prüfen | gelb | vor Launch Plan wählen (MapTiler Flex ≈ 25 $/Monat) |
| Ride with GPS (Links im Rennkatalog) | Nutzungsbedingungen der Plattform | gelb | mit Katalog entfernen |
| Evidenz-Regeln mit DOI (`coach_core/src/evidence`) | Zitate von Studien (nur Metadaten) | ok | – |

---

## 3. Sicherheits- und Single-User-Audit

### 3.1 Was heute gut ist (behalten)

- **Gesundheitsdaten bleiben auf dem Gerät.** drift-Datenbank, Einstellungen und Dateien je Benutzer
  (`lib/data/users/user_storage.dart`, `UserScope`/`UserSession`) – „Privacy by Design“, minimiert Art.-9-Pflichten
  auf Serverseite. Das ist ein Verkaufsargument („Deine Daten bleiben auf deinem Handy“).
- **Geheimnisse im sicheren Speicher** (`lib/data/secure/secret_store.dart`: `garminAPIKey`, `garminBearerToken`,
  `garminConnectToken`, `aiAppToken`, `accountSession`, `whoopToken`, `anthropicApiKey`, `intervalsApiKey`),
  iOS Keychain „nur dieses Gerät“, Android Keystore, von Auto Backup ausgeschlossen.
- **KI-Keys nur im Worker** (`worker/src/types.ts`, Secrets per Deploy), WHOOP-Client-Secret nur im Worker
  (`worker/src/whoop.ts`), Kartendienst-Keys nur im Worker (`maps.ts`).
- **Datenschutzmodus „reduziert“ als Standard**: Die App schickt Einordnungen statt Rohwerten an die KI.
- **Passwörter** im Worker mit PBKDF2-SHA-256, 100 000 Runden, 16 Byte Salz (`worker/src/accounts.ts:5`).
- Konstantzeit-Vergleich der Tokens (`auth.ts` `tokensMatch`), keine Secrets im Repo gefunden (KV-/D1-IDs in
  `wrangler.jsonc` sind keine Geheimnisse).

### 3.2 Befunde (nach Schwere)

| # | Befund | Fundstelle | Risiko im Massenmarkt | Maßnahme (Details Dokument 03) |
|---|---|---|---|---|
| S1 | **Ein Master-Token für alles** (`COACH_APP_TOKEN`), Gast-Tokens als HMAC darüber, Sperren nur per Worker-Variable `REVOKED_GUESTS` | `worker/src/auth.ts` | Leck eines Tokens = Vollzugriff bzw. dauerhafter KI-Zugang; Sperren erfordert Deploy | Echte Nutzerkonten mit kurzlebigen JWTs (Supabase Auth), Master-Token nur noch für Admin-Endpunkte oder ganz weg |
| S2 | **Kein Self-Service:** Registrierung nur mit Einladung, Worker-URL und Token werden vom Nutzer eingetippt | `accounts.ts`, `account_views.dart:280`, `settings_screen.dart:702` | Store-untauglich | Sign in with Apple / Google, feste Backend-URL im Build (`--dart-define`) |
| S3 | **KI im kostenlosen Kontingent** (Gemini Free, Groq, Cerebras, Mistral „Experiment“, **GitHub Models mit persönlichem Token**, Workers-AI-Freikontingent) | `worker/src/providers.ts`, `docs/einrichtung.md` Abschnitt 2 | Gemini-Bedingungen: für Nutzer in EWR/CH/UK **nur Paid Services**; Gratis-Kontingente dürfen Eingaben auswerten (Art. 9!); GitHub Models ist für Prototyping, nicht Produktion | Ein bezahlter Hauptanbieter (Gemini Paid oder Vertex AI EU), ein bezahlter Fallback; alle Gratis-/Privat-Tokens raus |
| S4 | **Eigener Claude-Key der Nutzer** wird über den Worker durchgereicht (`ownKey`) | `ai_client.dart:442`, `worker/src/anthropic.ts` | Fremdschlüssel durch eigene Infrastruktur = Haftung, Support | im Produkt entfernen |
| S5 | **Rate-Limit weich und nicht atomar** (KV-Zähler, „Grenze schaltet nie die KI ab“), Gäste/Konten 60 Anfragen/Tag, Betreiber unbegrenzt | `worker/src/usage.ts` | Kostenexplosion durch Missbrauch oder Bug; bei bezahlter KI direktes Geldrisiko | Harte Kontingente je Abo-Stufe in Postgres/Durable Object, Budget-Alarm beim KI-Anbieter, Kill-Switch |
| S6 | **Mandantentrennung im Worker nur per Anwendungslogik** (D1: `accounts`, `sessions`, `friendships`, `posts`, `comments`, `scores`, `squads`, `shared_routes` …) | `worker/src/db.ts` | Ein fehlendes `WHERE account_id = ?` = Datenleck zwischen Nutzern; keine RLS in D1 | Postgres mit **Row-Level Security** oder strikte Repository-Schicht mit Tests je Endpunkt |
| S7 | **Geteilte Strecken standardmäßig für alle mit Konto sichtbar** („je Strecke ‚Nur für mich‘“) | `worker/src/shared-routes.ts:3`, AGENTS.md | GPX beginnt oft an der Haustür → Standortdaten öffentlich; widerspricht Privacy by Default (Art. 25 DSGVO) | Standard „privat“, Teilen als bewusste Aktion, Start/Ende automatisch kappen |
| S8 | **Inoffizieller Garmin-Login verarbeitet Fremd-Passwörter** | `garmin_connect_session.dart:158` | Passwort wird zwar nicht gespeichert, läuft aber durch die App; Phishing-ähnliches Muster | entfernen (M8) |
| S9 | **Gesundheitsdaten an KI ohne explizite Art.-9-Einwilligung und ohne Apple-5.1.2(i)-Dialog** | `lib/services/ai/ai_client.dart`, Worker-Tasks `daily_note`, `coach_chat`, `ai_insights` | Seit Nov. 2025 verlangt Apple vor dem Teilen personenbezogener Daten mit Dritt-KI eine klare Offenlegung und Zustimmung | Einwilligungsdialog (Art. 9 Abs. 2 lit. a + Apple 5.1.2(i)), widerrufbar, Protokoll der Einwilligung |
| S10 | **Keine Cloud-Sicherung je Nutzer** – nur lokale Sicherung/Export (`lib/data/backup`) | – | Gerätewechsel = Datenverlust → Support-Tickets, 1-Sterne-Bewertungen | Optionales, Ende-zu-Ende-verschlüsseltes Backup (Phase 2) oder iCloud-/Drive-Datei-Export mit Anleitung |
| S11 | **Mehrere Benutzer auf einem Gerät** (`UserScope`) | `lib/app/user_scope.dart` | Abo gilt je Store-Konto, nicht je lokalem Benutzer → Lizenz-Missbrauch, Komplexität | im Produkt ausblenden (ein Benutzer je Installation) |
| S12 | **Öffentliches Repo** mit vollständiger Logik, Prompts (`worker/src/tasks.ts`) und Entscheidungslogs | GitHub | Wettbewerber kopieren Produkt in Tagen; Kommentare dokumentieren Vorbilder | Repo vor Launch **privat** stellen (GitHub Free erlaubt private Repos; macOS-Minuten für iOS-Builds kosten dann – siehe Dokument 04) |
| S13 | **SideStore-/Android-Download über geheime Pfade** (`/sidestore/<key>/…`, `/android/<key>/…`) | `sidestore.ts`, `android.ts` | Für Store-Vertrieb überflüssig; Schlüssel in Links | nach Store-Launch abschalten |
| S14 | **Logging**: `console.log` als Standard-Logger (`worker/src/types.ts:131`), `observability.enabled: true` | Worker | Gefahr, dass künftige Logs Gesundheitsdaten enthalten | Log-Richtlinie „keine Payloads“, Test, der Log-Ausgaben auf Felder prüft |
| S15 | **`/v1/weather/wind` ohne Anmeldung** | `weather.ts` | gering (öffentliche Daten, Ort auf 0,1° gerundet), aber offener Kostenhebel | Rate-Limit je IP |
| S16 | **Altersgrenze**: Gemini-API-Bedingungen verlangen Nutzer ab 18 | Gemini Additional Terms | App-Altersfreigabe und Onboarding müssen das abbilden | Altersabfrage im Onboarding, Store-Freigabe 17+/18 |

### 3.3 Single-User-Annahmen im Code (Auswahl)

- **Worker-Adresse und Token je Installation konfigurierbar** – das Produkt braucht genau ein Backend.
- **„Betreiber“ vs. „Gast“** (`usage.ts` `isOperator`) – Rollenmodell eines Privatbetreibers, nicht eines SaaS.
- **Saisonmodus** mit fest eingebautem Plan (`season-plan.json`), Disziplinseiten für das eigene Zielrennen.
- **Prompts fest auf Deutsch** und auf den Gründer zugeschnitten (z. B. Saisonphasen-Logik in `tasks.ts`).
- **Diagnose-Screens mit Garmin-Rohantworten** (`RawResponseRecord`) – für Endnutzer verwirrend, Support-Risiko.
- **Keine Telemetrie/Crash-Reporting** – für einen Solo-Betrieb unverzichtbar, sonst sieht man Fehler erst in den
  Bewertungen. Datenschutzfreundlich: Sentry (EU-Region) oder Firebase Crashlytics mit Einwilligung.
- **Keine Abo-/Entitlement-Prüfung** irgendwo im Code.

### 3.4 Zusammenfassung: Muss vor dem ersten Store-Upload erledigt sein

1. M8/M9/S8: inoffiziellen Garmin-Login und Personal-API entfernen.
2. M7: Zwift-Click-Freischalt-Umgehung entfernen (AIronQuads insgesamt aus dem MVP, siehe Dokument 02).
3. M1/M2/M3/M5/M14: Name, Rennkatalog, Body Battery, WHOOP-Skala, TSS-Begriffe ersetzen.
4. S1/S2/S3/S5/S9: Konten, feste Backend-URL, bezahlte KI mit harten Kontingenten, Einwilligungsdialoge.
5. S7/S11/S12: Teilen privat per Standard, Mehrbenutzer ausblenden, Repo privat.
6. Persönliche Inhalte (1.7) entfernen, neue Bundle-/Application-IDs.
