import { createHash, randomUUID } from 'node:crypto';
import { mkdirSync, readFileSync, renameSync, statSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';

const { chromium } = createRequire(import.meta.url)('playwright');
const assets = fileURLToPath(new URL('../../assets/map3d/', import.meta.url));
const routes = fileURLToPath(new URL('routes/', import.meta.url));
const cache = process.env.AIRONQUADS_TILES || join(homedir(), '.cache', 'aironquads-tiles');
const places = { alpen: 'alpen', see: 'see', stadt: 'stadt', flach: 'flach', ort: 'ort', 'ort-dunkel': 'ort' };
const origin = 'https://aironludi.invalid/';
const tileServices = /^https:\/\/(tiles\.openfreemap\.org\/|s3\.amazonaws\.com\/elevation-tiles-prod\/)/;
const deadline = 112000;
const patience = 45000;
const reserve = 20000;
const day = 86400000;

const { values: options } = parseArgs({ options: { out: { type: 'string' }, only: { type: 'string' }, size: { type: 'string', default: '390x780' } } });
const only = options.only ? options.only.split(',') : Object.keys(places);
const [width, height] = options.size.split('x').map(Number);
if (!options.out || !width || !height || only.some((name) => !places[name])) {
  console.error(`Aufruf: node tool/map3d/shots.mjs --out <Ordner> [--only ${Object.keys(places).join(',')}] [--size 390x780]`);
  process.exit(2);
}

const files = { CSS: 'maplibre-gl.css', LIBRARY: 'maplibre-gl.js' };
function page(dark) {
  return readFileSync(join(assets, 'ride.html'), 'utf8').replace(/\{\{([A-Z]+)\}\}/g, (_, name) =>
    name === 'DARK' ? String(dark) : readFileSync(join(assets, files[name] || `${name.toLowerCase()}.js`), 'utf8'));
}

function cached(file, maxAge) {
  try {
    if (maxAge && Date.now() - statSync(file).mtimeMs > maxAge) return null;
    const { status, type } = JSON.parse(readFileSync(`${file}.json`, 'utf8'));
    return { status, type, body: readFileSync(file) };
  } catch {
    return null;
  }
}

function store(file, content) {
  const draft = `${file}.${randomUUID()}`;
  writeFileSync(draft, content);
  renameSync(draft, file);
}

async function download(url) {
  for (let attempt = 1; ; attempt++) {
    try {
      const answer = await fetch(url, { signal: AbortSignal.timeout(20000) });
      if (answer.status >= 500 && attempt < 3) throw new Error(`Status ${answer.status}`);
      return { status: answer.status, type: answer.headers.get('content-type') || 'application/octet-stream', body: Buffer.from(await answer.arrayBuffer()) };
    } catch (error) {
      if (attempt >= 3) throw error;
      await sleep(500 * attempt);
    }
  }
}

async function tile(url) {
  const file = join(cache, createHash('sha1').update(url).digest('hex'));
  const hit = cached(file, url.endsWith('/planet') ? day : 0);
  if (hit) return hit;
  try {
    const fresh = await download(url);
    if ([200, 204, 404].includes(fresh.status)) {
      store(file, fresh.body);
      store(`${file}.json`, JSON.stringify({ status: fresh.status, type: fresh.type, url }));
    }
    return fresh;
  } catch (error) {
    const stale = cached(file, 0);
    if (stale) return stale;
    throw error;
  }
}

function ride(name) {
  const { points, along } = JSON.parse(readFileSync(join(routes, `${places[name]}.json`), 'utf8'));
  const kx = 111320 * Math.cos((points[0][1] * Math.PI) / 180);
  const at = (distance) => {
    let i = 1;
    while (i < along.length - 1 && along[i] < distance) i++;
    const t = (distance - along[i - 1]) / Math.max(0.01, along[i] - along[i - 1]), a = points[i - 1], b = points[i];
    return { lng: a[0] + (b[0] - a[0]) * t, lat: a[1] + (b[1] - a[1]) * t };
  };
  const position = (distance) => {
    const here = at(distance), ahead = at(distance + 15);
    const bearing = (Math.atan2((ahead.lng - here.lng) * kx, (ahead.lat - here.lat) * 110540) * 180) / Math.PI;
    return { ...here, bearing, distance, cadence: 0, others: [{ ...at(distance + 9), bearing, color: '#2e9e5b' }] };
  };
  const start = Math.min(400, along.at(-1) * 0.4);
  return { points, along, start: position(start), next: position(start + 8) };
}

async function shoot(browser, name, problems) {
  const began = Date.now();
  const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 1 });
  await context.route(tileServices, async (route) => {
    try {
      const { status, type, body } = await tile(route.request().url());
      await route.fulfill({ status, body, headers: { 'content-type': type, 'access-control-allow-origin': '*' } });
    } catch (error) {
      problems.add(`Kachel ${route.request().url()}: ${error.message}`);
      await route.abort().catch(() => {});
    }
  });
  await context.route(origin, (route) => route.fulfill({ contentType: 'text/html; charset=utf-8', body: page(name === 'ort-dunkel') }));
  await context.addInitScript(() => {
    window.messages = [];
    window.Ride3d = { postMessage: (message) => window.messages.push(message) };
  });
  const tab = await context.newPage();
  tab.setDefaultTimeout(deadline);
  tab.on('pageerror', (error) => problems.add(`Seitenfehler: ${error.message}`));
  tab.on('crash', () => problems.add('Seite abgestürzt'));
  tab.on('console', (message) => {
    if (message.type() === 'error' || /Baustein .+ fällt aus/.test(message.text())) problems.add(`console.${message.type()}: ${message.text()}`);
  });
  await tab.goto(origin);
  const { points, along, start, next } = ride(name);
  await tab.evaluate(([line, distances, position]) => {
    window.ride3d.setRoute(line, distances);
    window.ride3d.start(position);
  }, [points, along, start]);
  await tab.waitForFunction(() => window.messages.includes('ready') || window.messages.includes('error'), null, { polling: 250 });
  if (await tab.evaluate(() => window.messages.includes('error'))) throw new Error('die Seite meldet „error“');
  await tab.evaluate((position) => window.ride3d.move(position), next);
  const calm = await tab.evaluate((wait) => new Promise((done) => {
    const map = window.ride3d.map, timer = setTimeout(done, wait, false);
    map.once('idle', () => {
      clearTimeout(timer);
      done(true);
    });
    map.triggerRepaint();
  }), Math.max(5000, Math.min(patience, deadline - reserve - (Date.now() - began))));
  await tab.screenshot({ path: join(options.out, `${name}.png`) });
  return calm;
}

mkdirSync(options.out, { recursive: true });
mkdirSync(cache, { recursive: true });
let failed = false;
for (const name of only) {
  const began = Date.now(), problems = new Set(), timer = new AbortController();
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  let calm = true;
  try {
    calm = await Promise.race([
      shoot(browser, name, problems),
      sleep(deadline, null, { signal: timer.signal }).then(() => { throw new Error(`nach ${deadline / 1000} s abgebrochen`); }),
    ]);
  } catch (error) {
    problems.add(error.message);
  }
  timer.abort();
  const found = [...problems];
  await Promise.race([browser.close(), sleep(4000)]);
  failed ||= found.length > 0;
  console.log(`${name}: ${found.length ? 'FEHLER' : 'ok'} (${Math.round((Date.now() - began) / 1000)} s${calm ? '' : ', Karte noch in Bewegung'})`);
  for (const problem of found) console.log(`  ${problem}`);
}
process.exit(failed ? 1 : 0);
