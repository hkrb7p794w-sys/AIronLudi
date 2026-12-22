// Plastische Welt der 3D-Ansicht (Three.js als Ebene in MapLibre): Radfahrer mit Tretbewegung, Bäume, Häuser, Gras.
// Maße in Metern, x = Osten, y = Norden, z = oben, bezogen auf einen Ankerpunkt nahe dem Fahrer.
window.rideWorld = (dark) => {
  const T = THREE, random = (a, b = 0) => { const v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return v - Math.floor(v); };
  const sun = new T.Vector3(-0.55, -0.6, 0.75).normalize();
  const canvas = (size, draw) => {
    const element = document.createElement('canvas');
    element.width = element.height = size;
    draw(element.getContext('2d'), size);
    const texture = new T.CanvasTexture(element);
    texture.colorSpace = T.SRGBColorSpace;
    texture.anisotropy = 4;
    return texture;
  };

  /// Sammelt Flächen mit Farbe, Richtung und Texturlage zu einem Netz.
  class Shape {
    position = []; normal = []; color = []; uv = [];
    tri(points, normals, color, uvs = [[0, 0], [0, 0], [0, 0]]) {
      points.forEach((p, i) => { this.position.push(...p); this.normal.push(...(normals[i] || normals[0])); this.color.push(...(color.length === 3 && color[0].length ? color[i] : color)); this.uv.push(...uvs[i]); });
    }
    quad(a, b, c, d, normal, color, uv = [[0, 0], [1, 0], [1, 1], [0, 1]]) {
      this.tri([a, b, c], [normal], color, [uv[0], uv[1], uv[2]]);
      this.tri([a, c, d], [normal], color, [uv[0], uv[2], uv[3]]);
    }
    build() {
      const geometry = new T.BufferGeometry();
      for (const [name, size] of [['position', 3], ['normal', 3], ['color', 3], ['uv', 2]]) geometry.setAttribute(name, new T.BufferAttribute(new Float32Array(this[name]), size));
      return geometry;
    }
  }
  const rgb = (hex) => { const c = new T.Color(hex); return [c.r, c.g, c.b]; };

  // Blätter: ein Büschel als Bild; viele davon rund um die Krone, Licht wie auf einer Kugel.
  const leaves = canvas(128, (pen, size) => {
    for (let i = 0; i < 130; i++) {
      const angle = random(i, 1) * 6.283, reach = Math.sqrt(random(i, 2)) * size * 0.4, light = 74 + random(i, 3) * 26;
      pen.save();
      pen.translate(size / 2 + Math.cos(angle) * reach, size / 2 + Math.sin(angle) * reach);
      pen.rotate(random(i, 4) * 6.283);
      pen.fillStyle = `hsl(0 0% ${light}%)`;
      pen.beginPath();
      pen.ellipse(0, 0, 9, 4.5, 0, 0, 6.283);
      pen.fill();
      pen.restore();
    }
  });
  const needles = canvas(128, (pen, size) => {
    pen.lineCap = 'round';
    for (let i = 0; i < 260; i++) {
      const y = random(i, 1) * size, wide = (size / 2 - 4) * (0.35 + (0.65 * y) / size), side = random(i, 2) < 0.5 ? -1 : 1, start = random(i, 3) * wide * 0.75;
      pen.strokeStyle = `hsl(0 0% ${68 + random(i, 4) * 32}%)`;
      pen.lineWidth = 2.4;
      pen.beginPath();
      pen.moveTo(size / 2 + side * start, y * 0.86);
      pen.lineTo(size / 2 + side * (start + wide * 0.28), Math.min(size - 2, y * 0.86 + 13));
      pen.stroke();
    }
  });
  const blades = canvas(64, (pen, size) => {
    pen.lineCap = 'round';
    for (let i = 0; i < 26; i++) {
      const x = size * (0.2 + random(i, 1) * 0.6), top = size * (0.05 + random(i, 2) * 0.55);
      pen.strokeStyle = `hsl(0 0% ${60 + random(i, 3) * 40}%)`;
      pen.lineWidth = 2.2;
      pen.beginPath();
      pen.moveTo(x, size);
      pen.quadraticCurveTo(x, size * 0.6, x + (random(i, 4) - 0.5) * size * 0.5, top);
      pen.stroke();
    }
  });
  const facade = canvas(128, (pen, size) => {
    pen.fillStyle = '#ffffff';
    pen.fillRect(0, 0, size, size);
    for (let i = 0; i < 900; i++) { pen.fillStyle = `rgba(90,80,70,${random(i, 1) * 0.07})`; pen.fillRect(random(i, 2) * size, random(i, 3) * size, 3, 2); }
    pen.fillStyle = '#d8d4cc';
    pen.fillRect(38, 30, 52, 66);
    const glass = pen.createLinearGradient(0, 34, 0, 92);
    if (dark) { glass.addColorStop(0, '#ffdf9a'); glass.addColorStop(1, '#e8b35c'); } else { glass.addColorStop(0, '#8fb0c8'); glass.addColorStop(1, '#3e5468'); }
    pen.fillStyle = glass;
    pen.fillRect(43, 35, 42, 56);
    pen.fillStyle = '#f4f2ee';
    pen.fillRect(62, 35, 4, 56);
    pen.fillRect(43, 58, 42, 3);
    pen.fillStyle = 'rgba(60,50,40,.35)';
    pen.fillRect(36, 96, 56, 4);
  });
  const tiles = canvas(64, (pen, size) => {
    pen.fillStyle = '#ffffff';
    pen.fillRect(0, 0, size, size);
    for (let row = 0; row < 4; row++) {
      pen.fillStyle = 'rgba(0,0,0,.28)';
      pen.fillRect(0, row * 16, size, 3);
      for (let i = 0; i < 8; i++) { pen.fillStyle = `rgba(0,0,0,${random(row, i) * 0.16})`; pen.fillRect(i * 8 + (row % 2) * 4, row * 16 + 3, 7, 13); }
    }
  });
  facade.wrapS = facade.wrapT = tiles.wrapS = tiles.wrapT = T.RepeatWrapping;

  function trunk(shape, radius, height, color) {
    for (let i = 0; i < 6; i++) {
      const a = (i / 6) * 6.283, b = ((i + 1) / 6) * 6.283, at = (angle, r, z) => [Math.cos(angle) * r, Math.sin(angle) * r, z];
      shape.quad(at(a, radius, -0.6), at(b, radius, -0.6), at(b, radius * 0.6, height), at(a, radius * 0.6, height), [Math.cos((a + b) / 2), Math.sin((a + b) / 2), 0], color);
    }
  }
  /// Eine Karte mit Blättern: Mitte, zwei Richtungen; die Helligkeit fällt nach innen und unten ab.
  function card(shape, center, right, up, half, normal, color) {
    const corner = (x, y) => [0, 1, 2].map((k) => center[k] + right[k] * x * half + up[k] * y * half);
    shape.quad(corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1), normal, color);
  }
  const unit = (v) => { const l = Math.hypot(...v) || 1; return v.map((x) => x / l); };

  /// Laubbaum, Höhe 1: Krone aus mehreren Ballen.
  function broadleaf(seed, cards) {
    const wood = new Shape(), crown = new Shape();
    trunk(wood, 0.022, 0.5, rgb('#6a5645'));
    const balls = [[0, 0, 0.66, 0.24]];
    for (let i = 0; i < 6; i++) { const a = i * 1.05 + random(seed, i) * 0.8; balls.push([Math.cos(a) * 0.17, Math.sin(a) * 0.17, 0.47 + random(seed, i + 9) * 0.3, 0.13 + random(seed, i + 20) * 0.06]); }
    for (let i = 0; i < cards; i++) {
      const [bx, by, bz, r] = balls[i % balls.length], u = random(seed + i, 31) * 2 - 1, a = random(seed + i, 32) * 6.283, s = Math.sqrt(1 - u * u);
      const out = [Math.cos(a) * s, Math.sin(a) * s, u], center = [bx + out[0] * r * 0.8, by + out[1] * r * 0.8, bz + out[2] * r * 0.8];
      const t = random(seed + i, 33) * 6.283, right = [Math.cos(t), Math.sin(t), 0], up = unit([-Math.sin(t) * 0.35, Math.cos(t) * 0.35, 1]);
      const normal = unit([center[0], center[1], (center[2] - 0.5) * 1.1]), shade = 0.5 + 0.5 * Math.min(1, Math.max(0, (center[2] - 0.32) / 0.5));
      card(crown, center, right, up, 0.105 * Math.sqrt(90 / cards) * (0.8 + random(seed + i, 34) * 0.4), normal, [shade, shade, shade]);
    }
    return [wood.build(), crown.build()];
  }
  /// Nadelbaum, Höhe 1: schräg hängende Zweige in Stockwerken.
  function conifer(seed, rows) {
    const wood = new Shape(), crown = new Shape();
    trunk(wood, 0.018, 0.8, rgb('#5a4636'));
    for (let row = 0; row < rows; row++) {
      const t = row / rows, z = 0.14 + t * 0.82, reach = 0.19 * (1 - t) + 0.035, count = Math.max(3, Math.round(7 * (1 - t * 0.6)));
      for (let i = 0; i < count; i++) {
        const a = (i / count) * 6.283 + random(seed, row) * 6, out = [Math.cos(a), Math.sin(a), 0];
        const half = reach * 0.72, shade = 0.55 + 0.45 * random(seed + i, row);
        card(crown, [out[0] * reach * 0.5, out[1] * reach * 0.5, z - reach * 0.22], [-out[1], out[0], 0], unit([-out[0], -out[1], 0.75]), half, unit([out[0], out[1], 0.55]), [shade, shade, shade]);
      }
    }
    // Spitze: zwei gekreuzte Zweige.
    for (const a of [0, 1.57]) card(crown, [0, 0, 0.955], [Math.cos(a), Math.sin(a), 0], [0, 0, 1], 0.045, [0, 0, 1], [0.95, 0.95, 0.95]);
    return [wood.build(), crown.build()];
  }

  const foliage = (map, side = T.DoubleSide) => new T.MeshLambertMaterial({ map, alphaTest: 0.4, side, vertexColors: true });
  // Karten leuchten von beiden Seiten gleich: die Rückseite behält die Richtung der Krone.
  /// Abstand der Kamera zum Fahrer in Punkten.
  const distance = { value: 1 };
  const evenly = (material) => { material.onBeforeCompile = (shader) => { shader.fragmentShader = shader.fragmentShader.replace('#include <normal_fragment_begin>', 'vec3 normal = normalize(vNormal); vec3 nonPerturbedNormal = normal;')
    // Verkleinerte Bilder mischen Schwarz aus den durchsichtigen Stellen bei; das wird hier herausgerechnet.
    .replace('#include <map_fragment>', '#include <map_fragment>\n diffuseColor.rgb /= max(sampledDiffuseColor.a, 0.1);'
      // Was zwischen Kamera und Fahrer steht, löst sich zur Kamera hin auf (gerastert, ohne Sortieren).
      + ' if (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) > smoothstep(0.5, 0.85, 1.0 / (gl_FragCoord.w * rider))) discard;')
    .replace('void main() {', 'uniform float rider;\nvoid main() {'); shader.uniforms.rider = distance; }; return material; };
  const materials = {
    wood: new T.MeshLambertMaterial({ vertexColors: true }), leaves: evenly(foliage(leaves)), needles: evenly(foliage(needles)), blades: evenly(foliage(blades)),
    facade: new T.MeshLambertMaterial({ map: facade, vertexColors: true, side: T.DoubleSide }), tiles: new T.MeshLambertMaterial({ map: tiles, vertexColors: true, side: T.DoubleSide }),
  };

  const scene = new T.Scene(), camera = new T.Camera();
  scene.add(new T.HemisphereLight(dark ? '#5a6f9c' : '#dcebff', dark ? '#141a14' : '#7d8a5c', dark ? 2.2 : 1.9));
  const light = new T.DirectionalLight(dark ? '#8fa6d8' : '#fff1d6', dark ? 0.9 : 2.5);
  light.position.copy(sun);
  scene.add(light);

  const most = 900, kinds = [];
  for (const [near, far, map] of [[broadleaf(1, 110), broadleaf(1, 34), 'leaves'], [broadleaf(5, 110), broadleaf(5, 34), 'leaves'], [conifer(3, 13), conifer(3, 7), 'needles']]) {
    kinds.push([near, far].map((parts) => parts.map((geometry, i) => {
      const mesh = new T.InstancedMesh(geometry, i ? materials[map] : materials.wood, most);
      mesh.count = 0;
      mesh.frustumCulled = false;
      if (i) mesh.setColorAt(0, new T.Color());
      scene.add(mesh);
      return mesh;
    })));
  }
  const tuft = new Shape();
  for (const a of [0, 1.05, 2.1]) card(tuft, [0, 0, 0.5], [Math.cos(a), Math.sin(a), 0], [0, 0, 1], 0.5, [0, 0, 1], [1, 1, 1]);
  const grass = new T.InstancedMesh(tuft.build(), materials.blades, 5000);
  const post = new T.InstancedMesh((() => {
    const s = new Shape(), w = 0.06, side = (z0, z1, c) => [[1, 0], [0, 1], [-1, 0], [0, -1]].forEach(([x, y]) => s.quad([w * (x + y), w * (y - x), z0], [w * (x - y), w * (y + x), z0], [w * (x - y), w * (y + x), z1], [w * (x + y), w * (y - x), z1], [x, y, 0], c));
    side(-0.3, 0.68, rgb('#f4f4f2')); side(0.68, 0.88, rgb('#1c1c1c')); side(0.88, 1, rgb('#f4f4f2'));
    return s.build();
  })(), materials.wood, 60);
  for (const mesh of [grass, post]) { mesh.count = 0; mesh.frustumCulled = false; scene.add(mesh); }
  grass.setColorAt(0, new T.Color());
  const homes = [materials.facade, materials.tiles].map((material) => { const mesh = new T.Mesh(new T.BufferGeometry(), material); mesh.frustumCulled = false; scene.add(mesh); return mesh; });

  /// Radfahrer von Kopf bis Rad; pedal(Winkel) stellt Kurbel und Beine.
  function cyclist(jersey) {
    const group = new T.Group(), body = new T.Group(), lambert = (color) => new T.MeshLambertMaterial({ color });
    group.add(body);
    const skin = lambert('#d39b78'), cloth = lambert(jersey), black = lambert('#1d2026'), white = lambert('#f5f5f2'), metal = lambert('#c9ced6'), frame = lambert('#20252e');
    const add = (geometry, material, parent = body) => { const mesh = new T.Mesh(geometry, material); mesh.frustumCulled = false; parent.add(mesh); return mesh; };
    const up = new T.Vector3(0, 1, 0), v = (x, y, z) => new T.Vector3(x, y, z);
    const place = (mesh, a, b) => { mesh.position.copy(a).add(b).multiplyScalar(0.5); mesh.quaternion.setFromUnitVectors(up, b.clone().sub(a).normalize()); };
    const limb = (radius, a, b, material) => { const mesh = add(new T.CapsuleGeometry(radius, a.distanceTo(b), 4, 10), material); place(mesh, a, b); return mesh; };
    const wheels = [-0.5, 0.5].map((y) => {
      const wheel = new T.Group();
      wheel.position.set(0, y, 0.34);
      const tyre = add(new T.TorusGeometry(0.325, 0.018, 8, 36), black, wheel), rim = add(new T.TorusGeometry(0.295, 0.014, 6, 36), metal, wheel);
      tyre.rotation.y = rim.rotation.y = Math.PI / 2;
      for (let i = 0; i < 8; i++) { const spoke = add(new T.CylinderGeometry(0.003, 0.003, 0.58, 4), metal, wheel); spoke.rotation.x = (i / 8) * Math.PI; }
      body.add(wheel);
      return wheel;
    });
    const bottom = v(0, -0.06, 0.27), seat = v(0, -0.22, 0.86), head = v(0, 0.36, 0.84), rear = v(0, -0.5, 0.34), front = v(0, 0.5, 0.34);
    for (const [a, b, r] of [[bottom, seat, 0.017], [bottom, head, 0.022], [seat, head, 0.017], [rear, bottom, 0.013], [rear, seat, 0.011], [front, head, 0.015]]) limb(r, a, b, frame);
    limb(0.03, v(0, -0.32, 0.94), v(0, -0.14, 0.95), black);
    limb(0.014, v(-0.2, 0.42, 0.92), v(0.2, 0.42, 0.92), black);
    for (const x of [-0.2, 0.2]) limb(0.014, v(x, 0.42, 0.92), v(x, 0.54, 0.9), black);
    // Rumpf aus Becken, Rücken und Schultern.
    const torso = add(new T.SphereGeometry(1, 18, 14), cloth);
    torso.scale.set(0.175, 0.14, 0.34);
    torso.position.set(0, 0.02, 1.2);
    torso.rotation.x = -0.72;
    const hips = add(new T.SphereGeometry(1, 16, 12), black);
    hips.scale.set(0.17, 0.16, 0.15);
    hips.position.set(0, -0.22, 1.02);
    limb(0.065, v(-0.13, 0.2, 1.36), v(0.13, 0.2, 1.36), cloth);
    limb(0.05, v(0, 0.24, 1.38), v(0, 0.31, 1.45), skin);
    const face = add(new T.SphereGeometry(0.095, 16, 12), skin);
    face.position.set(0, 0.35, 1.49);
    const helmet = add(new T.SphereGeometry(1, 18, 12), white);
    helmet.scale.set(0.115, 0.155, 0.095);
    helmet.position.set(0, 0.33, 1.55);
    for (const x of [-0.045, 0, 0.045]) { const vent = add(new T.SphereGeometry(1, 8, 6), black); vent.scale.set(0.012, 0.1, 0.02); vent.position.set(x, 0.29, 1.632 - Math.abs(x) * 0.35); }
    for (const side of [-1, 1]) {
      const shoulder = v(side * 0.18, 0.2, 1.36), elbow = v(side * 0.24, 0.3, 1.12), hand = v(side * 0.2, 0.52, 0.95);
      limb(0.045, shoulder, elbow, cloth);
      limb(0.034, elbow, hand, skin);
      limb(0.035, hand, v(side * 0.2, 0.56, 0.95), black);
    }
    const legs = [-1, 1].map((side) => ({ side, thigh: limb(0.07, v(0, 0, 0), v(0, 0.36, 0), black), knee: add(new T.SphereGeometry(0.052, 10, 8), skin),
      shin: limb(0.045, v(0, 0, 0), v(0, 0.38, 0), skin), sock: limb(0.038, v(0, 0, 0), v(0, 0.08, 0), white), shoe: limb(0.038, v(0, 0, 0), v(0, 0.17, 0), white), crank: limb(0.012, v(0, 0, 0), v(0, 0.17, 0), metal) }));
    const shadow = add(new T.CircleGeometry(1, 24), new T.MeshBasicMaterial({ color: '#000000', transparent: true, opacity: dark ? 0.4 : 0.28, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -4, polygonOffsetUnits: -4 }), group);
    shadow.scale.set(0.26, 0.85, 1);
    shadow.position.set(0.2, 0.12, 0.05);
    const pedal = (angle) => {
      for (const leg of legs) {
        const turn = angle + (leg.side > 0 ? 0 : Math.PI), x = leg.side * 0.1;
        const axle = v(x, bottom.y, bottom.z), foot = v(x, bottom.y + Math.sin(turn) * 0.17, bottom.z + Math.cos(turn) * 0.17), hip = v(leg.side * 0.095, -0.2, 0.99);
        const ankle = v(x, foot.y - 0.09, foot.z + 0.1), span = ankle.clone().sub(hip), length = Math.min(0.86, span.length());
        const along = (0.44 ** 2 - 0.43 ** 2 + length ** 2) / (2 * length), bend = Math.sqrt(Math.max(0, 0.44 ** 2 - along ** 2)), way = span.clone().normalize();
        const knee = hip.clone().addScaledVector(way, along).add(v(0, -way.z, way.y).multiplyScalar(bend));
        place(leg.thigh, hip, knee);
        leg.knee.position.copy(knee);
        place(leg.shin, knee, ankle);
        place(leg.sock, ankle.clone().lerp(knee, 0.22), ankle);
        place(leg.shoe, v(x, foot.y - 0.08, foot.z + 0.02), v(x, foot.y + 0.09, foot.z + 0.01));
        place(leg.crank, axle, foot);
      }
    };
    pedal(0.8);
    scene.add(group);
    return { group, body, wheels, pedal, cloth };
  }

  let map, renderer, anchor = null, height = () => 0;
  const me = cyclist('#e8551f'), others = [];
  const meters = (lng, lat) => [(lng - anchor.lng) * anchor.kx, (lat - anchor.lat) * anchor.ky];
  /// Höhe aus einem Raster (8 m in der Nähe, weiter weg 40 und 160 m): Die Abfrage bei MapLibre ist für tausende Grashalme zu langsam.
  const node = (site, size, i, j) => {
    const key = `${size}:${i}:${j}`;
    let value = site.grid.get(key);
    if (value === undefined) site.grid.set(key, value = height(site.lng + (i * size) / site.kx, site.lat + (j * size) / site.ky) - site.z);
    return value;
  };
  const ground = (lng, lat) => {
    const px = (lng - anchor.lng) * anchor.kx, py = (lat - anchor.lat) * anchor.ky, far = Math.max(Math.abs(px), Math.abs(py)), size = far < 152 ? 8 : far < 400 ? 40 : 160;
    const x = px / size, y = py / size, i = Math.floor(x), j = Math.floor(y), u = x - i, v = y - j;
    return (node(anchor, size, i, j) * (1 - u) + node(anchor, size, i + 1, j) * u) * (1 - v) + (node(anchor, size, i, j + 1) * (1 - u) + node(anchor, size, i + 1, j + 1) * u) * v;
  };

  const seatOn = (rider, at, side) => {
    const angle = (at.bearing * Math.PI) / 180, dx = Math.sin(angle), dy = Math.cos(angle);
    const lng = at.lng + (dy * side) / anchor.kx, lat = at.lat - (dx * side) / anchor.ky, [x, y] = meters(lng, lat);
    const ahead = height(lng + (dx * 4) / anchor.kx, lat + (dy * 4) / anchor.ky), behind = height(lng - (dx * 4) / anchor.kx, lat - (dy * 4) / anchor.ky);
    rider.group.position.set(x, y, height(lng, lat) - anchor.z + 0.03);
    rider.group.rotation.set(0, 0, -angle);
    rider.group.rotateX(Math.atan2(ahead - behind, 8));
  };

  function trees(list, here) {
    const matrix = new T.Matrix4(), turn = new T.Quaternion(), axis = new T.Vector3(0, 0, 1), color = new T.Color(), counts = kinds.map(() => [0, 0]);
    for (const tree of list) {
      const [x, y] = meters(tree.lng, tree.lat), [hx, hy] = meters(here.lng, here.lat), level = Math.hypot(x - hx, y - hy) < 110 ? 0 : 1;
      const index = counts[tree.kind][level];
      if (index >= most) continue;
      counts[tree.kind][level]++;
      turn.setFromAxisAngle(axis, tree.turn);
      matrix.compose(new T.Vector3(x, y, ground(tree.lng, tree.lat)), turn, new T.Vector3(tree.height * tree.wide, tree.height * tree.wide, tree.height));
      kinds[tree.kind][level].forEach((mesh, part) => { mesh.setMatrixAt(index, matrix); if (part) mesh.setColorAt(index, color.set(tree.color)); });
    }
    kinds.forEach((levels, kind) => levels.forEach((parts, level) => parts.forEach((mesh) => { mesh.count = counts[kind][level]; mesh.instanceMatrix.needsUpdate = true; if (mesh.instanceColor) mesh.instanceColor.needsUpdate = true; })));
  }

  function verge(tufts, posts) {
    const matrix = new T.Matrix4(), turn = new T.Quaternion(), axis = new T.Vector3(0, 0, 1), color = new T.Color();
    grass.count = Math.min(5000, tufts.length);
    for (let i = 0; i < grass.count; i++) {
      const t = tufts[i], [x, y] = meters(t.lng, t.lat);
      matrix.compose(new T.Vector3(x, y, ground(t.lng, t.lat) - 0.05), turn.setFromAxisAngle(axis, t.turn), new T.Vector3(t.size * 1.5, t.size * 1.5, t.size));
      grass.setMatrixAt(i, matrix);
      grass.setColorAt(i, color.set(t.color));
    }
    grass.instanceMatrix.needsUpdate = true;
    grass.instanceColor.needsUpdate = true;
    post.count = Math.min(60, posts.length);
    for (let i = 0; i < post.count; i++) {
      const [x, y] = meters(posts[i].lng, posts[i].lat);
      post.setMatrixAt(i, matrix.compose(new T.Vector3(x, y, ground(posts[i].lng, posts[i].lat)), turn.setFromAxisAngle(axis, posts[i].turn), new T.Vector3(1, 1, 1)));
    }
    post.instanceMatrix.needsUpdate = true;
  }

  /// Häuser mit Fenstern; rechteckige bis 13 m Höhe bekommen ein Satteldach, alle anderen ein Flachdach.
  function build(houses) {
    const walls = new Shape(), roofs = new Shape();
    for (const house of houses) {
      const ring = house.polygon[0].slice(0, -1).map((p) => meters(p[0], p[1]));
      if (ring.length < 3) continue;
      let area = 0;
      ring.forEach((p, i) => { const q = ring[(i + 1) % ring.length]; area += p[0] * q[1] - q[0] * p[1]; });
      if (area < 0) ring.reverse();
      area = Math.abs(area / 2);
      if (area < 6) continue;
      const some = Math.ceil(ring.length / 6), base = Math.min(...house.polygon[0].filter((_, i) => i % some === 0).map((p) => ground(p[0], p[1]))), low = base + (house.properties.render_min_height || 0) - (house.properties.render_min_height ? 0 : 0.8);
      const tint = rgb(house.wall), cover = rgb(house.roof);
      // Ausrichtung nach der längsten Wand.
      let long = 0, angle = 0;
      ring.forEach((p, i) => { const q = ring[(i + 1) % ring.length], l = Math.hypot(q[0] - p[0], q[1] - p[1]); if (l > long) { long = l; angle = Math.atan2(q[1] - p[1], q[0] - p[0]); } });
      const ex = [Math.cos(angle), Math.sin(angle)], ey = [-ex[1], ex[0]], us = ring.map((p) => p[0] * ex[0] + p[1] * ex[1]), vs = ring.map((p) => p[0] * ey[0] + p[1] * ey[1]);
      let u0 = Math.min(...us), u1 = Math.max(...us), v0 = Math.min(...vs), v1 = Math.max(...vs), a = ex, b = ey;
      if (u1 - u0 < v1 - v0) { [u0, u1, v0, v1] = [v0, v1, -u1, -u0]; a = ey; b = [-ex[0], -ex[1]]; }
      const wide = v1 - v0, pitched = area > 0.78 * (u1 - u0) * wide && house.height <= 13 && wide < 16 && area > 25, rise = pitched ? Math.min(4.2, wide * 0.38) : 0;
      const top = base + Math.max(2.6, house.height - rise * 0.8);
      const edge = (p, q, h0, h1, peak) => {
        const length = Math.hypot(q[0] - p[0], q[1] - p[1]);
        if (length < 0.2) return;
        const normal = [(q[1] - p[1]) / length, -(q[0] - p[0]) / length, 0], n = length < 2 ? 0 : Math.max(1, Math.round(length / 3.2)), m = Math.max(1, Math.round((h1 - base) / 3)), foot = ((base - h0) / Math.max(1, h1 - base)) * m;
        walls.quad([...p, h0], [...q, h0], [...q, h1], [...p, h1], normal, tint, [[0, -Math.min(0.2, foot)], [n, -Math.min(0.2, foot)], [n, m], [0, m]]);
        if (peak) walls.tri([[...p, h1], [...q, h1], peak], [normal], tint);
      };
      if (pitched) {
        const at = (u, w) => [a[0] * u + b[0] * w, a[1] * u + b[1] * w], mid = (v0 + v1) / 2, over = 0.45, drop = (rise / (wide / 2)) * over;
        const c = [at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1)], ridge = [[...at(u0, mid), top + rise], [...at(u1, mid), top + rise]];
        edge(c[0], c[1], low, top); edge(c[1], c[2], low, top, ridge[1]); edge(c[2], c[3], low, top); edge(c[3], c[0], low, top, ridge[0]);
        const r0 = [...at(u0 - over, mid), top + rise + 0.08], r1 = [...at(u1 + over, mid), top + rise + 0.08], slope = Math.hypot(rise, wide / 2), n = (u1 - u0) / 2.4, m = slope / 1.6;
        for (const side of [-1, 1]) {
          const eave = side < 0 ? v0 - over : v1 + over, e0 = [...at(u0 - over, eave), top - drop + 0.08], e1 = [...at(u1 + over, eave), top - drop + 0.08];
          const normal = unit([b[0] * side * rise, b[1] * side * rise, wide / 2]);
          if (side < 0) roofs.quad(e0, e1, r1, r0, normal, cover, [[0, 0], [n, 0], [n, m], [0, m]]); else roofs.quad(e1, e0, r0, r1, normal, cover, [[0, 0], [n, 0], [n, m], [0, m]]);
        }
      } else {
        ring.forEach((p, i) => edge(p, ring[(i + 1) % ring.length], low, top));
        const flat = rgb(dark ? '#3b3d43' : '#8d8f92');
        for (const [i, j, k] of T.ShapeUtils.triangulateShape(ring.map((p) => new T.Vector2(...p)), [])) roofs.tri([[...ring[i], top], [...ring[j], top], [...ring[k], top]], [[0, 0, 1]], flat, [[0.1, 0.1], [0.1, 0.1], [0.1, 0.1]]);
      }
    }
    [walls, roofs].forEach((shape, i) => { homes[i].geometry.dispose(); homes[i].geometry = shape.build(); });
  }

  return {
    sun,
    layer: {
      id: 'world', type: 'custom', renderingMode: '3d',
      onAdd(owner, gl) {
        map = owner;
        height = (lng, lat) => map.queryTerrainElevation([lng, lat]) || 0;
        renderer = new T.WebGLRenderer({ canvas: map.getCanvas(), context: gl, antialias: true });
        renderer.autoClear = false;
      },
      render(gl, args) {
        if (!anchor) return;
        distance.value = map.transform.cameraToCenterDistance;
        const at = maplibregl.MercatorCoordinate.fromLngLat([anchor.lng, anchor.lat], anchor.z), s = at.meterInMercatorCoordinateUnits();
        camera.projectionMatrix.fromArray(args.defaultProjectionData.mainMatrix)
          .multiply(new T.Matrix4().makeTranslation(at.x, at.y, at.z).scale(new T.Vector3(s, -s, s)));
        camera.projectionMatrixInverse.copy(camera.projectionMatrix).invert();
        renderer.resetState();
        renderer.render(scene, camera);
      },
    },
    /// Neuer Bezugspunkt samt Höhen, in Häppchen gemessen; gilt erst mit settle(). Danach alles neu setzen.
    async survey(here, breathe) {
      const site = { lng: here.lng, lat: here.lat, kx: 111320 * Math.cos((here.lat * Math.PI) / 180), ky: 110540, z: height(here.lng, here.lat), grid: new Map() };
      for (const [size, half] of [[8, 20], [40, 11], [160, 11]]) {
        for (let i = -half; i <= half; i++) {
          for (let j = -half; j <= half; j++) node(site, size, i, j);
          await breathe();
        }
      }
      return site;
    },
    settle(site) { anchor = site; },
    ready: () => anchor !== null,
    trees, verge, build,
    ride(at, angle, rolled, lean) {
      if (!anchor) return;
      seatOn(me, at, 1.3);
      me.body.rotation.y = lean;
      me.pedal(angle);
      for (const wheel of me.wheels) wheel.rotation.x = -rolled / 0.34;
    },
    friends(list, angle) {
      while (others.length < list.length) others.push(cyclist('#ffffff'));
      others.forEach((rider, i) => {
        const friend = list[i];
        rider.group.visible = Boolean(friend && anchor);
        if (!rider.group.visible) return;
        rider.cloth.color.set(friend.color);
        seatOn(rider, friend, i % 2 ? 0.4 : -0.6);
        rider.pedal(angle + i + 1);
      });
    },
  };
};
