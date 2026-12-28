// 3D-Ansicht der Fahrt in AIronQuads: Gelände, Straßen und Wald aus OpenStreetMap, Kamera hinter dem Fahrer.
// Die App ruft window.ride3d.setRoute(...) und window.ride3d.move(...) auf (lib/features/indoor/indoor_map_3d.dart).
(function () {
  const tell = (message) => { if (window.Ride3d) window.Ride3d.postMessage(message); };
  const dark = document.documentElement.dataset.dark === 'true';
  const stage = window.rideStage(dark), fog = `#${stage.light.fog.getHexString()}`;
  const degrees = (radians) => (radians * 180) / Math.PI;
  const sunAzimuth = (degrees(Math.atan2(stage.sun.x, stage.sun.y)) + 360) % 360, sunPolar = degrees(Math.acos(stage.sun.z));
  document.documentElement.style.setProperty('--fog', fog);
  const c = dark
    ? { ground: '#26332a', wood: '#1a2b1e', town: '#2d3034', sand: '#4a4433', water: '#16344f', road: '#3d4046', edge: '#8a8c90',
        path: '#4d4638', rail: '#5d5d63', wall: '#4a4a52', roof: '#3a3230', shadow: 0.3,
        crowns: ['#5d8058', '#6a8c5c', '#557a58', '#74905f'], firs: ['#4a7058', '#527a5e'], tufts: ['#2d4429', '#354c2d'],
        walls: ['#5a5650', '#625c54', '#4f5157'], roofs: ['#4a322b', '#40352f', '#35373c'] }
    : { ground: '#a9bb7c', wood: '#7d8f58', town: '#c9c6b9', sand: '#e3d6a8', water: '#4f8fb8', road: '#75787c', edge: '#efefe9',
        path: '#c2ae88', rail: '#8f8b88', wall: '#ddd3c2', roof: '#9b6450', shadow: 0.2,
        crowns: ['#9cc25a', '#86b552', '#a8c25e', '#74a84c'], firs: ['#7fae72', '#8cb874', '#719f68'], tufts: ['#b3c274', '#a3b868', '#c4c98a', '#96ae5e'],
        walls: ['#f3ead8', '#e9dcc4', '#f6f3ec', '#e6cfae', '#dcd9d2'], roofs: ['#a4523a', '#8c4a38', '#7a5a4a', '#5d5f64'] };

  // Breite in echten Metern (512er-Kacheln): je Zoomstufe doppelt so viele Pixel je Meter.
  let metersPerPixel20 = 0.0746 * Math.cos((50 * Math.PI) / 180);
  const meters = (value) => ['interpolate', ['exponential', 2], ['zoom'],
    12, ['*', value, 1 / (metersPerPixel20 * 256)], 22, ['*', value, 4 / metersPerPixel20]];
  const widths = { track: 3, path: 2.2, service: 4, minor: 6, tertiary: 7, secondary: 8, primary: 9, trunk: 11, motorway: 14 };
  const paved = ['service', 'minor', 'tertiary', 'secondary', 'primary', 'trunk', 'motorway'], own = 5.6, lane = 1.3;
  const round = { 'line-cap': 'round', 'line-join': 'round' };
  // Je Straßenart eine eigene Ebene: Hinge die Breite von den Daten ab, rechnete MapLibre sie je Kachel mit deren Stufe,
  // und die Straßen würden in der Ferne zu schmal.
  const way = (prefix, kind, color, width, dash) => ({ id: `${prefix}-${kind}`, type: 'line', source: 'osm', 'source-layer': 'transportation',
    minzoom: paved.includes(kind) ? 0 : 14, layout: dash ? {} : round,
    filter: ['all', ['==', ['get', 'class'], kind], ['!=', ['get', 'brunnel'], 'tunnel'], ['!=', ['geometry-type'], 'Polygon']],
    paint: { 'line-color': color, 'line-width': meters(width), ...(dash ? { 'line-dasharray': dash } : {}) } });
  const fill = (id, layer, filter, paint) => ({ id, type: 'fill', source: 'osm', 'source-layer': layer, filter, paint: { 'fill-antialias': false, ...paint } });
  const track = (id, color, width, extra = {}) => ({ id, type: 'line', source: 'route', layout: round, paint: { 'line-color': color, 'line-width': meters(width), ...extra } });

  // Boden: feines, nahtloses Muster statt einer Farbe.
  const textures = {
    meadow: { base: dark ? '#2b3b2a' : '#97ad62', spots: dark ? ['#334630', '#243323', '#3a4a31'] : ['#a8b96f', '#839c52', '#b7bf7d', '#75904a'], length: 7 },
    wild: { base: dark ? '#29372a' : '#a3b474', spots: dark ? ['#303f2e', '#233024'] : ['#b2be82', '#8fa462', '#c2c48e'], length: 6 },
    forest: { base: dark ? '#1c2a1d' : '#6f7d4a', spots: dark ? ['#223223', '#172218'] : ['#7d8752', '#5f6d3f', '#8b7f55', '#566538'], length: 5 },
    field: { base: dark ? '#35372a' : '#c9bf80', spots: dark ? ['#3d3f30', '#2d2f24'] : ['#d6cc90', '#b7ad6d', '#ddd59f'], length: 26 },
  };
  function texture(name) {
    const { base, spots, length } = textures[name], size = 256, element = document.createElement('canvas');
    element.width = element.height = size;
    const pen = element.getContext('2d', { willReadFrequently: true });
    const random = (n) => { const v = Math.sin(n * 127.1 + name.length * 311.7) * 43758.5453; return v - Math.floor(v); };
    pen.fillStyle = base;
    pen.fillRect(0, 0, size, size);
    pen.lineCap = 'round';
    for (let i = 0; i < 2600; i++) {
      const x = random(i) * size, y = random(i + 0.3) * size, tilt = name === 'field' ? 0.15 : 1.4;
      pen.strokeStyle = spots[i % spots.length];
      pen.globalAlpha = 0.25 + random(i + 0.6) * 0.45;
      pen.lineWidth = 1 + random(i + 0.8) * 1.6;
      for (const dx of [-size, 0, size]) for (const dy of [-size, 0, size]) {
        if (x + dx < -30 || x + dx > size + 30 || y + dy < -30 || y + dy > size + 30) continue;
        pen.beginPath();
        pen.moveTo(x + dx, y + dy);
        pen.lineTo(x + dx + (random(i + 0.9) - 0.5) * tilt * length, y + dy - length);
        pen.stroke();
      }
    }
    return pen.getImageData(0, 0, size, size);
  }

  const wallHeight = ['coalesce', ['get', 'render_height'], 6];
  // Nahe Häuser zeichnet world.js; ihr Gegenstück rückt weit über das Bild (Filter nach Zustand kennt MapLibre nicht).
  const unlessNear = (value) => ['case', ['boolean', ['feature-state', 'near'], false], 100000, value];
  const homes = { type: 'fill-extrusion', source: 'osm', 'source-layer': 'building', minzoom: 14, filter: ['!=', ['get', 'hide_3d'], true] };
  const empty = { type: 'FeatureCollection', features: [] };
  const world = window.rideWorld(stage);
  const style = {
    version: 8,
    sources: {
      osm: { type: 'vector', url: 'https://tiles.openfreemap.org/planet' },
      dem: { type: 'raster-dem', encoding: 'terrarium', tileSize: 256, maxzoom: 14,
        tiles: ['https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png'] },
      route: { type: 'geojson', data: empty }, shadows: { type: 'geojson', data: empty },
    },
    layers: [
      { id: 'earth', type: 'background', paint: { 'background-color': c.ground } },
      { id: 'ground', type: 'background', paint: { 'background-pattern': 'wild' } },
      fill('farm', 'landcover', ['==', ['get', 'class'], 'farmland'], { 'fill-pattern': 'field' }),
      fill('grass', 'landcover', ['in', ['get', 'class'], ['literal', ['grass', 'wetland']]], { 'fill-pattern': 'meadow' }),
      fill('town', 'landuse', ['in', ['get', 'class'], ['literal', ['commercial', 'industrial', 'retail']]], { 'fill-color': c.town }),
      fill('village', 'landuse', ['==', ['get', 'class'], 'residential'], { 'fill-color': c.town, 'fill-opacity': 0.55 }),
      fill('wood', 'landcover', ['==', ['get', 'class'], 'wood'], { 'fill-pattern': 'forest' }),
      fill('sand', 'landcover', ['==', ['get', 'class'], 'sand'], { 'fill-color': c.sand }),
      fill('park', 'park', ['==', ['geometry-type'], 'Polygon'], { 'fill-pattern': 'meadow', 'fill-opacity': 0.4 }),
      fill('water', 'water', ['!=', ['get', 'brunnel'], 'tunnel'], { 'fill-color': c.water }),
      { id: 'river', type: 'line', source: 'osm', 'source-layer': 'waterway', filter: ['!=', ['get', 'brunnel'], 'tunnel'],
        layout: round, paint: { 'line-color': c.water, 'line-width': meters(4) } },
      { id: 'relief', type: 'hillshade', source: 'dem', paint: { 'hillshade-exaggeration': 0.3, 'hillshade-shadow-color': dark ? '#0a120c' : '#3f5230',
        'hillshade-highlight-color': dark ? '#3b4a3c' : '#f3f0cf', 'hillshade-accent-color': dark ? '#101a12' : '#5d6f44', 'hillshade-illumination-direction': sunAzimuth } },
      way('road', 'path', c.path, widths.path), way('road', 'track', c.path, widths.track),
      { id: 'rail', type: 'line', source: 'osm', 'source-layer': 'transportation', minzoom: 13,
        filter: ['==', ['get', 'class'], 'rail'], paint: { 'line-color': c.rail, 'line-width': meters(2.5) } },
      // Erst alle Ränder, dann alle Fahrbahnen: So gehen Kreuzungen und die eigene Straße ohne Kante ineinander über.
      ...paved.map((kind) => way('rim', kind, c.road, widths[kind] + 0.7)), track('own-rim', c.road, own + 0.7),
      ...paved.map((kind) => way('edge', kind, c.edge, widths[kind])), track('own-edge', c.edge, own),
      ...paved.map((kind) => way('road', kind, c.road, widths[kind] - 0.3)), track('own-road', c.road, own - 0.3),
      { ...track('own-middle', c.edge, 0.13, { 'line-dasharray': [23, 31] }), layout: {} },
      track('own-wear', '#000000', 1.1, { 'line-opacity': 0.06, 'line-offset': meters(lane) }),
      track('route', '#1e8bff', 0.34, { 'line-offset': meters(lane), 'line-opacity': 0.8 }),
      { id: 'shadows', type: 'fill', source: 'shadows', paint: { 'fill-color': dark ? '#000000' : '#1f2b1a', 'fill-opacity': c.shadow, 'fill-antialias': false } },
      { id: 'houses', ...homes, paint: { 'fill-extrusion-color': c.wall, 'fill-extrusion-height': unlessNear(wallHeight),
        'fill-extrusion-base': unlessNear(['coalesce', ['get', 'render_min_height'], 0]), 'fill-extrusion-vertical-gradient': true } },
      { id: 'roofs', ...homes, paint: { 'fill-extrusion-color': ['case', ['>', wallHeight, 16], '#8d8f92', c.roof],
        'fill-extrusion-height': unlessNear(['+', wallHeight, 1]), 'fill-extrusion-base': unlessNear(wallHeight) } },
    ],
    terrain: { source: 'dem', exaggeration: 1 },
    light: { anchor: 'map', position: [1.4, sunAzimuth, sunPolar], intensity: dark ? 0.25 : 0.4 },
    // Der Himmel selbst ist durchsichtig: Verlauf und Wolken liegen als Bild hinter der Karte.
    sky: { 'sky-color': 'rgba(0,0,0,0)', 'horizon-color': 'rgba(0,0,0,0)', 'fog-color': fog, 'sky-horizon-blend': 0,
      'horizon-fog-blend': 0.7, 'fog-ground-blend': 0.75, 'atmosphere-blend': 0 },
  };

  function clouds() {
    const element = document.getElementById('clouds'), pen = element.getContext('2d'), { width, height } = element;
    const random = (n) => { const v = Math.sin(n * 91.7) * 43758.5453; return v - Math.floor(v); };
    for (let i = 0; i < 16; i++) {
      const cx = random(i) * width, cy = height * (0.25 + random(i + 0.2) * 0.6), size = 28 + random(i + 0.4) * 55;
      for (let k = 0; k < 34; k++) {
        const spread = (random(i * 40 + k) - 0.5) * 2, x = cx + spread * size * 2.6, y = cy - random(i * 40 + k + 0.5) * size * 0.75 * (1 - spread * spread), r = size * (0.22 + random(i * 40 + k + 0.7) * 0.4);
        for (const shift of [-width, 0, width]) {
          const soft = pen.createRadialGradient(x + shift, y, 0, x + shift, y, r);
          soft.addColorStop(0, dark ? 'rgba(120,135,165,.10)' : 'rgba(255,255,255,.34)');
          soft.addColorStop(1, dark ? 'rgba(120,135,165,0)' : 'rgba(255,255,255,0)');
          pen.fillStyle = soft;
          pen.fillRect(x + shift - r, y - r, 2 * r, 2 * r);
        }
      }
    }
  }

  let map, route = [], along = [], shown = null, from = null, to = null, started = 0, ready = false, running = false;
  let builtAt = null, houses = [], blocked = '', near = new Set(), angle = 0, lean = 0, last = 0, friends = [], rolled = 0;
  const duration = 1000;
  const pick = (list, value) => list[Math.floor(value * list.length) % list.length];
  const random = (a, b, n) => { const v = Math.sin(a * 127.1 + b * 311.7 + n * 74.7) * 43758.5453; return v - Math.floor(v); };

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
  /// Lageplan als kleines Bild (1,5 m je Punkt): Nachsehen kostet fast nichts, egal wie verwinkelt ein Wald ist.
  const plan = document.createElement('canvas'), cell = 1.5;
  plan.width = plan.height = 900;
  function mask(here, kx, ky, draw, { size = 900, cell: step = cell } = {}) {
    if (plan.width !== size) plan.width = plan.height = size;
    const pen = plan.getContext('2d', { willReadFrequently: true }), half = size / 2;
    pen.globalCompositeOperation = 'source-over';
    pen.clearRect(0, 0, size, size);
    pen.fillStyle = pen.strokeStyle = '#000';
    pen.lineJoin = pen.lineCap = 'round';
    const trace = (points) => points.forEach((p, i) => { const x = half + ((p[0] - here.lng) * kx) / step, y = half - ((p[1] - here.lat) * ky) / step; if (i) pen.lineTo(x, y); else pen.moveTo(x, y); });
    draw({
      pen,
      areas(layer, classes, keep = () => true) {
        for (const f of map.querySourceFeatures('osm', { sourceLayer: layer })) {
          if ((classes && !classes.includes(f.properties.class)) || !f.geometry.type.endsWith('Polygon') || !keep(f)) continue;
          for (const polygon of f.geometry.type === 'Polygon' ? [f.geometry.coordinates] : f.geometry.coordinates) { pen.beginPath(); polygon.forEach(trace); pen.fill('evenodd'); }
        }
      },
      line(points, wide) { pen.lineWidth = wide / step; pen.beginPath(); trace(points); pen.stroke(); },
    });
    const pixels = pen.getImageData(0, 0, size, size).data;
    const lookup = (lng, lat) => {
      const x = Math.floor(half + ((lng - here.lng) * kx) / step), y = Math.floor(half - ((lat - here.lat) * ky) / step);
      return x >= 0 && y >= 0 && x < size && y < size && pixels[(y * size + x) * 4 + 3] > 100;
    };
    return Object.assign(lookup, { pixels, size, cell: step });
  }
  const pause = () => new Promise((done) => setTimeout(done, 0));

  /// Umgebung aufbauen, alle 120 m neu. Bäume stehen nur, wo OpenStreetMap Wald zeigt; ihre Plätze darin sind geschätzt,
  /// aber immer dieselben. Auf Straßen und Wasser steht nichts.
  let building = false, waiting = 0;
  async function surroundings() {
    const here = shown;
    if (!here || building) return;
    const kx = 111320 * Math.cos((here.lat * Math.PI) / 180), ky = 110540;
    if (builtAt && Math.hypot((here.lng - builtAt.lng) * kx, (here.lat - builtAt.lat) * ky) < 120) return;
    if (!map.isSourceLoaded('osm')) return;
    // Fehlt in der Ferne noch eine Höhenkachel, wartet der Aufbau höchstens 4 Sekunden, ohne Höhe am Fahrer 12.
    waiting ||= performance.now();
    if (!map.isSourceLoaded('dem') && performance.now() - waiting < (map.queryTerrainElevation([here.lng, here.lat]) ? 4000 : 12000)) return;
    waiting = 0;
    builtAt = here;
    building = true;
    try { await arrange(here, kx, ky); } finally { building = false; }
  }

  /// In Schritten mit Pausen dazwischen, damit die Fahrt nicht stockt.
  async function arrange(here, kx, ky) {
    const first = !world.ready();
    let began = performance.now();
    // Beim ersten Mal ohne Pausen: Da steht noch der Ladehinweis davor.
    const breathe = async () => { const took = performance.now() - began; if (first || took < 8) return; await pause(); began = performance.now(); };
    const wood = mask(here, kx, ky, (m) => m.areas('landcover', ['wood'])); await breathe();
    const town = mask(here, kx, ky, (m) => m.areas('landuse', ['residential', 'commercial', 'industrial', 'retail'])); await breathe();
    const nearby = [];
    const index = Math.max(0, along.findIndex((value) => value > here.distance) - 1);
    for (let i = index; i >= 0 && here.distance - along[i] < 700; i--) nearby.unshift(route[i]);
    for (let i = index + 1; i < route.length && along[i] - here.distance < 900; i++) nearby.push(route[i]);
    // Auf Straßen und Wasser wächst nichts; Bäume halten 3,5 m Abstand.
    const taken = (room) => mask(here, kx, ky, (m) => {
      m.areas('water');
      for (const road of map.querySourceFeatures('osm', { sourceLayer: 'transportation' })) {
        const wide = widths[road.properties.class];
        if (!wide) continue;
        for (const part of road.geometry.type === 'LineString' ? [road.geometry.coordinates] : road.geometry.type === 'MultiLineString' ? road.geometry.coordinates : []) m.line(part, wide + 1 + 2 * room);
      }
      m.line(nearby, own + 1 + 3 * room);
    });
    const noTree = taken(3.5); await breathe();
    const noGrass = taken(0); await breathe();

    const trees = [], shades = [], step = 10, reach = 330;
    const cellX = Math.round((here.lng * kx) / step), cellY = Math.round((here.lat * ky) / step), cells = Math.ceil(reach / step);
    // Sonne im Südwesten: Schatten fallen nach Nordosten, gut so lang wie der Gegenstand hoch ist.
    const { sx, sy, stretch } = stage.shadow();
    for (let i = -cells; i <= cells; i++) {
      for (let j = -cells; j <= cells; j++) {
        const far = Math.hypot(i, j) / cells;
        const a = cellX + i, b = cellY + j;
        if (far > 1 || (far > 0.55 && (a + b) % 2)) continue;
        const x = (a + random(a, b, 1) * 0.85) * step, y = (b + random(a, b, 2) * 0.85) * step;
        if (!wood(x / kx, y / ky) || noTree(x / kx, y / ky)) continue;
        // Nadelbäume stehen in Gruppen.
        const fir = random(Math.floor(a / 5), Math.floor(b / 5), 6) < 0.45, height = (fir ? 13 : 10) + random(a, b, 3) * 9;
        trees.push({ lng: x / kx, lat: y / ky, kind: fir ? 2 : random(a, b, 8) < 0.5 ? 0 : 1, height, wide: 0.9 + random(a, b, 4) * 0.35, turn: random(a, b, 7) * 6.28, color: pick(fir ? c.firs : c.crowns, random(a, b, 5)) });
        if (far > 0.5) continue;
        const long = height * 0.36 * stretch, wide = height * (fir ? 0.15 : 0.25), cx = x + sx * height * 0.62 * stretch, cy = y + sy * height * 0.62 * stretch, ring = [];
        for (let k = 0; k <= 10; k++) { const t = (k % 10) * 0.6283, u = Math.cos(t) * long, v = Math.sin(t) * wide; ring.push([(cx + sx * u - sy * v) / kx, (cy + sy * u + sx * v) / ky]); }
        shades.push([ring]);
      }
    }
    await breathe();

    const close = new Set(), all = [];
    for (const house of map.querySourceFeatures('osm', { sourceLayer: 'building' })) {
      if (house.id === undefined || house.properties.hide_3d) continue;
      for (const polygon of house.geometry.type === 'Polygon' ? [house.geometry.coordinates] : house.geometry.coordinates) {
        const [lng, lat] = polygon[0][0], x = (lng - here.lng) * kx, y = (lat - here.lat) * ky, a = Math.round(lng * 1e5), b = Math.round(lat * 1e5);
        const colour = house.properties.colour, height = house.properties.render_height || 5;
        if (Math.hypot(x, y) < 330) close.add(house.id);
        all.push({ ...area(polygon), id: house.id, properties: house.properties, height, away: Math.hypot(x, y), wall: !dark && colour && CSS.supports('color', colour) ? colour : pick(c.walls, random(a, b, 1)), roof: pick(c.roofs, random(a, b, 2)) });
      }
    }
    // Eine Kachel fasst viele Häuser zu einem Objekt zusammen: Ist eines nah, zeichnet world.js alle davon.
    // Häuser, durch die eine ungenaue Aufzeichnung führt, entfallen.
    const through = new Set();
    walk(here.distance - 60, here.distance + 350, 4, kx, ky, (x, y, dx, dy) => {
      for (const side of [-2, 2]) all.forEach((house) => { if (contains(house, (x + dy * side) / kx, (y - dx * side) / ky)) through.add(house); });
    });
    await breathe();
    const standing = all.filter((house) => close.has(house.id) && !through.has(house));
    for (const house of standing) {
      if (house.away > 250) continue;
      const long = Math.min(house.height, 40) * stretch, ring = house.polygon[0], points = [...ring, ...ring.map((p) => [p[0] + (sx * long) / kx, p[1] + (sy * long) / ky])];
      shades.push([hull(points)]);
    }
    // Wegesrand: Gras, außerorts Leitpfosten alle 50 m.
    const tufts = [], posts = [];
    walk(here.distance - 40, here.distance + 190, 0.12, kx, ky, (x, y, dx, dy, n) => {
      for (const side of [-1, 1]) {
        const off = side * (own / 2 + 0.75 + random(n, side, 1) ** 1.6 * 14), px = x + dy * off, py = y - dx * off;
        if (!noGrass(px / kx, py / ky) && !town(px / kx, py / ky)) tufts.push({ lng: px / kx, lat: py / ky, size: 0.16 + random(n, side, 2) ** 3 * 0.5, turn: random(n, side, 3) * 6.28, color: pick(c.tufts, random(n, side, 4)) });
      }
    });
    walk(Math.ceil((here.distance - 50) / 50) * 50, here.distance + 400, 50, kx, ky, (x, y, dx, dy) => {
      for (const side of [-1, 1]) {
        const px = x + dy * side * (own / 2 + 0.7), py = y - dx * side * (own / 2 + 0.7);
        if (!town(px / kx, py / ky)) posts.push({ lng: px / kx, lat: py / ky, turn: Math.atan2(dy, dx) });
      }
    });
    await breathe();
    await stage.run('arrange', { here, kx, ky, map, breathe, route: nearby, widths, own, mask: (draw, options) => mask(here, kx, ky, draw, options) });
    const site = await world.survey(here, breathe);
    // Ab hier gilt der neue Bezugspunkt: alles in einem Zug tauschen.
    world.settle(site);
    stage.run('settle', site, world.ground);
    world.trees(trees, here);
    world.verge(tufts, posts);
    houses = standing;
    const state = (id, value) => map.setFeatureState({ source: 'osm', sourceLayer: 'building', id }, { near: value });
    for (const id of near) if (!close.has(id)) state(id, false);
    for (const id of close) if (!near.has(id)) state(id, true);
    near = close;
    world.ride(shown, angle, rolled, lean);
    lines(here.distance);
    map.getSource('shadows').setData({ type: 'FeatureCollection', features: shades.map((coordinates) => ({ type: 'Feature', properties: {}, geometry: { type: 'Polygon', coordinates } })) });
    blocked = null;
    inTheWay();
    if (first) tell('ready');
  }

  /// Läuft die Strecke von [start] bis [end] in Schritten ab und meldet Ort, Richtung und eine feste Nummer.
  function walk(start, end, step, kx, ky, visit) {
    let i = 1;
    for (let n = Math.ceil(Math.max(0, start) / step); n * step < end; n++) {
      const at = n * step;
      while (i < along.length && along[i] < at) i++;
      if (i >= along.length) return;
      const a = route[i - 1], b = route[i], t = (at - along[i - 1]) / Math.max(0.01, along[i] - along[i - 1]);
      const dx = (b[0] - a[0]) * kx, dy = (b[1] - a[1]) * ky, length = Math.hypot(dx, dy) || 1;
      visit(a[0] * kx + dx * t, a[1] * ky + dy * t, dx / length, dy / length, n);
    }
  }

  function hull(points) {
    const sorted = [...points].sort((p, q) => p[0] - q[0] || p[1] - q[1]), cross = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
    const half = (list) => { const chain = []; for (const p of list) { while (chain.length > 1 && cross(chain[chain.length - 2], chain[chain.length - 1], p) <= 0) chain.pop(); chain.push(p); } chain.pop(); return chain; };
    const ring = [...half(sorted), ...half([...sorted].reverse())];
    return [...ring, ring[0]];
  }

  /// Häuser zwischen Kamera (rund 24 m hinter dem Fahrer) und Fahrer weglassen.
  function inTheWay() {
    if (!world.ready()) return;
    const at = to || shown, turn = (at.bearing * Math.PI) / 180, kx = 111320 * Math.cos((at.lat * Math.PI) / 180), ky = 110540, blocking = new Set();
    for (let back = -2; back <= 34; back += 3) {
      for (const side of [-3, 0, 3]) {
        const lng = at.lng + (side * Math.cos(turn) - back * Math.sin(turn)) / kx, lat = at.lat + (-side * Math.sin(turn) - back * Math.cos(turn)) / ky;
        houses.forEach((house, i) => { if (contains(house, lng, lat)) blocking.add(i); });
      }
    }
    const key = [...blocking].sort().join();
    if (key === blocked) return;
    blocked = key;
    world.build(houses.filter((_, i) => !blocking.has(i)));
  }

  /// Eigene Straße und Linie: nur die Umgebung und nur beim Aufbau, denn jede Änderung zeichnet das ganze Gelände neu.
  function lines(distance) {
    let first = Math.max(0, along.findIndex((value) => value > distance)), last = first;
    while (first > 0 && distance - along[first - 1] < 500) first--;
    while (last < along.length && along[last] - distance < 6000) last++;
    const coordinates = route.slice(Math.max(0, first - 1), last + 1);
    if (coordinates.length > 1) map.getSource('route').setData({ type: 'Feature', properties: {}, geometry: { type: 'LineString', coordinates } });
  }

  function frame(now) {
    const passed = Math.min(0.1, (now - last) / 1000), t = Math.min(1, (now - started) / duration), mix = (a, b) => a + (b - a) * t;
    last = now;
    const turn = ((to.bearing - from.bearing + 540) % 360) - 180, before = shown.travelled || 0;
    shown = { lng: mix(from.lng, to.lng), lat: mix(from.lat, to.lat), bearing: from.bearing + turn * t, distance: mix(from.distance, to.distance), travelled: mix(from.travelled || 0, to.travelled || 0) };
    rolled += Math.max(0, shown.travelled - before);
    angle += passed * ((to.cadence || 0) / 60) * 2 * Math.PI;
    lean += (Math.max(-0.22, Math.min(0.22, turn * 0.03)) - lean) * passed * 2.5;
    world.ride(shown, angle, rolled, lean);
    world.friends(friends.map((friend) => ({ ...friend, lng: mix(friend.old.lng, friend.lng), lat: mix(friend.old.lat, friend.lat) })), angle);
    map.jumpTo({ center: [shown.lng, shown.lat], bearing: shown.bearing });
    map.triggerRepaint();
    document.getElementById('clouds').style.transform = `translateX(${-(((shown.bearing % 360) + 360) % 360) / 3.6 / 2}%)`;
    // Zwischen zwei Meldungen treten die Beine weiter; ohne Tritt ruht das Bild (Akku).
    if (t < 1 || (to.cadence && now - started < 4000)) requestAnimationFrame(frame); else running = false;
  }

  window.ride3d = {
    setRoute(points, distances) { route = points; along = distances; builtAt = null; },
    move(next) {
      if (!ready) { window.ride3d.waiting = next; return; }
      const far = !shown || Math.abs(next.lng - shown.lng) + Math.abs(next.lat - shown.lat) > 0.003;
      const travelled = far ? 0 : (shown.travelled || 0) + Math.max(0, next.distance - shown.distance);
      to = { ...next, travelled };
      from = far ? to : shown;
      if (far) { shown = to; map.jumpTo({ center: [next.lng, next.lat], bearing: next.bearing }); }
      friends = next.others.map((friend, i) => ({ bearing: next.bearing, ...friend, old: friends[i] && Math.abs(friends[i].lng - friend.lng) + Math.abs(friends[i].lat - friend.lat) < 0.003 ? friends[i] : friend }));
      started = performance.now();
      if (!running) { running = true; last = started; requestAnimationFrame(frame); }
      if (far) lines(next.distance);
      surroundings();
      inTheWay();
    },
    start(first) {
      metersPerPixel20 = 0.0746 * Math.cos((first.lat * Math.PI) / 180);
      clouds();
      try {
        map = new maplibregl.Map({ container: 'map', style: stage.restyle(style), interactive: false, attributionControl: false, maxPitch: 85, fadeDuration: 0,
          pixelRatio: Math.min(window.devicePixelRatio || 1, 2), center: [first.lng, first.lat], bearing: first.bearing,
          zoom: 21, pitch: 78, canvasContextAttributes: { antialias: true } });
      } catch (error) { tell('error'); return; }
      map.on('style.load', () => {
        for (const name of Object.keys(textures)) map.addImage(name, texture(name));
        stage.run('images', map);
      });
      // Gleicher Bildausschnitt auf der kleinen Karte und im Vollbild (Maß: 780 Punkte Höhe).
      const pad = () => { const high = map.getContainer().clientHeight; map.jumpTo({ zoom: 21.3 + Math.log2(Math.max(0.3, high / 780)), padding: { top: high * 0.42, bottom: 0, left: 0, right: 0 } }); };
      pad();
      map.on('resize', pad);
      map.on('load', () => {
        map.addLayer(world.layer);
        // Sanftere Stufen zwischen nahen und fernen Kacheln, sonst reißen steile Hänge an der Grenze auf.
        // Die Stufe folgt deshalb nur der Entfernung (Abstände in Punkten: zum Rand der Kachel und zum Fahrer).
        // Stufe 21 reicht aus der Nähe (gut 1 cm je Punkt) und spart Kacheln; ab 20 sieht man Treppen in den Linien.
        map.terrain.tileManager.maxzoom = 21;
        map.getSource('dem').calculateTileZoom = (zoom, flat, up, middle) => {
          const far = Math.max(0, Math.log2(Math.hypot(flat, up) / middle));
          return zoom - far - Math.max(0, far - 7) * 0.8;
        };
        ready = true;
        window.ride3d.move(window.ride3d.waiting || first);
      });
      // Nachsehen, ob die Umgebung neu aufzubauen ist, auch im Stand (Kacheln laden nach).
      setInterval(() => { if (ready) surroundings(); }, 1000);
      // MapLibre 5.24.2 zeichnet Linien auf zwischengespeicherte Geländekacheln und erneuert die nächste nicht immer.
      let stale = false;
      map.on('sourcedata', (event) => {
        if (!['route', 'shadows'].includes(event.sourceId) || !event.tile || stale) return;
        stale = true;
        requestAnimationFrame(() => {
          stale = false;
          const cache = map.terrain && map.terrain.tileManager;
          if (cache && cache.freeRtt) cache.freeRtt();
          map.triggerRepaint();
        });
      });
      map.on('webglcontextlost', () => tell('error'));
      window.ride3d.map = map;
    },
  };
  tell('page');
})();
