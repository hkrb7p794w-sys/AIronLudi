window.rideStage = (dark) => {
  const T = THREE;
  const color = (value) => new T.Color(value);
  const sun = new T.Vector3(-0.55, -0.6, 0.75).normalize();
  const light = dark
    ? { sun: color('#8fa6d8'), sky: color('#5a6f9c'), ground: color('#141a14'), fog: color('#1d2b3d'), sunPower: 0.9, skyPower: 2.2 }
    : { sun: color('#fff1d6'), sky: color('#dcebff'), ground: color('#7d8a5c'), fog: color('#d9e6ee'), sunPower: 2.5, skyPower: 1.9 };

  const placeholderSky = () => {
    const stops = dark
      ? [[0, light.fog], [5, color('#152640')], [13, color('#0a1426')]]
      : [[0, light.fog], [5.7, color('#8fbfe8')], [13, color('#4a8fd6')]];
    const channels = stops.map(([degrees, value]) => { const hex = value.getHex(); return [degrees, [hex >> 16, (hex >> 8) & 255, hex & 255]]; });
    const at = (degrees) => {
      const above = channels.findIndex(([stop]) => stop >= degrees);
      if (above < 0) return channels[channels.length - 1][1];
      if (above === 0) return channels[0][1];
      const [low, from] = channels[above - 1], [high, to] = channels[above], mix = (degrees - low) / (high - low);
      return from.map((value, i) => Math.round(value + (to[i] - value) * mix));
    };
    const width = 4, height = 256, data = new Uint8Array(width * height * 4);
    for (let row = 0; row < height; row++) {
      const pixel = [...at(((row + 0.5) / height - 0.5) * 180), 255];
      for (let column = 0; column < width; column++) data.set(pixel, (row * width + column) * 4);
    }
    const texture = new T.DataTexture(data, width, height);
    texture.colorSpace = T.SRGBColorSpace;
    texture.wrapS = T.RepeatWrapping;
    texture.minFilter = texture.magFilter = T.LinearFilter;
    texture.needsUpdate = true;
    return texture;
  };

  const uniforms = {
    time: { value: 0 }, eye: { value: new T.Vector3() }, skyMap: { value: placeholderSky() }, fog: { value: light.fog },
    viewport: { value: new T.Vector2(1, 1) },
  };
  const parts = [], failed = new Set();
  let map = null, scene = null, renderer = null, level = 2, environmentNeeded = false;

  const restoreGraphics = () => {
    if (!renderer) return;
    renderer.setRenderTarget(null);
    renderer.resetState();
    map?.painter?.context?.setDirty();
    map?.triggerRepaint();
  };
  const tidy = (part) => {
    const report = (error) => console.warn(`AIronQuads: Baustein ${part.name} räumt nicht auf: ${error && error.stack ? error.stack : error}`);
    try {
      const result = part.drop && part.drop();
      if (result && result.then) result.then(undefined, report);
    } catch (error) {
      report(error);
    }
  };
  const discard = (part, hook, error) => {
    if (failed.has(part)) return;
    failed.add(part);
    console.warn(`AIronQuads: Baustein ${part.name} fällt aus (${hook}): ${error && error.stack ? error.stack : error}`);
    tidy(part);
    restoreGraphics();
  };
  const inTime = (hook, result) => {
    if (hook !== 'arrange') return result;
    let timer;
    const late = new Promise((_, fail) => { timer = setTimeout(() => fail(new Error('nach 6 s nicht fertig')), 6000); });
    return Promise.race([result, late]).finally(() => clearTimeout(timer));
  };
  const call = (part, hook, args) => {
    if (failed.has(part) || !part[hook]) return { done: false };
    try {
      const result = part[hook](...args);
      return { done: true, pending: result && result.then ? inTime(hook, result).then(undefined, (error) => discard(part, hook, error)) : null };
    } catch (error) {
      discard(part, hook, error);
      return { done: false };
    }
  };
  const run = (hook, ...args) => {
    const pending = parts.map((part) => call(part, hook, args).pending).filter(Boolean);
    return pending.length ? Promise.all(pending) : null;
  };
  const applyEnvironment = () => {
    if (!environmentNeeded || !scene) return;
    const texture = uniforms.skyMap.value;
    texture.mapping = T.EquirectangularReflectionMapping;
    if (texture.isRenderTargetTexture) texture.needsPMREMUpdate = true;
    scene.environment = texture;
    scene.environmentRotation.setFromRotationMatrix(new T.Matrix4().set(0, 0, -1, 0, -1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1));
  };

  const stage = {
    dark, sun, light, uniforms,
    get level() { return level; },
    set level(value) {
      if (value === level) return;
      level = value;
      run('level', value);
    },
    setSkyMap(texture) {
      uniforms.skyMap.value = texture;
      applyEnvironment();
    },
    needEnvironment() {
      environmentNeeded = true;
      applyEnvironment();
    },
    run,
    shadow() {
      const { x, y, z } = stage.sun, flat = Math.hypot(x, y), away = flat || 1;
      return { sx: -x / away, sy: -y / away, stretch: flat / z };
    },
    restyle(style) {
      return parts.reduce((current, part) => {
        if (!part.style || failed.has(part)) return current;
        const copy = JSON.parse(JSON.stringify(current));
        return call(part, 'style', [copy]).done ? copy : current;
      }, style);
    },
    attach(context) {
      ({ map, scene, renderer } = context);
      applyEnvironment();
      run('attach', context);
    },
    aim(camera, worldToClip) {
      const inverse = worldToClip.clone().invert().elements, eye = uniforms.eye.value;
      eye.set(inverse[8] / inverse[11], inverse[9] / inverse[11], inverse[10] / inverse[11]);
      camera.position.copy(eye);
      camera.updateMatrixWorld();
      camera.projectionMatrix.copy(worldToClip).multiply(new T.Matrix4().makeTranslation(eye.x, eye.y, eye.z));
      camera.projectionMatrixInverse.copy(camera.projectionMatrix).invert();
    },
    draw(renderer, scene, camera, width, height) {
      uniforms.time.value = performance.now() / 1000;
      uniforms.viewport.value.set(width, height);
      renderer.resetState();
      renderer.setViewport(0, 0, width, height);
      run('before', renderer, camera);
      renderer.setRenderTarget(null);
      renderer.setViewport(0, 0, width, height);
      renderer.render(scene, camera);
      run('after', renderer, camera);
    },
  };

  (window.rideParts || []).forEach((make, index) => {
    try {
      const part = make(stage);
      if (part) parts.push(part);
    } catch (error) {
      console.warn(`AIronQuads: Baustein ${index + 1} fällt aus (Anlegen): ${error && error.stack ? error.stack : error}`);
    }
  });
  return stage;
};
window.rideStage.skyUv = (x, y, z) => {
  const turn = Math.atan2(x, y) / (2 * Math.PI);
  return [turn - Math.floor(turn), Math.asin(Math.max(-1, Math.min(1, z / Math.hypot(x, y, z)))) / Math.PI + 0.5];
};
window.rideStage.skyDirection = (u, v) => {
  const around = u * 2 * Math.PI, up = (v - 0.5) * Math.PI;
  return [Math.sin(around) * Math.cos(up), Math.cos(around) * Math.cos(up), Math.sin(up)];
};
