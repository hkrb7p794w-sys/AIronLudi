# 06 – Datenschutz: Entwurf aus dem Code

Stand 25.12.2026, gilt für die **Store-Ausgabe**. Grundlage für die Datenschutzerklärung, das Verzeichnis der
Verarbeitungen, die Folgenabschätzung und die Angaben in den Stores.

> **Kein Rechtsrat und kein fertiger Text.** Was die App tut, steht hier nach dem Code. Rechtsgrundlagen, Fristen und
> Formulierungen prüft eine Anwältin oder ein Anwalt. `[…]` ergänzt der Betreiber, aber **nicht in diesem
> öffentlichen Repo**.

## 1. Was wo liegt

**Auf dem Gerät** (Datenbank, Einstellungen, sicherer Speicher): Profil und Körperdaten, Ernährungstagebuch, Training,
Schlaf, Puls und weitere Werte aus Health oder Health Connect, WHOOP und intervals.icu, aufgezeichnete Strecken,
Einwilligungen mit Zeitpunkt und Textstand. Zugangsdaten nur im sicheren Speicher. Sicherungen legt die Person selbst an;
Android sichert App-Daten außerdem in das Google-Konto der Person, ohne die Zugangsdaten.

**Auf dem Server** (Cloudflare Worker mit D1 und KV), nur mit Konto oder bei Nutzung der Funktion:

| Daten | Wozu | Wie lange |
|---|---|---|
| Benutzername, Anzeigename, Hash des Passworts und des Wiederherstellungscodes | Konto | bis zum Löschen des Kontos |
| Kennung von Apple oder Google | Anmelden | bis zum Löschen des Kontos |
| Sitzungen mit Gerätename, letzter Nutzung | angemeldet bleiben | 180 Tage ohne Nutzung, sonst bis zum Löschen |
| Kaufkennung, Ablaufdatum | Abo prüfen | bis zum Löschen des Kontos |
| Zähler unter dem Hash der Kennung, ohne Inhalte | KI-Grenzen | solange der Zeitraum zählt |
| Freunde, Beiträge, Kommentare, Reaktionen, Punkte, Challenges | Freunde & Liga | bis zum Löschen des Kontos; der Feed zeigt 90 Tage |
| erreichte Trophäen mit Datum (Training, Ernährungstagebuch) | Vergleich unter Freunden | bis zum Abschalten in der App oder Löschen des Kontos |
| geteilte Strecken und Workouts, Squads | Teilen | bis zum Löschen des Kontos |
| geteilte Mahlzeiten; Kochpläne | Teilen per Link | 7 Tage; 90 Tage; beim Löschen des Kontos sofort |
| Meldungen: Art, Grund, kurzer Auszug, wer gemeldet hat und wen | Schutz vor Missbrauch | offen bis zur Entscheidung, danach 90 Tage; beim Löschen eines der beiden Konten sofort |
| Sperre eines Kontos mit Zeitpunkt | Schutz vor Missbrauch | bis zur Aufhebung oder zum Löschen des Kontos (gesperrte Personen: per E-Mail) |
| Uhr-Pakete, gekoppelte Uhr | Karte auf der Uhr | 60 Tage; 1 Jahr; beim Löschen des Kontos sofort |
| Statistik: Summen je Monat, Frage und Antwort, nur nach eigener Einwilligung, keine Zeile je Person | App verbessern, Gesamtzahlen | dauerhaft; nach Monatsende gelöscht: Monate unter 20 Teilnehmenden, Antworten unter 5 |
| Netzadresse als Zähler (nur im Arbeitsspeicher) | Schutz vor Missbrauch | 1 Minute |
| Prüfwert des Anschlusses mit täglich neuem Zufallswert, Zahl der Kartenanfragen | Tagesgrenze der Kartendienste | bis zum Aufräumen nach dem Tag |

KI-Anfragen und Fotos speichert der Server nicht. Protokolle enthalten Fehler und Pfade, keine Inhalte.
Es gibt keine Werbung, kein Tracking und keinen fremden Dienst für Nutzungsstatistik oder Absturzberichte.

## 2. Wer Daten bekommt

| Empfänger | Was | Wann |
|---|---|---|
| Cloudflare | alles, was über den Server läuft | bei Konto, KI, Teilen, Karten, Wind |
| KI-Anbieter (Groq, Cerebras, GitHub Models, Cloudflare Workers AI; Gemini und Mistral erst mit bezahltem Zugang) | Eingabe, Foto, passende Angaben zu Training, Ernährung und Erholung | nur nach Einwilligung, bei KI-Funktionen |
| Apple, Google | Kauf, Anmeldung | bei Abo oder Anmeldung |
| Open Food Facts | Suchwort, Barcode | bei der Lebensmittelsuche |
| Kartendienste über unseren Server (Ortssuche Photon, Wegdaten Overpass, dazu der eingerichtete Routendienst) | Suchwort, Kartenausschnitt, Start, Ziel und Punkte der Strecke, ohne Konto und IP-Adresse | bei Routen |
| OpenFreeMap, Amazon Web Services (Geländedaten) | Kartenausschnitt und IP-Adresse, direkt vom Gerät | bei Karten, AWS nur in 3D |
| MET Norway (Norwegisches Meteorologisches Institut) | Ort auf 0,01° (≈ 1 km) gerundet, über unseren Server | bei Wind und Wetter |
| Freunde, andere Nutzer | was die Person teilt | nur beim Teilen |

## 3. Bausteine für die Datenschutzerklärung

1. **Verantwortlich:** `[Name, Anschrift, E-Mail]`, gegebenenfalls Datenschutzbeauftragte `[…]`.
2. **Gesundheitsdaten:** Verarbeitung nur mit ausdrücklicher Einwilligung (Art. 9 Abs. 2 lit. a DSGVO), erteilt auf dem ersten
   Bildschirm, widerrufbar unter Ich › Allgemein. Der Widerruf wirkt für die Zukunft und löscht nichts.
3. **KI:** eigene Einwilligung vor der ersten Anfrage. Ergebnisse sind Schätzungen, es gibt keine automatische Entscheidung mit
   rechtlicher Wirkung.
4. **Konto, Abo:** nötig für den Vertrag (Art. 6 Abs. 1 lit. b).
5. **Schutz vor Missbrauch** (Grenzen, Sperre nach falschen Anmeldungen): berechtigtes Interesse (Art. 6 Abs. 1 lit. f).
6. **Apple Health und Health Connect:** keine Werbung, kein Verkauf, keine Weitergabe außer den in Abschnitt 2 genannten Fällen.
7. **Rechte:** Auskunft und Mitnahme über die Datensicherung in der App, Löschen des Kontos in der App, Beschwerde bei der
   Aufsichtsbehörde `[…]`.
8. **Übermittlung in Drittländer:** je Anbieter prüfen `[Data Privacy Framework oder Standardvertragsklauseln]`.
9. **Anonyme Statistik:** eigene, freiwillige Einwilligung (aus, bis jemand sie einschaltet), widerrufbar unter Ich › Allgemein. Schon das
   Auslesen vom Gerät braucht sie (§ 25 TDDDG), die groben Angaben zu Ziel, Geschlecht und Training wohl auch nach Art. 9 DSGVO. Inhalt:
   `UsageStatistics.catalog`. Nie enthalten: Gewicht, Erkrankungen, freie Texte, Werte aus Health oder verbundenen Diensten.
   **Zu prüfen:** ob die Summen als anonym gelten, solange ein Monat läuft und erst wenige geantwortet haben.
10. **Verkauf der App:** Summen dürfen mitgehen. Konten und alles mit Personenbezug nur nach Information vorher, mit Zeit zum Löschen, und
   Gesundheitsdaten nur mit neuer Einwilligung gegenüber dem Käufer; wird die Gesellschaft als Ganzes verkauft, bleibt der
   Verantwortliche derselbe. `[mit Anwalt klären]`

## 4. Verzeichnis der Verarbeitungen (Art. 30), Gliederung

| Nr. | Verarbeitung | Betroffene | Kategorien | Empfänger |
|---|---|---|---|---|
| 1 | Konto und Anmeldung | Nutzer | Kontodaten | Cloudflare, Apple, Google |
| 2 | KI-Funktionen | Nutzer | Gesundheitsdaten, Fotos, Texte | Cloudflare, KI-Anbieter |
| 3 | Freunde, Liga, Squads | Nutzer | geteilte Aktivitäten, bei Squads live Position auf der Strecke | Cloudflare, andere Nutzer |
| 4 | Abo | Kunden | Kaufkennung, Laufzeit | Cloudflare, Apple, Google |
| 5 | Karten, Routen, Wetter | Nutzer | Standort, Strecke | Kartendienste, MET Norway |
| 6 | Support | Anfragende | E-Mail, Inhalt | `[E-Mail-Anbieter]` |
| 7 | Anonyme Statistik | Nutzer mit Einwilligung | grobe Angaben, nur Summen | Cloudflare |

Technische Maßnahmen: verschlüsselte Übertragung, Passwörter als PBKDF2-Hash, Sitzungen nur als Hash, Sperre nach falschen
Anmeldungen, Grenzen je Anschluss und Sitzung, tägliches Löschen abgelaufener und verwaister Einträge, Geheimnisse nur als Worker-Secrets, keine Inhalte in Protokollen.

## 5. Folgenabschätzung (Art. 35), Gliederung

1. **Beschreibung:** Abschnitte 1 und 2.
2. **Notwendigkeit:** Daten bleiben auf dem Gerät, die KI bekommt im Standard nur Einordnungen statt Messwerten.
3. **Risiken:**

| Risiko | Schutz heute | Rest |
|---|---|---|
| Gesundheitsdaten beim KI-Anbieter | getrennte Einwilligung, kein Anbieter mit Training | Verträge und Drittland klären |
| falsche KI-Empfehlung | Regeln entscheiden, KI formuliert; Hinweis auf ärztlichen Rat | Texte laufend prüfen |
| Essstörung | Schutzgrenzen `GoalRules`, kein Defizit unter 18 oder bei Untergewicht | Hinweis auf Hilfsangebote prüfen |
| Wohnort über geteilte Strecken | neue Strecken sind privat, geteilt wird nur auf Wunsch | Hinweis beim Teilen: samt Start und Ziel |
| fremder Zugriff auf ein Konto | Hash, Sperre, Sitzungen beendbar | – |

4. **Ergebnis:** `[Bewertung mit Anwalt]`. Ist die Folgenabschätzung Pflicht, braucht es wohl auch eine
   Datenschutzbeauftragte (Dokument 05, 1.2).

## 6. Angaben in den Stores

Beide Stores fragen, was das Gerät **verlässt**. „Verknüpft“ heißt: mit dem Konto verbunden.

| Art | Apple | Google | Zweck |
|---|---|---|---|
| Gesundheit und Fitness | erhoben, verknüpft | erhoben, mit KI-Anbieter geteilt, freiwillig | App-Funktion |
| Fotos (Mahlzeiten) | erhoben | erhoben, geteilt, freiwillig | App-Funktion |
| genauer Standort | erhoben | erhoben, freiwillig | App-Funktion |
| Name, Kennung | erhoben, verknüpft | erhoben | Konto |
| Käufe | erhoben, verknüpft | erhoben | Abo |
| Inhalte der Nutzer (Beiträge, Kommentare, Chat) | erhoben, verknüpft | erhoben, freiwillig | App-Funktion |
| Nutzung der App und grobe Angaben zur Person (Statistik) | erhoben, **nicht** verknüpft | erhoben, freiwillig | Analyse |
| Kontakte, Verlauf, Werbung, Diagnose | nein | nein | – |

Tracking im Sinn von Apple: **nein**. Die Angaben stehen auch in `ios/Runner/PrivacyInfo.xcprivacy`; beides gemeinsam ändern. Löschen: in der App und, für Google, zusätzlich über die **Webseite** `/delete-account` am Worker (`worker/src/legal.ts`).

## 7. Offen vor dem Verkauf

- **Betreiber:** Anbieter für die KI festlegen, Verträge zur Auftragsverarbeitung abschließen, Texte prüfen lassen, Seiten für
  Datenschutz, Impressum, Hilfe und AGB und Kontolöschung freischalten (`worker/src/legal.ts`, `docs/einrichtung.md` Abschnitt 10).
- **Betreiber:** Meldungen zügig prüfen (Ich › Konto › Meldungen, nur mit dem Konto des Betreibers).
