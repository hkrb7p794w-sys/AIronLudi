# Hinweise zu Fremdcode

## Incyclist (devices)

Die Protokolle für den Zwift Click und die eingebaute Zwift-Schaltung von Smart-Trainern sowie die Übersetzungen der
virtuellen Gänge in `packages/coach_core/lib/src/trainer/` folgen dem Quellcode von
[incyclist/devices](https://github.com/incyclist/devices) (nach Dart übertragen, nicht kopiert).

```
MIT License

Copyright (c) 2021 Incyclist

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Incyclist (services)

Das Lesen von GPX-Dateien, Abstände, Rundkurse, Steigung und die Glättung des Höhenprofils in
`packages/coach_core/lib/src/trainer/` (`gpx_reader.dart`, `indoor_route.dart`, `route_smoothing.dart`) folgen dem
Quellcode von [incyclist/services](https://github.com/incyclist/services) (Stand `ed4e166`, nach Dart übertragen).

```
MIT License

Copyright (c) 2023 Incyclist

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## MapLibre GL JS

`assets/map3d/maplibre-gl.js` und `maplibre-gl.css` (Version 5.24.2, unverändert bis auf den Verweis auf die Source Map)
stammen aus [maplibre/maplibre-gl-js](https://github.com/maplibre/maplibre-gl-js), BSD-3-Clause; voller Text in
`assets/map3d/LICENSE.txt`. Kartendaten © OpenStreetMap-Mitwirkende (ODbL), Schema © OpenMapTiles, Kacheln von
OpenFreeMap; Gelände: Terrain Tiles (Mapzen, AWS Open Data).

## OpenFreeMap / OpenMapTiles

Die Straßenkarte des Routenplaners zeichnet die App selbst (`lib/ui/street_map_painter.dart`) aus Vektorkacheln von
[OpenFreeMap](https://openfreemap.org): Kartendaten © OpenStreetMap-Mitwirkende (ODbL), Schema © OpenMapTiles.

## three.js

`assets/map3d/three.js` (Version 0.188.0, mit esbuild zu einer Datei gebündelt) stammt aus
[mrdoob/three.js](https://github.com/mrdoob/three.js), MIT; voller Text in `assets/map3d/LICENSE-three.txt`.
