# Betrieb und Notfälle

Für den Betreiber der Store-Ausgabe. Zugänge: Cloudflare (*Workers & Pages › coach-ai*, *D1 › coach-social › Console*), GitHub
(*Settings › Secrets and variables › Actions*). Überall Zwei-Faktor-Anmeldung einschalten.

## Regelmäßig

| Wann | Was |
|---|---|
| täglich in der ersten Woche, dann wöchentlich | Meldungen (Ich › Konto › Meldungen), Abstürze in App Store Connect und Play Console, KI-Verbrauch beim Anbieter |
| monatlich | Cloudflare *Metrics*: Anfragen, D1-Zeilen; Rechnung des KI-Anbieters; Ich › Konto › Nutzungsstatistik ansehen und die Tabelle aufheben |
| jährlich | Schlüssel tauschen, Datenschutztexte und Liste der Empfänger prüfen |

Beim KI-Anbieter ein hartes Ausgabenlimit und eine Warnung per Mail einrichten.

## Notschalter

Als **Variable** in GitHub anlegen, dann *Actions › Worker › Run workflow*; nach etwa zwei Minuten gilt sie. Schneller, wenn es
eilt: denselben Namen in Cloudflare unter *coach-ai › Settings › Variables and Secrets* als **Secret** setzen, das wirkt sofort.
Löschen geht nur in Cloudflare; eine gelöschte GitHub-Variable lässt den Wert dort stehen.

| Lage | Wert |
|---|---|
| KI kostet zu viel oder liefert Unsinn | `AI_OPEN_TOTAL_DAILY_LIMIT` = `0` sperrt sie für alle Store-Konten, eine kleinere Zahl drosselt |
| Einzelne nutzen zu viel | `AI_OPEN_DAILY_LIMIT` senken |
| Alte App-Version macht Fehler | `STORE_MIN_BUILD` = kleinste gute Build-Nummer, dazu `STORE_URL_IOS` und `STORE_URL_ANDROID`; ältere bitten um ein Update |
| Neuer Stand des Servers ist kaputt | *Deployments › Rollback* |

## Konto sperren und entsperren

Sperren: Ich › Konto › Meldungen › „Konto sperren“. Die Person wird abgemeldet. Widerspricht sie, noch einmal ansehen und
gegebenenfalls in der D1-Konsole aufheben:

```sql
DELETE FROM suspensions WHERE account_id = (SELECT id FROM accounts WHERE username = 'name');
```

Entscheidung kurz begründen und der Person mitteilen; das verlangt das EU-Gesetz über digitale Dienste (Art. 17).

## Daten wiederherstellen

D1 hebt frühere Stände von selbst auf (*Time Travel*, im kostenlosen Tarif 7 Tage, im bezahlten 30):

```sh
npx wrangler d1 time-travel info coach-social
npx wrangler d1 time-travel restore coach-social --timestamp=2027-01-31T12:00:00Z
```

Das setzt **die ganze Datenbank** zurück; alles danach geht verloren. Vorher mit `npx wrangler d1 export coach-social --remote
--output=stand.sql` den jetzigen Stand sichern. Die Datei enthält personenbezogene Daten: verschlüsselt ablegen, danach löschen.
In der Zwischenzeit gelöschte Konten nach dem Zurücksetzen erneut löschen.

## Datenpanne (Art. 33 und 34 DSGVO)

Ab dem Moment, in dem du davon weißt, bleiben **72 Stunden** für die Meldung.

1. **Stoppen:** betroffenen Schlüssel sperren (unten), notfalls den Worker unter *Settings › Domains & Routes* abschalten.
2. **Festhalten:** wann bemerkt, was, welche Daten, wie viele Personen, was schon getan ist. Protokolle sichern, bevor sie verfallen.
3. **Bewerten:** Entsteht ein Risiko für die Personen? Im Zweifel ja, denn es geht um Gesundheitsdaten.
4. **Melden** bei der Datenschutzbehörde des eigenen Bundeslands (Online-Formular). Unvollständig melden ist erlaubt, nachreichen
   auch.
5. **Personen benachrichtigen**, wenn das Risiko hoch ist: was passiert ist, was sie tun sollten, wer hilft.
6. **Auch ohne Meldung** Vorfall und Begründung aufschreiben (Art. 33 Abs. 5).

## Schlüssel tauschen

| Schlüssel | Folge beim Tausch |
|---|---|
| KI-Anbieter, Karten, `GOOGLE_PLAY_KEY`, `APPLE_IAP_KEY`, `ASC_KEY` | beim Anbieter neu erstellen, in GitHub ersetzen, Worker neu bereitstellen, alten löschen; niemand merkt etwas |
| `COACH_APP_TOKEN` | private Apps brauchen den neuen Zugang |
| Sitzungen aller Personen | `DELETE FROM sessions;` in D1: Alle melden sich neu an |
| `STORE_KEYSTORE_B64` | nie verlieren: Datei und Passwort zusätzlich außerhalb von GitHub aufbewahren. Mit *Play App Signing* lässt sich der Schlüssel zum Hochladen ersetzen |
