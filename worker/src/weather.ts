/**
 * Windvorhersage für das Garmin-Datenfeld AIronLudi-Watt (`garmin/power/`): stündlicher Wind in 10 m Höhe von
 * Open-Meteo (frei, ohne Schlüssel) für ein 3×3-Raster rund um den Startort, kompakt für die Uhr.
 *
 *   GET /v1/weather/wind?lat=50.1&lon=8.7
 *   → { "version": 1, "t0": <Unix-Sekunden der ersten Stunde>, "step": 3600, "hours": 9,
 *       "lat": [9 Breiten], "lon": [9 Längen], "east": [9·hours], "north": [9·hours] }
 *
 * `east`/`north`: Windvektor (wohin die Luft strömt) in 0,1 m/s, je Punkt die Stunden hintereinander. Die Uhr rechnet
 * daraus mit ihrer Fahrtrichtung den Gegenwind. Ohne Anmeldung, weil das Datenfeld kein Token hat: Es geht nur um
 * öffentliche Wetterdaten, der Ort kommt auf 0,1° (≈ 10 km) gerundet an und wird nicht gespeichert oder protokolliert;
 * je Rasterzelle höchstens eine Anfrage an Open-Meteo je 30 Minuten (Cache).
 */

import { type Deps, UPSTREAM_TIMEOUT_MS } from "./types";

/** Ausschnitt der Cache-API (`caches.default`); Tests ersetzen ihn. */
export interface WeatherCache {
  match(request: Request): Promise<Response | undefined>;
  put(request: Request, response: Response): Promise<void>;
}

export interface WeatherContext {
  deps: Deps;
  cache?: WeatherCache;
}

/** Abstand der Rasterpunkte (Grad): ≈ 28 km in Nord-Süd-Richtung, in Mitteleuropa ≈ 28 km in Ost-West-Richtung. */
export const GRID_STEP_LAT = 0.25;
export const GRID_STEP_LON = 0.4;
/** Eine Stunde zurück (für die laufende Stunde) und acht voraus – reicht für lange Ausfahrten. */
export const PAST_HOURS = 1;
export const FORECAST_HOURS = 8;
export const CACHE_SECONDS = 30 * 60;

export interface WindPack {
  version: 1;
  t0: number;
  step: number;
  hours: number;
  lat: number[];
  lon: number[];
  east: number[];
  north: number[];
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

const round = (value: number, digits: number) => Math.round(value * 10 ** digits) / 10 ** digits;

/** Ort aus der Anfrage, auf 0,1° gerundet (Datenschutz und Cache-Schlüssel); sonst eine Fehlermeldung. */
export function parseWindQuery(params: URLSearchParams): { lat: number; lon: number } | string {
  const lat = Number(params.get("lat"));
  const lon = Number(params.get("lon"));
  if (!params.has("lat") || !params.has("lon") || !Number.isFinite(lat) || !Number.isFinite(lon))
    return "lat und lon fehlen";
  if (lat < -85 || lat > 85 || lon < -180 || lon > 180) return "Ort außerhalb des gültigen Bereichs";
  return { lat: round(lat, 1), lon: round(lon, 1) };
}

/** 3×3-Raster um den Ort, zeilenweise von Süd nach Nord, je Zeile von West nach Ost. */
export function gridPoints(lat: number, lon: number): Array<[number, number]> {
  const points: Array<[number, number]> = [];
  for (let row = -1; row <= 1; row++) {
    for (let column = -1; column <= 1; column++) {
      let pointLon = lon + column * GRID_STEP_LON;
      if (pointLon > 180) pointLon -= 360;
      if (pointLon < -180) pointLon += 360;
      points.push([round(lat + row * GRID_STEP_LAT, 2), round(pointLon, 2)]);
    }
  }
  return points;
}

interface OpenMeteoHourly {
  time?: unknown;
  wind_speed_10m?: unknown;
  wind_direction_10m?: unknown;
}

/** Antwort von Open-Meteo (eine Liste je Ort) → kompaktes Paket; `null`, wenn sie nicht passt. */
export function packWind(body: unknown, points: Array<[number, number]>): WindPack | null {
  const entries = Array.isArray(body) ? body : [body];
  if (entries.length !== points.length) return null;
  let times: number[] | null = null;
  const series: Array<{ speed: unknown[]; direction: unknown[] }> = [];
  for (const entry of entries) {
    const hourly = (entry as { hourly?: OpenMeteoHourly } | null)?.hourly;
    if (!hourly || !Array.isArray(hourly.time) || !Array.isArray(hourly.wind_speed_10m)) return null;
    if (!Array.isArray(hourly.wind_direction_10m)) return null;
    if (!times) times = hourly.time.filter((value): value is number => typeof value === "number");
    series.push({ speed: hourly.wind_speed_10m, direction: hourly.wind_direction_10m });
  }
  if (!times || times.length < 2) return null;
  const hours = Math.min(times.length, ...series.map((s) => Math.min(s.speed.length, s.direction.length)));
  const east: number[] = [];
  const north: number[] = [];
  for (const { speed, direction } of series) {
    for (let hour = 0; hour < hours; hour++) {
      const s = speed[hour];
      const d = direction[hour];
      // Fehlender Wert: windstill annehmen statt das ganze Paket zu verwerfen.
      const metres = typeof s === "number" && Number.isFinite(s) ? s : 0;
      const radians = ((typeof d === "number" && Number.isFinite(d) ? d : 0) * Math.PI) / 180;
      // Richtung ist, woher der Wind kommt; der Vektor zeigt, wohin die Luft strömt.
      east.push(Math.round(-metres * Math.sin(radians) * 10) || 0);
      north.push(Math.round(-metres * Math.cos(radians) * 10) || 0);
    }
  }
  const t0 = times[0] as number;
  const step = (times[1] as number) - t0;
  if (step <= 0) return null;
  return {
    version: 1,
    t0,
    step,
    hours,
    lat: points.map(([pointLat]) => pointLat),
    lon: points.map(([, pointLon]) => pointLon),
    east,
    north,
  };
}

export function openMeteoUrl(points: Array<[number, number]>): string {
  const params = new URLSearchParams({
    latitude: points.map(([lat]) => lat).join(","),
    longitude: points.map(([, lon]) => lon).join(","),
    hourly: "wind_speed_10m,wind_direction_10m",
    wind_speed_unit: "ms",
    timeformat: "unixtime",
    past_hours: String(PAST_HOURS),
    forecast_hours: String(FORECAST_HOURS),
  });
  return `https://api.open-meteo.com/v1/forecast?${params.toString()}`;
}

export async function handleWeather(request: Request, context: WeatherContext): Promise<Response | null> {
  const url = new URL(request.url);
  if (url.pathname !== "/v1/weather/wind") return null;
  if (request.method !== "GET") return json(405, { error: "Nur GET" });
  const place = parseWindQuery(url.searchParams);
  if (typeof place === "string") return json(400, { error: place });

  const cacheKey = new Request(`https://weather.cache/wind/${place.lat}/${place.lon}`);
  const cached = await context.cache?.match(cacheKey);
  if (cached) return json(200, await cached.json());

  const points = gridPoints(place.lat, place.lon);
  let response: Response;
  try {
    response = await context.deps.fetch(openMeteoUrl(points), {
      headers: { accept: "application/json" },
      signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
    });
  } catch {
    return json(502, { error: "Wetterdienst nicht erreichbar", code: "upstream" });
  }
  if (response.status === 429) return json(429, { error: "Wetterdienst ausgelastet", code: "rate_limited" });
  if (!response.ok) {
    context.deps.log(`Open-Meteo: HTTP ${response.status}`);
    return json(502, { error: "Wetterdienst antwortet nicht", code: "upstream" });
  }
  let body: unknown;
  try {
    body = await response.json();
  } catch {
    return json(502, { error: "Antwort des Wetterdienstes ungültig", code: "upstream" });
  }
  const pack = packWind(body, points);
  if (!pack) return json(502, { error: "Antwort des Wetterdienstes ungültig", code: "upstream" });
  if (context.cache) {
    await context.cache.put(
      cacheKey,
      new Response(JSON.stringify(pack), {
        headers: { "content-type": "application/json", "cache-control": `public, max-age=${CACHE_SECONDS}` },
      }),
    );
  }
  return json(200, pack);
}
