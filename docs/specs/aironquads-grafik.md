# Spec: Wesentlich bessere Grafik der 3D-Fahrt in AIronQuads

Stand: 2026-12-28
Geprüft: 2026-12-29 (2de206a547)

## Ziel

Die 3D-Ansicht der Fahrt sieht aus wie Spielzeug: einfarbige Berge, flaches Wasser mit Kachelkanten, Himmel als
Farbverlauf, platte Fassaden, eckige Straßen. Danach wirkt sie deutlich echter: berechneter Himmel mit plastischen Wolken,
Wasser mit Wellen und Spiegelung, Fels und Schnee an den Bergen, Material und Schatten an Häusern, Bäumen und Fahrer, dazu
eine Filmstufe. Ablauf, Bedienung und Kamera bleiben, und die Fahrt bleibt auf dem Telefon flüssig.

## Entscheidungen

- **Vorlage:** Der Nutzer nennt sechs Techniken für three.js-Spiele (itsflxkzy.com, „jet-prompts“): Geländerauschen,
  physikalische Materialien, Wellen, Streulicht, plastische Wolken, Filmstufe. Übernommen werden die Techniken, nicht der Text.
- **Gelände bleibt echt:** kein erfundenes Gebirge, denn die Strecken sind echt. Statt Erosion zu simulieren, färbt die App
  das echte Gelände nach Neigung und Höhe. (Annahme)
- **Telefon vor Laptop:** Teures wird einmal beim Start in eine Textur gerechnet (Himmel, Wolken) oder je Kachel (Fels).
  Je Bild laufen nur günstige Schritte. (Annahme)
- **Sonne:** Licht und Schatten kommen fest aus Südwest, 28° hoch. Die Kamera zeigt vom Himmel nur etwa 0° bis 13° über dem
  Horizont, deshalb steht die sichtbare Scheibe mit Hof (dunkel: der Mond) in derselben Richtung etwa 9° hoch. Verlauf, Wolken und
  Sterne sind für diesen Ausschnitt gestaltet. (Annahme)
- **Automatische Stufe statt Einstellung:** Reicht die Leistung nicht, schaltet die Seite selbst zurück. (Annahme)
- **Zwei Himmelsbilder:** ein kleines für Spiegelung und Licht, ein feines mit viel Auflösung am Horizont für die Anzeige. (Annahme)
- **Lesbarkeit geht vor:** blaue Linie, Straße, Freunde und Ghost bleiben gut zu erkennen. (Annahme)
- **Dunkles Farbschema** bleibt eine Nachtfahrt, mit Mond, Sternen und erleuchteten Fenstern. (Annahme)

## Nicht im Umfang

- Bewegungsunschärfe und Farbsäume: stören das Lesen der Strecke und kosten Leistung
- Tageszeit und Wetter, Durchfahren von Wolken, Regen
- 2D-Karte, Vorschau der Strecke, neue Einstellungen, neue Datenquellen, Netzabrufe zu weiteren Diensten
- Neue Version von MapLibre oder three.js

## Technischer Kontext

- `assets/map3d/`: `ride.html` (Platzhalter), `ride.js` (Karte, Aufbau der Umgebung, Bewegung), `world.js` (three.js als
  Ebene `world` in MapLibre). `lib/features/indoor/indoor_map_3d.dart` setzt alles zu einer Seite zusammen und lädt sie in
  eine WebView (iOS 18, Android 8). Kein Modulsystem, kein Nachladen, WebGL 2.
- MapLibre 5.24.2 zeichnet Gelände, Straßen, Flächen, danach zeichnet three.js 0.188.0 in **dieselbe** Zeichenfläche mit
  demselben Tiefenpuffer. Die Zeichenfläche ist durchsichtig; der Himmel liegt heute als HTML dahinter.
- Koordinaten in three.js: Meter, x Osten, y Norden, z oben, um einen Ankerpunkt, der alle 120 m wechselt.
- `three.js` ist ein Bündel mit wenigen Exporten; weitere Klassen fehlen dort heute.
- Echte Bilder nur im Browser: Chromium und Playwright sind vorhanden (`require('playwright')`), die Grafik rechnet hier die
  CPU. Ein Bild dauert mehrere Sekunden, die Bildrate sagt nichts über Telefone. Höchstens ein Prüfstand je Agent zugleich.
- `lib` und Dart-Tests sind nur in T1 betroffen. Der Flutter-Prüfstand (`test/screenshots`) zeigt diese Ansicht nicht;
  Coder und UI-Review nehmen `node tool/map3d/shots.mjs`. Fehlende Flutter-Bilder sind hier kein „Muss“; an deren Stelle treten
  die Bilder des Prüfstands.
- **Regeln für WebGL:** In Texturen wird nur in `before` und `after` gerechnet, nie aus einem eigenen `requestAnimationFrame`. Wer über
  mehrere Bilder rechnet, ruft `map.triggerRepaint()`, denn im Stand kommt sonst kein Bild. `setRenderTarget(null)` stellt das
  Ansichtsfenster auf die Größe beim Anlegen des Renderers; `world.js` setzt es deshalb je Bild neu.
- **Hinweise aus T1:** `scene.environment` entsteht erst mit `stage.needEnvironment()`; danach hellt es in three r188 auch jedes
  `MeshLambertMaterial` auf, Lichtstärken also abstimmen. Der Haken `style` ändert den Stil direkt, ein Rückgabewert zählt nicht. Die
  Kamera hat keine Drehung in der View-Matrix: `scene.fog`, `-mvPosition.z`, Sprites und `sizeAttenuation` rechnen falsch, Entfernungen über
  `uniforms.eye` bestimmen. Schattenrichtung und -länge liefert `stage.shadow()`. `drop()` räumt einen ausgefallenen Baustein auf.
  Höhen: `map.queryTerrainElevation` kostet je Aufruf über 0,1 ms; viele Abfragen über `map.terrain.getElevationForLngLatZoom` mit einmal je Umbau
  bestimmter Zoomstufe (wie in `water.js`). Material und Shader beim Umbau behalten, nur Geometrie tauschen; am Stück höchstens etwa 12 ms rechnen.
  `arrange` bekommt auch `widths`, `own` und `mask`. Streckenbilder und Kacheln des Prüfstands: `~/.cache/aironquads-tiles`.
- **Kamera:** Neigung 78°, 36,87° Sichtfeld, Horizont bei etwa 39 % von oben.

## Tickets

### T1: Fundament mit Bausteinen, Prüfstand und unverändertem Bild

- **Status:** erledigt
- **Verbrauch:** 1238116
- **Abhängig von:** –
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d`, `tool/map3d`, `lib/features/indoor/indoor_map_3d.dart`, `test/features/indoor_map_3d_test.dart`, `.github/workflows/flutter.yml`, `THIRD_PARTY_NOTICES.md`, `.gitignore`

**Ziel:** Die folgenden Tickets können gleichzeitig je eine eigene Datei bearbeiten und ihr Ergebnis auf echten Strecken
ansehen. Das Bild ändert sich noch nicht.

**Kontext:** Bausteine sind klassische Skripte, die sich eintragen: `(window.rideParts ||= []).push((stage) => ({ name, … }))`.

- `stage` entsteht in `stage.js`: `{ dark, sun (THREE.Vector3 zur Lichtquelle, Länge 1), light: { sun, sky, ground, fog } (THREE.Color, dazu
  Stärken `sunPower`, `skyPower`), uniforms: { time, eye, skyMap, fog, viewport }, level, setSkyMap(texture) }`, alle Uniforms als `{ value }`.
  `time` in Sekunden, `eye` Kamera in Metern um den Anker. Heutige Werte aus `world.js` und `ride.js` ziehen unverändert dorthin.
- `skyMap`: Rechteckbild, u = atan2(x, y) / 2π modulo 1 (Nord 0, Ost 0,25), v = asin(z) / π + 0,5 (v = 0 unten), `RepeatWrapping` in u,
  RGBA8 in sRGB. T1 liefert einen schlichten Verlauf in den heutigen Farben, T2 ersetzt ihn mit `setSkyMap`. `stage` leitet daraus
  `scene.environment` samt Drehung ab (z ist oben), aber erst ab dem ersten Baustein, der es braucht: Lambert-Material nutzt es nicht.
- Haken, alle freiwillig: `style(style)` vor dem Anlegen der Karte, `images(map)`, `attach({ map, scene, renderer })`,
  `arrange({ here, kx, ky, map, breathe, route })` beim Umbau der Umgebung (`route` = Streckenpunkte in der Nähe; darf Daten sammeln, noch
  nichts zeigen, darf asynchron sein), `settle(site, ground)` beim Tausch, `before(renderer, camera)` und `after(renderer, camera)` je Bild
  vor und nach der Szene, `level(value)`.
- Fahrer: `window.rideRider(stage, scene)` aus `rider.js` gibt `(jersey) => ({ group, body, wheels, pedal(angle), cloth })` zurück;
  `cloth` ist je Fahrer ein eigenes Material, alles andere darf geteilt sein.
- Dateien: `stage.js`, `sky.js`, `water.js`, `relief.js`, `road.js`, `rider.js` (Radfahrer aus `world.js`, alte Kommentare entfallen), `film.js`; `sky.js`,
  `water.js`, `relief.js`, `road.js` und `film.js` tragen sich nur mit Namen ein. Reine Rechenfunktionen legt jeder Baustein unter `window.ride<Name>`
  ab, ohne beim Laden `document`, `maplibregl` oder einen Renderer zu brauchen, damit `node --test` sie über `vm` laden kann.
- Orte des Prüfstands (Start → Ziel, Länge und Breite): alpen 10.2935,46.5325 → 10.45,46.529; see 11.327,47.588 → 11.352,47.572; stadt 9.2155,49.139 →
  9.222,49.146; flach 5.215,52.355 → 5.24,52.36; ort und ort-dunkel 11.09,49.246 → 11.13,49.23. Eine lauffähige Vorlage nennt der Auftrag.
  Playwright über `createRequire` laden. `IndoorMap3d`-Test in Zeile 86 verbietet jedes `{{`, three.js enthält das aber: benannte Platzhalter prüfen.

**Akzeptanzkriterien:**

- [ ] `ride.html` und `indoor_map_3d.dart` laden die neuen Dateien in fester Reihenfolge (Stage, Bausteine, Welt, Fahrt); kein benannter Platzhalter bleibt übrig
- [ ] Wirft ein Haken einen Fehler oder lehnt sein Promise ab, fällt nur dieser Baustein aus, die Fahrt läuft weiter, `console.warn` nennt ihn, und der WebGL-Zustand wird mit `setRenderTarget(null)` und `resetState()` zurückgesetzt
- [ ] Je Bild steht das Ansichtsfenster vor der Szene auf der Größe der Zeichenfläche, auch nach Drehen und Wechsel der Pixeldichte
- [ ] Sonne, Schattenrichtung, Lichtfarben und -stärken und `fog-color` kommen aus `stage`; wer dort ändert, ändert alles
- [ ] `three.js` ist weiter 0.188.0 und enthält alle Exporte des Pakets; `tool/map3d/build_three.mjs` erzeugt es neu, ohne dass `node_modules` eingecheckt wird
- [ ] `node tool/map3d/shots.mjs --out <Ordner> [--only alpen,see,stadt,flach,ort,ort-dunkel] [--size 390x780]` zeichnet echte Strecken aus eingecheckten Streckendateien, legt Kartenkacheln in einem Ordner außerhalb des Repos ab und nutzt sie erneut, meldet Seitenfehler, `console.error` und ausgefallene Bausteine mit Exit-Code 1 und endet je Ort nach höchstens 120 s
- [ ] Die sechs Bilder sehen aus wie vor der Änderung
- [ ] `flutter.yml` führt `node --test tool/map3d/*.test.mjs` aus

**Tests:** `test/features/indoor_map_3d_test.dart`: geladene Seite enthält alle Bausteine in der richtigen Reihenfolge und keinen
Platzhalter. `tool/map3d/stage.test.mjs`: Eintragen, Reihenfolge, fehlerhafter Haken und abgelehntes Promise, Zuordnung von
Richtung zu Bildpunkt, Stichproben der Exporte (`MeshPhysicalMaterial`, `Data3DTexture`, `FramebufferTexture`, `CatmullRomCurve3`).

### T2: Berechneter Himmel mit plastischen Wolken

- **Status:** in Arbeit
- **Verbrauch:** 1056714
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/sky.js`, `assets/map3d/stage.js`, `assets/map3d/ride.html`, `tool/map3d/sky.test.mjs`, `tool/map3d/stage.test.mjs`, `tool/map3d/shots.mjs`

**Ziel:** Der Himmel ist hell um die Sonne, tiefblau oben, dunstig am Horizont und trägt Wolken mit Licht- und Schattenseite.

**Kontext:** Streulicht nach Rayleigh und Mie in JS als Tabelle rechnen, die der Shader liest, damit die Tests das echte Ergebnis belegen.
Plastische Wolken aus 3D-Rauschen (Perlin-Worley-Art) einmal beim Start in ein Anzeigebild rechnen, in Streifen über mehrere
Bilder in `before`. Je Bild nur ein Bildschirmviereck auf der Fernebene hinter allem, dazu günstiges Detailrauschen gegen
Unschärfe. Aus demselben Himmel entsteht das kleine `skyMap` (`stage.setSkyMap`). Der HTML-Himmel in `ride.html` bleibt als Rückfall, bis
das Anzeigebild steht. Das Licht wechselt hier auf 28° Höhe.

**Akzeptanzkriterien:**

- [ ] Licht und Schatten kommen aus 28° Höhe im Südwesten; bei Blick dorthin steht dort eine helle Scheibe mit Hof etwa 9° hoch
- [ ] Wolken im sichtbaren Bereich (0° bis 13°) haben eine helle Sonnenseite und eine graue Unterseite und sind bei 780 Punkten Höhe scharf gezeichnet, ohne Streifen und ohne Naht bei Blick nach Norden
- [ ] Himmel am Horizont und Dunst über fernem Gelände (`fog-color`) gehen ohne Kante ineinander über, in allen Richtungen
- [ ] Beim Drehen und Bergauffahren bleibt der Himmel an der Himmelsrichtung stehen
- [ ] Dunkel: Nachthimmel mit Mond und Sternen, Wolken schwach beleuchtet
- [ ] Anzeigebild höchstens 4096 × 1024 mit mehr Zeilen nahe dem Horizont, `skyMap` höchstens 1024 × 512; beide entstehen auch im Stand; scheitert das Rechnen, bleibt der HTML-Himmel sichtbar

**Tests:** `tool/map3d/sky.test.mjs`: Lichtrichtung, Blau oben stärker als am Horizont, heller zur Sonne hin, Höhenachse des Anzeigebilds hin und
zurück, Nord ohne Naht.

### T3: Wasser mit Wellen, Spiegelung und Ufer

- **Status:** in Arbeit
- **Verbrauch:** 729853
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/water.js`, `tool/map3d/water.test.mjs`

**Ziel:** Seen, Meer und breite Flüsse bewegen sich, spiegeln den Himmel und haben ein Ufer statt einer blauen Fläche mit
Kachelkanten.

**Kontext:** Wasser um den Fahrer (mindestens 1,5 km) als Netz auf Wasserhöhe über die Karte legen. `querySourceFeatures` liefert je Kachel
beschnittene, überlappende Stücke; am einfachsten wie `mask()` in `ride.js` in einen Lageplan rastern, der auch Ufer und Aussparungen trägt. Straßen, Brücken und
die blaue Linie liegen in MapLibre flach auf dem Gelände, das Netz würde sie übermalen. Die
ferne Fläche von MapLibre im passenden Farbton. Wellen im Shader aus mehreren Richtungen mit echter Geschwindigkeit je Länge
(ω² = g·k), als Neigung der Oberfläche, nicht als bewegtes Netz. Fresnel, Himmel aus `stage.uniforms.skyMap` (Platzhalter aus T1, das echte Bild kommt mit T2), Glitzern zur Sonne. Weit weg werden die Wellen flacher, damit nichts flimmert.

**Akzeptanzkriterien:**

- [ ] Bilder `see` und `flach`: keine Kachelkanten im Wasser, keine Löcher, kein Flackern mit der Geländefläche
- [ ] Flacher Blick spiegelt den Himmel, steiler Blick zeigt dunkleres Wasser; am Ufer heller und türkis mit schmalem Schaumsaum
- [ ] Mindestens 24 Wellen, nah fein und fern ruhig; die Fläche bewegt sich, solange die Fahrt gezeichnet wird, und hält im Stand an (Akku)
- [ ] Inseln und Löcher in Flächen bleiben Land; Tunnelwasser wird nicht gezeichnet
- [ ] Ohne Wasser in der Nähe entstehen keine Netze und keine Zeichenaufrufe
- [ ] Straßen und Brücken aus `transportation` und die eigene Strecke (5,6 m und Rand) sind aus dem Wasser ausgespart; Bäume, Häuser, Hügel und Fahrer verdecken es richtig

**Tests:** `tool/map3d/water.test.mjs`: Geschwindigkeit je Wellenlänge, Netz einer Fläche mit Insel (Flächeninhalt), Abstand zum
Ufer, Kanten am Kachelrand zählen nicht als Ufer, Brücke bleibt ausgespart.

### T4: Berge mit Fels, Schnee und feinem Relief

- **Status:** in Arbeit
- **Verbrauch:** 191878
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/relief.js`, `tool/map3d/relief.test.mjs`

**Ziel:** Steile Hänge zeigen Fels, hohe Lagen Schnee, Wiesen haben Struktur statt einer Farbe.

**Kontext:** Eigenes Kachelprotokoll in MapLibre (`maplibregl.addProtocol`), das je Kachel aus denselben Höhendaten (Terrarium, AWS) ein
durchscheinendes Bild rechnet und über den Flächen, aber unter Straßen und Wasser liegt (`style`). Kein weiterer Dienst. Nachbarpunkte am Kachelrand so
behandeln, dass keine Naht bleibt; Rauschen aus Weltkoordinaten. Gerechnet wird in einem Worker aus einem Blob. Die Ebene `relief` gibt es schon (Schummerung),
die neue heißt `rock`. Schneegrenze: 2 700 m + (46,5 − |Breite|) · 110 m, zwischen 300 m und 5 200 m, Übergang ± 150 m mit Rauschen.

**Akzeptanzkriterien:**

- [ ] Fels ab etwa 35° Neigung, weicher Übergang, mit waagrechten Schichten und Rinnen in Falllinie; darunter bleibt Wiese oder Wald sichtbar
- [ ] Schnee ab der Schneegrenze aus dem Kontext, nie auf Hängen über 50°
- [ ] Flaches Land (Bild `flach`) wird nicht zu Fels, auch nicht durch Rauschen in den Höhendaten
- [ ] Keine Nähte zwischen Kacheln, auch nicht zwischen Zoomstufen in der Nähe
- [ ] Fehlt eine Höhenkachel, bleibt die Stelle durchsichtig; dunkel gedämpfte Farben
- [ ] Der Hauptfaden rechnet nichts je Bildpunkt; langsame oder fehlende Kacheln halten `ready` nicht auf; ohne Worker entfällt der Fels

**Tests:** `tool/map3d/relief.test.mjs`: Neigung aus Höhen samt Kachelbreite, Grenzen für Fels und Schnee, gleiche Farbe am
gemeinsamen Rand zweier Kacheln, fehlende Daten.

### T5: Häuser, Bäume und Gras mit Material und Schatten

- **Status:** in Arbeit
- **Verbrauch:** 1970597
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/world.js`, `tool/map3d/world.test.mjs`

**Ziel:** Orte und Wälder wirken plastisch: Putz, Fenster mit Spiegelung, Dachziegel, Schatten an Wänden und in Kronen.

**Kontext:** Heute `MeshLambertMaterial` mit kleinen gezeichneten Bildern. Physikalische Materialien mit passenden Bildern für Farbe,
Rauheit und Unebenheit, alle beim Start gezeichnet. Umgebungslicht aus `scene.environment` (setzt `stage`). Schatten auf dem
Boden liefert weiter die Ebene `shadows`; dazu eine Schattenkarte für Häuser und Bäume im Umkreis von etwa 80 m, die nur neu entsteht,
wenn der Fahrer sich mehr als 10 m bewegt hat. Die Haken und den
Aufruf von `window.rideRider` in `world.js` unverändert lassen. Grasfarben kommen aus `ride.js` (gehört T6) und werden in `world.js` angepasst.

**Akzeptanzkriterien:**

- [ ] Fassaden: Sockel, Fensterlaibung mit Tiefe, Glas spiegelt den Himmel, Erdgeschoss mit Tür; mindestens vier Fassadenarten, Hochhäuser anders als Wohnhäuser, je Haus immer dieselbe
- [ ] Dächer mit Ziegelrelief, Dachüberstand und Schornstein auf Satteldächern; Flachdächer mit Rand
- [ ] Bäume mit dichterer Krone, hellem Rand gegen die Sonne und dunklerem Inneren, leichte Bewegung im Wind
- [ ] Gras am Wegrand ohne die dunklen Klumpen im heutigen Bild `ort`, fügt sich farblich in die Wiese ein
- [ ] Häuser und Bäume werfen Schatten aufeinander, ohne Streifen oder schwebende Schatten
- [ ] Dunkel: Fenster leuchten warm, nicht alle
- [ ] Je naher Baum höchstens 350 Dreiecke, je ferner höchstens 110, je Haus mit vier Wänden höchstens 400

**Tests:** `tool/map3d/world.test.mjs`: Fassadenart je Haus stabil und nach Höhe, Fenster und Tür je Wandlänge, Schornstein nur bei
Satteldach, Grenze der Dreiecke.

### T6: Fahrer, Rad und Straße

- **Status:** offen
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/rider.js`, `assets/map3d/road.js`, `assets/map3d/ride.js`, `tool/map3d/rider.test.mjs`, `tool/map3d/road.test.mjs`

**Ziel:** Fahrer und Rad, die immer im Bild sind, wirken echt, und die Straße läuft in weichen Kurven über Asphalt mit Struktur.

**Kontext:** Radfahrer heute aus Kugeln und Kapseln mit einfarbigem Material. Die Straße zeichnet MapLibre als Linien der Quelle `route`
aus den rohen Streckenpunkten, deshalb die Ecken. Die Position kommt aus der App und bleibt; geglättet wird nur, was gezeichnet wird.
Vorsicht bei Mustern auf Linien (`line-pattern`): Sie verzerren sich mit der Breite. Geht Struktur auf der Linie nicht sauber, dann als
schmales Netz im Nahbereich, das dem Gelände folgt (`road.js`). Ein deckendes Netz verdeckt die blaue Linie und die Randlinien von MapLibre:
entweder nur durchscheinende Körnung, oder das Netz zeichnet diese Linien selbst. Die Rundung liegt als reine Funktion in `road.js`.

**Akzeptanzkriterien:**

- [ ] Fahrer mit glattem Übergang zwischen Rumpf, Schultern, Hüfte und Beinen, Trikot mit Falten und Streifen, Helm mit Öffnungen, Rahmen mit Lack, Felgen und Kette aus Metall
- [ ] Trittbewegung, Neigung in Kurven, Radumdrehung und Farbe von Freunden und Ghost bleiben wie heute
- [ ] Schatten von Fahrer und Rad in ihrer echten Haltung auf der Straße statt einer Ellipse, in Richtung weg von der Sonne
- [ ] Knicke der Strecke sind gerundet, höchstens 1,2 m neben der Aufzeichnung; der Fahrer bleibt auf der Fahrbahn; Serpentinen und Wendepunkte bleiben erhalten
- [ ] Asphalt mit Körnung, Flicken und Fahrspuren im Nahbereich, Randlinie und Mittellinie sauber; blaue Linie weiter gut sichtbar
- [ ] Dunkel: Vorder- und Rücklicht mit Lichtkegel auf der Straße
- [ ] Höchstens 25 000 Dreiecke je Fahrer, Freunde teilen Netze und Material

**Tests:** `tool/map3d/road.test.mjs`: Rundung höchstens 1,2 m Abweichung, Anfang und Ende gleich, gerade Strecke unverändert, doppelte Punkte.
`tool/map3d/rider.test.mjs`: Beinlänge und Fuß auf dem Pedal für alle Kurbelwinkel, Dreiecke, Schattenrichtung.

### T7: Filmstufe und automatische Anpassung an das Gerät

- **Status:** offen
- **Abhängig von:** T2, T3, T4, T5, T6
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d`, `tool/map3d`

**Ziel:** Das Bild bekommt einen einheitlichen Look, und auf schwächeren Telefonen bleibt die Fahrt flüssig.

**Kontext:** In `after` das fertige Bild samt Karte in eine Textur kopieren (`FramebufferTexture` in Größe der Zeichenfläche, `NoColorSpace`), Leuchten in halber Auflösung, dann
Tonkurve, warme Lichter und kühle Schatten, leichte Vignette, feines Korn. Fernes Gelände bekommt Dunst schon von MapLibre. Danach den
Zustand von WebGL so hinterlassen, dass MapLibre weiterzeichnet. Stufen: 2 alles, 1 ohne Leuchten, ohne Schattenkarte und Pixeldichte
höchstens 1,5, 0 ohne Filmstufe, einfaches Wasser und Pixeldichte 1. `stage.level` und Haken `level` gibt es seit T1.

**Akzeptanzkriterien:**

- [ ] Himmel und weiße Flächen laufen nicht zu reinem Weiß aus, Schatten nicht zu Schwarz zu; blaue Linie und Trikotfarben bleiben klar
- [ ] Kein Unterschied in Größe oder Lage des Bildes, auch nach Drehen, Vollbild und Wechsel der Pixeldichte
- [ ] Liegt der Mittelwert von 60 Bildern über 28 ms, geht es eine Stufe herunter, frühestens 5 s nach dem Start und nach dem letzten Wechsel; hoch geht es in derselben Fahrt nicht mehr, damit nichts pendelt
- [ ] Pausen, Standbilder und Aufbau der Umgebung zählen nicht als langsame Bilder
- [ ] Alpha bleibt erhalten: Ohne Himmelsbild ist weiter der HTML-Himmel zu sehen, nie Schwarz
- [ ] Kann das Gerät die Textur nicht anlegen, läuft die Fahrt ohne Filmstufe weiter
- [ ] `shots.mjs --level 0|1|2` zeichnet jede Stufe; alle sechs Orte ohne Seitenfehler; `shots.mjs --cost` zeigt je Baustein die Zeit

**Tests:** `tool/map3d/film.test.mjs`: Tonkurve steigend und unter 1, Stufenwechsel (langsam, einzelner Ausreißer, Pause, Sperrzeit,
nie wieder hoch).
