import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const read = (name) => readFileSync(new URL(`../../assets/map3d/${name}`, import.meta.url), 'utf8');
const scripts = ['three.js', 'stage.js', 'world.js'].map((name) => new vm.Script(read(name), { filename: name }));
const anything = () => {
  const proxy = new Proxy(function () {}, { get: (_, key) => (key === Symbol.toPrimitive ? () => 0 : key === 'then' ? undefined : proxy), apply: () => proxy, set: () => true });
  return proxy;
};

function load() {
  const context = vm.createContext({
    console, performance, setTimeout, clearTimeout,
    document: { createElement: () => ({ getContext: anything }) },
    maplibregl: { MercatorCoordinate: { fromLngLat: () => ({ x: 0, y: 0, z: 0, meterInMercatorCoordinateUnits: () => 1 }) } },
  });
  context.window = context;
  for (const script of scripts) script.runInContext(context);
  return context;
}

const context = load();
const { rideWorld } = context;

const rectangle = (wide, deep) => [[0, 0], [wide, 0], [wide, deep], [0, deep]];
const house = (ring, height, seed = 0.3, dark = false) => rideWorld.shell({ ring, height, seed, dark, base: 0, low: -0.8, wall: '#f3ead8', roof: '#a4523a' });
const shapes = (built) => [...built.walls, built.roofs, built.stone];
const total = (built) => shapes(built).reduce((sum, shape) => sum + shape.triangles, 0);
const heights = (shape) => shape.position.filter((_, i) => i % 3 === 2);
const row = (v) => Math.floor(v * 4);
const panels = (built, wanted) => built.walls.reduce((sum, shape) => {
  for (let i = 0; i < shape.uv.length; i += 12) if (row((shape.uv[i + 1] + shape.uv[i + 5]) / 2) === wanted) sum++;
  return sum;
}, 0);

test('Die Fassadenart bleibt je Haus gleich und unterscheidet Hochhäuser von Wohnhäusern', () => {
  const { facadeKind, houseSeed, FACADES } = rideWorld;
  assert.ok(FACADES.length >= 4);
  const seeds = Array.from({ length: 200 }, (_, i) => houseSeed(11 + i * 0.0003, 49 + i * 0.0002));
  const low = new Set(seeds.map((seed) => facadeKind(8, seed))), high = new Set(seeds.map((seed) => facadeKind(30, seed)));
  assert.ok(low.size >= 4);
  assert.ok(high.size >= 2);
  assert.ok([...high].every((kind) => !low.has(kind)));
  assert.equal(houseSeed(11.09, 49.246), houseSeed(11.09, 49.246));
  const first = house(rectangle(12, 9), 8, seeds[3]), again = house(rectangle(12, 9), 8, seeds[3]);
  assert.equal(first.kind, again.kind);
  assert.deepEqual(first.walls[first.kind].position, again.walls[again.kind].position);
});

test('Fensterfelder und Tür richten sich nach der Wandlänge', () => {
  const { bays, openings } = rideWorld;
  assert.deepEqual([1, 3, 6, 12].map(bays), [0, 1, 2, 4]);
  const plan = openings(rectangle(7, 14), 0.4);
  assert.deepEqual([...plan.map((side) => side.bays)], [2, 5, 2, 5]);
  const doors = plan.filter((side) => side.door >= 0);
  assert.equal(doors.length, 1);
  assert.equal(doors[0], plan[1]);
  assert.ok(doors[0].door < doors[0].bays);
  assert.deepEqual(openings(rectangle(1, 1.2), 0.4).map((side) => side.door).join(), '-1,-1,-1,-1');
  for (const height of [8, 30]) assert.equal(panels(house(rectangle(12, 9), height), 2), 1, `Höhe ${height}`);
  assert.equal(panels(house(rectangle(12, 9), 30), 1), 4 * 9);
});

test('Schornstein nur auf dem Satteldach, Flachdach mit Rand', () => {
  const pitched = house(rectangle(12, 9), 8), flat = house(rectangle(12, 9), 20);
  assert.deepEqual([pitched.pitched, pitched.chimney, flat.pitched, flat.chimney], [true, true, false, false]);
  const ridge = Math.max(...heights(pitched.roofs));
  assert.ok(Math.max(...heights(pitched.stone)) > ridge + 0.3);
  assert.equal(flat.roofs.triangles, 0);
  assert.ok(Math.abs(Math.max(...heights(flat.stone)) - 20.4) < 1e-6);
});

test('Das Satteldach steht über die Wände hinaus', () => {
  const built = house(rectangle(12, 9), 8), x = built.roofs.position.filter((_, i) => i % 3 === 0), y = built.roofs.position.filter((_, i) => i % 3 === 1);
  assert.ok(Math.min(...x) < -0.3 && Math.max(...x) > 12.3);
  assert.ok(Math.min(...y) < -0.3 && Math.max(...y) > 9.3);
});

test('Fensterwahl je Feld steht als ganze Zahl an der Wand', () => {
  const built = house(rectangle(12, 9), 30), lamps = built.walls[built.kind].lamp;
  assert.ok(lamps.every(Number.isInteger));
  assert.ok(new Set(lamps).size > 10);
});

test('Jede Fassadenart hat Fenster, Glas und eine eigene Zeichnung', () => {
  const images = rideWorld.FACADES.map((_, kind) => rideWorld.facadeImages(kind, 64));
  const glass = (kind, wanted) => {
    let count = 0;
    for (let i = wanted * 64 * 64; i < (wanted + 1) * 64 * 64; i++) if (images[kind].surface[i * 4] > 0) count++;
    return count / (64 * 64);
  };
  images.forEach((_, kind) => {
    for (const wanted of [0, 1]) assert.ok(glass(kind, wanted) > 0.1, `Art ${kind}, Zeile ${wanted}`);
    assert.equal(glass(kind, 3), 0);
  });
  assert.ok(Math.min(glass(4, 1), glass(5, 1)) > Math.max(...[0, 1, 2, 3].map((kind) => glass(kind, 1))));
  assert.equal(new Set(images.map((image) => Buffer.from(image.color).toString('base64'))).size, images.length);
});

test('Je Baum und je Haus bleiben die Dreiecke in der Grenze', () => {
  const own = load(), T = own.THREE, stage = own.rideStage(false);
  let scene;
  stage.attach = (given) => { ({ scene } = given); };
  own.THREE = { ...T, WebGLRenderer: class { shadowMap = { render() {} }; } };
  own.rideRider = () => () => ({ group: new T.Group() });
  own.rideWorld(stage).layer.onAdd({ getCanvas() {} }, {});
  const parts = scene.children.filter((child) => child.isInstancedMesh && child.instanceMatrix.count === 900).map((mesh) => mesh.geometry.attributes.position.count / 3);
  assert.equal(parts.length, 12);
  [[232, 232, 142], [110, 110, 110]].forEach((bound, level) => {
    for (let kind = 0; kind < 3; kind++) {
      const count = parts[kind * 4 + level * 2] + parts[kind * 4 + level * 2 + 1];
      if (level) assert.ok(count <= bound[kind], `ferner Baum ${kind}: ${count}`);
      else assert.ok(count <= 350 && count > bound[kind], `naher Baum ${kind}: ${count}`);
    }
  });
  for (const [wide, deep] of [[5, 4], [12, 9], [14, 12], [60, 40], [200, 90]]) {
    for (const height of [3, 8, 13, 30, 80, 250]) {
      for (const seed of [0.05, 0.3, 0.55, 0.8, 0.99]) {
        const count = total(house(rectangle(wide, deep), height, seed));
        assert.ok(count <= 400, `${wide} x ${deep} x ${height}: ${count}`);
      }
    }
  }
});

test('Fenster, Wind und Randlicht greifen in die Shader von three ein', () => {
  const own = load(), T = own.THREE, stage = own.rideStage(true);
  let scene;
  stage.attach = (given) => { scene = given.scene; };
  own.THREE = { ...T, WebGLRenderer: class { shadowMap = { render() {} }; } };
  own.rideRider = () => () => ({ group: new T.Group() });
  own.rideWorld(stage).layer.onAdd({ getCanvas() {} }, {});
  const compiled = (material, lib) => {
    const shader = { vertexShader: lib.vertexShader, fragmentShader: lib.fragmentShader, uniforms: {} };
    material.onBeforeCompile(shader);
    return shader;
  };
  const meshes = scene.children.filter((child) => child.isMesh);
  const facade = compiled(meshes.find((mesh) => mesh.material.metalnessMap).material, T.ShaderLib.standard);
  assert.equal(facade.uniforms.night.value, 1);
  assert.match(facade.fragmentShader, /totalEmissiveRadiance \+= night \* pane \* step\(0\.62, chance\)/);
  assert.match(facade.fragmentShader, /mix\(vec3\(1\.0\), vColor\.rgb, sampledDiffuseColor\.a\)/);
  assert.doesNotMatch(facade.fragmentShader, /#include <color_fragment>/);
  const crown = compiled(meshes.find((mesh) => mesh.isInstancedMesh && mesh.material.alphaTest > 0).material, T.ShaderLib.standard);
  assert.equal(crown.uniforms.time, stage.uniforms.time);
  assert.ok(crown.uniforms.rim.value > 0);
  assert.match(crown.vertexShader, /transformed\.xy \+= sway/);
  assert.match(crown.fragmentShader, /rim \* diffuseColor\.rgb \* sunColor \* silhouette/);
});

test('Die Schattenkarte entsteht nur nach 10 m neu und rechnet mit voller Tiefe', () => {
  const own = load(), T = own.THREE, stage = own.rideStage(false);
  const ranges = [], range = [0, 0.997], passes = [];
  let renderer, scene;
  const gl = {
    DEPTH_RANGE: 1, drawingBufferWidth: 390, drawingBufferHeight: 780,
    getParameter: () => [...range], depthRange: (near, far) => { range[0] = near; range[1] = far; },
  };
  stage.attach = (given) => { ({ scene } = given); };
  stage.draw = () => renderer.shadowMap.render([], scene, null);
  own.THREE = { ...T, WebGLRenderer: class {
    shadowMap = { needsUpdate: false, render() { ranges.push([...range]); passes.push(this.needsUpdate); this.needsUpdate = false; } };
    constructor() { renderer = this; }
  } };
  const rider = new T.Group();
  own.rideRider = () => () => ({ group: rider, body: new T.Group(), wheels: [], pedal() {} });
  const world = own.rideWorld(stage);
  world.layer.onAdd({ getCanvas() {}, queryTerrainElevation: () => 0, transform: { cameraToCenterDistance: 20 } }, gl);
  assert.equal(renderer.shadowMap.enabled, true);
  assert.equal(renderer.shadowMap.autoUpdate, false);
  world.settle({ lng: 8, lat: 50, kx: 1, ky: 1, z: 0, grid: new Map() });
  const drive = (east) => {
    rider.position.set(east, 0, 0);
    world.layer.render(gl, { defaultProjectionData: { mainMatrix: new T.Matrix4().elements } });
    return passes.at(-1);
  };
  assert.deepEqual([drive(0), drive(5), drive(9.9), drive(10.5), drive(12)], [true, false, false, true, false]);
  assert.deepEqual(ranges[0], [0, 1]);
  assert.deepEqual(range, [0, 0.997]);
  const sun = scene.children.find((child) => child.isDirectionalLight);
  assert.ok(sun.castShadow);
  assert.ok(sun.shadow.camera.right >= 80 && sun.shadow.camera.left <= -80);
  assert.ok(Math.abs(sun.target.position.x - 10.5) < 1e-6);
  const meshes = scene.children.filter((child) => child.isMesh);
  assert.ok(meshes.filter((mesh) => mesh.material.metalnessMap).every((mesh) => mesh.castShadow && mesh.receiveShadow));
  assert.ok(meshes.filter((mesh) => mesh.isInstancedMesh && mesh.instanceMatrix.count === 900).every((mesh) => mesh.castShadow && mesh.receiveShadow));
  assert.deepEqual(scene.children.find((child) => child.isHemisphereLight).position.toArray().join(), '0,0,1');
});

test('Gras nimmt die Farbe der Wiese an', () => {
  const own = load(), T = own.THREE, stage = own.rideStage(false);
  let scene;
  stage.attach = (given) => { ({ scene } = given); };
  own.THREE = { ...T, WebGLRenderer: class { shadowMap = { render() {} }; } };
  own.rideRider = () => () => ({ group: new T.Group() });
  const world = own.rideWorld(stage);
  world.layer.onAdd({ getCanvas() {}, queryTerrainElevation: () => 0 }, {});
  world.settle({ lng: 8, lat: 50, kx: 1, ky: 1, z: 0, grid: new Map() });
  world.verge([{ lng: 8, lat: 50, size: 0.3, turn: 0, color: '#2d4429' }], []);
  const grass = scene.children.find((child) => child.isInstancedMesh && child.instanceMatrix.count === 5000);
  const used = new T.Color();
  grass.getColorAt(0, used);
  const apart = (a, b) => Math.hypot(a.r - b.r, a.g - b.g, a.b - b.b);
  const meadow = new T.Color('#a3b474');
  assert.ok(apart(used, meadow) < apart(new T.Color('#2d4429'), meadow) / 2);
  assert.ok(grass.material.isMeshBasicMaterial);
});
