import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const read = (name) => readFileSync(new URL(`../../assets/map3d/${name}`, import.meta.url), 'utf8');
const embedded = ['DARK', 'CSS', 'LIBRARY'];
const scripts = [...read('ride.html').matchAll(/\{\{([A-Z]+)\}\}/g)]
  .filter(([, name]) => !embedded.includes(name))
  .map(([, name]) => `${name.toLowerCase()}.js`)
  .map((name) => [name, new vm.Script(read(name), { filename: name })]);

const anything = () => {
  const target = function () {};
  const proxy = new Proxy(target, { get: (_, key) => (key === Symbol.toPrimitive ? () => 0 : key === 'then' ? undefined : proxy), apply: () => proxy, set: () => true });
  return proxy;
};
const fakeDocument = (dark, properties) => ({
  documentElement: { dataset: { dark: String(dark) }, style: { setProperty: (name, value) => properties.set(name, value) } },
  getElementById: anything,
  createElement: () => ({ getContext: anything }),
});

function load({ beforeRide, ...extra } = {}) {
  const warnings = [], properties = new Map();
  const context = vm.createContext({
    console: { warn: (text) => warnings.push(text), log() {}, error() {} }, document: fakeDocument(false, properties),
    performance, setTimeout, clearTimeout, setInterval() {}, requestAnimationFrame() {}, devicePixelRatio: 2, ...extra,
  });
  context.window = context;
  for (const [name, script] of scripts) {
    if (name === 'ride.js') beforeRide?.(context);
    script.runInContext(context);
  }
  return { context, warnings, properties };
}

function fakeRenderer(calls) {
  const note = (name) => (...args) => calls.push([name, ...args.filter((value) => typeof value === 'number' || value === null)]);
  return { setRenderTarget: note('setRenderTarget'), resetState: note('resetState'), setViewport: note('setViewport'), render: note('render') };
}

const register = (context, ...parts) => { context.rideParts = parts.map((part) => () => part); };
const plain = (value) => JSON.parse(JSON.stringify(value));
const close = (actual, expected) => actual.forEach((value, i) => assert.ok(Math.abs(value - expected[i]) < 1e-6, `${actual} != ${expected}`));

test('Bausteine tragen sich in der Reihenfolge der Skripte ein', () => {
  const { context } = load();
  const stage = context.rideStage(false);
  const names = context.rideParts.map((make) => make(stage).name);
  assert.deepEqual(plain(names), ['sky', 'water', 'relief', 'road', 'film']);
});

test('Haken laufen in der Reihenfolge des Eintragens', () => {
  const { context } = load();
  const order = [];
  register(context, { name: 'a', images: () => order.push('a') }, { name: 'b' }, { name: 'c', images: () => order.push('c') });
  context.rideStage(false).run('images', {});
  assert.deepEqual(order, ['a', 'c']);
});

test('Ein fehlerhafter Haken wirft nur seinen Baustein raus und setzt WebGL zurück', () => {
  const { context, warnings } = load();
  const seen = [], calls = [];
  register(context,
    { name: 'kaputt', before: () => { seen.push('kaputt'); throw new Error('Peng'); }, after: () => seen.push('kaputt danach') },
    { name: 'heil', before: () => seen.push('heil') });
  const stage = context.rideStage(false), renderer = fakeRenderer(calls);
  stage.attach({ map: { triggerRepaint: () => calls.push(['repaint']) }, scene: {}, renderer });
  stage.draw(renderer, {}, {}, 300, 600);
  stage.draw(renderer, {}, {}, 300, 600);
  assert.deepEqual(seen, ['kaputt', 'heil', 'heil']);
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /kaputt.*before.*Peng/s);
  const reset = calls.findIndex(([name], i) => name === 'setRenderTarget' && calls[i + 1][0] === 'resetState' && calls[i + 2][0] === 'repaint');
  assert.ok(reset >= 0);
  assert.equal(calls.filter(([name]) => name === 'render').length, 2);
});

test('Ein abgelehntes Promise wirft nur seinen Baustein raus', async () => {
  const { context, warnings } = load();
  const seen = [], calls = [];
  register(context,
    { name: 'spaet', arrange: async () => { throw new Error('zu spät'); }, settle: () => seen.push('spaet') },
    { name: 'heil', arrange: async () => seen.push('arrange'), settle: () => seen.push('settle') });
  const stage = context.rideStage(false);
  stage.attach({ map: { triggerRepaint() {} }, scene: {}, renderer: fakeRenderer(calls) });
  await stage.run('arrange', {});
  stage.run('settle', {}, () => 0);
  assert.deepEqual(seen, ['arrange', 'settle']);
  assert.match(warnings[0], /spaet.*arrange.*zu spät/s);
  assert.deepEqual(calls.map(([name]) => name), ['setRenderTarget', 'resetState']);
});

test('Ein Baustein, der sich nicht anlegen lässt, fehlt nur selbst', () => {
  const { context, warnings } = load();
  context.rideParts = [() => { throw new Error('nein'); }, () => ({ name: 'heil', images: () => warnings.push('lief') })];
  context.rideStage(false).run('images', {});
  assert.match(warnings[0], /Baustein 1/);
  assert.equal(warnings[1], 'lief');
});

test('Ein fehlerhafter Stil-Haken lässt keine halben Änderungen zurück', () => {
  const { context } = load();
  register(context,
    { name: 'kaputt', style: (style) => { style.layers.push('halb'); throw new Error('Peng'); } },
    { name: 'heil', style: (style) => { style.layers.push('rock'); } });
  assert.deepEqual(plain(context.rideStage(false).restyle({ layers: ['erde'] }).layers), ['erde', 'rock']);
});

test('Je Bild steht das Ansichtsfenster auf der Zeichenfläche, vor und nach den Haken', () => {
  const { context } = load();
  const calls = [];
  register(context, { name: 'a', before: () => calls.push(['before']), after: () => calls.push(['after']) });
  const stage = context.rideStage(false), renderer = fakeRenderer(calls);
  stage.draw(renderer, {}, {}, 390, 780);
  stage.draw(renderer, {}, {}, 1560, 780);
  const frame = (width) => [['resetState'], ['setViewport', 0, 0, width, 780], ['before'], ['setRenderTarget', null], ['setViewport', 0, 0, width, 780], ['render'], ['after']];
  assert.deepEqual(calls, [...frame(390), ...frame(1560)]);
  assert.deepEqual([stage.uniforms.viewport.value.x, stage.uniforms.viewport.value.y], [1560, 780]);
  assert.ok(stage.uniforms.time.value > 0);
});

test('level meldet nur Änderungen', () => {
  const { context } = load();
  const seen = [];
  register(context, { name: 'a', level: (value) => seen.push(value) });
  const stage = context.rideStage(false);
  stage.level = 2;
  stage.level = 1;
  assert.deepEqual(seen, [1]);
  assert.equal(stage.level, 1);
});

test('Richtung und Bildpunkt des Himmels: Nord 0, Ost 0,25, unten 0', () => {
  const { context } = load();
  const { skyUv, skyDirection } = context.rideStage;
  close(skyUv(0, 1, 0), [0, 0.5]);
  close(skyUv(1, 0, 0), [0.25, 0.5]);
  close(skyUv(0, -1, 0), [0.5, 0.5]);
  close(skyUv(-1, 0, 0), [0.75, 0.5]);
  close([skyUv(0, 0, 1)[1], skyUv(0, 0, -1)[1]], [1, 0]);
  close(skyUv(...skyDirection(0.8, 0.6)), [0.8, 0.6]);
});

test('Der Platzhalterhimmel hat unten die Dunstfarbe und oben das Blau', () => {
  const { context } = load();
  const stage = context.rideStage(false), texture = stage.uniforms.skyMap.value, { data, width, height } = texture.image;
  const at = (row) => [...data.slice(row * width * 4, row * width * 4 + 3)];
  assert.deepEqual(at(0), [0xd9, 0xe6, 0xee]);
  assert.deepEqual(at(height - 1), [0x4a, 0x8f, 0xd6]);
  assert.equal(texture.wrapS, context.THREE.RepeatWrapping);
  assert.equal(texture.colorSpace, context.THREE.SRGBColorSpace);
});

test('scene.environment entsteht erst auf Wunsch und liegt mit z oben', () => {
  const { context } = load();
  const T = context.THREE, stage = context.rideStage(false), scene = new T.Scene();
  stage.attach({ map: {}, scene, renderer: fakeRenderer([]) });
  assert.equal(scene.environment, null);
  stage.needEnvironment();
  assert.equal(scene.environment, stage.uniforms.skyMap.value);
  const sampling = new T.Matrix3().setFromMatrix4(new T.Matrix4().makeRotationFromEuler(scene.environmentRotation)).transpose();
  for (const [u, v] of [[0.1, 0.5], [0.25, 0.7], [0.6, 0.2], [0.9, 0.95]]) {
    const d = new T.Vector3(...context.rideStage.skyDirection(u, v)).applyMatrix3(sampling);
    close([Math.atan2(d.z, d.x) / (2 * Math.PI) + 0.5, Math.asin(d.y) / Math.PI + 0.5], [u, v]);
  }
  const next = new T.Texture();
  stage.setSkyMap(next);
  assert.equal(scene.environment, next);
  assert.equal(stage.uniforms.skyMap.value, next);
});

test('Die Kamera steht im Auge, ohne das Bild zu verschieben', () => {
  const { context } = load();
  const T = context.THREE, stage = context.rideStage(false), camera = new T.Camera();
  const worldToClip = new T.Matrix4().makePerspective(-0.1, 0.1, 0.2, -0.2, 0.3, 900).multiply(new T.Matrix4().makeRotationX(-1.3)).multiply(new T.Matrix4().makeTranslation(4, 20, -6));
  stage.aim(camera, worldToClip);
  close(stage.uniforms.eye.value.toArray(), [-4, -20, 6]);
  close(camera.position.toArray(), [-4, -20, 6]);
  const point = new T.Vector3(3, 15, 1);
  close(point.clone().project(camera).toArray(), point.clone().applyMatrix4(worldToClip).toArray());
});

test('three.js ist 0.188.0 mit allen Exporten', () => {
  const { context } = load();
  assert.equal(context.THREE.REVISION, '188');
  for (const name of ['MeshPhysicalMaterial', 'Data3DTexture', 'FramebufferTexture', 'CatmullRomCurve3']) assert.equal(typeof context.THREE[name], 'function', name);
});

test('Licht und Sonne der Welt kommen aus stage', () => {
  const lights = [];
  const { context } = load();
  context.THREE = { ...context.THREE };
  for (const name of ['HemisphereLight', 'DirectionalLight']) {
    const Light = context.THREE[name];
    context.THREE[name] = class extends Light { constructor(...args) { super(...args); lights.push(this); } };
  }
  const stage = context.rideStage(false);
  stage.sun.set(1, 0, 1).normalize();
  Object.assign(stage.light, { sunPower: 7, skyPower: 3 });
  stage.light.sun.set('#ff0000');
  stage.light.sky.set('#00ff00');
  stage.light.ground.set('#0000ff');
  context.rideWorld(stage);
  const [sky, sun] = lights;
  assert.deepEqual([sky.color.getHexString(), sky.groundColor.getHexString(), sky.intensity], ['00ff00', '0000ff', 3]);
  assert.deepEqual([sun.color.getHexString(), sun.intensity], ['ff0000', 7]);
  close(sun.position.toArray(), stage.sun.toArray());
});

test('Karte, Schummerung, Häuserlicht und HTML-Himmel folgen stage', () => {
  let options;
  const maplibregl = { Map: class { constructor(given) { options = given; return anything(); } } };
  const { context, properties } = load({
    maplibregl,
    beforeRide: (window) => {
      window.rideParts = [(stage) => {
        stage.light.fog.set('#123456');
        stage.sun.set(1, 0, 1).normalize();
        return { name: 'a', style: (style) => { style.layers.push({ id: 'rock' }); } };
      }];
    },
  });
  context.ride3d.start({ lat: 50, lng: 8, bearing: 0 });
  const { style } = options;
  assert.equal(style.sky['fog-color'], '#123456');
  assert.equal(properties.get('--fog'), '#123456');
  close(style.light.position, [1.4, 90, 45]);
  assert.equal(style.layers.find((layer) => layer.id === 'relief').paint['hillshade-illumination-direction'], 90);
  assert.equal(style.layers.at(-1).id, 'rock');
});

test('Der Schatten folgt live der Sonne', () => {
  const { context } = load();
  const stage = context.rideStage(false), { x, y, z } = stage.sun;
  const usual = stage.shadow();
  assert.ok(usual.sx > 0 && usual.sy > 0);
  close([usual.sx, usual.sy, usual.stretch], [-x / Math.hypot(x, y), -y / Math.hypot(x, y), Math.hypot(x, y) / z]);
  stage.sun.set(1, 0, 1).normalize();
  const moved = stage.shadow();
  close([moved.sx, moved.sy, moved.stretch], [-1, 0, 1]);
  stage.sun.set(0, 0, 1);
  const zenith = stage.shadow();
  close([zenith.sx, zenith.sy, zenith.stretch], [0, 0, 0]);
});

async function rebuild({ layers = {}, ...extra } = {}) {
  const sources = new Map(), handlers = new Map();
  let given, settled = false;
  const house = { id: 1, properties: { render_height: 10 }, geometry: { type: 'Polygon', coordinates: [[[8.0005, 50.0005], [8.0007, 50.0005], [8.0007, 50.0006], [8.0005, 50.0006], [8.0005, 50.0005]]] } };
  const map = {
    on: (name, handler) => handlers.set(name, handler), getContainer: () => ({ clientHeight: 780 }), jumpTo() {}, addLayer() {}, setFeatureState() {}, triggerRepaint() {},
    terrain: { tileManager: {} }, isSourceLoaded: () => true, queryTerrainElevation: () => 0,
    getSource: (id) => ({ setData: (data) => sources.set(id, data) }),
    querySourceFeatures: (_, { sourceLayer }) => (sourceLayer === 'building' ? [house] : layers[sourceLayer] || []),
  };
  const world = {
    ready: () => settled, survey: async () => ({}), settle: () => { settled = true; }, ground: () => 0,
    trees() {}, verge() {}, ride() {}, friends() {}, build() {}, layer: {},
  };
  const { context, warnings } = load({
    ...extra,
    maplibregl: { Map: class { constructor() { return map; } } },
    beforeRide: (window) => {
      window.rideWorld = () => world;
      window.rideParts = [(stage) => {
        stage.sun.set(1, 0, 1).normalize();
        return { name: 'a', arrange: (site) => { given = site; } };
      }];
    },
  });
  context.ride3d.setRoute([[8, 50], [8, 50.01]], [0, 1105]);
  context.ride3d.start({ lat: 50, lng: 8, bearing: 0, distance: 0, others: [] });
  handlers.get('load')();
  await new Promise((done) => setImmediate(done));
  return { given, sources, warnings };
}

test('Beim Umbau bekommen Bausteine Straßenmaße und Lagepläne, Häuserschatten folgen der Sonne', async () => {
  const { given, sources, warnings } = await rebuild();
  assert.deepEqual(warnings, []);
  assert.equal(given.own, 5.6);
  assert.equal(given.widths.primary, 9);
  const points = sources.get('shadows').features[0].geometry.coordinates[0];
  const metres = (lng) => (lng - 8) * 111320 * Math.cos((50 * Math.PI) / 180);
  close([metres(Math.min(...points.map(([lng]) => lng)))], [metres(8.0005) - 10]);
  close([Math.min(...points.map(([, lat]) => lat)), Math.max(...points.map(([, lat]) => lat))], [50.0005, 50.0006]);
});

function fakeCanvas(marked) {
  const calls = [];
  const fresh = () => ({ lineWidth: 1, globalAlpha: 1, globalCompositeOperation: 'source-over' });
  const pen = Object.assign(fresh(), {
    clearRect() {}, beginPath() {}, fill() {}, stroke: () => calls.push(['stroke', pen.lineWidth]),
    moveTo: (x, y) => calls.push(['moveTo', x, y]), lineTo: (x, y) => calls.push(['lineTo', x, y]),
    getImageData: (x, y, width, height) => {
      const data = new Uint8ClampedArray(width * height * 4);
      const [column, row] = marked;
      data[(row * width + column) * 4 + 3] = 255;
      return { data };
    },
  });
  const createElement = () => {
    let side = 0;
    return { get width() { return side; }, set width(value) { side = value; Object.assign(pen, fresh()); }, getContext: () => pen };
  };
  return { calls, createElement };
}

test('Lagepläne beachten Größe, Maßstab und Auswahl und beginnen mit frischem Stift', async () => {
  const { calls, createElement } = fakeCanvas([60, 45]);
  const east = (metres) => 8 + metres / (111320 * Math.cos((50 * Math.PI) / 180)), north = (metres) => 50 + metres / 110540;
  const pond = (metres, brunnel) => ({ properties: { brunnel }, geometry: { type: 'Polygon', coordinates: [[[east(metres), north(0)], [east(metres + 4), north(0)], [east(metres), north(4)]]] } });
  const { given } = await rebuild({ document: { ...fakeDocument(false, new Map()), createElement }, layers: { water: [pond(-20), pond(30, 'tunnel')] } });
  const options = { size: 100, cell: 2 };

  calls.length = 0;
  const lookup = given.mask(({ line, pen }) => {
    line([[east(0), north(0)], [east(20), north(10)]], 8);
    pen.globalAlpha = 0.2;
    pen.globalCompositeOperation = 'destination-out';
  }, options);
  assert.deepEqual(calls.map(([name]) => name), ['moveTo', 'lineTo', 'stroke']);
  close(calls[0].slice(1), [50, 50]);
  close(calls[1].slice(1), [60, 45]);
  assert.equal(calls[2][1], 4);
  assert.deepEqual([lookup.size, lookup.cell, lookup.pixels.length], [100, 2, 40000]);
  assert.equal(lookup(east(20.5), north(9.5)), true);
  assert.equal(lookup(east(0), north(0)), false);
  assert.equal(lookup(east(120), north(9.5)), false);

  calls.length = 0;
  let state;
  given.mask(({ areas, pen }) => {
    state = [pen.globalAlpha, pen.globalCompositeOperation];
    areas('water', null, (feature) => feature.properties.brunnel !== 'tunnel');
  }, options);
  assert.deepEqual(state, [1, 'source-over']);
  assert.deepEqual(calls.map(([name]) => name), ['moveTo', 'lineTo', 'lineTo']);
  close(calls[0].slice(1), [40, 50]);

  const usual = given.mask(() => {});
  assert.deepEqual([usual.size, usual.cell], [900, 1.5]);
});

test('Ein nie endendes arrange fällt nach 6 s aus', async () => {
  const timers = new Map();
  let count = 0;
  const { context, warnings } = load({ setTimeout: (run, delay) => { timers.set(++count, { run, delay }); return count; }, clearTimeout: (id) => timers.delete(id) });
  const seen = [];
  register(context,
    { name: 'haengt', arrange: () => new Promise(() => {}), settle: () => seen.push('haengt'), drop: () => seen.push('weg') },
    { name: 'heil', arrange: async () => {}, settle: () => seen.push('heil') });
  const stage = context.rideStage(false), pending = stage.run('arrange', {});
  await new Promise((done) => setImmediate(done));
  assert.deepEqual([...timers.values()].map(({ delay }) => delay), [6000]);
  assert.deepEqual(warnings, []);
  [...timers.values()][0].run();
  await pending;
  stage.run('settle', {}, () => 0);
  assert.deepEqual(seen, ['weg', 'heil']);
  assert.match(warnings[0], /haengt.*arrange.*6 s/s);
});

test('Beim Ausfall räumt der Baustein mit drop auf, Fehler darin werden nur gemeldet', async () => {
  const { context, warnings } = load();
  const seen = [];
  register(context,
    { name: 'a', images: () => { throw new Error('Peng'); }, drop: () => { seen.push('a'); throw new Error('auch kaputt'); } },
    { name: 'b', images: () => { throw new Error('Peng'); }, drop: async () => { seen.push('b'); throw new Error('auch kaputt'); } },
    { name: 'c', images: () => seen.push('c'), drop: () => seen.push('c weg') });
  const stage = context.rideStage(false);
  stage.run('images', {});
  stage.run('images', {});
  await new Promise((done) => setImmediate(done));
  assert.deepEqual(seen, ['a', 'b', 'c', 'c']);
  assert.equal(warnings.length, 4);
  for (const name of ['a', 'b']) assert.ok(warnings.some((text) => new RegExp(`${name} räumt nicht auf.*auch kaputt`, 's').test(text)), name);
});

test('Eine Fabrik ohne Ergebnis wird nicht eingetragen', () => {
  const { context, warnings } = load();
  context.rideParts = [() => undefined, () => ({ name: 'heil', style: (style) => { style.layers.push('rock'); } })];
  const stage = context.rideStage(false);
  assert.deepEqual(plain(stage.restyle({ layers: [] }).layers), ['rock']);
  stage.run('images', {});
  assert.deepEqual(warnings, []);
});
