# AIronLudi-Watt (Garmin) – virtueller Wattmesser

Connect-IQ-**Datenfeld** für **Edge 540**, **Edge Explore 2** und **Forerunner 265**: zeigt die aktuelle Leistung in
Watt, ohne Hardware-Powermeter. Rad: Fahrphysik aus Geschwindigkeit, Steigung, Masse, Roll- und Luftwiderstand.
Lauf: Laufleistung aus Pace, Steigung und Körpermasse. Ist ein echter Wattmesser gekoppelt (oder liefert die Uhr
selbst Laufleistung), zeigt das Feld standardmäßig dessen Wert („Watt · Sensor“). Die Leistung geht zusätzlich als
eigenes Feld `virtual_power` (W, je Sekunde) und `avg_virtual_power` (Ø der Einheit) in die FIT-Datei – in Garmin
Connect als Diagramm sichtbar. Sie zählt dort bewusst **nicht** als echte Leistung (kein `nativeNum`), damit sie keine
Messwerte eines echten Wattmessers überschreibt und Strava/Trainingsbelastung nicht verfälscht.

| Datei | Inhalt |
|---|---|
| `source/PowerModel.mc` | Physik: reine Funktionen (Rad, Lauf, Luftdichte, Puls-Leistung) |
| `source/PowerEngine.mc` | Filter: Geschwindigkeit, Beschleunigung, Steigung, Glättungsfenster, Ø und Arbeit |
| `source/PowerSettings.mc` | Einstellungen aus der Garmin-Connect-App, mit Grenzen |
| `source/WindForecast.mc` | Windvorhersage über den Worker laden, speichern, Gegenwind aus der Fahrtrichtung |
| `source/CdaCalibration.mc` | Selbstkalibrierung des CdA beim Rollenlassen (Energiebilanz, Median) |
| `source/WorkerConfig.mc` | Worker-Adresse (beim Build eingesetzt) |
| `source/PowerField.mc` | Datenfeld: Darstellung je Feldgröße, FIT-Felder, Timer-Ereignisse |
| `source/PowerTests.mc` | Unit-Tests (`(:test)`, nur im Testbuild) |
| `ci/devices/` | Minimale Gerätebeschreibungen für die Typprüfung ohne Garmin-Zugang (nicht zum Installieren) |

## 1. Physikmodell

Rechenschritt etwa einmal je Sekunde (`compute()`). Eingänge aus `Activity.Info`: `currentSpeed` (am Edge mit
Geschwindigkeitssensor automatisch dessen Wert), `altitude` (barometrisch), `ambientPressure`, `currentCadence`,
`currentHeartRate`, `currentPower`.

### Rad

$$P = \frac{v\,\big(F_\text{roll} + F_\text{grav} + F_\text{accel} + F_\text{aero}\big)}{\eta}$$

| Anteil | Formel | Standard |
|---|---|---|
| Rollwiderstand | $F_\text{roll} = m\,g\,C_{rr}\cos\theta$ | $C_{rr}$ 0,005 (Asphalt normal); Liste 0,004 / 0,005 / 0,008 / 0,012 / 0,020 oder eigener Wert |
| Hangabtrieb | $F_\text{grav} = m\,g\,\sin\theta$ | $\theta$ aus der Steigung $s=\Delta h/\Delta s$: $\cos\theta = 1/\sqrt{1+s^2}$, $\sin\theta = s/\sqrt{1+s^2}$ |
| Beschleunigung | $F_\text{accel} = (m + 1{,}5\,\text{kg})\,a$ | 1,5 kg ≈ Trägheit der Laufräder ($I/r^2$); $a$ gefiltert, auf ±1,5 m/s² begrenzt |
| Luftwiderstand | $F_\text{aero} = \tfrac12\,\rho\,C_dA\,(v+v_w)\,\lvert v+v_w\rvert$ | $C_dA$: eigener Wert, sonst gelernt (Abschnitt „Selbstkalibrierung“), sonst Liste 0,24 / 0,30 / 0,36 (Standard, Oberlenker) / 0,50 / 0,45; $v_w$ Gegenwind aus der Vorhersage (Abschnitt „Wind“) oder fester Wert |
| Antrieb | $\eta = 0{,}975$ | Kette und Lager: Kurbelleistung liegt um diesen Faktor über der Leistung am Rad |

- Masse $m = m_\text{Fahrer} + m_\text{Rad} + m_\text{Ausrüstung}$ (Standard 75 + 9 + 1,5 kg), $g = 9{,}80665$ m/s².
- Luftdichte $\rho = p/(R\,T)$ mit $R = 287{,}058$ J/(kg·K), $p$ = gemessener Luftdruck; fehlt er,
  Standardatmosphäre $p = 101325\,(1 - 2{,}25577\cdot10^{-5}\,h)^{5{,}25588}$. $T$ aus der Einstellung (Standard
  15 °C), weil der Temperatursensor am Handgelenk bzw. in der Sonne zu stark abweicht.
- **Prüfwerte** (auch in den Tests): 30 km/h flach, 85,5 kg → **167 W**; 4 m/s bei 6 % → **238 W**; 30 km/h mit
  20 km/h Gegenwind → **399 W**.

### Lauf

$$P = \text{ECOR}\cdot m\cdot v\cdot \frac{C(i)}{C(0)} + \tfrac12\,\rho\,C_dA\,(v+v_w)^2\,v + m\,v\,a$$

- **ECOR** (mechanische Energiekosten je kg und Meter) 1,04 J/kg/m auf flachem Boden – entspricht den Werten
  gängiger Laufleistungsmesser (Stryd-Skala); einstellbar 0,7–1,4.
- **Steigung:** $C(i) = 155{,}4i^5 - 30{,}4i^4 - 43{,}3i^3 + 46{,}3i^2 + 19{,}5i + 3{,}6$ (Minetti et al. 2002,
  Energiekosten des Laufens bei Steigung $i$, gültig −45 % bis +45 %). Das Verhältnis $C(i)/C(0)$ skaliert die
  flache Leistung: +10 % → ×1,66, −10 % → ×0,60, −20 % → ×0,50 (Minimum); noch steiler bergab steigt der Aufwand
  wieder (Bremsen). So gibt es beim Laufen bergab keine negativen Werte.
- Luftwiderstand mit $C_dA$ 0,24 m² (klein: 12 km/h → 5 W). Masse nur Körpergewicht.
- **Prüfwert:** 12 km/h flach, 70 kg → **248 W**; bei 10 % → **408 W**.
- **Laufdynamik** (Bodenkontaktzeit, vertikale Oszillation) wird nicht verwendet: Sie kommt nur mit HRM-Pro/RD-Pod,
  steht Datenfeldern nicht verlässlich zur Verfügung und ändert die mechanische Leistung nur geringfügig. Die
  Schrittfrequenz nutzt das Feld nicht für die Leistung; die Geschwindigkeit der FR 265 ist bereits durch den
  Beschleunigungssensor gestützt.

### Wind (Standard: Vorhersage)

- **Laden:** Das Feld fragt den eigenen Worker (`GET /v1/weather/wind?lat=…&lon=…`, Ort auf 0,1° ≈ 10 km gerundet).
  Der holt bei Open-Meteo den stündlichen Wind in 10 m Höhe für ein 3×3-Raster um den Ort (Abstand ≈ 28 km) von
  einer Stunde zurück bis acht voraus und schickt ihn als Windvektor (Ost-/Nordanteil in 0,1 m/s). Die Uhr speichert
  das Paket. **Ablauf:** Radprofil öffnen, solange das Handy verbunden ist → Vorhersage da. Unterwegs ohne Handy gilt
  die gespeicherte (bis 30 min nach der letzten Stunde); mit Handy wird alle 15 Minuten nachgeladen, nach einem Fehler
  nach 2 Minuten erneut.
- **Gegenwind:** nächster Rasterpunkt (höchstens ≈ 110 km entfernt), zeitlich linear zwischen den Stunden,
  $v_{w,10} = -(w_\text{Ost}\sin\varphi + w_\text{Nord}\cos\varphi)$ mit der Fahrtrichtung $\varphi$ (GPS-Kurs `track`,
  sonst Kompass). Unter 1 m/s (Stand) kein Wind.
- **Fahrerhöhe:** Wind in 1–1,5 m Höhe ist schwächer als in 10 m (Grenzschicht, logarithmisches Windprofil).
  $v_w = k\cdot v_{w,10}$ mit $k$ je Strecke: offen/Felder 0,65, gemischt 0,5 (Standard), geschützt/Wald/Stadt 0,35.
- **Anzeige** (hohe Felder, Kombi): „Wind +12“ = 12 km/h Gegenwind in Fahrerhöhe, „Wind -8“ = Rückenwind,
  „Wind --“ = keine Vorhersage (dann wird ohne Wind gerechnet).
- **Grenzen:** Böen, Windschatten von Hecken, Wald und Häusern, Seitenwind (erhöht den Luftwiderstand zusätzlich) und
  Fehler der Vorhersage selbst. Der Wind macht den großen systematischen Fehler kleiner, nicht null.
- Alternativ fester Gegenwind (Einstellung) oder aus.

### Selbstkalibrierung des CdA (Standard: an, nur mit Trittfrequenzsensor)

Beim Rollenlassen ist die Tretleistung bekannt: 0 W. Dann muss die verlorene Energie genau Roll- und Luftwiderstand
gedeckt haben. Je Rollabschnitt (Energiebilanz):

$$C_dA = \frac{\tfrac12 (m + 1{,}5)(v_1^2 - v_2^2) - m\,g\,(h_2 - h_1) - C_{rr}\,m\,g\,s}{\sum \tfrac12\,\rho\,v_\text{Luft}\lvert v_\text{Luft}\rvert\,v\,\Delta t}$$

- **Zählt**, wenn die Kurbel seit mindestens 3 s steht, über 20 km/h, Steigung bekannt und zwischen −10 % und +10 %,
  kein echter Wattmesser. Ein Abschnitt braucht ≥ 6 s und ≥ 400 J Luftwiderstandsarbeit je m² und muss einen CdA
  zwischen 0,15 und 0,9 ergeben – starkes Bremsen fällt so heraus.
- **Gelernt** wird der Median der letzten 15 Abschnitte, gültig ab 8 (auch über mehrere Einheiten; auf dem Gerät
  gespeichert). Die Garmin-Connect-App zeigt „Gelernter CdA“ und die Zahl der Abschnitte (nach dem nächsten Abgleich).
- **Vorrang:** eigener CdA > gelernter > Liste. „Gelerntes zurücksetzen“ löscht alles (z. B. neues Rad, andere Haltung).
- Warum Energiebilanz statt Verzögerung: Die gefilterte Beschleunigung hinkt 2–3 s nach und verstärkt GPS-Rauschen
  (Ableitung); in der Nachrechnung lag sie beim Ausrollen rund 6 % daneben. Die Bilanz über den Abschnitt braucht
  keine Ableitung und trifft den CdA auf etwa 2–3 % (flach, bergab und mit Wind).
- Der Rollwiderstand kommt aus der Einstellung „Untergrund“; ein falscher Wert landet zum Teil im CdA. Wind geht mit
  ein (Vorhersage), Restfehler mitteln sich über viele Abschnitte in verschiedene Richtungen heraus.

### Puls-Anker (optional, Standard aus)

GPS-Geschwindigkeit kennt keinen Wind. Ist der Puls-Anker eingeschaltet (Anteil $w$ 1–50 %, dazu FTP, Schwellen- und
Ruhepuls), schätzt das Feld eine Leistung aus dem Puls
$P_\text{HF} = \text{FTP}\cdot\text{clamp}\big(\tfrac{HF - HF_\text{Ruhe}}{HF_\text{Schwelle} - HF_\text{Ruhe}}, 0, 1{,}5\big)$,
glättet sie und die Physik-Leistung über 30 s und verschiebt die Anzeige um $w\cdot(\bar P_\text{HF} - \bar P_\text{Physik})$,
höchstens ±30 % von $\bar P_\text{Physik}$ (mindestens ±15 W). Der Puls reagiert langsam (≈ 30 s) – deshalb nur als Anker
für längere Abschnitte, nicht für Antritte.

## 2. Filter und „so gut wie live“

| Schritt | Verfahren |
|---|---|
| Geschwindigkeit | exponentielle Glättung, $\tau = 1$ s ($\alpha = \Delta t/(\tau + \Delta t)$) |
| Beschleunigung | Ableitung der **geglätteten** Geschwindigkeit, begrenzt (Rad ±1,5, Lauf ±2 m/s²), dann $\tau = 2$ s – GPS-Sprünge erzeugen so keine Watt-Spitzen |
| Höhe | $\tau = 2$ s |
| Steigung | $\Delta h/\Delta s$ zwischen jetzt und der jüngsten der letzten 12 Stützstellen, die mindestens 20 m (Lauf 10 m) zurückliegt; begrenzt auf ±30 %, dann $\tau = 3$ s. Zu wenig Strecke (Stand, sehr langsam): letzte Steigung bleibt |
| Anzeige | gleitender Mittelwert über 1, 3 (Standard), 5, 10 oder 30 s |
| Durchschnitt und Arbeit | nur bei laufendem Timer, Nullen zählen mit (wie Garmins Ø-Leistung), negative Werte als 0 |

- **Stand:** unter 0,8 m/s (Lauf 0,5 m/s) **0 W**; die Beschleunigung wird verworfen, damit beim Anfahren keine
  Spitze aus alten Werten entsteht.
- **Rollen lassen:** Mit Trittfrequenzsensor gilt Kurbel = 0 U/min als 0 W (erst nachdem der Sensor einmal > 0
  gemeldet hat, damit Uhren ohne Sensor nicht immer 0 zeigen).
- **Bergab:** negative Werte werden standardmäßig auf 0 W gesetzt; Einstellung „Bergab negative Watt zeigen“ zeigt
  sie (zum Kalibrieren). Das FIT-Feld ist dafür vorzeichenbehaftet.
- **Lücken** über 5 s (Pause, Neustart): Filter zurücksetzen, Summen bleiben; „Zurücksetzen“ der Aktivität setzt alles
  zurück.
- **Speicher und CPU:** Alle Puffer (2 × 12 und 30 Zahlen) werden einmal angelegt; `compute()` legt keine Objekte an,
  nur Gleitkomma-Rechnung und eine Schleife über höchstens 30 Werte. Die Sportart (`Activity.getProfileInfo()`)
  wird nur beim Start, bei „Timer starten“ und nach geänderten Einstellungen gelesen.

## 3. Anzeige

- Große Zahl mit der größten Zahlenschrift, die in Breite und Höhe des Felds passt; darüber „Watt · 3s“ (bzw.
  „Watt · Sensor“, „Ø Watt“). Kombi-Anzeige (Standard): darunter „Ø 215 W“, in hohen Feldern zusätzlich Steigung und
  Arbeit („+4,2 % · 312 kJ“). Sehr flache Felder zeigen nur die Zahl.
- Rund (FR 265): an den Rändern angeschnittene Felder (`getObscurityFlags`) nutzen nur ¾ der Breite.
- Farben folgen dem Hintergrund des Geräts (Edge hell/dunkel, AMOLED schwarz).
- Ohne Geschwindigkeit und Leistung (vor dem GPS-Fix): „---“.

## 4. Einstellungen (Garmin-Connect-App › Geräte › Connect IQ › AIronLudi-Watt › Einstellungen)

Sportart (Automatisch nach Aktivitätsprofil / Rad / Lauf), Anzeige (Aktuell / Ø / Kombi), Glättung, Körpergewicht,
Radgewicht, Ausrüstung, Untergrund, eigener $C_{rr}$, Fahrposition, eigener $C_dA$, CdA-Kalibrierung (lernen / aus /
zurücksetzen) mit gelerntem Wert und Zahl der Abschnitte (nur Anzeige), Wind (Vorhersage / fest / aus), Strecke
(offen / gemischt / geschützt), Lufttemperatur, fester Gegenwind, Laufökonomie, negative Watt bergab, echten
Wattmesser bevorzugen, Puls-Anker mit FTP, Schwellen- und Ruhepuls, abweichende Worker-Adresse.

Berechtigungen: `Communications` (Windvorhersage über den Worker), `Positioning` (Ort für den Wind; ohne sie liefert
`Activity.Info` keinen Ort), `FitContributor` (FIT-Felder). Die Uhr schickt nur den auf 0,1° gerundeten Ort.

## 5. Bauen, testen, kalibrieren

Bauen (Connect IQ SDK 9.3, Java 21):

```sh
monkeyc -f garmin/power/monkey.jungle -d edge540 -y developer.der -o AIronLudiWatt-edge540.prg -l 3 -w
```

In CI (`.github/workflows/garmin.yml`) für `fr265`, `edge540` und `edgeexplore2`, jeweils normal und als Testbuild
(`--unit-test`, prüft die Tests mit). Artefakt wie bei der Karte (`aironludi-karte` bzw. `aironludi-karte-test`),
Dateien `AIronLudiWatt-<gerät>.prg`. Auf das Gerät: per USB nach `GARMIN/APPS` kopieren, dann im Rad- bzw.
Laufprofil eine Datenseite › Feld *Connect IQ* › *AIronLudi-Watt*.

**Unit-Tests im Simulator** (Garmins Gerätedateien über den SDK-Manager nötig):

```sh
monkeyc -f garmin/power/monkey.jungle -d edge540 -y developer.der -o test.prg -l 3 --unit-test
connectiq &                       # Simulator starten
monkeydo test.prg edge540 -t      # führt alle (:test)-Funktionen aus
```

**Simulator mit Fahrdaten:**

1. Datenfeld starten: `monkeydo AIronLudiWatt-edge540.prg edge540` (ebenso `edgeexplore2`, `fr265`).
2. *Simulation › Activity Data*: Geschwindigkeit, Höhe, Trittfrequenz, Puls und Leistung als Werte oder Verlauf
   vorgeben, *Start*. Prüfen: 30 km/h, konstante Höhe, 85,5 kg → etwa 167 W; Höhe steigen lassen (z. B. 0,5 m/s bei
   8,3 m/s ≈ 6 %) → Leistung steigt um etwa 410 W; Geschwindigkeit 0 → 0 W.
3. *Simulation › FIT Data › Simulate Data* spielt eine aufgezeichnete FIT-Datei ab – am besten eine eigene Fahrt
   **mit** echtem Wattmesser, dabei „Echten Wattmesser bevorzugen“ ausschalten und die Kurve `virtual_power` mit der
   gemessenen Leistung vergleichen.
4. *Settings › Data Field Layout* bzw. *Data Field Size* (je nach Gerät) für kleine und geteilte Felder;
   *Settings › Background Color* für helle Edge-Themen.
5. *File › Edit Persistent Storage › Edit Application.Properties data* ändert die Einstellungen ohne Handy.
6. Wind: Simulator mit Internet, `workerUrl` in den Einstellungen setzen, *Simulation › Activity Data* mit Ort und
   Kurs; die Kombi-Anzeige zeigt „Wind ±…“. Ohne Verbindung „Wind --“.

**Kalibrieren** (einmal auf einer bekannten Strecke, am besten windstill):

- **Ohne Wattmesser (empfohlen): Selbstkalibrierung.** Mit Trittfrequenzsensor bei normalen Fahrten öfter über
  20 km/h rollen lassen (nicht bremsen), z. B. in leichten Gefällen; nach etwa acht Abschnitten gilt der gelernte CdA.
  Schneller geht es auf einer ruhigen, geraden, flachen Straße: fünfmal aus etwa 35 km/h in Rennhaltung ohne Treten
  und Bremsen bis 20 km/h ausrollen, abwechselnd in beide Richtungen.
- Mit fremdem Wattmesser (geliehen): $C_dA$ so wählen, dass der Ø auf einer flachen Hin-und-zurück-Strecke stimmt.
- Bekannter Anstieg (≥ 5 %, ≥ 5 min): dort dominiert die Hangabtriebskraft, Fehler kommen fast nur aus Masse und
  Steigung – Gewichte prüfen.
- Lauf: ECOR so anpassen, dass ein bekanntes Schwellentempo die gewohnte Schwellenleistung ergibt.

Grenzen: Wind (die Vorhersage kennt keine Böen und keinen Windschatten durch Hecken oder Wald), Windschatten in der Gruppe (Leistung zu hoch),
GPS ohne Geschwindigkeitssensor unter Bäumen, barometrische Drift bei Wetterwechsel (kurzfristig ohne Wirkung, weil nur
Höhenänderungen über 20 m zählen).
