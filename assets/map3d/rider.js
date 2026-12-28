window.rideRider = (stage, scene) => {
  const T = THREE, { dark } = stage;
  return (jersey) => {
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
  };
};
