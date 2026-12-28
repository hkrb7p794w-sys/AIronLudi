import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const read = (name) => readFileSync(new URL(`../../assets/map3d/${name}`, import.meta.url), 'utf8');
const scripts = new Map(['three.js', 'stage.js', 'sky.js', 'water.js', 'relief.js', 'road.js', 'film.js', 'rider.js', 'world.js', 'ride.js'].map((name) => [name, new vm.Script(read(name), { filename: name })]));

function load(names = [], extra = {}) {
  const warnings = [];
  const context = vm.createContext({ console: { warn: (text) => warnings.push(text), log() {}, error() {} }, performance, ...extra });
  context.window = context;
  for (const name of ['three.js', 'stage.js', ...names]) scripts.get(name).runInContext(context);
  return { context, warnings };
}

function fakeRenderer(calls) {
  const note = (name) => (...args) => calls.push([name, ...args.filter((value) => typeof value === 'number' || value === null)]);
  return { setRenderTarget: note('setRenderTarget'), resetState: note('resetState'), setViewport: note('setViewport'), render: note('render') };
}

const register = (context, ...parts) => { context.rideParts = parts.map((part) => () => part); };
const plain = (value) => JSON.parse(JSON.stringify(value));
const close = (actual, expected) => actual.forEach((value, i) => assert.ok(Math.abs(value - expected[i]) < 1e-6, `${actual} != ${expected}`));

test('Bausteine tragen sich in der Reihenfolge der Skripte ein', () => {
  const { context } = load(['sky.js', 'water.js', 'relief.js', 'road.js', 'film.js']);
  const names = context.rideParts.map((make) => make({}).name);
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

test('Licht und Sonne der Welt kommen aus stage', () => {
  const lights = [];
  const { context } = load(['rider.js', 'world.js'], { document: fakeDocument(false, new Map()) });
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
  const properties = new Map();
  let options;
  const maplibregl = { Map: class { constructor(given) { options = given; return anything(); } } };
  const { context } = load([], { document: fakeDocument(false, properties), maplibregl, devicePixelRatio: 2, setInterval() {} });
  context.rideParts = [(stage) => {
    stage.light.fog.set('#123456');
    stage.sun.set(1, 0, 1).normalize();
    return { name: 'a', style: (style) => { style.layers.push({ id: 'rock' }); } };
  }];
  for (const name of ['rider.js', 'world.js', 'ride.js']) scripts.get(name).runInContext(context);
  context.ride3d.start({ lat: 50, lng: 8, bearing: 0 });
  const { style } = options;
  assert.equal(style.sky['fog-color'], '#123456');
  assert.equal(properties.get('--fog'), '#123456');
  close(style.light.position, [1.4, 90, 45]);
  assert.equal(style.layers.find((layer) => layer.id === 'relief').paint['hillshade-illumination-direction'], 90);
  assert.equal(style.layers.at(-1).id, 'rock');
});
