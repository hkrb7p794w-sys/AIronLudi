# AIronLudi installieren – Anleitungen

Drei Wege, je nach Ausgangslage:

- **A – iPhone, neu:** Die Person hatte noch keine Coach-/AIronLudi-App.
- **B – Umstieg von der bisherigen App:** iPhone (Swift-App „AIronLudi“/„Coach“) bzw. Android (Kotlin-App „IronLudi“).
- **C – Android, neu.**

Alles läuft über den KI-Worker der Betreiberin bzw. des Betreibers (Einrichtung: [`einrichtung.md`](einrichtung.md)).
Niemand sonst braucht ein Konto bei Cloudflare, GitHub oder einem KI-Anbieter. Die Links, die du bekommst, sind
**privat** – nicht weitergeben.

> **Solange die neue App noch getestet wird** (Repo-Variablen `DEPLOY_SIDESTORE`/`DEPLOY_ANDROID` nicht auf `true`),
> liefern SideStore-Quelle und Android-Download-Seite noch die **alte** App. Die neue gibt es dann nur so:
> iPhone – Datei `AIronLudi.ipa` aus dem neuesten Release unter
> <https://github.com/hkrb7p794w-sys/AIronLudi/releases> (in Safari laden, dann SideStore › **My Apps** › **+** › Datei
> wählen); Android – Artefakt `AIronLudi-<Laufnummer>` des letzten Laufs „Android“ in GitHub Actions (nur für die
> Betreiberin bzw. den Betreiber, ZIP entpacken, APK aufs Handy).

---

## A – iPhone, neu

**Vorher bereitlegen:** iPhone mit Code-Sperre und iOS 18 oder neuer, USB-Kabel, WLAN, eine **eigene Apple-ID**
(kostenlos reicht), einmalig einen **Windows-PC oder Mac**. Von der Betreiberin bzw. dem Betreiber zwei Links:
**SideStore-Link** und **Einladungslink**. Dauer: 30–45 Minuten.

### 1. SideStore installieren (einmal, mit Computer)

1. **Am iPhone:** im App Store **LocalDevVPN** installieren, öffnen, **Connect**, VPN erlauben.
2. **Am Computer:**
   - *Windows:* iTunes von Apple installieren (<https://www.apple.com/itunes/download/win64>, sonst die App
     „Apple-Geräte“ aus dem Microsoft Store) und **iloader**
     (<https://github.com/nab138/iloader/releases/latest/download/iloader-windows-x64.msi>).
   - *Mac:* nur **iloader** (<https://github.com/nab138/iloader/releases/latest>, Datei für macOS, in „Programme“
     ziehen; bei „nicht überprüfter Entwickler“: Rechtsklick › Öffnen).
3. iPhone per USB anschließen, am iPhone **Vertrauen** und Code eingeben.
4. **iloader** öffnen › mit der Apple-ID anmelden › iPhone wählen › **Install SideStore (Stable)** › warten bis
   „Success“. Das Kabel kann ab.

### 2. Am iPhone freischalten

1. *Einstellungen › Allgemein › VPN & Geräteverwaltung* › die Apple-ID › **Vertrauen**.
2. *Einstellungen › Datenschutz & Sicherheit › Entwicklermodus* einschalten, Neustart, **Einschalten** bestätigen.
3. **LocalDevVPN** › Connect (bei allen SideStore-Schritten verbunden lassen).
4. **SideStore** öffnen, mit derselben Apple-ID anmelden, *My Apps* › bei SideStore **7 DAYS** antippen.
5. *Sources* › **+** › **SideStore-Link** einfügen › Quelle öffnen › bei **AIronLudi** auf **Installieren**.
6. *SideStore › Settings:* **Background Refresh** an, Mitteilungen erlauben.

### 3. AIronLudi einrichten

1. AIronLudi öffnen, Einrichtung durchgehen (Sportarten, Ziel, Körperdaten). Apple Health erlauben, wenn die Uhr
   Daten liefern soll – es geht auch ohne.
2. Den **Einladungslink** antippen (Nachrichten/WhatsApp) › AIronLudi übernimmt KI-Zugang und Rangliste.
3. *Optional:* *Ich › Konto › Konto erstellen* (für Freunde, Feed, Wettkämpfe; Wiederherstellungscode
   notieren).
4. *Optional:* Garmin unter *Ich › Training und Fitness › Garmin-Konto*, WHOOP darunter (siehe
   [`einrichtung.md`](einrichtung.md), Abschnitte 6 und 7).
5. *Empfohlen:* *Ich › Allgemein › Datensicherung* › Ordner in iCloud Drive wählen.
6. *Optional:* Widgets (Homescreen lange drücken › **+** › AIronLudi) und *Ich › Sperrbildschirm*
   (Live-Aktivitäten für Gym und Ernährung). Knöpfe statt Taschenlampe und Kamera: Sperrbildschirm gedrückt halten ›
   *Anpassen* › *Sperrbildschirm*, unten auf **–**, dann **+** › AIronLudi, z. B. *Mahlzeit erfassen*.
7. *Empfohlen mit Widgets:* Damit sie morgens ohne Öffnen der App die Nacht zeigen, in der **Kurzbefehle**-App unter
   *Automation* › **+** › *Tageszeit* (etwa eine halbe Stunde nach dem Aufstehen, täglich, *Sofort ausführen*, ohne
   Benachrichtigung) die Aktion **Daten aktualisieren** von AIronLudi wählen. Schritt für Schritt in der App unter
   *Ich › Health und Erholung › Datenquellen › Morgens automatisch aktualisieren*.

**Laufend:** Mit kostenloser Apple-ID läuft die App **7 Tage**. Mindestens einmal pro Woche SideStore öffnen
(LocalDevVPN verbunden) › *My Apps* › **Refresh All**. Updates meldet SideStore; *My Apps* › **Update** – die Daten
bleiben.

**Neue Version bauen (seit 24.12.2026 nur auf Abruf):** Auf github.com im Repo *Actions › iOS Build › Run workflow*,
Branch `main`, **Run workflow**. Ist der Lauf grün, meldet SideStore das Update.

---

## B – Umstieg von der bisherigen App

### B1 – iPhone (bisherige Swift-App)

Die neue App hat dieselbe Kennung und ersetzt die alte in SideStore. Sie liest die alte Datenbank aber **nicht**
direkt – deine Daten ziehen über eine **Sicherungsdatei** um. Deshalb unbedingt in dieser Reihenfolge:

1. **In der alten App sichern:** *Ich › Allgemein › Datensicherung* ›
   **„Sicherung teilen oder in ‚Dateien‘ sichern“** › *In Dateien sichern* › z. B. *iCloud Drive* ›
   Datei `IronLudi-Sicherung-<Datum>.json` sichern. (Ist dort schon ein Ordner für die automatische Sicherung
   gewählt, liegt dort zusätzlich `IronLudi-Sicherung.json`.)
2. **Neue App installieren:** SideStore › *My Apps* › bei AIronLudi **Update**, sobald die neue Version in der Quelle
   ist – bzw. während der Testphase die `AIronLudi.ipa` wie oben im Kasten beschrieben.
3. **Sicherung einspielen:** Beim ersten Start auf dem ersten Bildschirm oben **„Sicherung einspielen“** › die Datei aus
   Schritt 1 wählen. (Später geht das auch unter *Ich › Allgemein › Datensicherung ›
   Sicherung einspielen*.) Übernommen werden Gym-Einheiten, Mahlzeiten, Lebensmittel und alle Einstellungen;
   Garmin-Werte holt die App beim nächsten Abruf neu.
4. **Zugänge prüfen:** Die Sicherung enthält aus Sicherheitsgründen keine Schlüssel. Meist übernimmt die neue App
   KI-Zugang, Garmin und Konto aus dem Schlüsselbund; falls nicht:
   - KI: Einladungslink erneut antippen (bzw. als Betreiber:in *Ich › Technik › KI-Worker*, siehe unten),
   - Garmin: *Ich › Training und Fitness › Garmin-Konto* neu anmelden,
   - Konto: *Ich › Konto › Anmelden*.
5. Widgets und Live-Aktivitäten neu einrichten (*Ich › Sperrbildschirm*).

### B2 – Android (bisherige Kotlin-App „IronLudi“)

Die neue App liest die Sicherung der bisherigen Android-App (`IronLudi-Gym-Sicherung-<Datum>.json`) ein:
Trainings, Pläne, eigene Übungen, Mahlzeiten, Favoriten, Lebensmittel, eigene Rezepte, Gewichte, Körperwerte,
Rezept-Wünsche und Mahlzeiten-Erinnerungen. Nicht übernommen werden ein gerade laufendes Training (vorher beenden),
Tagestypen (die neue App leitet sie aus Wochenplan und Training ab) und die Rezeptideen der Woche (neu erstellen).
**Reihenfolge einhalten:**

1. In der alten App ein laufendes Training beenden, dann *Training › Zahnrad › „Sicherung speichern“* (z. B. in
   Google Drive oder „Downloads“). Prüfen, dass die Datei da ist.
2. **Alte App deinstallieren** (erst nach Schritt 1!), dann die neue über den Android-Link installieren. Ein Update
   über die alte App geht nicht: Die neue App ist mit einem anderen Schlüssel signiert (Keystore vom 16.11.2026),
   Android lehnt sie sonst mit „App nicht installiert“ ab.
3. In der neuen App auf dem ersten Bildschirm unter dem Einführungstext **„Sicherung einspielen“** (bzw. später *Ich › KI und
   Automatisierung › Datensicherung › Sicherung einspielen*) › Datei aus Schritt 1 wählen › **Einspielen**. Die App
   schließt sich danach einmal; neu öffnen.
4. **Einrichtung abschließen** (Sportarten, Ziel): Die Android-App kannte kein Profil. Körperwerte und Ernährungsweise
   sind schon eingetragen; Ziel und Tempo wählst du neu, damit die Schutzgrenzen gelten.
5. KI-Zugang: Android-Link erneut öffnen › **„In der App verbinden“**.

---

## C – Android, neu

**Von der Betreiberin bzw. dem Betreiber:** ein **Android-Link** (in deren App unter *Ich › Technik ›
KI-Worker › „Android-Link erstellen“ › „Android-Link teilen“* – je Person ein eigener Link mit eigenem Gastzugang).
Dauer: etwa 5 Minuten, nur das Handy (Android 8 oder neuer).

1. Link in Chrome öffnen › **„App herunterladen“**.
2. Heruntergeladene Datei öffnen. Fragt Android nach „unbekannten Apps“: **Einstellungen** › „Dieser Quelle
   vertrauen“ einschalten › zurück › **Installieren**.
3. Warnt **Google Play Protect**: *Weitere Details* › **Trotzdem installieren**.
4. Zurück auf der Seite **„In der App verbinden“** › AIronLudi öffnet sich und übernimmt den KI-Zugang.
5. Einrichtung durchgehen (Sportarten, Ziel, Körperdaten). Health Connect erlauben, wenn eine Uhr Daten liefern soll –
   es geht auch ohne.
6. *Optional:* Konto, Garmin, WHOOP wie bei A3; Sicherung unter *Ich › KI und Automatisierung ›
   Datensicherung* (Ordner z. B. in Google Drive); laufende Gym-Einheit und „Mahlzeiten heute“ als Mitteilung:
   *Ich › Sperrbildschirm*.

**Aktualisieren:** Gibt es eine neue Version, zeigt AIronLudi oben **„Neue Version … verfügbar“** (geprüft beim Öffnen,
höchstens alle sechs Stunden; nur mit verbundenem KI-Zugang). **„Jetzt laden“** öffnet die Download-Seite – die neue
Version dort genauso installieren wie oben, die Daten bleiben. **„Später“** blendet diese Version aus; die nächste
erscheint wieder. Ganz von selbst installiert Android Apps außerhalb des Play Stores nicht. Ohne Hinweis geht es auch
von Hand: denselben Link wieder öffnen.

---

## So ist die App aufgebaut

| Reiter | Wofür |
|---|---|
| **Heute** | Erholung, Belastung, „Jetzt dran“ (Wochen-, Saison- und Ausdauerplan), Ernährung heute, KI-Empfehlungen |
| **Plan** | Woche, Ausdauerplan, Gym, Routen, Verpflegung (Fuel Planner), Saison |
| **Verlauf** | Aktivitäten nach Wochen (Meine · Freunde); oben rechts **Auswertungen**: Gesundheit, Erholung, Herzfrequenz, Trends, Schlaf, Fitness & Form, Wochenbericht |
| **Ernährung** | Tag, Erfassen, Rezepte, Verpflegung, Woche, Gewicht |
| **Ich** | Benutzer, Konto, Freunde & Liga, KI, alle Einstellungen; unter *Technik* auch „Demo ansehen“ |

## Ausdauerplan: Laufen, Rad/Zwift, Schwimmen

1. *Plan › Ausdauerplan › Plan erstellen:* **Auf ein Ziel** (Wettkampf, Datum, optional Zielzeit h:mm) oder
   **Für einen Zeitraum** (4, 8 oder 12 Wochen). Disziplinen, Trainingstage, Tag der langen Einheit und Zeit je
   Woche wählen. Schwellenwerte (Lauf-Pace, FTP, CSS, Schwellenpuls) eintragen, soweit bekannt – daraus werden die
   Ziele je Schritt.
2. Der Plan passt sich jeden Tag selbst an (nach dem Abruf): härteres Training als geplant, ausgefallene Einheiten
   und schlechte Erholungswerte. Was sich geändert hat und warum, steht unter **Anpassungen**.
3. **An die Uhr:** In einer Einheit **Einheit an Uhr senden** (Garmin-Konto unter *Ich › Training und
   Fitness › Garmin-Konto* nötig) – oder *Automatisch in den Garmin-Kalender* einschalten: Diese und die
   nächsten drei Wochen stehen dann im Garmin-Kalender und werden bei jeder Planänderung ersetzt.
4. **Zwift:** Bei Rad-Einheiten **Für Zwift exportieren (.zwo)**, Datei am PC nach
   `Dokumente\Zwift\Workouts\<Zwift-ID>\` kopieren. In Zwift unter
   *Plan › Eigene Workouts*. **FIT-Datei teilen** gibt es für alle Einheiten.

## Saisonplan: Schwimmen, Laufintervalle und Zwift

*Ich › Training und Fitness › Saison › Saisonplan* (nur im Modus Saisonplan):

1. **Zeitrahmen je Phase** (Standard an): Lange Schwimmeinheiten werden auf die Phase gekürzt (Grundlage 50 min,
   Marathon-Aufbau 45 min, Taper und Regeneration 35 min, Almere 60 min, Entlastungswochen weniger). Tests und
   Technik bleiben; die Einheit zeigt unter **Angepasst**, was gekürzt wurde.
2. **KI prüft den Plan:** *Ich › KI › Daten für eine externe KI exportieren* (oder *Mit Claude auswerten*) enthält die
   letzten 4 und die nächsten 8 Wochen des Saisonplans. Die KI kann Schwimmen, Qualitätslauf, lockere Läufe, Longrun
   und Rad/Zwift einzelner Wochen ändern; beim Übernehmen prüft die App jede Änderung (Grenzen für Umfang und
   Intensität, keine Rennwochen) und zeigt *Bisher*, *Neu* und die Begründung zum Ankreuzen. Unter *Anpassungen der
   KI* stehen alle Änderungen, **Zurücksetzen** stellt den ursprünglichen Plan wieder her.
3. **Automatisch übertragen** (nach jedem Abruf und nach jeder Änderung, immer die nächsten 14 Tage):
   - *Schwimmen an die Uhr* (Standard an): Garmin-Konto unter *Ich › Training und Fitness › Garmin-Konto* nötig.
     Legt das Home-Assistant-Add-on die Schwimmeinheiten noch an, eines von beiden ausschalten.
   - *Qualitätsläufe an die Uhr* (Standard aus).
   - *Rad an Zwift* über **intervals.icu** (kostenloses Konto):
     1. intervals.icu › *Settings* › Feld **Zwift** › **Connect**, mit dem richtigen Zwift-Konto anmelden und
        zustimmen. Geplante Rad-Workouts der jeweils nächsten Woche gehen dann automatisch an Zwift.
     2. intervals.icu › *Settings* › unten *Developer Settings* › **API Key** erzeugen und kopieren.
     3. In AIronLudi unter *intervals.icu (für Zwift)* einfügen › **Speichern und prüfen** („Verbunden als …“).
        Athleten-ID 0 lassen (eigenes Konto).
     4. Die FTP in Zwift, in intervals.icu und unter *Einstellungen › Disziplinen* gleich halten – die Workouts
        stehen in Prozent der FTP. In Zwift steht das heutige Workout auf der Startseite, die kommenden unter
        *Workouts › Custom › Intervals.icu*.
   Der API-Key liegt nur im sicheren Speicher des Geräts (nicht in Sicherungen); **API-Key löschen** entfernt ihn.
   **Jetzt übertragen** startet die Übertragung sofort und zeigt das Ergebnis.

## Routen planen: Laufen und Rad (OpenStreetMap)

1. *Plan › Routen › Neue Route planen:* Start als **Adresse** eingeben (Vorschläge erscheinen beim Tippen,
   Eingabetaste sucht), mit **Aktueller Standort** (fragt einmal nach der Freigabe) oder durch **langes Drücken** auf
   die Karte. Antippen der Karte öffnet sie im Vollbild. Der Knopf ◎ (*Mein Standort*) zeigt dich als blauen Punkt
   und zentriert die Karte – den Start ändert er nicht. Mit dem **Stern** neben der Adresse merkst du einen Ort als
   Favorit (z. B. Zuhause); Favoriten erscheinen beim Antippen der Adresszeile und lassen sich unter *Routen ›
   Favorisierte Orte* umbenennen oder löschen. **Disziplin:** Laufen (Fuß- und Waldwege, Parks), Rennrad (Asphalt), Gravel
   (Schotter, Feld- und Waldwege) oder Spazieren (ruhige Wege und Parks, z. B. Gassi mit dem Hund). **Umgebung:** *Wald & Natur*, *Am Wasser* (Kanäle, Flüsse, Seen;
   ein Rundweg führt zum nächsten Ufer und ein Stück daran entlang), *Straße & Asphalt* oder *Ausgewogener Mix*.
2. **Strecke:** *Rundweg*, *Zum Ziel* (Zieladresse eingeben oder Ziel-Pin setzen; ist es näher als die Wunschdistanz, gibt es einen Umweg – oder *Mit Wunschdistanz* ausschalten: dann der beste Weg direkt zum Ziel, z. B. Lauf zur Arbeit; beim Laufen bevorzugt auf Fuß-, Park- und Uferwegen)
   oder *Richtung* (Himmelsrichtung, offenes Ziel, genau auf die Distanz gekürzt). **Distanz** wählen (der Planer
   trifft sie auf ±2,5 %), optional **Höhenmeter vorgeben**.
3. **Routen vorschlagen:** bis zu drei Varianten – *Direkt & ausgeglichen*, *Höhenmeter-Fokus*, *Grün &
   verkehrsarm* – mit Karte, Richtungspfeilen, Höhenprofil, Anstieg/Abstieg und geschätzter Dauer. **Neu würfeln**
   probiert andere Wege. Solange Vorschläge da sind, kannst du die Karte gefahrlos zoomen und verschieben; einen
   Punkt verschiebst du mit **langem Drücken** (auch im Vollbild) oder **Startpunkt ändern**, ganz neu beginnst du mit ↺ oben rechts.
4. **Aus dem Ausdauerplan:** In einer Einheit *Route dazu planen* – Disziplin und Distanz sind vorbelegt, die
   Route gehört dann zur Einheit. **In Einheit übernehmen:** heute, eine kommende Einheit des Ausdauerplans oder ein anderer Tag – die Route steht
   dann unter *Heute › Route für heute*. **GPX** oder **FIT** öffnet das Teilen-Menü (z. B. Garmin Connect, Komoot,
   Wahoo, Dateien).
5. **Frei planen:** oben auf *Frei planen* umschalten. *Punkte*: Start und weitere Punkte antippen oder über die Lupe als Adresse suchen; *Zeichnen*: mit
   dem Finger eine grobe Linie ziehen. Jeder Abschnitt wird auf echte Wege gelegt; unten stehen Distanz, Höhenmeter
   und Dauer. Einen Punkt antippen wählt ihn: verschieben oder löschen; lange auf die Linie drücken fügt einen Punkt ein. ↶ nimmt die letzte Aktion zurück, ⟳ schließt den Rundweg zum Start, **Speichern** legt die Route ab. Kennt die Karte an einer Stelle keinen Weg (z. B. eine Brücke, die nach einer Baustelle noch als gesperrt
   eingetragen ist), verbindet **Luftlinie** (gerader Pfeil in der Leiste) die nächsten Punkte direkt; einen schon
   gesetzten Abschnitt stellst du um, indem du seinen Endpunkt antippst. Luftlinien sind gestrichelt.
6. **Archiv und Uhr:** Gelaufene bzw. gefahrene Routen wandern ins *Archiv*, sobald am geplanten Tag eine passende
   Aktivität vorliegt (oder per „Als erledigt markieren“). Auf jeder Route stehen Kilometermarken. **An Uhr senden**
   zeigt den Weg je Hersteller: Garmin über Garmin Connect („An Gerät senden“), Apple Watch über eine App mit
   Routen-Import, Coros, Suunto, Polar und Wahoo über ihre Apps. Mit angemeldetem Garmin-Konto (*Ich ›
   Training und Fitness › Garmin-Konto*) legt **Direkt an Garmin Connect senden** den Kurs ohne Datei an; er steht
   dann in Garmin Connect unter *Training › Strecken* – dort „An Gerät senden“, auf der Uhr *Navigation › Kurse*.
   Auf einer Forerunner (z. B. 265): Lauf starten, **UP** halten › *Navigation › Kurse* › Kurs › *Kurs durchführen*.
   Einmalig unter **UP** halten › *Navigation › Alarme* die Alarme **Kursabweichung** und **Abbiegehinweise**
   einschalten, unter *Navigation › Datenseiten* die **Karte** (mit Datenfeld) und ggf. **Höhenprofil**.
   **Karte mit Wegenetz auf der Garmin (AIronLudi-Datenfeld, Forerunner 265/265S):** *An Uhr senden* › **Karte auf
   die Uhr** legt Route, Varianten (±2/±4 km) und die Wege rundherum für die Uhr bereit; unterwegs braucht sie kein
   Handy. Einmalig das Datenfeld installieren und als Datenseite anlegen (`docs/einrichtung.md`, Abschnitt 9) und mit
   *Uhr koppeln* den Code eingeben, den die Karte zeigt. Die Route gilt für den nächsten Lauf, danach vergisst die
   Uhr sie; *Von der Uhr nehmen* löscht sie vorher.
7. **Gassi und unterwegs:** Beim Spazieren gibt es die Wegart *Hundewiese* (die Runde führt über eine). Auf der
   Karte stehen Trinkbrunnen, beim Spazieren auch Hundewiesen und Kotbeutel. Das Lesezeichen oben im Planer speichert
   eine **Vorlage** (z. B. „Gassi 3 km ab Zuhause“), die unter *Routen* mit einem Tipp plant. In einer gespeicherten
   Route zeigt **Route folgen** deinen Standort live, die Restdistanz und vibriert, wenn du von der Route abkommst
   (auch bei gesperrtem Bildschirm – dann als Mitteilung mit Vibration; der Sonnen-Knopf lässt den Bildschirm auf Wunsch an).
8. **Wetter und Wind:** In einer gespeicherten Route steht das Wetter für den geplanten Tag (sonst heute) – Startzeit
   wählen, dann Temperatur, Regen und Wind über die geschätzte Dauer. Hättest du auf einem Rundweg zum Schluss
   Gegenwind, schlägt die App **Richtung umkehren** vor. Mit eingerichtetem Worker (MapTiler) ist die Karte im
   Dunkelmodus dunkel.
9. **Gebiete (optional):** *Plan › Routen › Gebiete anzeigen*. Geschlossene Runden erobern die umschlossene
   Fläche, alle Läufe und Fahrten mit GPS füllen deine Kachel-Karte. Neue Aktivitäten kommen nach jedem Abruf von
   selbst dazu; **Letzte 12 Wochen laden** holt ältere von Garmin (höchstens 15 je Durchgang). Alles bleibt bei
   deinem Benutzer.
10. **Routenvorschläge zu geplanten Läufen:** In jeder Laufeinheit (Ausdauerplan oder Wochenplan) steht ein
   **Routenvorschlag** passend zum Training: Tempo und Intervalle flach, Regeneration flach auf weichem Untergrund,
   lange Läufe als große Runde. **Annehmen** ordnet die Route der Einheit zu, **Ablehnen** zeigt eine andere Runde
   (die abgelehnte kommt nicht wieder). Die Runden wechseln die Richtung, sodass du nicht jede Woche dieselbe Strecke
   läufst. Einstellen unter *Ich › Disziplinen › Laufen › Routenvorschläge*: an/aus, bevorzugtes Gelände (Wald &
   Natur, Am Wasser, Straße & Asphalt oder ausgewogen) und Start der Runden (Favorit, sonst „Zuhause“ oder Standort).

Die Routen kommen von öffentlichen, kostenlosen OSM-Diensten (Valhalla der FOSSGIS, ersatzweise BRouter; passende
Wege über Overpass; Adressen über Photon bzw. Nominatim). Sind sie
überlastet, hilft es, kurz zu warten.

## Laufen und Radfahren aufzeichnen

*Training › Aufzeichnen* zeichnet mit dem GPS des Telefons auf, eine Uhr brauchst du dafür nicht.

1. Laufen, Gehen oder Radfahren wählen; auf Wunsch eine geplante **Route** oder ein **Ziel** (Kilometer oder Minuten).
2. Beim ersten Mal den Standort erlauben: *Beim Verwenden der App* und **Genauer Standort** an. Das reicht auch bei
   gesperrtem Bildschirm.
3. Warten, bis „GPS gut“ dasteht, dann starten. Nach jeder Runde (Laufen 1 km, Rad 5 km) kommt eine Ansage, auch über
   Kopfhörer. Länge und Inhalt stellst du unter *Runden und Ansagen* ein.
4. Beenden: erst **Pause**, dann **Beenden**. Die Aktivität steht ab einer Minute im Verlauf und lässt sich an Garmin,
   Health oder als FIT-Datei (z. B. für Strava) weitergeben.

**Intervalle und Zielpace:** Unter *Intervalle* stellst du Aufwärmen, Wiederholungen, Erholung und Ausklang ein, auf Wunsch
mit Zielpace. Einen Lauf aus dem Plan öffnest du über *Lauf aufzeichnen* auf seiner Seite; die Schritte sind dann schon
drin. Die Stimme sagt jeden Wechsel an und meldet, wenn du deutlich zu schnell oder zu langsam bist. „Nächster“ springt
zum nächsten Schritt.

**Versehentlich beendet?** *Doch weiter aufzeichnen* setzt dieselbe Aktivität fort. Hat das Telefon die App unterbrochen,
steht die Aufzeichnung beim nächsten Öffnen bis zu zwei Stunden lang als Pause in der Leiste; danach geht sie in den
Verlauf.

Die Seite darfst du unterwegs verlassen; über den Reitern bleibt eine Leiste mit Strecke und Zeit. Zeichnest du
gleichzeitig mit einer Garmin-Uhr auf, zählt die Uhr und nichts doppelt.

## Live-Puls im Gym (Pulssender)

1. Brustgurt anlegen oder an der Garmin-Uhr **Herzfrequenz übertragen** einschalten (wo die Funktion steht, hängt
   vom Uhrenmodell ab).
2. *Ich › Training und Fitness › Pulssender › Suchen*, den Sender antippen. Beim ersten Mal fragt das Telefon nach
   der Erlaubnis für Bluetooth.
3. In der Live-Einheit steht dann über den Satzknöpfen dein Puls mit Zone. Verbunden wird nur, solange eine Einheit
   offen ist; reißt die Verbindung ab, verbindet die App von selbst neu oder zeigt **Verbinden**.
4. Beim Beenden speichert die App den Puls mit der Einheit: Durchschnitt, Maximum, Zeit je Zone und Verlauf stehen im
   Abschluss und später unter *Training › Gym* in der Einheit (Abschnitt **Puls**). Mit Apple Health bzw. Health
   Connect gehen die Werte je Minute dorthin mit; beim ersten Mal fragt das Telefon nach der Erlaubnis für
   Herzfrequenz. Unter einer Minute Messung wird kein Puls gespeichert.

**Bei gesperrtem Bildschirm:** Der Puls steht auch auf dem Sperrbildschirm – in der Live-Aktivität (iPhone, auch in
der Dynamic Island) bzw. in der Mitteilung der laufenden Einheit (Android). Er wird etwa alle 5 Sekunden aktualisiert.
Aufzeichnung und „Pause nach Puls“ laufen weiter; unter Android braucht das die Live-Aktivität (*Ich › Training und
Fitness › Gym*), weil die Mitteilung die App wach hält.

**Pause nach Puls:** Unter *Ich › Training und Fitness › Gym › Pause nach Puls* endet die Satzpause, sobald dein Puls
unter die Schwelle gesunken ist (frühestens nach 30 Sekunden, spätestens nach der eingestellten Zeit). In der Pause
steht neben dem Puls „bereit unter …“.

**HRV am Morgen:** Mit Brustgurt unter *Ich › Training und Fitness › Pulssender › HRV am Morgen messen* (oder im
Morgenbericht). Morgens nach dem Aufwachen ruhig liegen oder sitzen, **Messung starten**, 2 Minuten normal atmen.
Die App zeigt die Herzratenvariabilität (RMSSD) und ab 5 Messungen deinen üblichen Bereich. Liefert keine Uhr eine
HRV der Nacht, rechnen Morgenbericht und Erholung mit deiner Messung. Viele Uhren senden beim Übertragen der
Herzfrequenz keine Schlagabstände – dann meldet die App das.

Die Zonen richten sich nach deiner maximalen Herzfrequenz: eigener Wert unter *Ich › Training und Fitness › Laufen ›
Herzfrequenz*, sonst der Wert der Uhr, sonst geschätzt aus dem Alter. Welcher gerade gilt, steht auf der Seite „Pulssender“.

## Für dich als Betreiber:in: KI-Worker in der App eintragen

Nur auf deinem eigenen Gerät (alle anderen nutzen den Einladungs- bzw. Android-Link):

1. *Actions › Worker* in GitHub: im letzten Lauf unter **Summary** steht die Adresse, z. B.
   `https://coach-ai.<subdomain>.workers.dev`.
2. AIronLudi › *Ich › Technik › KI-Worker*: Adresse und **App-Token** (der Wert des Secrets
   `COACH_APP_TOKEN`) eintragen › **Speichern und testen**. Es erscheint ein Gruß der KI mit Anbieter und Modell.
3. Ab dann gibt es dort **„SideStore-Quelle teilen“** und **„Android-Link erstellen“**; Einladungslinks unter
   *Ich › Begleiter & Rangliste*.

## KI kostenlos nutzen

Ohne eigenen Key läuft die KI über die kostenlosen Anbieter im Worker (Gemini, Cerebras, Groq, Mistral, GitHub Models,
Workers AI). Für dich als Betreiber:in gibt es dort kein Tageslimit (Gäste: 60 Anfragen am Tag).

- **Mit Claude auswerten** (*Ich › KI › Mit Claude auswerten*): Vorlage wählen › **In Claude öffnen**. Prompt, Daten
  und Antwortformat liegen dann in der Zwischenablage; in Claude ins Eingabefeld tippen › *Einfügen* › senden. Die
  Antwort kopieren (Kopieren-Symbol), zurück in AIronLudi › **Antwort übernehmen** – die App prüft sie und zeigt, was
  übernommen wird. Kostenlos über dein Claude-Konto (auch im Free-Plan, im Rahmen seiner Nutzungsgrenzen). Ist das
  Kontingent erschöpft: **An andere KI-App senden** (ChatGPT, Gemini …), gleicher Ablauf. Dasselbe geht nach
  *Daten für eine externe KI exportieren* › *Export erstellen*.
- **Wochenanalyse** (*Ich › KI und Automatisierung › KI*, Schalter *Wochenanalyse*, nur mit *KI nutzen: Vollständig*):
  Jeden Montag beim ersten Öffnen oder im Hintergrund wertet die KI die Woche aus; neue Empfehlungen stehen unter
  *Heute › KI-Empfehlungen*, eine Mitteilung meldet sie. Regeln, Ziele und Pläne ändert sie nicht.

## Optional: Claude mit eigenem Anthropic-Key

Wer ein eigenes Konto in der Claude Console hat, kann die KI-Funktionen über Claude laufen lassen – bezahlt über das
eigene Konto, für niemanden sonst nutzbar. Ohne eigenen Key ändert sich nichts.

1. In der Claude Console (platform.claude.com) unter **API Keys** einen Key nur für AIronLudi anlegen und unter
   *Billing* Guthaben aufladen; am besten ein monatliches Ausgabenlimit setzen.
2. AIronLudi › *Ich › KI und Automatisierung › KI › Eigener Claude-Key*: Key einfügen › **Speichern und prüfen**. Die
   App testet beide gewählten Modelle und schaltet den Key beim ersten Mal ein.
3. Modelle wählen: *Einfache Aufgaben* (Standard Claude Haiku 5.5, rund 0,1 Cent je Anfrage) und *Anspruchsvolle
   Analysen* (Standard Claude Opus 5.5, etwa 2–5 Cent). Kosten je Anfrage: *KI › Anbieter und Nutzung*.
4. **Bei leerem Guthaben kostenlos weiter** (Standard an): Ist das Guthaben leer, ein Limit erreicht oder Anthropic
   nicht erreichbar, läuft dieselbe Anfrage automatisch über die kostenlosen Anbieter im Worker.
5. Ausschalten mit dem Schalter oben, **Key löschen** entfernt ihn vom Gerät (bei Anthropic bleibt er gültig).

Mit Claude Max, Ultra oder Team gibt es monatliches API-Guthaben ohne Zusatzkosten (claude.ai › *Einstellungen ›
Abrechnung › API credits*, eine Console-Organisation verknüpfen, dort den Key anlegen). Pro und Free enthalten keins.

Der Key liegt nur im Schlüsselbund bzw. Keystore dieses Geräts und nur für dein Profil, nicht in Sicherungen. Bei
jeder Anfrage geht er verschlüsselt an den KI-Worker, der ihn nur für diese Anfrage an Anthropic weitergibt.

## Wenn etwas hakt

| Problem | Lösung |
|---|---|
| iloader sieht das iPhone nicht | anderes Kabel, iPhone entsperren, „Vertrauen“ erneut bestätigen; Windows: iTunes bzw. „Apple-Geräte“ installiert? |
| AIronLudi fehlt unter *Einstellungen › Apps › Health › Datenzugriff & Geräte* | iOS zeigt die App dort erst, wenn sie Health nutzen darf: *Ich › Health und Erholung* › **Daten aus Apple Health übernehmen** einschalten und erlauben. Schaltet sich der Schalter mit einem Hinweis auf SideStore wieder aus, fehlt der Installation die Health-Berechtigung (SideStore mit kostenloser Apple-ID entfernt sie). Dann geht es ohne Apple Health weiter – Garmin, WHOOP und eigene Einträge funktionieren wie gewohnt. *Ich › Technik › Apple Health* › **Apple Health prüfen** zeigt den Stand |
| AIronLudi öffnet nicht mehr („nicht verfügbar“) | 7 Tage abgelaufen: LocalDevVPN verbinden › SideStore › My Apps › Refresh |
| „KI-Worker ist nicht eingerichtet“ | Einladungslink erneut antippen bzw. *Ich › Technik › KI-Worker* prüfen |
| Android: „App nicht installiert“ | Auf dem Handy ist noch die alte Kotlin-App (anderer Signaturschlüssel): erst sichern, dann deinstallieren (Abschnitt B2). Kommt die Meldung bei einem Update der **neuen** App, fehlten beim Build die Secrets `ANDROID_KEYSTORE_*` – Betreiber:in fragen |
| Foto-Analyse meldet „KI nicht erreichbar … (Fehlercode 502)“ | Kein Bildmodell hat geantwortet. Betreiber:in: Unter *Settings › Secrets and variables › Actions* alle KI-Keys anlegen (`GROQ_API_KEY`, `MISTRAL_API_KEY`, `CEREBRAS_API_KEY`, `GH_MODELS_TOKEN`, `GEMINI_API_KEY` – dieselben Werte wie bisher), dann *Actions › Worker › Run workflow*. `…/v1/health` zeigt, welche Anbieter aktiv sind |
| Kühlschrank-Rezepte melden einen Fehler | Der Worker ist noch nicht neu bereitgestellt (*Actions › Worker › Run workflow*) |
| Prospekt lesen meldet „Unbekannte Aufgabe“ oder lehnt das PDF ab | Worker neu bereitstellen (*Actions › Worker › Run workflow*, ab Version 0.8.0). PDFs liest nur Gemini (`GEMINI_API_KEY`); sonst Screenshots der Seiten wählen |
| Angebote der Woche kommen nicht von selbst („Angebote nicht gefunden“) | Die automatische Suche braucht Worker 0.8.0 oder neuer und Google Gemini (`GEMINI_API_KEY`); mit KI-Anbieter „Datenschutz zuerst“ ist sie aus. Bei KI-Stufe „Nur auf Anfrage“ wird erst beim Erstellen der Rezepte gesucht. Findet die Suche nichts, versucht die App es nach sechs Stunden erneut; „Jetzt suchen“ sucht sofort |
| Rezeptideen wiederholen sich oder „Anderes Gericht vorschlagen“ bringt nichts Neues | Worker neu bereitstellen (*Actions › Worker › Run workflow*, ab Version 0.8.0): Erst dann plant die KI zuerst das Menü der ganzen Woche und kennt beim Tauschen die Gerichte des Plans |
| „Der KI-Worker unterstützt eigene Claude-Keys noch nicht“ | Worker neu bereitstellen (*Actions › Worker › Run workflow*, ab Version 0.7.0) |
| „Anthropic hat deinen Claude-API-Key abgelehnt“ / „Guthaben aufgebraucht“ | Key bzw. Guthaben in der Claude Console prüfen; mit *Bei leerem Guthaben kostenlos weiter* läuft die KI bis dahin über die kostenlosen Anbieter |
| „In der Zwischenablage steht noch der Prompt“ | In Claude die Antwort kopieren (Kopieren-Symbol unter der Antwort), dann erneut *Antwort übernehmen* |
| Claude öffnet sich nicht | Der Prompt liegt trotzdem in der Zwischenablage: Claude selbst öffnen und einfügen, oder *An andere KI-App senden* |

## Datenseiten auf der Garmin (Empfehlung, Forerunner 265)

Ändern: Aktivität öffnen, **UP** halten › Einstellungen der Aktivität › *Datenseiten*, oder in Garmin Connect. Während
eines gesendeten Workouts zeigt die Uhr zusätzlich ihre eigene Workout-Seite.

| Aktivität | Seite 1 | Seite 2 | Seite 3 |
|---|---|---|---|
| Laufen (locker, lang) | Herzfrequenz, HF-Zone, Durchschnittspace, Distanz | AIronLudi-Karte (ein Feld) | Timer, Trittfrequenz, Anstieg gesamt |
| Laufen (Intervalle, Schwelle) | Rundenpace, Schrittdauer (Rest), Herzfrequenz | Rundenzeit, Rundendistanz, Pace der letzten Runde | Timer, Distanz, AIronLudi-Karte als eigene Seite |
| Schwimmen (Becken) | Intervalldistanz, Intervallzeit, Intervallpace | Distanz, Timer, Swolf des Intervalls | Pausentimer, Wiederholung bei |
| Rad | 3-s-Leistung, Herzfrequenz, Trittfrequenz, Schrittdauer (Rest) | Geschwindigkeit, Distanz, Timer | Steigung, Anstieg gesamt, Rundenleistung |
