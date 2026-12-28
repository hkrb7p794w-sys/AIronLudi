# Spec: Wesentlich bessere Grafik der 3D-Fahrt in AIronQuads

Stand: 2026-12-28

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
- **Sonne:** fest aus Südwest, 28° hoch, warmes Licht. Zehn Grad wie in der Vorlage machte Täler und Orte zu dunkel. (Annahme)
- **Automatische Stufe statt Einstellung:** Reicht die Leistung nicht, schaltet die Seite selbst zurück. (Annahme)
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
  Coder und UI-Review nehmen `node tool/map3d/shots.mjs`.

## Tickets

### T1: Fundament mit Bausteinen, Prüfstand und unverändertem Bild

- **Status:** offen
- **Abhängig von:** –
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d`, `tool/map3d`, `lib/features/indoor/indoor_map_3d.dart`, `test/features/indoor_map_3d_test.dart`, `.github/workflows/flutter.yml`, `THIRD_PARTY_NOTICES.md`, `.gitignore`

**Ziel:** Die folgenden Tickets können gleichzeitig je eine eigene Datei bearbeiten und ihr Ergebnis auf echten Strecken
ansehen. Das Bild ändert sich noch nicht.

**Kontext:** Bausteine sind klassische Skripte, die sich eintragen:
`(window.rideParts ||= []).push((stage) => ({ … }))`. `stage` entsteht in `stage.js`:
`{ dark, sun: THREE.Vector3 (zur Sonne, Länge 1), light: { sun, sky, ground, fog } (THREE.Color), uniforms: { time, eye, skyMap, fog, viewport }, level }`,
alle Uniforms als `{ value }`; `eye` ist die Kamera in Metern um den Anker, `skyMap` ein Himmelsbild in Rechteckform
(Breite = Himmelsrichtung ab Norden im Uhrzeigersinn, Höhe = −90° bis 90°) oder `null`. Alle Haken eines Bausteins sind freiwillig: `style(style)` vor dem Anlegen
der Karte, `images(map)`, `attach({ map, scene, renderer })`, `arrange({ here, kx, ky, map, breathe })` beim Umbau der
Umgebung (darf Daten sammeln, noch nichts zeigen), `settle(site, ground)` beim Tausch, `before(renderer, camera)` und
`after(renderer, camera)` je Bild vor und nach der Szene, `level(value)`. Dateien: `stage.js`, `sky.js`, `water.js`, `relief.js`,
`rider.js` (Radfahrer aus `world.js`), `film.js`; `sky.js`, `water.js`, `relief.js` und `film.js` tragen sich nur leer ein.
Den Prüfstand gibt es als Vorlage im Auftrag des Hauptagenten.

**Akzeptanzkriterien:**

- [ ] `ride.html` und `indoor_map_3d.dart` laden die neuen Dateien in fester Reihenfolge (Stage, Bausteine, Welt, Fahrt); kein Platzhalter bleibt übrig
- [ ] Wirft ein Haken einen Fehler, fällt nur dieser Baustein aus, die Fahrt läuft weiter, und `console.warn` nennt ihn
- [ ] `three.js` ist weiter 0.188.0 und enthält zusätzlich mindestens `ShaderMaterial`, `RawShaderMaterial`, `MeshStandardMaterial`, `MeshPhysicalMaterial`, `PlaneGeometry`, `DataTexture`, `WebGLRenderTarget`, `FramebufferTexture`, `PMREMGenerator`, `InstancedBufferAttribute`, `ShadowMaterial`, `Vector4`, `Matrix3`, `Raycaster`, `EquirectangularReflectionMapping`, Filter-, Wrap-, Blend- und Tonwert-Konstanten; `tool/map3d/build_three.mjs` erzeugt es neu, ohne dass `node_modules` eingecheckt wird
- [ ] `node tool/map3d/shots.mjs --out <Ordner> [--only alpen,see,stadt,flach,ort,ort-dunkel] [--size 390x780]` zeichnet echte Strecken aus eingecheckten Streckendateien, legt Kartenkacheln in einem Ordner außerhalb des Repos ab und nutzt sie erneut, meldet Seitenfehler mit Exit-Code 1 und endet je Ort nach höchstens 120 s
- [ ] Die sechs Bilder sehen aus wie vor der Änderung
- [ ] `flutter.yml` führt `node --test tool/map3d/*.test.mjs` aus

**Tests:** `test/features/indoor_map_3d_test.dart`: geladene Seite enthält alle Bausteine in der richtigen Reihenfolge und keinen
Platzhalter. `tool/map3d/stage.test.mjs`: Eintragen, Reihenfolge, fehlerhafter Haken, Exporte von `three.js`.

### T2: Berechneter Himmel mit plastischen Wolken

- **Status:** offen
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/sky.js`, `assets/map3d/stage.js`, `assets/map3d/ride.html`, `tool/map3d/sky.test.mjs`

**Ziel:** Der Himmel ist hell um die Sonne, tiefblau oben, dunstig am Horizont und trägt Wolken mit Licht- und Schattenseite.

**Kontext:** Streulicht nach Rayleigh und Mie und durchschrittene Wolken aus 3D-Rauschen (Perlin-Worley-Art) einmal beim
Start in ein Himmelsbild rechnen, in Streifen über mehrere Bilder, damit die Seite nicht stockt. Je Bild nur ein
Bildschirmviereck auf Fernebene hinter allem (`before`), das daraus liest. Das Bild geht als `stage.uniforms.skyMap` an Wasser,
Häuser und Fahrer. Der HTML-Himmel in `ride.html` bleibt als Rückfall, bis das Himmelsbild steht. Die Sonne wechselt hier auf 28° Höhe.

**Akzeptanzkriterien:**

- [ ] Die Sonne steht im Südwesten 28° hoch und ist bei Blick dorthin als heller Fleck mit Hof zu sehen
- [ ] Wolken haben eine helle Sonnenseite und eine graue Unterseite, keine Streifen, keine sichtbare Naht bei Blick nach Norden
- [ ] Himmel am Horizont und Dunst über fernem Gelände (`fog-color`) gehen ohne Kante ineinander über, in allen Richtungen
- [ ] Beim Drehen und Bergauffahren bleibt der Himmel an der Himmelsrichtung stehen
- [ ] Dunkel: Nachthimmel mit Mond und Sternen, Wolken schwach beleuchtet
- [ ] Himmelsbild höchstens 2048 × 1024; scheitert das Rechnen, bleibt der bisherige Himmel

**Tests:** `tool/map3d/sky.test.mjs`: Sonnenrichtung, Blau oben stärker als am Horizont, heller zur Sonne hin, Zuordnung von
Richtung zu Bildpunkt (Nord, Ost, Zenit) samt Naht.

### T3: Wasser mit Wellen, Spiegelung und Ufer

- **Status:** offen
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/water.js`, `tool/map3d/water.test.mjs`

**Ziel:** Seen, Meer und breite Flüsse bewegen sich, spiegeln den Himmel und haben ein Ufer statt einer blauen Fläche mit
Kachelkanten.

**Kontext:** Flächen der Ebene `water` um den Fahrer (mindestens 1,5 km) als Netz auf Wasserhöhe über die Karte legen, die
ferne Fläche von MapLibre im passenden Farbton. Wellen im Shader aus mehreren Richtungen mit echter Geschwindigkeit je Länge
(ω² = g·k), als Neigung der Oberfläche, nicht als bewegtes Netz. Fresnel, Himmel aus `stage.uniforms.skyMap` (ist es `null`:
Himmelsfarbe aus `stage.light.sky`), Glitzern zur Sonne. Weit weg werden die Wellen flacher, damit nichts flimmert.

**Akzeptanzkriterien:**

- [ ] Bilder `see` und `flach`: keine Kachelkanten im Wasser, keine Löcher, kein Flackern mit der Geländefläche
- [ ] Flacher Blick spiegelt den Himmel, steiler Blick zeigt dunkleres Wasser; am Ufer heller und türkis mit schmalem Schaumsaum
- [ ] Mindestens 24 Wellen, nah fein und fern ruhig; die Fläche bewegt sich, solange die Fahrt gezeichnet wird, und hält im Stand an (Akku)
- [ ] Inseln und Löcher in Flächen bleiben Land; Tunnelwasser wird nicht gezeichnet
- [ ] Ohne Wasser in der Nähe entstehen keine Netze und keine Zeichenaufrufe
- [ ] Brücken, Ufer, Bäume und Fahrer verdecken das Wasser richtig

**Tests:** `tool/map3d/water.test.mjs`: Geschwindigkeit je Wellenlänge, Netz einer Fläche mit Insel (Flächeninhalt), Abstand zum
Ufer, Kanten am Kachelrand zählen nicht als Ufer.

### T4: Berge mit Fels, Schnee und feinem Relief

- **Status:** offen
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/relief.js`, `tool/map3d/relief.test.mjs`

**Ziel:** Steile Hänge zeigen Fels, hohe Lagen Schnee, Wiesen haben Struktur statt einer Farbe.

**Kontext:** Eigenes Kachelprotokoll in MapLibre (`maplibregl.addProtocol`), das je Kachel aus denselben Höhendaten (Terrarium, AWS) ein
durchscheinendes Bild rechnet und über den Flächen, aber unter Straßen und Wasser liegt (`style`). Kein weiterer Dienst. Nachbarpunkte am Kachelrand so
behandeln, dass keine Naht bleibt; Rauschen aus Weltkoordinaten. Rechnen in Häppchen oder in einem Worker aus einem Blob.

**Akzeptanzkriterien:**

- [ ] Fels ab etwa 35° Neigung, weicher Übergang, mit waagrechten Schichten und Rinnen in Falllinie; darunter bleibt Wiese oder Wald sichtbar
- [ ] Schnee ab einer Höhe, die mit der geografischen Breite sinkt (Alpen 46,5° N etwa 2 700 m), nie auf Hängen über 50°
- [ ] Flaches Land (Bild `flach`) wird nicht zu Fels, auch nicht durch Rauschen in den Höhendaten
- [ ] Keine Nähte zwischen Kacheln, auch nicht zwischen Zoomstufen in der Nähe
- [ ] Fehlt eine Höhenkachel, bleibt die Stelle durchsichtig; dunkel gedämpfte Farben
- [ ] Eine Kachel blockiert die Seite nie länger als 12 ms am Stück auf der CPU dieses Rechners

**Tests:** `tool/map3d/relief.test.mjs`: Neigung aus Höhen samt Kachelbreite, Grenzen für Fels und Schnee, gleiche Farbe am
gemeinsamen Rand zweier Kacheln, fehlende Daten.

### T5: Häuser, Bäume und Gras mit Material und Schatten

- **Status:** offen
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/world.js`, `tool/map3d/world.test.mjs`

**Ziel:** Orte und Wälder wirken plastisch: Putz, Fenster mit Spiegelung, Dachziegel, Schatten an Wänden und in Kronen.

**Kontext:** Heute `MeshLambertMaterial` mit kleinen gezeichneten Bildern. Physikalische Materialien mit passenden Bildern für Farbe,
Rauheit und Unebenheit, alle beim Start gezeichnet. Umgebungslicht aus `stage.uniforms.skyMap`, sonst wie bisher. Schatten auf dem
Boden liefert weiter die Ebene `shadows`; dazu eine Schattenkarte für Häuser und Bäume im Umkreis von etwa 80 m, die nur neu entsteht,
wenn der Fahrer sich mehr als 10 m bewegt hat. Andere Bausteine rufen in `world.js` die vorhandenen Haken auf, die bleiben.

**Akzeptanzkriterien:**

- [ ] Fassaden: Sockel, Fensterlaibung mit Tiefe, Glas spiegelt den Himmel, Erdgeschoss mit Tür; mindestens vier Fassadenarten, Hochhäuser anders als Wohnhäuser, je Haus immer dieselbe
- [ ] Dächer mit Ziegelrelief, Dachüberstand und Schornstein auf Satteldächern; Flachdächer mit Rand
- [ ] Bäume mit dichterer Krone, hellem Rand gegen die Sonne und dunklerem Inneren, leichte Bewegung im Wind
- [ ] Gras am Wegrand ohne die dunklen Klumpen im heutigen Bild `ort`, fügt sich farblich in die Wiese ein
- [ ] Häuser und Bäume werfen Schatten aufeinander, ohne Streifen oder schwebende Schatten
- [ ] Dunkel: Fenster leuchten warm, nicht alle; höchstens 30 % mehr Dreiecke als vorher

**Tests:** `tool/map3d/world.test.mjs`: Fassadenart je Haus stabil und nach Höhe, Fenster und Tür je Wandlänge, Schornstein nur bei
Satteldach, Grenze der Dreiecke.

### T6: Fahrer, Rad und Straße

- **Status:** offen
- **Abhängig von:** T1
- **UI:** ja
- **Modell:** sonnet
- **Umfang:** normal
- **Dateien:** `assets/map3d/rider.js`, `assets/map3d/ride.js`, `tool/map3d/rider.test.mjs`, `tool/map3d/road.test.mjs`

**Ziel:** Fahrer und Rad, die immer im Bild sind, wirken echt, und die Straße läuft in weichen Kurven über Asphalt mit Struktur.

**Kontext:** Radfahrer heute aus Kugeln und Kapseln mit einfarbigem Material. Die Straße zeichnet MapLibre als Linien der Quelle `route`
aus den rohen Streckenpunkten, deshalb die Ecken. Die Position kommt aus der App und bleibt; geglättet wird nur, was gezeichnet wird.
Vorsicht bei Mustern auf Linien (`line-pattern`): Sie verzerren sich mit der Breite. Geht Struktur auf der Linie nicht sauber, dann als
schmales Netz im Nahbereich, das dem Gelände folgt.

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

**Kontext:** In `after` das fertige Bild samt Karte in eine Textur kopieren (`FramebufferTexture`), Leuchten in halber Auflösung, dann
Tonkurve, warme Lichter und kühle Schatten, leichte Vignette, feines Korn. Fernes Gelände bekommt Dunst schon von MapLibre. Danach den
Zustand von WebGL so hinterlassen, dass MapLibre weiterzeichnet. Stufen: 2 alles, 1 ohne Leuchten, ohne Schattenkarte und Pixeldichte
höchstens 1,5, 0 ohne Filmstufe, einfaches Wasser und Pixeldichte 1. `stage.level` und Haken `level` gibt es seit T1.

**Akzeptanzkriterien:**

- [ ] Himmel und weiße Flächen laufen nicht zu reinem Weiß aus, Schatten nicht zu Schwarz zu; blaue Linie und Trikotfarben bleiben klar
- [ ] Kein Unterschied in Größe oder Lage des Bildes, auch nach Drehen, Vollbild und Wechsel der Pixeldichte
- [ ] Liegt der Mittelwert von 60 Bildern über 28 ms, geht es eine Stufe herunter, frühestens 5 s nach dem Start und nach dem letzten Wechsel; hoch geht es in derselben Fahrt nicht mehr, damit nichts pendelt
- [ ] Pausen, Standbilder und Aufbau der Umgebung zählen nicht als langsame Bilder
- [ ] Kann das Gerät die Textur nicht anlegen, läuft die Fahrt ohne Filmstufe weiter
- [ ] `shots.mjs --level 0|1|2` zeichnet jede Stufe; alle sechs Orte ohne Seitenfehler; `shots.mjs --cost` zeigt je Baustein die Zeit

**Tests:** `tool/map3d/film.test.mjs`: Tonkurve steigend und unter 1, Stufenwechsel (langsam, einzelner Ausreißer, Pause, Sperrzeit,
nie wieder hoch).
