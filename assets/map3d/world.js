// Maße in Metern, x = Osten, y = Norden, z = oben, bezogen auf einen Ankerpunkt nahe dem Fahrer.
(() => {
  const random = (a, b = 0) => { const v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return v - Math.floor(v); };
  const unit = (v) => { const l = Math.hypot(...v) || 1; return v.map((x) => x / l); };
  const known = new Map();
  const rgb = (hex) => {
    let value = known.get(hex);
    if (!value) { const c = new THREE.Color(hex); known.set(hex, value = [c.r, c.g, c.b]); }
    return value;
  };
  const NO_UV = [[0, 0], [0, 0], [0, 0]];
  const turned = (a, b, c, normal) => ((b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1])) * normal[0]
    + ((b[2] - a[2]) * (c[0] - a[0]) - (b[0] - a[0]) * (c[2] - a[2])) * normal[1]
    + ((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])) * normal[2] < 0;
  const shaded = (color, factor) => color.map((value) => value * factor);
  const clamp = (value) => Math.min(1, Math.max(0, value));

  /// Sammelt Flächen mit Farbe, Richtung und Texturlage zu einem Netz.
  class Shape {
    position = []; normal = []; color = []; uv = []; lamp = [];
    vertex(p, n, c, t, lamp) {
      this.position.push(p[0], p[1], p[2]);
      this.normal.push(n[0], n[1], n[2]);
      this.color.push(c[0], c[1], c[2]);
      this.uv.push(t[0], t[1]);
      this.lamp.push(lamp);
    }
    tri(points, normals, color, uvs = NO_UV, lamp = 0) {
      for (let i = 0; i < 3; i++) this.vertex(points[i], normals[i] || normals[0], color, uvs[i], lamp);
    }
    quad(a, b, c, d, normal, color, uv = [[0, 0], [1, 0], [1, 1], [0, 1]], lamp = 0) {
      const back = turned(a, b, c, normal), second = back ? d : b, fourth = back ? b : d, u = uv[back ? 3 : 1], w = uv[back ? 1 : 3];
      this.vertex(a, normal, color, uv[0], lamp);
      this.vertex(second, normal, color, u, lamp);
      this.vertex(c, normal, color, uv[2], lamp);
      this.vertex(a, normal, color, uv[0], lamp);
      this.vertex(c, normal, color, uv[2], lamp);
      this.vertex(fourth, normal, color, w, lamp);
    }
    get triangles() { return this.position.length / 9; }
    build() {
      const geometry = new THREE.BufferGeometry();
      for (const [name, size] of [['position', 3], ['normal', 3], ['color', 3], ['uv', 2], ['lamp', 1]]) geometry.setAttribute(name, new THREE.BufferAttribute(new Float32Array(this[name]), size));
      return geometry;
    }
  }

  const FACADES = ['plaster', 'shutters', 'brick', 'timber', 'ribbon', 'curtain'];
  const RESIDENTIAL = 4, HIGHRISE_FROM = 16, ROWS = 4, GROUND = 0, UPPER = 1, DOOR = 2, PLAIN = 3;
  const BAY = 2.9, FLOOR = 3, SOCLE = 0.45, MOST_FLOORS = 28;

  const facadeKind = (height, seed) => (height > HIGHRISE_FROM ? RESIDENTIAL + Math.floor(seed * (FACADES.length - RESIDENTIAL)) : Math.floor(seed * RESIDENTIAL));
  const houseSeed = (lng, lat) => random(Math.round(lng * 1e5), Math.round(lat * 1e5));
  const bays = (length) => (length < 1.6 ? 0 : Math.max(1, Math.round(length / BAY)));
  const lengths = (ring) => ring.map((p, i) => { const q = ring[(i + 1) % ring.length]; return Math.hypot(q[0] - p[0], q[1] - p[1]); });
  const openings = (ring, seed) => {
    const sides = lengths(ring), front = sides.indexOf(Math.max(...sides));
    return sides.map((length, i) => { const count = bays(length); return { bays: count, door: i === front && count ? Math.floor(random(seed, 5) * count) : -1 }; });
  };

  const rowUv = (row, v) => (row + 0.006 + 0.988 * v) / ROWS;
  const strip = (row, from, to, bottom = 0, top = 1) => [[from, rowUv(row, bottom)], [to, rowUv(row, bottom)], [to, rowUv(row, top)], [from, rowUv(row, top)]];

  function wallTint(kind, wall, seed, dark) {
    if (FACADES[kind] === 'brick') return shaded(rgb(['#ffffff', '#ffe3cc', '#e9d9d0', '#fff0d8'][Math.floor(random(seed, 8) * 4)]), dark ? 0.22 : 1);
    if (FACADES[kind] === 'timber') return shaded(rgb(['#b98a62', '#9a7050', '#c9a679', '#8f8b84'][Math.floor(random(seed, 8) * 4)]), dark ? 0.22 : 1);
    return rgb(wall);
  }

  const blank = () => ({ walls: FACADES.map(() => new Shape()), roofs: new Shape(), stone: new Shape() });

  function shell(house, into = blank()) {
    const { dark, seed, simple } = house, ring = [...house.ring];
    let area = 0;
    ring.forEach((p, i) => { const q = ring[(i + 1) % ring.length]; area += p[0] * q[1] - q[0] * p[1]; });
    if (area < 0) ring.reverse();
    area = Math.abs(area / 2);
    let long = 0, angle = 0;
    ring.forEach((p, i) => { const q = ring[(i + 1) % ring.length], l = Math.hypot(q[0] - p[0], q[1] - p[1]); if (l > long) { long = l; angle = Math.atan2(q[1] - p[1], q[0] - p[0]); } });
    const ex = [Math.cos(angle), Math.sin(angle)], ey = [-ex[1], ex[0]], us = ring.map((p) => p[0] * ex[0] + p[1] * ex[1]), vs = ring.map((p) => p[0] * ey[0] + p[1] * ey[1]);
    let u0 = Math.min(...us), u1 = Math.max(...us), v0 = Math.min(...vs), v1 = Math.max(...vs), a = ex, b = ey;
    if (u1 - u0 < v1 - v0) { [u0, u1, v0, v1] = [v0, v1, -u1, -u0]; a = ey; b = [-ex[0], -ex[1]]; }
    const wide = v1 - v0, pitched = area > 0.78 * (u1 - u0) * wide && house.height <= 13 && wide < 16 && area > 25, rise = pitched ? Math.min(4.2, wide * 0.38) : 0;
    const { base, low } = house, raised = low > base, floor0 = raised ? low : base, top = raised ? Math.max(low + 0.6, base + house.height - rise * 0.8) : base + Math.max(2.6, house.height - rise * 0.8), tall = top - floor0;
    const kind = facadeKind(house.height, seed), walls = into.walls[kind], { roofs, stone } = into;
    const tint = wallTint(kind, house.wall, seed, dark), cover = rgb(house.roof);
    const plinth = rgb(dark ? '#3a3835' : '#8f877c'), trim = rgb(dark ? '#4a4a48' : '#d9d4c8'), board = rgb(dark ? '#2a221c' : '#6e5646');
    const ground = raised ? 0 : tall <= FLOOR + 1.2 ? tall : FLOOR + 0.1;
    let plan;
    const floors = ground < tall ? Math.min(MOST_FLOORS, Math.max(1, Math.round((tall - ground) / FLOOR))) : 0;

    const edge = (p, q, index, peak) => {
      const length = Math.hypot(q[0] - p[0], q[1] - p[1]);
      if (length < 0.2) return;
      const normal = [(q[1] - p[1]) / length, -(q[0] - p[0]) / length, 0];
      if (simple) {
        const count = bays(length), shift = Math.floor(random(seed, index + 11) * 50), across = count || 0.18, storeys = Math.max(1, Math.round(tall / FLOOR)), v0 = ((low - floor0) / tall) * storeys;
        walls.quad([p[0], p[1], low], [q[0], q[1], low], [q[0], q[1], top], [p[0], p[1], top], normal, tint, [[shift, v0], [shift + across, v0], [shift + across, storeys], [shift, storeys]], Math.floor(random(seed * 97 + index, 1) * 997));
        if (peak) walls.tri([[p[0], p[1], top], [q[0], q[1], top], peak], [normal], tint, [[0, 0], [0.18, 0], [0.09, 0.18]]);
        return;
      }
      const { bays: count, door } = plan[index];
      const along = (t, z, out = 0) => [p[0] + ((q[0] - p[0]) * t) / length + normal[0] * out, p[1] + ((q[1] - p[1]) * t) / length + normal[1] * out, z];
      const panel = (from, to, z0, z1, uv, lamp = 0, out = 0, shape = walls, color = tint) => shape.quad(along(from, z0, out), along(to, z0, out), along(to, z1, out), along(from, z1, out), normal, color, uv, lamp);
      const plinthed = (from, to) => {
        if (to - from < 0.05) return;
        panel(from, to, low, base + SOCLE, [[from / 2, 0], [to / 2, 0], [to / 2, 0.4], [from / 2, 0.4]], 0, 0.07, stone, plinth);
        stone.quad(along(from, base + SOCLE, 0.07), along(to, base + SOCLE, 0.07), along(to, base + SOCLE), along(from, base + SOCLE), [0, 0, 1], plinth, [[0, 0], [1, 0], [1, 0.1], [0, 0.1]]);
      };
      const lamp = () => Math.floor(random(seed * 97 + index, floorLamp++) * 997);
      let floorLamp = 1;
      if (!count) {
        panel(0, length, low, top, strip(PLAIN, 0, length / BAY));
      } else if (raised) {
        const shift = Math.floor(random(seed, index + 11) * 50), step = tall / floors;
        for (let floor = 0; floor < floors; floor++) panel(0, length, floor0 + floor * step, floor0 + (floor + 1) * step, strip(UPPER, shift, shift + count), lamp());
      } else {
        const bay = length / count, shift = Math.floor(random(seed, index + 11) * 50), foot = base + Math.min(SOCLE, ground * 0.2);
        const run = (from, to) => { if (to > from) panel(from * bay, to * bay, foot, base + ground, strip(GROUND, shift + from, shift + to), lamp()); };
        if (door < 0) {
          run(0, count);
          plinthed(0, length);
        } else {
          run(0, door);
          run(door + 1, count);
          panel(door * bay, (door + 1) * bay, base, base + ground, strip(DOOR, 0, 1), lamp());
          plinthed(0, door * bay);
          plinthed((door + 1) * bay, length);
        }
        const step = floors ? (top - base - ground) / floors : 0;
        for (let floor = 0; floor < floors; floor++) panel(0, length, base + ground + floor * step, base + ground + (floor + 1) * step, strip(UPPER, shift, shift + count), lamp());
      }
      if (peak) {
        walls.tri([[...p, top], [...q, top], peak], [normal], tint, [[0, rowUv(PLAIN, 0)], [length / BAY, rowUv(PLAIN, 0)], [length / BAY / 2, rowUv(PLAIN, 1)]]);
        const size = Math.min(1.7, rise * 0.55);
        if (size > 0.9) panel(length / 2 - size / 2, length / 2 + size / 2, top + 0.1, top + 0.1 + size, strip(UPPER, 0.2, 0.8, 0.18, 0.86), lamp(), 0.03);
      }
    };

    let chimney = false;
    if (pitched) {
      const at = (u, w) => [a[0] * u + b[0] * w, a[1] * u + b[1] * w], mid = (v0 + v1) / 2, over = 0.45, drop = (rise / (wide / 2)) * over;
      const c = [at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1)], ridge = [[...at(u0, mid), top + rise], [...at(u1, mid), top + rise]];
      plan = simple ? null : openings(c, seed);
      edge(c[0], c[1], 0); edge(c[1], c[2], 1, ridge[1]); edge(c[2], c[3], 2); edge(c[3], c[0], 3, ridge[0]);
      const r0 = [...at(u0 - over, mid), top + rise + 0.08], r1 = [...at(u1 + over, mid), top + rise + 0.08], slope = Math.hypot(rise, wide / 2), n = (u1 - u0) / 2.4, m = slope / 1.6;
      const lower = (p, by) => [p[0], p[1], p[2] - by];
      for (const side of [-1, 1]) {
        const eave = side < 0 ? v0 - over : v1 + over, e0 = [...at(u0 - over, eave), top - drop + 0.08], e1 = [...at(u1 + over, eave), top - drop + 0.08];
        const normal = unit([b[0] * side * rise, b[1] * side * rise, wide / 2]), outward = [b[0] * side, b[1] * side, 0];
        if (side < 0) roofs.quad(e0, e1, r1, r0, normal, cover, [[0, 0], [n, 0], [n, m], [0, m]]); else roofs.quad(e1, e0, r0, r1, normal, cover, [[0, 0], [n, 0], [n, m], [0, m]]);
        if (simple) continue;
        stone.quad(lower(e0, 0.2), lower(e1, 0.2), e1, e0, outward, board, [[0, 0], [n, 0], [n, 0.1], [0, 0.1]]);
        stone.quad(lower(e0, 0.2), lower(r0, 0.2), r0, e0, [-a[0], -a[1], 0], board, [[0, 0], [m, 0], [m, 0.1], [0, 0.1]]);
        stone.quad(lower(e1, 0.2), lower(r1, 0.2), r1, e1, [a[0], a[1], 0], board, [[0, 0], [m, 0], [m, 0.1], [0, 0.1]]);
        const lip = (end) => [end[0] + b[0] * side * 0.18, end[1] + b[1] * side * 0.18, end[2] - 0.08];
        const crest = (end) => [end[0], end[1], end[2] + 0.09];
        roofs.quad(lip(r0), lip(r1), crest(r1), crest(r0), normal, shaded(cover, 0.75), [[0, 0], [n, 0], [n, 0.2], [0, 0.2]]);
      }
      chimney = !simple;
      if (simple) return { kind, pitched, chimney, plan, ...into };
      const u = u0 + (u1 - u0) * (random(seed, 21) < 0.5 ? 0.25 : 0.72), w = mid + (random(seed, 22) < 0.5 ? -1 : 1) * wide * 0.16, half = 0.32;
      const foot = top + rise * (1 - Math.abs(w - mid) / (wide / 2)) - 0.25, head = top + rise + 0.55, soot = rgb(dark ? '#3c2b25' : random(seed, 23) < 0.6 ? '#9b5a47' : '#a8a29a');
      const box = [at(u - half, w - half), at(u + half, w - half), at(u + half, w + half), at(u - half, w + half)];
      box.forEach((p, i) => { const q = box[(i + 1) % 4], n2 = unit([q[1] - p[1], p[0] - q[0], 0]); stone.quad([...p, foot], [...q, foot], [...q, head], [...p, head], n2, soot, [[0, 0], [0.3, 0], [0.3, 0.6], [0, 0.6]]); });
      stone.quad(...box.map((p) => [...p, head]), [0, 0, 1], shaded(soot, 0.35));
    } else {
      plan = simple ? null : openings(ring, seed);
      ring.forEach((p, i) => edge(p, ring[(i + 1) % ring.length], i));
      const flat = rgb(dark ? '#3b3d43' : random(seed, 24) < 0.5 ? '#8d8f92' : '#a39a8c');
      for (const [i, j, k] of THREE.ShapeUtils.triangulateShape(ring.map((p) => new THREE.Vector2(...p)), [])) stone.tri([[...ring[i], top], [...ring[j], top], [...ring[k], top]], [[0, 0, 1]], flat, [i, j, k].map((n) => [ring[n][0] / 4, ring[n][1] / 4]));
      if (!simple) ring.forEach((p, i) => {
        const q = ring[(i + 1) % ring.length], length = Math.hypot(q[0] - p[0], q[1] - p[1]);
        if (length < 0.2) return;
        const normal = [(q[1] - p[1]) / length, -(q[0] - p[0]) / length, 0], out = (point, by, z) => [point[0] + normal[0] * by, point[1] + normal[1] * by, z];
        const uv = [[0, 0], [length / 2, 0], [length / 2, 0.2], [0, 0.2]];
        stone.quad(out(p, 0.14, top - 0.12), out(q, 0.14, top - 0.12), out(q, 0.14, top + 0.4), out(p, 0.14, top + 0.4), normal, trim, uv);
        stone.quad(out(p, 0.14, top + 0.4), out(q, 0.14, top + 0.4), out(q, -0.18, top + 0.4), out(p, -0.18, top + 0.4), [0, 0, 1], trim, uv);
        stone.quad(out(q, -0.18, top), out(p, -0.18, top), out(p, -0.18, top + 0.4), out(q, -0.18, top + 0.4), shaded(normal, -1), shaded(trim, 0.8), uv);
      });
    }
    return { kind, pitched, chimney, plan, ...into };
  }

  const noise = (x, y, seed) => {
    let h = Math.imul(x, 374761393) ^ Math.imul(y, 668265263) ^ Math.imul(seed + 1, 1274126177);
    h = Math.imul(h ^ (h >>> 13), 1103515245);
    return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
  };
  const inside = (x, y, [x0, y0, x1, y1], grow = 0) => x >= x0 - grow && x < x1 + grow && y >= y0 - grow && y < y1 + grow;

  function wallPixel(kind, x, y, px, py, out) {
    const grain = noise(px, py, kind) - 0.5;
    out.tint = 1; out.glass = 0; out.rough = 0.92; out.metal = 0;
    if (FACADES[kind] === 'brick') {
      const course = y * 18, row = Math.floor(course), shift = (row % 2) * 0.5, brick = x * 8 + shift, mortar = course - row < 0.16 || brick - Math.floor(brick) < 0.07;
      const tone = 0.82 + 0.34 * noise(Math.floor(brick) % 8, row, 3) + grain * 0.08;
      out.color = mortar ? [196, 188, 176] : [164 * tone, 82 * tone, 62 * tone];
      out.height = mortar ? -0.25 : grain * 0.15;
    } else if (FACADES[kind] === 'timber') {
      const board = x * 12, gap = board - Math.floor(board) < 0.1, tone = 205 + 40 * noise(Math.floor(board), 0, 4) + grain * 20 + Math.sin(y * 60 + noise(Math.floor(board), 1, 4) * 9) * 6;
      out.color = gap ? [95, 88, 80] : [tone, tone, tone];
      out.height = gap ? -0.5 : 0;
    } else if (FACADES[kind] === 'ribbon') {
      const joint = x < 0.012 || y < 0.015, tone = joint ? 150 : 222 + grain * 26;
      out.color = [tone, tone, tone];
      out.height = joint ? -0.3 : grain * 0.1;
      out.rough = 0.85;
    } else if (FACADES[kind] === 'curtain') {
      const tone = 128 + grain * 10;
      out.color = [tone * 0.86, tone * 0.93, tone];
      out.height = 0; out.rough = 0.45; out.metal = 0.3;
    } else {
      const tone = 240 + grain * 22 + (noise(px >> 3, py >> 3, 6) - 0.5) * 9;
      out.color = [tone, tone, tone];
      out.height = grain * 0.16;
    }
    return out;
  }

  function glassPixel(x, y, rect, out) {
    const [x0, y0, x1, y1] = rect, up = (y - y0) / (y1 - y0), across = (x - x0) / (x1 - x0);
    const shine = Math.max(0, 1 - Math.abs(across - 1.25 + up * 0.9) * 5);
    const shade = up > 0.9 ? 0.45 : across < 0.07 ? 0.65 : 1;
    out.color = [(48 + up * 68 + shine * 26) * shade, (68 + up * 86 + shine * 26) * shade, (90 + up * 100 + shine * 22) * shade];
    out.height = -1; out.rough = 0.1; out.metal = 0.45; out.tint = 0; out.glass = 1;
    return out;
  }

  const solid = (out, color, height, rough = 0.7) => { out.color = color; out.height = height; out.rough = rough; out.metal = 0; out.tint = 0; out.glass = 0; return out; };

  function windowPixel(kind, x, y, rect, columns, rows, out) {
    const [x0, y0, x1, y1] = rect, frame = 0.032;
    if (!inside(x, y, rect)) return null;
    const across = (x - x0) / (x1 - x0), up = (y - y0) / (y1 - y0);
    const edge = !inside(x, y, rect, -frame);
    const bar = (value, parts, width) => { const at = value * parts; return Math.floor(at) > 0 && at - Math.floor(at) < width * parts; };
    if (edge || bar(across, columns, 0.06) || bar(up, rows, 0.045)) {
      const light = FACADES[kind] === 'curtain' || FACADES[kind] === 'ribbon' ? [100, 108, 118] : FACADES[kind] === 'timber' ? [232, 226, 214] : [240, 238, 232];
      return solid(out, up > 0.92 ? shaded(light, 0.62) : light, -0.6, 0.5);
    }
    return glassPixel(x, y, rect, out);
  }

  function surround(kind, x, y, rect, px, py, out) {
    const [x0, y0, x1, y1] = rect;
    if (x >= x0 - 0.06 && x < x1 + 0.06 && y >= y0 - 0.05 && y < y0) return solid(out, [214, 208, 196], y > y0 - 0.02 ? 0.9 : 0.6, 0.8);
    wallPixel(kind, x, y, px, py, out);
    if (x >= x0 - 0.05 && x < x1 + 0.05 && y >= y0 - 0.1 && y < y0 - 0.05) out.color = shaded(out.color, 0.66);
    if (inside(x, y, rect, 0.035)) {
      out.color = shaded(out.color, y >= y1 ? 0.52 : x < x0 ? 0.68 : 0.82);
      out.height -= 0.5;
    } else if (FACADES[kind] === 'brick' && x >= x0 - 0.06 && x < x1 + 0.06 && y >= y1 && y < y1 + 0.09) {
      return solid(out, [206, 196, 178], 0.25, 0.85);
    }
    return out;
  }

  function facadePixel(kind, row, x, y, px, py, out) {
    const name = FACADES[kind], high = kind >= RESIDENTIAL;
    if (row === PLAIN) return wallPixel(kind, x, y, px, py, out);
    if (row === DOOR) {
      const rect = high ? [0.14, 0, 0.86, 0.74] : [0.3, 0, 0.7, 0.74];
      if (x >= rect[0] - 0.1 && x < rect[2] + 0.1 && y >= 0.79 && y < 0.87) return solid(out, y > 0.84 ? [150, 150, 148] : [88, 86, 84], 1, 0.6);
      if (x >= rect[0] - 0.08 && x < rect[2] + 0.08 && y >= 0.75 && y < 0.79) { wallPixel(kind, x, y, px, py, out); out.color = shaded(out.color, 0.45); return out; }
      if (high) return windowPixel(kind, x, y, rect, 2, 1, out) || surround(kind, x, y, rect, px, py, out);
      if (!inside(x, y, rect)) return surround(kind, x, y, rect, px, py, out);
      if (!inside(x, y, [rect[0] + 0.035, -1, rect[2] - 0.035, rect[3] - 0.035])) return solid(out, [232, 228, 218], -0.4);
      if (x > 0.38 && x < 0.62 && y > 0.54 && y < 0.66) return glassPixel(x, y, [0.38, 0.54, 0.62, 0.66], out);
      if (x > 0.62 && x < 0.65 && y > 0.34 && y < 0.37) return solid(out, [214, 196, 130], 0, 0.3);
      const panel = x > 0.38 && x < 0.62 && ((y > 0.06 && y < 0.28) || (y > 0.34 && y < 0.5));
      const wood = [[112, 74, 48], [74, 96, 86], [110, 52, 42], [112, 74, 48]][kind], tone = panel ? 0.82 : 1 + (noise(px, py >> 4, 9) - 0.5) * 0.12;
      return solid(out, shaded(wood, y > 0.68 ? tone * 0.6 : tone), panel ? -0.9 : -0.7, 0.55);
    }
    if (high) {
      if (row === GROUND) {
        const rect = [0.05, 0.02, 0.95, 0.82];
        return windowPixel(kind, x, y, rect, 2, 1, out) || surround(kind, x, y, rect, px, py, out);
      }
      const rect = name === 'ribbon' ? [0, 0.34, 1, 0.82] : [0, 0.14, 1, 0.96];
      if (inside(x, y, rect)) return windowPixel(kind, x, y, [-0.04, rect[1], 1.04, rect[3]], name === 'ribbon' ? 3 : 2, 1, out);
      wallPixel(kind, x, y, px, py, out);
      if (y >= rect[1] - 0.04 && y < rect[1]) return solid(out, [196, 198, 200], 0.8, 0.5);
      return out;
    }
    const rect = row === GROUND ? [[0.24, 0.2, 0.76, 0.78], [0.3, 0.2, 0.7, 0.78], [0.22, 0.22, 0.78, 0.76], [0.2, 0.24, 0.8, 0.76]][kind]
      : [[0.27, 0.22, 0.73, 0.8], [0.33, 0.22, 0.67, 0.78], [0.28, 0.24, 0.72, 0.8], [0.26, 0.28, 0.74, 0.76]][kind];
    const pane = windowPixel(kind, x, y, rect, 2, kind === 0 ? 1 : 2, out);
    if (pane) return pane;
    if (name === 'shutters' && y >= rect[1] && y < rect[3]) {
      const gap = x < rect[0] ? rect[0] - x : x - rect[2];
      if (gap > 0.01 && gap < 0.15) {
        const slat = (y * 26) % 1 < 0.35;
        return solid(out, shaded([78, 112, 92], slat ? 0.66 : gap < 0.03 || gap > 0.13 ? 0.8 : 1), slat ? 0.2 : 0.7, 0.65);
      }
    }
    surround(kind, x, y, rect, px, py, out);
    if (name === 'timber' && inside(x, y, rect, 0.065) && !inside(x, y, rect, 0.035) && y >= rect[1]) return solid(out, [236, 231, 220], 0.4);
    return out;
  }

  function relief(heights, width, height, strength, cell = height) {
    const data = new Uint8Array(width * height * 4);
    for (let y = 0; y < height; y++) {
      const first = Math.floor(y / cell) * cell, row = y * width, below = Math.max(first, y - 1) * width, above = Math.min(first + cell - 1, y + 1) * width;
      for (let x = 0; x < width; x++) {
        const dx = (heights[row + (x + 1 === width ? 0 : x + 1)] - heights[row + (x === 0 ? width : x) - 1]) * strength, dy = (heights[above + x] - heights[below + x]) * strength, i = (row + x) * 4, length = Math.sqrt(dx * dx + dy * dy + 1);
        data[i] = 127.5 - (127.5 * dx) / length;
        data[i + 1] = 127.5 - (127.5 * dy) / length;
        data[i + 2] = 127.5 + 127.5 / length;
        data[i + 3] = 255;
      }
    }
    return data;
  }

  function paint(width, height, cell, strength, pixel) {
    const color = new Uint8Array(width * height * 4), surface = new Uint8Array(width * height * 4), heights = new Float32Array(width * height), out = { color: null, height: 0, rough: 0, metal: 0, tint: 0, glass: 0 };
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        pixel(x, y, out);
        const i = (y * width + x) * 4;
        const [red, green, blue] = out.color;
        color[i] = red > 255 ? 255 : red;
        color[i + 1] = green > 255 ? 255 : green;
        color[i + 2] = blue > 255 ? 255 : blue;
        color[i + 3] = out.tint * 255;
        surface[i] = out.glass * 255;
        surface[i + 1] = out.rough * 255;
        surface[i + 2] = out.metal * 255;
        surface[i + 3] = 255;
        heights[y * width + x] = out.height;
      }
    }
    return { color, surface, normal: relief(heights, width, height, strength, cell) };
  }

  const facadeImages = (kind, size = 128) => paint(size, size * ROWS, size, 1.6,
    (x, y, out) => facadePixel(kind, Math.floor(y / size), (x + 0.5) / size, ((y % size) + 0.5) / size, x, y, out));

  const tileImages = (size = 128) => paint(size, size, size, 2.2, (x, y, out) => {
    const course = ((y + 0.5) / size) * 4, row = Math.floor(course), up = course - row, column = ((x + 0.5) / size) * 8 + (row % 2) * 0.5, across = column - Math.floor(column);
    const tone = 180 + 75 * noise(Math.floor(column) % 8, row, 12) + (noise(x, y, 13) - 0.5) * 26;
    const shadow = up > 0.86 ? 0.52 : across < 0.09 ? 0.7 : 1;
    solid(out, [tone * shadow, tone * shadow, tone * shadow], 1 - up + 0.55 * Math.sin(Math.PI * across), 0.72);
    out.tint = 1;
  });

  const stoneImages = (size = 64) => paint(size, size, size, 0.9, (x, y, out) => {
    const grain = noise(x, y, 15) - 0.5, tone = 232 + grain * 40 + (noise(x >> 2, y >> 2, 16) - 0.5) * 22;
    solid(out, [tone, tone, tone], grain * 0.4, 0.93);
    out.tint = 1;
  });

  const world = (stage) => {
  const T = THREE, { dark } = stage;
  const canvas = (size, draw) => {
    const element = document.createElement('canvas');
    element.width = element.height = size;
    draw(element.getContext('2d'), size);
    const texture = new T.CanvasTexture(element);
    texture.colorSpace = T.SRGBColorSpace;
    texture.anisotropy = 4;
    return texture;
  };
  const image = (data, width, height, colorSpace = T.NoColorSpace) => {
    const texture = new T.DataTexture(data, width, height);
    Object.assign(texture, { colorSpace, wrapS: T.RepeatWrapping, wrapT: T.RepeatWrapping, magFilter: T.LinearFilter, minFilter: T.LinearMipmapLinearFilter, generateMipmaps: true, anisotropy: 4 });
    texture.needsUpdate = true;
    return texture;
  };

  // Blätter: ein Büschel als Bild; viele davon rund um die Krone, Licht wie auf einer Kugel.
  const leaves = canvas(128, (pen, size) => {
    for (let i = 0; i < 270; i++) {
      const angle = random(i, 1) * 6.283, reach = Math.sqrt(random(i, 2)) * size * 0.43, light = 62 + random(i, 3) * 38;
      pen.save();
      pen.translate(size / 2 + Math.cos(angle) * reach, size / 2 + Math.sin(angle) * reach);
      pen.rotate(random(i, 4) * 6.283);
      pen.fillStyle = `hsl(0 0% ${light}%)`;
      pen.beginPath();
      pen.ellipse(0, 0, 6.8, 3.6, 0, 0, 6.283);
      pen.fill();
      pen.restore();
    }
  });
  const needles = canvas(128, (pen, size) => {
    pen.lineCap = 'round';
    for (let i = 0; i < 720; i++) {
      const y = random(i, 1) * size, wide = (size / 2 - 6) * (0.2 + (0.8 * y) / size), side = random(i, 2) < 0.5 ? -1 : 1, start = random(i, 3) * wide * 0.92;
      pen.strokeStyle = `hsl(0 0% ${56 + random(i, 4) * 44}%)`;
      pen.lineWidth = 2;
      pen.beginPath();
      pen.moveTo(size / 2 + side * start, y * 0.9);
      pen.lineTo(size / 2 + side * (start + 3 + random(i, 5) * 4), Math.min(size - 2, y * 0.9 + 4 + random(i, 6) * 6));
      pen.stroke();
    }
  });
  const blades = canvas(64, (pen, size) => {
    pen.lineCap = 'round';
    for (let i = 0; i < 24; i++) {
      const x = size * (0.2 + random(i, 1) * 0.6), top = size * (0.05 + random(i, 2) * 0.55);
      pen.strokeStyle = `hsl(0 0% ${86 + random(i, 3) * 14}%)`;
      pen.lineWidth = 2;
      pen.beginPath();
      pen.moveTo(x, size);
      pen.quadraticCurveTo(x, size * 0.6, x + (random(i, 4) - 0.5) * size * 0.6, top);
      pen.stroke();
    }
  });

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

  /// Laubbaum, Höhe 1: Krone aus mehreren Ballen.
  function broadleaf(seed, cards) {
    const wood = new Shape(), crown = new Shape();
    trunk(wood, 0.022, 0.5, rgb('#6a5645'));
    const core = new THREE.IcosahedronGeometry(0.1, 0).attributes.position, dark = rgb('#47632c');
    for (let i = 0; i < core.count; i += 3) {
      const points = [0, 1, 2].map((k) => [core.getX(i + k), core.getY(i + k), core.getZ(i + k) + 0.63]);
      wood.tri(points, points.map((p) => unit([p[0], p[1], p[2] - 0.63])), dark);
    }
    const balls = [[0, 0, 0.67, 0.24]];
    for (let i = 0; i < 6; i++) { const a = i * 1.05 + random(seed, i) * 0.8; balls.push([Math.cos(a) * 0.18, Math.sin(a) * 0.18, 0.47 + random(seed, i + 9) * 0.3, 0.13 + random(seed, i + 20) * 0.06]); }
    for (let i = 0; i < cards; i++) {
      const [bx, by, bz, r] = balls[i % balls.length], u = random(seed + i, 31) * 2 - 1, a = random(seed + i, 32) * 6.283, s = Math.sqrt(1 - u * u);
      const out = [Math.cos(a) * s, Math.sin(a) * s, u], center = [bx + out[0] * r * 0.82, by + out[1] * r * 0.82, bz + out[2] * r * 0.82];
      const t = random(seed + i, 33) * 6.283, right = [Math.cos(t), Math.sin(t), 0], up = unit([-Math.sin(t) * 0.35, Math.cos(t) * 0.35, 1]);
      const normal = unit([out[0] * 0.5 + center[0] * 2.4, out[1] * 0.5 + center[1] * 2.4, out[2] * 0.4 + (center[2] - 0.6) * 2.4]);
      const outer = clamp((Math.hypot(center[0], center[1], (center[2] - 0.62) * 1.1) - 0.08) / 0.27), high = clamp((center[2] - 0.34) / 0.48);
      const shade = 0.22 + 0.78 * outer * (0.45 + 0.55 * high) + 0.15 * high;
      card(crown, center, right, up, 0.108 * Math.sqrt(90 / cards) * (0.8 + random(seed + i, 34) * 0.4), normal, [shade, shade, shade]);
    }
    return { wood, crown };
  }
  /// Nadelbaum, Höhe 1: schräg hängende Zweige in Stockwerken.
  function conifer(seed, rows, around) {
    const wood = new Shape(), crown = new Shape();
    trunk(wood, 0.018, 0.8, rgb('#5a4636'));
    for (let i = 0; i < 6; i++) {
      const a = (i / 6) * 6.283, b = ((i + 1) / 6) * 6.283, at = (angle) => [Math.cos(angle) * 0.09, Math.sin(angle) * 0.09, 0.2];
      wood.tri([at(a), at(b), [0, 0, 0.86]], [unit([Math.cos((a + b) / 2), Math.sin((a + b) / 2), 0.2])], rgb('#22361f'));
    }
    for (let row = 0; row < rows; row++) {
      const t = row / rows, z = 0.14 + t * 0.82, reach = 0.2 * (1 - t) + 0.035, count = Math.max(3, Math.round(around * (1 - t * 0.6)));
      for (let i = 0; i < count; i++) {
        const a = (i / count) * 6.283 + random(seed, row) * 6, out = [Math.cos(a), Math.sin(a), 0];
        const half = reach * 0.68, shade = 0.3 + 0.35 * t + 0.45 * random(seed + i, row);
        card(crown, [out[0] * reach * 0.55, out[1] * reach * 0.55, z - reach * 0.22], [-out[1], out[0], 0], unit([-out[0], -out[1], 1.15]), half, unit([out[0], out[1], 0.55]), [shade, shade, shade]);
      }
    }
    // Spitze: zwei gekreuzte Zweige.
    for (const a of [0, 1.57]) card(crown, [0, 0, 0.955], [Math.cos(a), Math.sin(a), 0], [0, 0, 1], 0.045, [0, 0, 1], [0.95, 0.95, 0.95]);
    return { wood, crown };
  }
  const TREES = [
    { leaf: 'leaves', make: (near) => broadleaf(1, near ? 154 : 37) },
    { leaf: 'leaves', make: (near) => broadleaf(5, near ? 154 : 37) },
    { leaf: 'needles', make: (near) => conifer(3, near ? 17 : 7, near ? 9 : 6) },
  ];

  // Karten leuchten von beiden Seiten gleich: die Rückseite behält die Richtung der Krone.
  /// Abstand der Kamera zum Fahrer in Punkten.
  const distance = { value: 1 };
  const night = { value: dark ? 1 : 0 }, sunDirection = { value: stage.sun }, sunColor = { value: stage.light.sun };
  const evenly = (material, rim = 0) => {
    material.onBeforeCompile = (shader) => {
      Object.assign(shader.uniforms, { rider: distance, time: stage.uniforms.time, sunDirection, sunColor, rim: { value: rim } });
      shader.vertexShader = shader.vertexShader
        .replace('void main() {', 'uniform float time, rim;\nvoid main() {')
        .replace('#include <begin_vertex>', '#include <begin_vertex>\n#ifdef USE_INSTANCING\n float gust = instanceMatrix[3].x * 0.31 + instanceMatrix[3].y * 0.23; float sway = min(1.0, rim) * transformed.z * transformed.z;'
          + ' transformed.xy += sway * (0.007 * vec2(sin(time * 1.3 + gust), cos(time * 1.7 + gust)) + 0.0035 * sin(time * 4.3 + gust + position.x * 41.0 + position.y * 37.0));\n#endif');
      shader.fragmentShader = shader.fragmentShader.replace('#include <normal_fragment_begin>', 'vec3 normal = normalize(vNormal); vec3 nonPerturbedNormal = normal;')
    // Verkleinerte Bilder mischen Schwarz aus den durchsichtigen Stellen bei; das wird hier herausgerechnet.
        .replace('#include <map_fragment>', '#include <map_fragment>\n diffuseColor.rgb /= max(sampledDiffuseColor.a, 0.1);'
      // Was zwischen Kamera und Fahrer steht, löst sich zur Kamera hin auf (gerastert, ohne Sortieren).
          + ' if (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) > smoothstep(0.5, 0.85, 1.0 / (gl_FragCoord.w * rider))) discard;')
        .replace('#include <emissivemap_fragment>', '#include <emissivemap_fragment>\n vec3 toEye = normalize(vViewPosition); float silhouette = pow(1.0 - clamp(abs(dot(normal, toEye)), 0.0, 1.0), 1.6);'
          + ' totalEmissiveRadiance += rim * diffuseColor.rgb * sunColor * silhouette * (0.9 * max(dot(normal, sunDirection), 0.0) + 1.6 * pow(max(dot(-toEye, sunDirection), 0.0), 3.0));')
        .replace('void main() {', 'uniform float rider, rim;\nuniform vec3 sunDirection, sunColor;\nvoid main() {');
    };
    return material;
  };
  const panes = (material) => {
    material.onBeforeCompile = (shader) => {
      shader.uniforms.night = night;
      shader.vertexShader = shader.vertexShader.replace('void main() {', 'attribute float lamp;\nvarying float vLamp;\nvoid main() {\n vLamp = lamp;');
      shader.fragmentShader = shader.fragmentShader.replace('void main() {', 'uniform float night;\nvarying float vLamp;\nvoid main() {')
        .replace('#include <color_fragment>', 'diffuseColor.rgb *= mix(vec3(1.0), vColor.rgb, sampledDiffuseColor.a); diffuseColor.a = 1.0;')
        .replace('#include <emissivemap_fragment>', '#include <emissivemap_fragment>\n float pane = texture2D(roughnessMap, vRoughnessMapUv).r;'
          + ' float chance = fract(sin(dot(vec2(floor(vMapUv.x) + 61.0 * floor(vMapUv.y), floor(vLamp + 0.5) * 0.173), vec2(12.9898, 78.233))) * 43758.5453);'
          + ' diffuseColor.rgb *= mix(1.0, 0.75 + 0.5 * fract(chance * 7.31), pane);'
          + ' totalEmissiveRadiance += night * pane * step(0.62, chance) * (0.45 + 0.75 * fract(chance * 13.7)) * vec3(1.0, 0.56, 0.2);');
    };
    return material;
  };
  const surfaced = (images, width, height, extra) => {
    const surface = image(images.surface, width, height);
    return new T.MeshStandardMaterial({ map: image(images.color, width, height, T.SRGBColorSpace), normalMap: image(images.normal, width, height), roughnessMap: surface, roughness: 1, metalness: 0, vertexColors: true, side: T.DoubleSide, ...extra(surface) });
  };
  const foliage = (map, rim) => evenly(new T.MeshStandardMaterial({ map, alphaTest: 0.4, side: T.DoubleSide, vertexColors: true, roughness: 0.85, metalness: 0 }), rim);
  const stone = surfaced(stoneImages(), 64, 64, () => ({}));
  const materials = {
    wood: new T.MeshStandardMaterial({ vertexColors: true, roughness: 0.95, metalness: 0 }), leaves: foliage(leaves, 1.1), needles: foliage(needles, 1),
    blades: evenly(new T.MeshBasicMaterial({ map: blades, alphaTest: 0.4, side: T.DoubleSide, vertexColors: true })),
    facades: [], plain: [],
    tiles: surfaced(tileImages(), 128, 128, () => ({})), stone,
  };

  const glazed = (images, height) => panes(surfaced(images, 128, height, (surface) => ({ metalnessMap: surface, metalness: 1 })));
  FACADES.forEach((_, kind) => {
    const images = facadeImages(kind);
    materials.facades.push(glazed(images, 128 * ROWS));
    materials.plain.push(glazed(Object.fromEntries(Object.entries(images).map(([name, data]) => [name, data.slice(UPPER * 128 * 128 * 4, (UPPER + 1) * 128 * 128 * 4)])), 128));
  });

  const scene = new T.Scene(), camera = new T.Camera();
  scene.environmentIntensity = dark ? 0.6 : 0.4;
  stage.needEnvironment();
  const dome = new T.HemisphereLight(stage.light.sky, stage.light.ground, stage.light.skyPower);
  dome.position.set(0, 0, 1);
  scene.add(dome);
  const light = new T.DirectionalLight(stage.light.sun, stage.light.sunPower);
  light.position.copy(stage.sun);
  light.castShadow = true;
  light.shadow.mapSize.set(2048, 2048);
  Object.assign(light.shadow.camera, { left: -80, right: 80, top: 80, bottom: -80, near: 20, far: 420 });
  Object.assign(light.shadow, { bias: -0.0004, normalBias: 0.14, radius: 2.5 });
  scene.add(light, light.target);
  const shadowed = (mesh) => { mesh.castShadow = mesh.receiveShadow = true; return mesh; };

  const most = 900, kinds = [];
  for (const { leaf, make } of TREES) {
    kinds.push([make(true), make(false)].map((shapes) => [shapes.wood, shapes.crown].map((shape, i) => {
      const mesh = shadowed(new T.InstancedMesh(shape.build(), i ? materials[leaf] : materials.wood, most));
      mesh.count = 0;
      mesh.frustumCulled = false;
      if (i) mesh.setColorAt(0, new T.Color());
      scene.add(mesh);
      return mesh;
    })));
  }
  const tuft = new Shape();
  for (const a of [0, 1.05, 2.1]) card(tuft, [0, 0, 0.5], [Math.cos(a), Math.sin(a), 0], [0, 0, 1], 0.5, [0, 0, 1], [1, 1, 1]);
  tuft.color = tuft.position.flatMap((z, i) => (i % 3 !== 2 ? [] : z > 0.5 ? [1.08, 1.08, 1.02] : [0.86, 0.86, 0.86]));
  const grass = new T.InstancedMesh(tuft.build(), materials.blades, 5000);
  const post = new T.InstancedMesh((() => {
    const s = new Shape(), w = 0.06, side = (z0, z1, c) => [[1, 0], [0, 1], [-1, 0], [0, -1]].forEach(([x, y]) => s.quad([w * (x + y), w * (y - x), z0], [w * (x - y), w * (y + x), z0], [w * (x - y), w * (y + x), z1], [w * (x + y), w * (y - x), z1], [x, y, 0], c));
    side(-0.3, 0.68, rgb('#f4f4f2')); side(0.68, 0.88, rgb('#1c1c1c')); side(0.88, 1, rgb('#f4f4f2'));
    return s.build();
  })(), materials.wood, 60);
  for (const mesh of [grass, post]) { mesh.count = 0; mesh.frustumCulled = false; scene.add(mesh); }
  grass.setColorAt(0, new T.Color());
  const homes = [materials.facades, materials.plain].flatMap((walls, far) => [...walls, materials.tiles, materials.stone].map((material) => {
    const mesh = shadowed(new T.Mesh(new T.BufferGeometry(), material));
    mesh.castShadow = !far;
    mesh.frustumCulled = mesh.visible = false;
    scene.add(mesh);
    return mesh;
  }));
  const PER_SET = FACADES.length + 2, FEW_NEWCOMERS = 40, CATCH_UP_EVERY = 20, CATCH_UP_BUDGET = 2;

  let map, renderer, anchor = null, height = () => 0, stale = true, built = null, heading = 0;
  const shadowAt = new T.Vector3();
  const cyclist = window.rideRider(stage, scene), me = cyclist('#e8551f'), others = [];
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
    const meadow = new T.Color(dark ? '#2b3b2b' : '#98ad67');
    grass.count = Math.min(5000, tufts.length);
    for (let i = 0; i < grass.count; i++) {
      const t = tufts[i], [x, y] = meters(t.lng, t.lat);
      matrix.compose(new T.Vector3(x, y, ground(t.lng, t.lat) - 0.05), turn.setFromAxisAngle(axis, t.turn), new T.Vector3(t.size * 1.15, t.size * 1.15, t.size * 0.7));
      grass.setMatrixAt(i, matrix);
      grass.setColorAt(i, color.set(t.color).lerp(meadow, 0.75));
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

  const closeBy = (ring) => {
    const { x, y } = me.group.position, dx = Math.sin(heading), dy = Math.cos(heading);
    return ring.some((p) => {
      const along = Math.min(110, Math.max(-20, (p[0] - x) * dx + (p[1] - y) * dy));
      return Math.hypot(p[0] - x - along * dx, p[1] - y - along * dy) < 90;
    });
  };
  const shapesOf = (into) => [...into.walls, into.roofs, into.stone];

  /// Häuser mit Fenstern; rechteckige bis 13 m Höhe bekommen ein Satteldach, alle anderen ein Flachdach.
  function place(house, sets, near) {
    const ring = house.polygon[0].slice(0, -1).map((p) => meters(p[0], p[1])), spans = [];
    if (ring.length < 3) return { ring, spans };
    let twice = 0;
    for (let i = 0; i < ring.length; i++) { const p = ring[i], q = ring[(i + 1) % ring.length]; twice += p[0] * q[1] - q[0] * p[1]; }
    if (Math.abs(twice) < 12) return { ring, spans };
    const some = Math.ceil(ring.length / 6);
    let base = Infinity;
    for (let i = 0; i < house.polygon[0].length; i += some) base = Math.min(base, ground(house.polygon[0][i][0], house.polygon[0][i][1]));
    const low = base + (house.properties.render_min_height || 0) - (house.properties.render_min_height ? 0 : 0.8);
    const far = near || closeBy(ring) ? 0 : 1, shapes = shapesOf(sets[far]), from = shapes.map((shape) => shape.position.length);
    shell({ ring, base, low, height: house.height, seed: houseSeed(...house.polygon[0][0]), wall: house.wall, roof: house.roof, dark, simple: far === 1 }, sets[far]);
    shapes.forEach((shape, i) => { if (shape.position.length > from[i]) spans.push([far * PER_SET + i, from[i], shape.position.length]); });
    return { ring, spans };
  }

  function upload(index, shape) {
    const mesh = homes[index];
    mesh.geometry.dispose();
    mesh.geometry = shape.build();
    mesh.visible = shape.triangles > 0;
    mesh.userData.original = mesh.geometry.attributes.position.array.slice();
  }

  function show(record, shown) {
    for (const [index, from, to] of record.spans) {
      const mesh = homes[index], position = mesh.geometry.attributes.position;
      if (shown) position.array.set(mesh.userData.original.subarray(from, to), from); else position.array.fill(0, from, to);
      position.addUpdateRange(from, to - from);
      position.needsUpdate = true;
      if (index < PER_SET) stale = true;
    }
    record.shown = shown;
  }

  function rebuild(houses) {
    const sets = [blank(), blank()], records = new Map(), { x, y } = me.group.position;
    for (const house of houses) records.set(house, { ...place(house, sets), shown: true });
    sets.flatMap(shapesOf).forEach((shape, i) => upload(i, shape));
    built = { site: anchor, records, x, y };
    stale = true;
  }

  const joined = (first, second) => {
    const all = new Float32Array(first.length + second.length);
    all.set(first);
    all.set(second, first.length);
    return all;
  };

  function grow(index, shape) {
    const mesh = homes[index], old = mesh.geometry, added = shape.build(), geometry = new T.BufferGeometry();
    for (const [name, attribute] of Object.entries(added.attributes)) geometry.setAttribute(name, new T.BufferAttribute(joined(old.attributes[name].array, attribute.array), attribute.itemSize));
    mesh.userData.original = joined(mesh.userData.original, added.attributes.position.array);
    mesh.geometry = geometry;
    mesh.visible = true;
    old.dispose();
  }

  function admit(houses, until = Infinity) {
    const detail = blank(), placed = [];
    for (const house of houses) {
      placed.push([house, place(house, [detail], true)]);
      if (performance.now() >= until) break;
    }
    const offsets = homes.slice(0, PER_SET).map((mesh) => mesh.geometry.attributes.position.array.length);
    shapesOf(detail).forEach((shape, i) => { if (shape.triangles) grow(i, shape); });
    for (const [house, { ring, spans }] of placed) {
      const before = built.records.get(house), record = { ring, spans: spans.map(([i, from, to]) => [i, from + offsets[i], to + offsets[i]]), shown: true };
      if (before && !before.shown) show(record, false);
      if (before) show(before, false);
      built.records.set(house, record);
    }
    return placed.length;
  }

  function catchUp() {
    if (!built || built.site !== anchor) return;
    const { x, y } = me.group.position;
    if (Math.hypot(x - built.x, y - built.y) < CATCH_UP_EVERY) return;
    const pending = built.x === Infinity, due = [];
    Object.assign(built, { x, y });
    for (const [house, { ring, spans }] of built.records) {
      if (spans.length && spans[0][0] >= PER_SET && closeBy(ring)) due.push([Math.min(...ring.map((p) => Math.hypot(p[0] - x, p[1] - y))), house]);
    }
    due.sort((a, b) => a[0] - b[0]);
    const before = stale, done = due.length ? admit(due.map(([, house]) => house), performance.now() + CATCH_UP_BUDGET) : 0;
    stale = before || (done === due.length && (pending || done > 0));
    if (done < due.length) built.x = Infinity;
  }

  function build(houses) {
    const newcomers = built && built.site === anchor ? houses.filter((house) => !built.records.has(house)) : null;
    if (!newcomers || newcomers.length > FEW_NEWCOMERS) return rebuild(houses);
    if (newcomers.length) {
      admit(newcomers);
      stale = true;
    }
    const wanted = new Set(houses);
    for (const [house, record] of built.records) if (wanted.has(house) !== record.shown) show(record, !record.shown);
  }

  return {
    ground,
    layer: {
      id: 'world', type: 'custom', renderingMode: '3d',
      onAdd(owner, gl) {
        map = owner;
        height = (lng, lat) => map.queryTerrainElevation([lng, lat]) || 0;
        renderer = new T.WebGLRenderer({ canvas: map.getCanvas(), context: gl, antialias: true });
        renderer.autoClear = false;
        Object.assign(renderer.shadowMap, { enabled: true, type: T.PCFShadowMap, autoUpdate: false });
        const castShadows = renderer.shadowMap.render;
        renderer.shadowMap.render = (...args) => {
          if (!renderer.shadowMap.needsUpdate) return castShadows.apply(renderer.shadowMap, args);
          const [near, far] = gl.getParameter(gl.DEPTH_RANGE);
          gl.depthRange(0, 1);
          castShadows.apply(renderer.shadowMap, args);
          gl.depthRange(near, far);
        };
        stage.attach({ map, scene, renderer });
      },
      render(gl, args) {
        if (!anchor) return;
        distance.value = map.transform.cameraToCenterDistance;
        const at = maplibregl.MercatorCoordinate.fromLngLat([anchor.lng, anchor.lat], anchor.z), s = at.meterInMercatorCoordinateUnits();
        stage.aim(camera, new T.Matrix4().fromArray(args.defaultProjectionData.mainMatrix)
          .multiply(new T.Matrix4().makeTranslation(at.x, at.y, at.z).scale(new T.Vector3(s, -s, s))));
        if (stale || shadowAt.distanceTo(me.group.position) > 10) {
          stale = false;
          shadowAt.copy(me.group.position);
          light.target.position.copy(shadowAt);
          light.position.copy(stage.sun).multiplyScalar(220).add(shadowAt);
          renderer.shadowMap.needsUpdate = true;
        }
        stage.draw(renderer, scene, camera, gl.drawingBufferWidth, gl.drawingBufferHeight);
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
    settle(site) { anchor = site; stale = true; },
    ready: () => anchor !== null,
    trees, verge, build,
    ride(at, angle, rolled, lean) {
      if (!anchor) return;
      heading = (at.bearing * Math.PI) / 180;
      seatOn(me, at, 1.3);
      catchUp();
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
  window.rideWorld = Object.assign(world, { FACADES, facadeKind, houseSeed, bays, openings, shell, facadeImages, tileImages });
})();
