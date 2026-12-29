# Release-Roadmap der Store-Ausgabe

Stand 28.12.2026. Führt vom heutigen Stand bis zur Veröffentlichung und ersetzt den Zeitplan in
`docs/commercialization/05_recht_marketing_und_roadmap.md` (Abschnitt 3); Supabase und RevenueCat von dort sind nicht nötig, der
eigene Worker übernimmt Konten und Abo.

**Zeichen:** ✅ fertig und geprüft · 🟡 fertig, aber noch nicht mit echten Zugängen geprüft · 👤 nur der Betreiber kann es tun ·
⚖️ mit Anwalt oder Steuerberatung · ⏳ später, blockiert den Start nicht.

## 1. Entscheiden und anmelden (👤, dauert am längsten, deshalb zuerst)

| | Schritt | Kosten | Was danach geht |
|---|---|---|---|
| ✅ | **Name gewählt:** Trainbalance (26.12.2026), Untertitel „AI Coach: Training & Food“ | – | Alles andere mit dem Namen |
| ⚖️ | Nachgebildetes Protokoll des „Zwift Click“ und der virtuellen Schaltung: darf es in eine verkaufte App? Sonst dort weglassen | – | Kein Streit mit dem Hersteller |
| 👤⚖️ | Name beim DPMA und EUIPO (TMview) recherchieren, möglichst anmelden | Recherche 0 €, Anmeldung DPMA ab ≈ 290 € | Kein Umbenennen nach dem Start |
| 👤 | Gewerbe anmelden, Nebentätigkeit beim Arbeitgeber klären, Steuerfragen | ≈ 20–60 € | Verträge mit Apple und Google |
| 👤 | Apple Developer Program | 99 $ im Jahr | TestFlight, Abo, Anmelden mit Apple |
| 👤 | Google Play Console | 25 $ einmalig | Interner Test, Abo. Privates Konto: vor dem Start 12 Tester, 14 Tage am Stück |
| 👤 | Bezahlter KI-Zugang mit Vertrag zur Auftragsverarbeitung, dann `AI_PAID_PROVIDERS` | nach Verbrauch, Deckel siehe 4 | KI für Store-Konten |
| 👤 | Anschrift fürs Impressum festlegen (steht öffentlich im Store) | Geschäftsadresse ≈ 10–30 € im Monat | Secrets `OPERATOR_…` |

## 2. App

| | Punkt | Wo |
|---|---|---|
| ✅ | Eigene Ausgabe ohne inoffizielle Zugänge und fremde Marken | `AppEdition`, `store_terms_test.dart` |
| ✅ | Name, Kennung und Symbol an einer Stelle | `store/store.json`, `tool/store_build.dart` |
| ✅ | Deutsch und Englisch, auch Widgets, Siri und Servermeldungen | `l10n_test.dart` |
| ✅ | USA: Meilen und Pfund, amerikanische Schreibweise, Datum und 12-Stunden-Uhr, Lebensmittelsuche nach Land | `units.dart`, `american.dart`, `units_test.dart` |
| ✅ | Einwilligung Gesundheitsdaten, 18+, eigene Einwilligung für KI, Widerruf | `consent_views.dart` |
| ✅ | KI gekennzeichnet: Chat, Tagesnotiz, Empfehlungen, Pläne, geschätzte Nährwerte | `chat_screen.dart` u. a. |
| ✅ | **Niemand kommt daran vorbei:** Nutzungsbedingungen (Store) und „Wichtige Hinweise“ (beide Ausgaben) vor jeder Nutzung, für jeden Benutzer, bei neuem Text erneut | `router.dart`, `notices_screen.dart`, `ConsentKind` |
| ✅ | Hinweis „kein ärztlicher Rat“, Zweck der App, Schutzgrenzen für Gewichtsziele | `consent_views.dart`, `legal_screen.dart`, `GoalRules` |
| ✅ | Rechtliches: Impressum, Datenschutz, AGB, Hilfe, Datenherkunft, Lizenzen | `legal_screen.dart` |
| ✅ | Konto in der App löschen, alle Daten sichern und mitnehmen | `account_views.dart`, `backup_screen.dart` |
| ✅ | Melden, Blockieren, Inhalte entfernen, Konten sperren | `reports.ts`, `report_views.dart` |
| ✅ | Demo mit erfundenen Daten samt Rückweg (auch für die Store-Prüfer) | `demo_section.dart` |
| ✅ | Bitte um ein Update, wenn eine Version nicht mehr zum Server passt | `store_version_service.dart` |
| ✅ | Bitte um eine Bewertung nach Erfolgen (Einheit, voller Ernährungstag, Trophäe), frühestens nach einer Woche und höchstens alle 120 Tage; „App bewerten“ unter Ich (iPhone: `APP_STORE_ID` eintragen) | `review_service.dart` |
| ✅ | Große Schrift, Kontrast, Tap-Flächen | `test/a11y`, `layout_overflow_test.dart` |
| 🟡 | Kaufbildschirm, Testphase, wiederherstellen, Abo verwalten | `features/subscription`; braucht echte Abo-Produkte |
| 🟡 | Anmelden mit Apple und Google | `sso.ts`; braucht echte Schlüssel. Apple auf Android fehlt ⏳ |
| ✅ | Fehlerprotokoll in der App, Teilen nur von Hand | Kein Absturzdienst: Abstürze zeigen App Store Connect und Play Console selbst |

## 3. Bauen und hochladen

| | Punkt | Wo |
|---|---|---|
| ✅ | Bauen ohne Mac, Prüfung auf alte Namen im fertigen Paket | `store.yml`, `check_bundle.sh` |
| 🟡 | Signieren und Hochladen zu TestFlight und als Entwurf in die Play Console | `store.yml` mit Haken „Hochladen“ |
| ✅ | Bricht ab, solange Name, Kennung oder Adressen fehlen | `store/ready.sh` |
| ✅ | Berechtigungen nach den Regeln von Google Play | `store_build.dart` (`_playPermissions`) |
| 👤 | Secrets anlegen | `docs/einrichtung.md`, Abschnitt 10 |

## 4. Server

| | Punkt | Wo |
|---|---|---|
| ✅ | Trennung der Konten, Grenzen je Anschluss und Sitzung, Aufräumen | `guard.ts`, `maintenance.ts` und Tests |
| ✅ | Kosten gedeckelt: 20 KI-Anfragen je Person, 500 für alle zusammen am Tag; Notschalter | `quota.ts`, `docs/betrieb.md` |
| ✅ | Käufe serverseitig geprüft | `purchases.ts` |
| ✅ | Notfallplan: Datenpanne, Wiederherstellen, Schlüssel tauschen | `docs/betrieb.md` |
| 👤 | Bezahlter Cloudflare-Tarif, sobald die freien Grenzen knapp werden | ab 5 $ im Monat |
| ✅ | Kartendienste im Store nur über den eigenen Server, nur mit gewerblicher Erlaubnis, sonst ausgeblendet | `routing.ts`, `docs/decisions.md` |
| 👤⏳ | Routenplaner im Store: Anbieter mit schriftlicher Erlaubnis für Weiterleitung und Zwischenspeicher oder eigener Valhalla-Server | `docs/einrichtung.md`, Abschnitt 8 |

## 5. Recht

| | Punkt | Wo |
|---|---|---|
| ✅ | Entwürfe: Datenschutzerklärung, AGB, Impressum, Hilfe, Kontolöschung, deutsch und englisch | `worker/src/legal.ts` |
| ✅ | Entwürfe: Verzeichnis der Verarbeitungen, technische Maßnahmen, Folgenabschätzung, Store-Angaben | `docs/commercialization/06…` |
| ✅ | Zweckbestimmung: kein Medizinprodukt | `docs/decisions.md`, Rechtliches in der App |
| ✅ | Widerrufsrecht mit Muster und Weg zum Store, auch unter Ich › Abo; Kontaktstelle (DSA), Streitbeilegung (VSBG), Allergien, Verkehr | `legal.ts`, `plus_views.dart` |
| ✅ | Entwurf: eigene Seite zu Gesundheitsdaten für die USA (Washington, Nevada) | `/health-privacy` in `legal.ts` |
| ⚖️ | USA: Gesetze zur Altersprüfung im App Store (Texas, seit 2026 durchsetzbar; Utah und Louisiana prüfen). Die App ist ab 18; klären, ob sie zusätzlich die Alterssignale von Apple und Google abfragen muss | – |
| 👤 | `OPERATOR_EXTRA`: Telefon, USt-IdNr. oder Register, soweit vorhanden | `docs/einrichtung.md` |
| ⚖️ | Klären: Widerrufsbutton (§ 356a BGB) bei Käufen über die Stores, Grundlage der Übermittlung je Anbieter in den USA, Ausnahme für Kleinstunternehmen beim Barrierefreiheitsstärkungsgesetz, Teilnahme an der Streitbeilegung | – |
| ✅ | Quellen zu den Gesundheitsempfehlungen (Apple-Richtlinie 1.4.1): Seite „Wissenschaftliche Quellen“ unter „Rechtliches“, nur im Store | `source_topics.dart` |
| ⚖️ | **Alle Texte prüfen lassen**, Frage nach Datenschutzbeauftragtem klären | – |
| 👤 | Verträge zur Auftragsverarbeitung mit Cloudflare und KI-Anbieter | – |

## 6. Einträge in den Stores

| | Punkt | Wo |
|---|---|---|
| ✅ | Name, Untertitel, Beschreibung, Suchwörter, deutsch und englisch | `store/listing/de.md`, `en.md` |
| ✅ | Bilder mit Überschrift in den verlangten Größen | `store/listing/screenshots.mjs` |
| ✅ | Antworten auf alle Fragebögen und Hinweise für die Prüfer | `store/listing/angaben.md` |
| ✅ | Länder in drei Wellen und Preise je Währung | `store/listing/angaben.md`, „Länder und Preise“ |
| 👤 | Beide Einträge ausfüllen, Abo-Produkte anlegen | `docs/einrichtung.md`, Abschnitt 10 |

## 7. Testen

0. 👤 Store-Fassung vorab in SideStore ansehen (`docs/einrichtung.md`, Abschnitt 11). Kauf, Anmeldung mit Apple oder Google und Apple
   Health gehen dort nicht.
1. 👤 TestFlight und interner Test mit zwei eigenen Geräten: `store/listing/angaben.md`, Abschnitt „Prüfliste vor dem Einreichen“.
2. 👤 Beta mit 12 bis 30 Personen, mindestens 14 Tage. Rückmeldungen als GitHub-Issue, Claude behebt sie.
3. Weiter erst, wenn eine Woche lang nichts Schweres gemeldet wurde und Kauf, Kündigung und Wiederherstellen auf beiden Plattformen
   klappen.

## 8. Einreichen und danach

1. 👤 Repo auf privat stellen, vorher Kosten der Mac-Builds ansehen (öffentliche Repos bauen kostenlos).
2. 👤 Erst iPhone einreichen, Android nach der Pflichtphase der Tester. Rechne mit ein bis drei Runden.
3. 👤 Gestaffelt veröffentlichen (Apple: sieben Tage, Google: 10 %, 50 %, 100 %).
4. In der ersten Woche täglich: Abstürze, Bewertungen, Meldungen, KI-Kosten (`docs/betrieb.md`).
5. ⏳ Landingpage, Rechner fürs Web, Creator-Kooperationen (Dokument 05, Abschnitt 2).

**Abbruchkriterien** stehen in Dokument 04, Abschnitt 6.
