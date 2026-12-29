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

function stageWorld(dark = false) {
  const own = load(), T = own.THREE, stage = own.rideStage(dark);
  let renderer;
  const asked = [], range = [0, 0.997];
  const gl = {
    DEPTH_RANGE: 1, drawingBufferWidth: 390, drawingBufferHeight: 780,
    getParameter: () => { asked.push(1); return [...range]; }, depthRange: (near, far) => { range[0] = near; range[1] = far; },
  };
  own.rideParts = [];
  own.THREE = { ...T, WebGLRenderer: class {
    shadowMap = { needsUpdate: false, render() { this.needsUpdate = false; } };
    constructor() { renderer = this; }
  } };
  const rider = new T.Group();
  own.rideRider = () => () => ({ group: rider, body: new T.Group(), wheels: [], pedal() {} });
  const world = own.rideWorld(stage);
  let scene;
  const attach = stage.attach;
  stage.attach = (given) => { ({ scene } = given); attach(given); };
  stage.draw = () => renderer.shadowMap.render([], scene, null);
  world.layer.onAdd({ getCanvas() {}, queryTerrainElevation: () => 0, transform: { cameraToCenterDistance: 20 } }, gl);
  const site = () => ({ lng: 8, lat: 50, kx: 1, ky: 1, z: 0, grid: new Map() });
  world.settle(site());
  const frame = () => world.layer.render(gl, { defaultProjectionData: { mainMatrix: new T.Matrix4().elements } });
  const homes = () => scene.children.filter((child) => child.isMesh && !child.isInstancedMesh && child.material.map);
  return { own, T, stage, world, scene, renderer, rider, asked, frame, homes, site };
}

const block = (east, north, wide = 10, deep = 9, height = 8, extra = {}) => ({
  polygon: [[[8 + east, 50 + north], [8 + east + wide, 50 + north], [8 + east + wide, 50 + north + deep], [8 + east, 50 + north + deep], [8 + east, 50 + north]]],
  height, wall: '#f3ead8', roof: '#a4523a', properties: {}, ...extra,
});
const town = () => Array.from({ length: 3000 }, (_, i) => block((i % 60) * 14 - 420, Math.floor(i / 60) * 14 - 350, 10, 9, 6 + (i % 14)));
const corners = (mesh) => (mesh.geometry.attributes.position?.count || 0) / 3;
const snapshot = (meshes) => meshes.map((mesh) => Array.from(mesh.geometry.attributes.position?.array || []));
const flattened = (positions) => {
  let count = 0;
  for (let i = 0; i < positions.length; i += 9) if (positions.slice(i, i + 9).every((value) => value === 0)) count++;
  return count;
};

test('Viele Häuser: nah volle Details mit Schatten, fern eine einfache Hülle ohne, zusammen höchstens 90 000 Dreiecke', () => {
  const { world, homes } = stageWorld();
  world.build(town());
  const meshes = homes(), near = meshes.filter((mesh) => mesh.castShadow), far = meshes.filter((mesh) => !mesh.castShadow);
  assert.equal(near.length, 8);
  assert.equal(far.length, 8);
  assert.ok(meshes.every((mesh) => mesh.receiveShadow));
  const sum = (list) => list.reduce((total, mesh) => total + corners(mesh), 0);
  assert.ok(sum(near) > 1000 && sum(far) > 10000);
  assert.ok(sum(meshes) <= 90000, `${sum(meshes)}`);
  const nearby = near.flatMap((mesh) => Array.from(mesh.geometry.attributes.position?.array || []));
  for (let i = 0; i < nearby.length; i += 3) assert.ok(Math.hypot(nearby[i], Math.max(0, nearby[i + 1] - 110, -20 - nearby[i + 1])) < 110);
});

test('Ausblenden und Einblenden eines Hauses kommen ohne Umbau aus und erneuern die Schattenkarte', () => {
  const { world, homes, frame, renderer } = stageWorld();
  const houses = [block(5, 20), block(-20, 40), block(300, 300)];
  world.build(houses);
  frame();
  let updates = 0;
  renderer.shadowMap.render = function () { if (this.needsUpdate) updates++; this.needsUpdate = false; };
  const meshes = homes(), geometries = meshes.map((mesh) => mesh.geometry), full = snapshot(meshes);
  frame();
  assert.equal(updates, 0);
  world.build(houses.slice(1));
  assert.ok(meshes.every((mesh, i) => mesh.geometry === geometries[i]));
  const without = snapshot(meshes), gone = without.reduce((total, list, i) => total + flattened(list) - flattened(full[i]), 0);
  assert.ok(gone > 50);
  assert.ok(without.every((list, i) => list.length === full[i].length));
  assert.ok(meshes.some((mesh) => mesh.geometry.attributes.position?.updateRanges.length));
  frame();
  assert.equal(updates, 1);
  world.build(houses);
  assert.ok(meshes.every((mesh, i) => mesh.geometry === geometries[i]));
  assert.deepEqual(snapshot(meshes), full);
  frame();
  assert.equal(updates, 2);
});

test('Ein Haus, das beim Umbau fehlte, kommt später mit vollen Details dazu', () => {
  const { world, homes, frame, renderer } = stageWorld();
  const houses = [block(5, 20), block(-20, 40)];
  world.build(houses.slice(1));
  frame();
  const near = () => homes().filter((mesh) => mesh.castShadow).reduce((total, mesh) => total + corners(mesh), 0), before = near();
  world.build(houses);
  assert.ok(near() > before + 50);
  assert.equal(renderer.shadowMap.needsUpdate, false);
  let updated = false;
  renderer.shadowMap.render = function () { updated ||= this.needsUpdate; };
  frame();
  assert.equal(updated, true);
});

test('Ein neuer Umbau erneuert die Schattenkarte, sonst wird der Tiefenbereich nicht abgefragt', () => {
  const { world, frame, asked } = stageWorld();
  world.build([block(5, 20)]);
  frame();
  const first = asked.length;
  assert.ok(first > 0);
  frame();
  frame();
  assert.equal(asked.length, first);
  world.build([block(5, 20), block(9, 60)].concat(Array.from({ length: 50 }, (_, i) => block(i * 12, 90))));
  frame();
  assert.equal(asked.length, first + 1);
});

test('Gebäudeteile über dem Boden beginnen erst in ihrer Höhe, ohne Sockel und Tür', () => {
  for (const simple of [false, true]) {
    for (const height of [30, 14]) {
      const built = rideWorld.shell({ ring: rectangle(12, 9), height, seed: 0.3, dark: false, base: 0, low: 12, wall: '#f3ead8', roof: '#a4523a', simple });
      const lowest = Math.min(...shapes(built).flatMap((shape) => heights(shape)));
      assert.ok(lowest > 11.2, `${simple} ${height}: ${lowest}`);
      assert.ok(Math.min(...built.walls.flatMap((shape) => heights(shape))) >= 12);
      if (!simple) assert.equal(panels(built, 2), 0);
    }
  }
  const { world, homes } = stageWorld();
  world.build([block(5, 20, 10, 9, 30, { properties: { render_min_height: 12 } })]);
  const all = snapshot(homes()).flat();
  assert.ok(Math.min(...all.filter((_, i) => i % 3 === 2)) >= 11.2);
});

test('Jedes Dreieck der Häuser ist zu seiner Richtung hin gewickelt', () => {
  const rings = [rectangle(12, 9), rectangle(9, 12), rectangle(12, 9).reverse(), [[0, 0], [14, 0], [14, 6], [7, 6], [7, 11], [0, 11]]];
  for (const ring of rings) {
    for (const [height, seed, simple] of [[8, 0.1, false], [8, 0.9, false], [8, 0.3, true], [24, 0.3, false], [24, 0.3, true]]) {
      for (const shape of shapes(house(ring, height, seed))) assertFacing(shape);
      for (const shape of shapes(rideWorld.shell({ ring, height, seed, simple, dark: false, base: 0, low: -0.8, wall: '#f3ead8', roof: '#a4523a' }))) assertFacing(shape);
    }
  }
});

function assertFacing({ position, normal }) {
  for (let i = 0; i < position.length; i += 9) {
    const [ax, ay, az, bx, by, bz, cx, cy, cz] = position.slice(i, i + 9);
    const u = [bx - ax, by - ay, bz - az], v = [cx - ax, cy - ay, cz - az];
    const cross = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
    const along = cross.reduce((sum, value, k) => sum + value * normal[i + k], 0);
    assert.ok(along > -1e-9, `Dreieck bei ${[ax, ay, az].map((value) => value.toFixed(2))} mit Richtung ${normal.slice(i, i + 3)}`);
  }
}

test('Die Häuser fordern das Umgebungslicht an', () => {
  const { scene, stage } = stageWorld();
  assert.equal(scene.environment, stage.uniforms.skyMap.value);
});

test('Am Tag leuchtet kein Fenster', () => {
  for (const dark of [false, true]) {
    const { world, homes, T } = stageWorld(dark);
    world.build([block(5, 20), block(300, 300)]);
    const glazed = homes().filter((mesh) => mesh.material.metalnessMap);
    assert.equal(glazed.length, 12);
    for (const mesh of glazed) {
      const shader = { vertexShader: T.ShaderLib.standard.vertexShader, fragmentShader: T.ShaderLib.standard.fragmentShader, uniforms: {} };
      mesh.material.onBeforeCompile(shader);
      assert.equal(shader.uniforms.night.value, dark ? 1 : 0);
    }
  }
});

test('Nahe Häuser haben einen vorstehenden Sockel, die einfache Hülle keinen', () => {
  const outside = (built) => {
    let count = 0;
    const { position } = built.stone;
    for (let i = 0; i < position.length; i += 3) if (position[i + 2] <= 0.45 + 1e-6 && (position[i] < -0.05 || position[i] > 12.05 || position[i + 1] < -0.05 || position[i + 1] > 9.05)) count++;
    return count;
  };
  const plain = (simple) => rideWorld.shell({ ring: rectangle(12, 9), height: 20, seed: 0.3, simple, dark: false, base: 0, low: -0.8, wall: '#f3ead8', roof: '#a4523a' });
  assert.ok(outside(plain(false)) > 12);
  assert.equal(outside(plain(true)), 0);
});

const pixel = (images, width, row, x, y) => (row * width + Math.floor(y * width)) * width + Math.floor(x * width);

test('Die Fensterlaibung liegt verschattet und vertieft in der Wand', () => {
  const images = rideWorld.facadeImages(0, 128);
  const brightness = (x, y) => images.color[pixel(images, 128, 1, x, y) * 4];
  assert.ok(brightness(0.45, 0.815) < brightness(0.45, 0.93) * 0.75);
  const tilt = (x, y) => Math.abs(images.normal[pixel(images, 128, 1, x, y) * 4] - 127);
  const widest = Math.max(...[-2, -1, 0, 1, 2].map((step) => tilt(0.235 + step / 128, 0.5)));
  assert.ok(widest > 40, `${widest}`);
  assert.ok(tilt(0.12, 0.5) < 20);
});

test('Die Dachziegel haben ein Relief, auf dem Dach und im Bild', () => {
  const { normal, color } = rideWorld.tileImages(128);
  const steep = (channel) => normal.filter((value, i) => i % 4 === channel && Math.abs(value - 127) > 40).length;
  assert.ok(steep(0) > 500 && steep(1) > 500, `${steep(0)} ${steep(1)}`);
  assert.ok(new Set(color.filter((_, i) => i % 4 === 0)).size > 40);
  const { world, homes } = stageWorld();
  world.build([block(5, 20)]);
  const roof = homes().find((mesh) => mesh.visible && mesh.castShadow && !mesh.material.metalnessMap && mesh.material.normalMap.image.width === 128);
  assert.deepEqual(Array.from(roof.material.normalMap.image.data), Array.from(normal));
});

const towards = (world, east, north, bearing) => world.ride({ lng: 8 + east, lat: 50 + north, bearing }, 0, 0, 0);
const triangles = (meshes, near) => meshes.filter((mesh) => mesh.castShadow === near).reduce((total, mesh) => total + corners(mesh), 0);
const standing = (meshes, near) => snapshot(meshes.filter((mesh) => mesh.castShadow === near)).reduce((total, list) => total + list.length / 9 - flattened(list), 0);
const clock = (context, step) => {
  let now = 0;
  context.performance = { now: () => (now += step) };
};

test('Nach dem Abbiegen bekommen die Häuser neben dem Fahrer die volle Fassung', () => {
  const { own, world, homes, frame, renderer } = stageWorld();
  clock(own, 0);
  const houses = [block(5, 20), block(150, 5), block(170, -15)];
  towards(world, 0, 0, 0);
  world.build(houses);
  frame();
  const meshes = homes(), far = standing(meshes, false), near = triangles(meshes, true);
  assert.ok(far > 0);
  towards(world, 10, 0, 90);
  assert.equal(triangles(homes(), true), near);
  let updates = 0;
  renderer.shadowMap.render = function () { if (this.needsUpdate) updates++; this.needsUpdate = false; };
  towards(world, 100, 0, 90);
  frame();
  assert.equal(updates, 1);
  assert.ok(triangles(homes(), true) > near + 100);
  assert.equal(standing(homes(), false), 0);
  const upgraded = standing(homes(), true), geometries = homes().map((mesh) => mesh.geometry);
  world.build([houses[0], houses[2]]);
  assert.ok(standing(homes(), true) < upgraded - 50);
  assert.equal(standing(homes(), false), 0);
  world.build(houses);
  assert.equal(standing(homes(), true), upgraded);
  assert.equal(standing(homes(), false), 0);
  assert.ok(homes().every((mesh, i) => mesh.geometry === geometries[i]));
});

test('Ein ausgeblendetes Haus bleibt beim Nachholen ausgeblendet und kommt in der vollen Fassung zurück', () => {
  const { own, world, homes } = stageWorld();
  clock(own, 0);
  const houses = [block(5, 20), block(150, 5)];
  towards(world, 0, 0, 0);
  world.build(houses);
  const before = standing(homes(), true);
  world.build([houses[0]]);
  towards(world, 100, 0, 90);
  assert.equal(standing(homes(), true), before);
  assert.equal(standing(homes(), false), 0);
  world.build(houses);
  assert.ok(standing(homes(), true) > before + 50);
  assert.equal(standing(homes(), false), 0);
});

test('Reicht die Zeit nicht, kommt das nächste Haus zuerst und der Rest beim folgenden Schritt', () => {
  const { own, world, homes } = stageWorld();
  clock(own, 5);
  towards(world, 0, 0, 0);
  world.build([block(5, 20), block(185, 0), block(150, 0)]);
  const meshes = () => homes().filter((mesh) => mesh.castShadow);
  const beyond = (from) => snapshot(meshes()).flat().some((value, i, all) => i % 3 === 0 && value > from && value < from + 11 && all[i + 1] < 12);
  towards(world, 100, 0, 90);
  assert.deepEqual([beyond(149), beyond(184)], [true, false]);
  towards(world, 101, 0, 90);
  assert.deepEqual([beyond(149), beyond(184)], [true, true]);
});

test('Beim Nachbauen bleibt ein ausgeblendetes Haus ausgeblendet', () => {
  const { world, homes } = stageWorld();
  const [a, b, c] = [block(5, 20), block(-20, 40), block(9, 60)];
  world.build([a, c]);
  world.build([c]);
  const hidden = standing(homes(), true);
  world.build([b, c]);
  const fresh = stageWorld();
  fresh.world.build([b, c]);
  assert.ok(standing(homes(), true) > hidden);
  assert.equal(standing(homes(), true), standing(fresh.homes(), true));
});

test('Nach einem neuen Bezugspunkt bleibt von der alten Geometrie nichts, auch bei wenigen Häusern', () => {
  const { world, homes, site } = stageWorld();
  world.build([block(5, 20), block(-20, 40)]);
  world.settle(site());
  world.build([block(9, 60)]);
  const fresh = stageWorld();
  fresh.world.build([block(9, 60)]);
  assert.equal(triangles(homes(), true), triangles(fresh.homes(), true));
});

test('Eine lange Suche zehrt nicht vom Zeitbudget für die Häuser', () => {
  const { own, world, homes, rider } = stageWorld();
  let now = 0;
  own.performance = { now: () => now };
  const { position } = rider;
  Object.defineProperty(rider, 'position', { get: () => { now += 5; return position; } });
  towards(world, 0, 0, 0);
  world.build([block(5, 20), block(150, 0), block(170, 0), block(185, 0)]);
  towards(world, 100, 0, 90);
  assert.equal(standing(homes(), false), 0);
});

test('Beim Nachholen über mehrere Bilder entsteht die Schattenkarte erst zum Schluss neu', () => {
  const { own, world, homes, frame, renderer } = stageWorld();
  clock(own, 5);
  towards(world, 0, 0, 0);
  world.build([block(5, 20), block(150, 0), block(170, 0), block(185, 0)]);
  frame();
  let updates = 0;
  renderer.shadowMap.render = function () { if (this.needsUpdate) updates++; this.needsUpdate = false; };
  const seen = [100, 101, 102].map((east) => {
    towards(world, east, 0, 90);
    frame();
    return [updates, standing(homes(), false) > 0];
  });
  assert.deepEqual(seen, [[1, true], [1, true], [2, false]]);
});

test('Ein ausgeblendetes nahes Haus kehrt nach dem Nachholen eines anderen zurück', () => {
  const { own, world, homes } = stageWorld();
  clock(own, 0);
  const houses = [block(5, 20), block(150, 5)];
  towards(world, 0, 0, 0);
  world.build(houses);
  const first = standing(homes(), true);
  world.build([houses[1]]);
  assert.equal(standing(homes(), true), 0);
  towards(world, 100, 0, 90);
  const caught = standing(homes(), true);
  assert.ok(caught > 50);
  world.build(houses);
  assert.equal(standing(homes(), true), first + caught);
});

test('Umbauen, Nachholen und Ausblenden legen keine neuen Globalen an', () => {
  const { own, world, frame } = stageWorld();
  clock(own, 0);
  const houses = [block(5, 20), block(150, 5)];
  const before = Object.getOwnPropertyNames(own);
  towards(world, 0, 0, 0);
  world.build(houses);
  world.build([houses[1]]);
  towards(world, 100, 0, 90);
  world.build(houses);
  frame();
  assert.deepEqual(Object.getOwnPropertyNames(own), before);
});
