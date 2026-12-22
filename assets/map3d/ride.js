// 3D-Ansicht der Fahrt in AIronQuads: Gelände, Häuser und Straßen aus OpenStreetMap, Kamera hinter dem Fahrer.
// Die App ruft window.ride3d.setRoute(...) und window.ride3d.move(...) auf (lib/features/indoor/indoor_map_3d.dart).
(function () {
  const tell = (message) => { if (window.Ride3d) window.Ride3d.postMessage(message); };
  const dark = document.documentElement.dataset.dark === 'true';
  const c = dark
    ? { ground: '#26332a', grass: '#2b3d2d', wood: '#1f3524', farm: '#34382a', town: '#2d3034', sand: '#4a4433', water: '#16344f',
        road: '#4a4d54', edge: '#6b6e75', path: '#5a5040', rail: '#5d5d63', house: ['#4a4a52', '#5b5a63', '#6b6a75'],
        crown: ['#1c3323', '#22402a', '#192c1f'], leaf: ['#26402a', '#2d4a2f', '#223a27'], trunk: '#2e251d',
        roof: ['#4a3029', '#41352e', '#3b3d43'], sky: '#0b1a33', horizon: '#2a3f5f', fog: '#1d2b3d' }
    : { ground: '#c3d6a0', grass: '#a9cc7f', wood: '#86b06a', farm: '#d9d8a0', town: '#d9d6cc', sand: '#ecdfae', water: '#5aa9dc',
        road: '#8b8f96', edge: '#f4f4f0', path: '#cdb891', rail: '#8f8b88', house: ['#ece4d6', '#ddd0bd', '#c9ccd1'],
        crown: ['#3a5f38', '#446b3e', '#335532'], leaf: ['#56803f', '#648d47', '#4a7339'], trunk: '#6b543f',
        roof: ['#a9604a', '#8a6a56', '#86878a'], sky: '#4f9be8', horizon: '#d6e9f8', fog: '#dcebf5' };

  // Breite in echten Metern: ab Zoom 14 verdoppelt jede Stufe die Pixel je Meter (512er-Kacheln, etwa 50° Breite).
  let metersPerPixel20 = 0.0746 * Math.cos((50 * Math.PI) / 180);
  const meters = (value) => ['interpolate', ['exponential', 2], ['zoom'],
    12, ['*', value, 1 / (metersPerPixel20 * 256)], 20, ['*', value, 1 / metersPerPixel20]];
  // Wandfarbe nach Höhe, wenn OpenStreetMap keine kennt; Häuser zwischen Kamera und Fahrer entfallen (showHouses).
  const walls = ['interpolate', ['linear'], ['coalesce', ['get', 'render_height'], 6], 4, ['to-color', c.house[0]], 15, ['to-color', c.house[1]], 50, ['to-color', c.house[2]]];
  // Ausgeblendet heißt: weit über dem Bild; Transparenz je Haus und Filter nach Zustand kennt MapLibre nicht.
  const unlessHidden = (value) => ['case', ['boolean', ['feature-state', 'hidden'], false], 100000, value];
  const height = ['coalesce', ['get', 'render_height'], 6];
  // Dach als dünne Platte in Ziegelrot, Braun oder Grau (hohe Häuser grau); Fassaden kennt OpenStreetMap nicht.
  const buildings = (suffix, from) => [
    { id: `houses${suffix}`, type: 'fill-extrusion', ...from, paint: {
      'fill-extrusion-color': dark ? walls : ['to-color', ['get', 'colour'], walls],
      'fill-extrusion-height': unlessHidden(height),
      'fill-extrusion-base': unlessHidden(['coalesce', ['get', 'render_min_height'], 0]), 'fill-extrusion-vertical-gradient': true } },
    { id: `roofs${suffix}`, type: 'fill-extrusion', ...from, paint: {
      'fill-extrusion-color': ['case', ['>', height, 16], c.roof[2],
        ['match', ['%', ['floor', ['*', 10, height]], 4], 0, c.roof[0], 1, c.roof[1], 2, c.roof[0], c.roof[2]]],
      'fill-extrusion-height': unlessHidden(['+', height, 0.6]), 'fill-extrusion-base': unlessHidden(height) } },
  ];
  // Je Straßenart eine eigene Ebene: Hinge die Breite von den Daten ab, rechnete MapLibre sie je Kachel mit deren Stufe,
  // und die Straßen würden in der Ferne zu schmal.
  const widths = { track: 3, path: 2.2, service: 4, minor: 6, tertiary: 7, secondary: 8, primary: 9, trunk: 11, motorway: 14 };
  const paved = ['service', 'minor', 'tertiary', 'secondary', 'primary', 'trunk', 'motorway'];
  const way = (prefix, kind, color, extra) => ({ id: `${prefix}-${kind}`, type: 'line', source: 'osm',
    'source-layer': 'transportation', minzoom: paved.includes(kind) ? 0 : 14, layout: { 'line-cap': 'round', 'line-join': 'round' },
    filter: ['all', ['==', ['get', 'class'], kind], ['!=', ['get', 'brunnel'], 'tunnel'], ['!=', ['geometry-type'], 'Polygon']],
    paint: { 'line-color': color, 'line-width': meters(widths[kind] + extra) } });
  const round = { 'line-cap': 'round', 'line-join': 'round' };
  const fill = (id, layer, filter, color) => ({ id, type: 'fill', source: 'osm', 'source-layer': layer, filter,
    paint: { 'fill-color': color, 'fill-antialias': false } });
  const empty = { type: 'FeatureCollection', features: [] };
  const line = (coordinates, done) => ({ type: 'Feature', properties: { done }, geometry: { type: 'LineString', coordinates } });

  const style = {
    version: 8,
    sources: {
      osm: { type: 'vector', url: 'https://tiles.openfreemap.org/planet' },
      dem: { type: 'raster-dem', encoding: 'terrarium', tileSize: 256, maxzoom: 14,
        tiles: ['https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png'] },
      photo: { type: 'raster', tiles: ['photo://{z}/{x}/{y}'], tileSize: 256, minzoom: 11, maxzoom: 19 },
      route: { type: 'geojson', data: empty },
      trees: { type: 'geojson', data: empty }, spared: { type: 'geojson', data: empty }, others: { type: 'geojson', data: empty },
    },
    layers: [
      { id: 'ground', type: 'background', paint: { 'background-color': c.ground } },
      fill('town', 'landuse', ['in', ['get', 'class'], ['literal', ['residential', 'commercial', 'industrial', 'retail']]], c.town),
      fill('farm', 'landcover', ['==', ['get', 'class'], 'farmland'], c.farm),
      fill('grass', 'landcover', ['in', ['get', 'class'], ['literal', ['grass', 'wetland']]], c.grass),
      fill('wood', 'landcover', ['==', ['get', 'class'], 'wood'], c.wood),
      fill('sand', 'landcover', ['==', ['get', 'class'], 'sand'], c.sand),
      fill('park', 'park', ['==', ['geometry-type'], 'Polygon'], c.grass),
      fill('water', 'water', ['!=', ['get', 'brunnel'], 'tunnel'], c.water),
      { id: 'river', type: 'line', source: 'osm', 'source-layer': 'waterway', filter: ['!=', ['get', 'brunnel'], 'tunnel'],
        layout: round, paint: { 'line-color': c.water, 'line-width': meters(4) } },
      way('road', 'path', c.path, 0), way('road', 'track', c.path, 0),
      { id: 'rail', type: 'line', source: 'osm', 'source-layer': 'transportation', minzoom: 13,
        filter: ['==', ['get', 'class'], 'rail'], paint: { 'line-color': c.rail, 'line-width': meters(2.5) } },
      ...paved.map((kind) => way('edge', kind, c.edge, 0.8)), ...paved.map((kind) => way('road', kind, c.road, 0)),
      { id: 'photo', type: 'raster', source: 'photo', paint: { 'raster-fade-duration': 0, 'raster-saturation': 0.12,
        'raster-contrast': 0.08, 'raster-brightness-min': dark ? 0 : 0.12, 'raster-brightness-max': dark ? 0.38 : 1 } },
      { id: 'route-edge', type: 'line', source: 'route', layout: round, filter: ['!', ['get', 'done']],
        paint: { 'line-color': '#ffffff', 'line-width': meters(2.6) } },
      { id: 'route', type: 'line', source: 'route', layout: round,
        paint: { 'line-color': ['case', ['get', 'done'], '#9cc4ff', '#1e7bff'], 'line-width': meters(1.8) } },
      ...buildings('', { source: 'osm', 'source-layer': 'building', minzoom: 14, filter: ['!=', ['get', 'hide_3d'], true] }),
      ...buildings('-near', { source: 'spared' }),
      { id: 'trees', type: 'fill-extrusion', source: 'trees',
        paint: { 'fill-extrusion-color': ['get', 'color'], 'fill-extrusion-height': ['get', 'top'], 'fill-extrusion-base': ['get', 'base'] } },
      { id: 'others', type: 'circle', source: 'others', paint: { 'circle-radius': 9, 'circle-color': ['get', 'color'],
        'circle-stroke-color': '#ffffff', 'circle-stroke-width': 3, 'circle-translate': [0, -12] } },
    ],
    terrain: { source: 'dem', exaggeration: 1 },
    light: { anchor: 'map', position: [1.4, 210, 40], intensity: dark ? 0.25 : 0.4 },
    sky: { 'sky-color': c.sky, 'horizon-color': c.horizon, 'fog-color': c.fog, 'sky-horizon-blend': 0.7,
      'horizon-fog-blend': 0.6, 'fog-ground-blend': 0.6, 'atmosphere-blend': 0 },
  };

  let map, route = [], along = [], shown = null, from = null, to = null, started = 0, ready = false, treesAt = null, trees = [], hidden = null, houses = [], flat = new Set(), blocked = null, running = false;
  const duration = 1000;

  const area = (polygon) => {
    const xs = polygon[0].map((p) => p[0]), ys = polygon[0].map((p) => p[1]);
    return { polygon, box: [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)] };
  };
  const contains = ({ polygon, box }, x, y) => {
    if (x < box[0] || x > box[2] || y < box[1] || y > box[3]) return false;
    let hit = false;
    for (const ring of polygon) {
      for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        const [xi, yi] = ring[i], [xj, yj] = ring[j];
        if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) hit = !hit;
      }
    }
    return hit;
  };

  function collectHouses(here, kx, ky) {
    houses = [];
    blocked = null;
    for (const house of map.querySourceFeatures('osm', { sourceLayer: 'building' })) {
      if (house.id === undefined) continue;
      for (const polygon of house.geometry.type === 'Polygon' ? [house.geometry.coordinates] : house.geometry.coordinates) {
        const [lng, lat] = polygon[0][0];
        if (house.properties.hide_3d || Math.abs(lng - here.lng) * kx > 1500 || Math.abs(lat - here.lat) * ky > 1500) continue;
        houses.push({ ...area(polygon), id: house.id, properties: house.properties, height: house.properties.render_height ?? 6 });
      }
    }
  }

  /// Häuser in der Sichtlinie von der Kamera (rund 115 m hinter und 24 m über dem Fahrer) weglassen. Die Kacheln fassen
  /// viele Häuser zu einem Objekt zusammen: Das Objekt wird ausgeblendet, seine übrigen Häuser zeichnet `spared`.
  function showHouses() {
    const at = to || shown, angle = (at.bearing * Math.PI) / 180;
    const kx = 111320 * Math.cos((at.lat * Math.PI) / 180), ky = 110540, blocking = new Set();
    for (let back = 0; back <= 125; back += 5) {
      for (const side of [-6, 0, 6]) {
        const lng = at.lng + (side * Math.cos(angle) - back * Math.sin(angle)) / kx, lat = at.lat + (-side * Math.sin(angle) - back * Math.cos(angle)) / ky;
        for (const house of houses) if (house.height > back * 0.18 - 1 && contains(house, lng, lat)) blocking.add(house);
      }
    }
    const key = [...blocking].map((house) => `${house.id}:${house.box[0]}`).sort().join();
    if (key === blocked) return;
    blocked = key;
    const now = new Set([...blocking].map((house) => house.id));
    map.getSource('spared').setData({ type: 'FeatureCollection', features: houses.filter((house) => now.has(house.id) && !blocking.has(house))
      .map((house) => ({ type: 'Feature', properties: house.properties, geometry: { type: 'Polygon', coordinates: house.polygon } })) });
    const state = (id, value) => map.setFeatureState({ source: 'osm', sourceLayer: 'building', id }, { hidden: value });
    for (const id of flat) if (!now.has(id)) state(id, false);
    for (const id of now) if (!flat.has(id)) state(id, true);
    flat = now;
  }

  /// Bäume nur dort, wo OpenStreetMap Wald zeigt; die Plätze im Wald sind geschätzt, aber immer dieselben.
  function plantTrees() {
    const here = shown;
    if (!here) return;
    const kx = 111320 * Math.cos((here.lat * Math.PI) / 180), ky = 110540;
    if (treesAt && Math.hypot((here.lng - treesAt.lng) * kx, (here.lat - treesAt.lat) * ky) < 60) return;
    const woods = map.querySourceFeatures('osm', { sourceLayer: 'landcover', filter: ['==', ['get', 'class'], 'wood'] });
    if (!map.isSourceLoaded('osm')) return;
    treesAt = { lng: here.lng, lat: here.lat };
    const rings = [];
    for (const wood of woods) {
      for (const polygon of wood.geometry.type === 'Polygon' ? [wood.geometry.coordinates] : wood.geometry.coordinates) {
        rings.push(area(polygon));
      }
    }
    const inside = (x, y) => rings.some((area) => contains(area, x, y));
    collectHouses(here, kx, ky);
    // Abstand zur Strecke, damit kein Baum auf der Fahrbahn steht.
    const near = route.filter((p) => Math.abs(p[0] - here.lng) * kx < 420 && Math.abs(p[1] - here.lat) * ky < 420)
      .map((p) => [p[0] * kx, p[1] * ky]);
    // Auch auf anderen Straßen stehen keine Bäume: belegte Felder von 5 m.
    const taken = new Set(), field = 5;
    for (const road of map.querySourceFeatures('osm', { sourceLayer: 'transportation', filter: ['!', ['in', ['get', 'class'], ['literal', ['path', 'ferry']]]] })) {
      const parts = road.geometry.type === 'LineString' ? [road.geometry.coordinates] : road.geometry.type === 'MultiLineString' ? road.geometry.coordinates : [];
      for (const part of parts) {
        for (let i = 1; i < part.length; i++) {
          const ax = part[i - 1][0] * kx, ay = part[i - 1][1] * ky, dx = part[i][0] * kx - ax, dy = part[i][1] * ky - ay;
          if (Math.hypot(ax - here.lng * kx, ay - here.lat * ky) > 1500) continue;
          const count = Math.min(400, Math.ceil(Math.hypot(dx, dy) / field)) || 1;
          for (let k = 0; k <= count; k++) taken.add(`${Math.floor((ax + (dx * k) / count) / field)},${Math.floor((ay + (dy * k) / count) / field)}`);
        }
      }
    }
    const clear = (x, y) => {
      const cx = Math.floor(x / field), cy = Math.floor(y / field);
      for (let i = -1; i <= 1; i++) for (let j = -1; j <= 1; j++) if (taken.has(`${cx + i},${cy + j}`)) return false;
      for (let i = 1; i < near.length; i++) {
        const [ax, ay] = near[i - 1], dx = near[i][0] - ax, dy = near[i][1] - ay, len = dx * dx + dy * dy;
        if (len > 40000) continue;
        const t = len ? Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / len)) : 0;
        if (Math.hypot(x - ax - t * dx, y - ay - t * dy) < 9) return false;
      }
      return true;
    };
    const random = (a, b, n) => { const v = Math.sin(a * 127.1 + b * 311.7 + n * 74.7) * 43758.5453; return v - Math.floor(v); };
    const step = 13, reach = 300;
    trees = [];
    const cellX = Math.round((here.lng * kx) / step), cellY = Math.round((here.lat * ky) / step), cells = Math.ceil(reach / step);
    for (let i = -cells; i <= cells; i++) {
      for (let j = -cells; j <= cells; j++) {
        if (i * i + j * j > cells * cells) continue;
        const a = cellX + i, b = cellY + j;
        const x = (a + random(a, b, 1) * 0.8) * step, y = (b + random(a, b, 2) * 0.8) * step;
        if (!inside(x / kx, y / ky) || !clear(x, y)) continue;
        const leafy = random(a, b, 6) < 0.6, height = 9 + random(a, b, 3) * 9, radius = (leafy ? 2.8 : 2.1) + random(a, b, 4) * 1.4;
        const color = (leafy ? c.leaf : c.crown)[Math.floor(random(a, b, 5) * 3)], twist = random(a, b, 7) * 6;
        const features = [];
        const add = (r, base, top, fillColor) => {
          const ring = [];
          for (let k = 0; k <= 8; k++) {
            // Leicht unregelmäßiger Umriss, damit nicht jeder Baum gleich aussieht.
            const n = k % 8, angle = twist + n * 0.7854, reach = r * (0.88 + 0.24 * random(a + n, b, 8));
            ring.push([(x + reach * Math.cos(angle)) / kx, (y + reach * Math.sin(angle)) / ky]);
          }
          features.push({ type: 'Feature', properties: { base, top, color: fillColor }, geometry: { type: 'Polygon', coordinates: [ring] } });
        };
        add(0.3, 0, height * 0.35, c.trunk);
        // Laubbäume rund, Nadelbäume spitz: Anteil der Höhe und Breite je Stufe.
        const tiers = leafy ? [[0.22, 0.7], [0.34, 1], [0.6, 0.95], [0.78, 0.72], [0.92, 0.4], [1]]
          : [[0.14, 1], [0.32, 0.8], [0.5, 0.6], [0.68, 0.4], [0.84, 0.2], [1]];
        for (let k = 0; k < 5; k++) add(radius * tiers[k][1], height * tiers[k][0], height * tiers[k + 1][0], color);
        trees.push({ lng: x / kx, lat: y / ky, features });
      }
    }
    hidden = null;
    showTrees();
    showHouses();
  }

  /// Bäume zwischen Kamera (gut 100 m hinter dem Fahrer) und Fahrer weglassen, sonst verdecken sie ihn in Kurven.
  function showTrees() {
    const at = to || shown, angle = (at.bearing * Math.PI) / 180;
    const kx = 111320 * Math.cos((at.lat * Math.PI) / 180), ky = 110540;
    const blocks = (tree) => {
      const x = (tree.lng - at.lng) * kx, y = (tree.lat - at.lat) * ky;
      const back = -(x * Math.sin(angle) + y * Math.cos(angle)), side = Math.abs(x * Math.cos(angle) - y * Math.sin(angle));
      return back > -4 && back < 115 && side < 8;
    };
    const gone = trees.map(blocks), key = gone.reduce((all, value, i) => (value ? `${all},${i}` : all), '');
    if (key === hidden) return;
    hidden = key;
    map.getSource('trees').setData({ type: 'FeatureCollection', features: trees.flatMap((tree, i) => (gone[i] ? [] : tree.features)) });
  }

  function lines(distance, here) {
    let index = along.findIndex((value) => value > distance);
    if (index < 0) index = along.length;
    const point = [here.lng, here.lat];
    // Nur die Umgebung: Eine Strecke von 180 km jede Sekunde neu zu zerlegen wäre zu teuer.
    let first = index, last = index;
    while (first > 0 && distance - along[first - 1] < 400) first--;
    while (last < along.length && along[last] - distance < 6000) last++;
    const done = route.slice(Math.max(0, first - 1), index).concat([point]);
    const ahead = [point].concat(route.slice(index, last + 1));
    const features = [];
    if (done.length > 1) features.push(line(done, true));
    if (ahead.length > 1) features.push(line(ahead, false));
    map.getSource('route').setData({ type: 'FeatureCollection', features });
  }

  function frame(now) {
    if (!to) { running = false; return; }
    const t = Math.min(1, (now - started) / duration), mix = (a, b) => a + (b - a) * t;
    const turn = ((to.bearing - from.bearing + 540) % 360) - 180;
    shown = { lng: mix(from.lng, to.lng), lat: mix(from.lat, to.lat), bearing: from.bearing + turn * t };
    map.jumpTo({ center: [shown.lng, shown.lat], bearing: shown.bearing });
    if (t < 1) requestAnimationFrame(frame); else running = false;
  }

  window.ridePhotos.onCredit = (names) => tell(`photos:${names}`);

  window.ride3d = {
    setRoute(points, distances) { route = points; along = distances; treesAt = null; },
    move(next) {
      if (!ready) { window.ride3d.waiting = next; return; }
      const far = !shown || Math.abs(next.lng - shown.lng) + Math.abs(next.lat - shown.lat) > 0.003;
      from = far ? next : shown;
      to = next;
      started = performance.now();
      if (far) { shown = next; map.jumpTo({ center: [next.lng, next.lat], bearing: next.bearing }); }
      if (!running) { running = true; requestAnimationFrame(frame); }
      lines(next.distance, next);
      map.getSource('others').setData({ type: 'FeatureCollection', features: next.others.map((o) =>
        ({ type: 'Feature', properties: { color: o.color }, geometry: { type: 'Point', coordinates: [o.lng, o.lat] } })) });
      plantTrees();
      showTrees();
      showHouses();
    },
    start(first) {
      metersPerPixel20 = 0.0746 * Math.cos((first.lat * Math.PI) / 180);
      try {
        map = new maplibregl.Map({ container: 'map', style, interactive: false, attributionControl: false, maxPitch: 85, fadeDuration: 0,
          pixelRatio: Math.min(window.devicePixelRatio || 1, 2), center: [first.lng, first.lat], bearing: first.bearing,
          zoom: 18, pitch: 78 });
      } catch (error) { tell('error'); return; }
      // Gleicher Bildausschnitt auf der kleinen Karte und im Vollbild (Maß: 780 Punkte Höhe).
      const size = () => Math.max(0.3, map.getContainer().clientHeight / 780);
      const pad = () => map.jumpTo({ zoom: 19 + Math.log2(size()),
        padding: { top: map.getContainer().clientHeight * 0.42, bottom: 0, left: 0, right: 0 } });
      pad();
      const rider = document.getElementById('rider');
      const place = () => { const at = map.project(map.getCenter()); rider.style.transform = `translate(${at.x}px,${at.y}px) translate(-50%,-94%) scale(${Math.max(0.55, Math.min(1.2, size()))})`; };
      map.on('move', place);
      map.on('resize', () => { pad(); place(); });
      map.on('load', () => {
        ready = true;
        place();
        rider.style.opacity = 1;
        window.ride3d.move(window.ride3d.waiting || first);
        tell('ready');
      });
      map.on('idle', () => { if (ready) plantTrees(); });
      // MapLibre 5.24.2 zeichnet die Linie auf zwischengespeicherte Geländekacheln und erneuert die nächste nicht immer.
      map.on('sourcedata', (event) => {
        if (event.sourceId !== 'route' || !event.tile) return;
        const terrain = map.terrain;
        const cache = terrain && (terrain.tileManager || terrain.sourceCache);
        if (cache && cache.freeRtt) cache.freeRtt();
      });
      map.on('webglcontextlost', () => tell('error'));
      window.ride3d.map = map;
    },
  };
  tell('page');
})();
