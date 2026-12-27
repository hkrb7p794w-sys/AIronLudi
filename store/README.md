# Store-Ausgabe

Name, Kennung und Adressen stehen nur in `store.json`. `prepare.sh` trägt sie im Build ein (`tool/store_build.dart`); die
Änderungen gehören nicht ins Repo. Einrichtung für den Verkauf: `docs/einrichtung.md`, Abschnitt 10.

## Testversion in SideStore

Die Store-Fassung lässt sich vor der Veröffentlichung neben AIronLudi installieren und mit und ohne Abo ausprobieren.

1. In GitHub *Actions › iOS Build › Run workflow*, Branch `main`, bei „Ausgabe“ **store** wählen. Ohne Auswahl entsteht wie
   bisher die private App.
2. Mit der Repo-Variable `DEPLOY_SIDESTORE` = `true` und dem Worker ab Version 0.26.0 steht die Testversion danach als zweite
   App in derselben SideStore-Quelle: *Sources* › Quelle öffnen › **Installieren**. Sonst die `Store.ipa` aus dem GitHub-Release
   (Vorabversion) laden und in SideStore über *My Apps › +* öffnen.
3. Unter *Ich › Technik* Adresse und App-Token des Workers eintragen oder unter *Ich › Konto* mit Benutzername anmelden. Danach
   gehen KI und Freunde.
4. *Ich › Allgemein* › **Testversion: Abo aktiv** schaltet das Abo ein und aus. Der Kaufbildschirm zeigt 7,99 € im Monat und
   49,99 € im Jahr, beim Jahresabo mit 7 Tagen kostenlos; Kaufen und Wiederherstellen kosten nichts. Wiederherstellen findet
   nur ein Abo, das schon einmal aktiv war.

### Grenzen

- **Kauf und Anmeldung mit Apple oder Google** gibt es erst mit TestFlight. Der Worker erfährt vom Test-Abo nichts.
- **Apple Health:** Mit kostenloser Apple-ID entfernt SideStore die Berechtigung. Auch das geht erst mit TestFlight.
- **Höchstens drei Apps** mit kostenloser Apple-ID, SideStore zählt mit. Wie alle Apps dort läuft die Testversion sieben Tage.
- **Links:** Beide Apps melden dieselben Link-Schemata an. Welche App einen Link `coach://…` öffnet, entscheidet iOS.
- **Größe:** Workers KV nimmt höchstens 25 MiB je Datei. Ist die IPA größer, bricht die Bereitstellung mit einer
  Meldung ab; die Datei steht dann nur im GitHub-Release. Ab 24 MiB warnt der Lauf.
- **Aus** sind Update-Hinweis und Bewertungsbitte.

`STORE_TEST` setzt nur dieser Lauf. In `store.json` ist es verboten, und ohne `EDITION=store` startet die App damit nicht.
