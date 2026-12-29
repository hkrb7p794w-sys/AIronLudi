/**
 * Stündliche Vorhersage für Routenplaner, Indoor-Fahrt und Verpflegung der Store-Ausgabe.
 *
 *   GET /v1/weather/forecast?lat=50.12&lon=8.68
 *   → { "hourly": { "time": ["2026-07-12T10:00:00Z", …], "temperature_2m": […], … } }  (Felder wie bei Open-Meteo)
 *
 * Quelle: MET Norway, Locationforecast 2.0 (CC BY 4.0, auch gewerblich). Die Nutzungsbedingungen verlangen für Apps einen
 * eigenen Server mit Zwischenspeicher und eine Kontaktangabe im User-Agent; ohne `OPERATOR_EMAIL` bleibt der Weg zu.
 * Ohne Anmeldung, der Ort kommt auf 0,01° (≈ 1 km) gerundet an und wird weder gespeichert noch protokolliert.
 */

import { type Env, UPSTREAM_TIMEOUT_MS } from "./types";
import type { WeatherContext } from "./weather";

const SOURCE = "https://api.met.no/weatherapi/locationforecast/2.0/complete";
const MIN_CACHE_SECONDS = 30 * 60;
const MAX_CACHE_SECONDS = 3 * 60 * 60;
const HOUR = 3_600_000;

const SERIES = [
  "temperature_2m",
  "precipitation_probability",
  "precipitation",
  "weather_code",
  "wind_speed_10m",
  "wind_direction_10m",
  "wind_gusts_10m",
  "relative_humidity_2m",
] as const;

type Values = Record<(typeof SERIES)[number], number | null>;
export type HourlyForecast = {
  hourly: { time: string[] } & Record<(typeof SERIES)[number], Array<number | null>>;
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

const round = (value: number, digits = 1) => Math.round(value * 10 ** digits) / 10 ** digits;
const number = (value: unknown): number | null =>
  typeof value === "number" && Number.isFinite(value) ? value : null;
const record = (value: unknown): Record<string, unknown> =>
  typeof value === "object" && value !== null ? (value as Record<string, unknown>) : {};

/** Symbol von MET Norway → WMO-Code, soweit die App ihn in Worte fasst. */
export function weatherCode(symbol: unknown): number | null {
  if (typeof symbol !== "string") return null;
  if (symbol.includes("thunder")) return 95;
  if (symbol.includes("snow") || symbol.includes("sleet")) return 73;
  if (symbol.includes("heavyrain")) return 65;
  if (symbol.includes("lightrain")) return 51;
  if (symbol.includes("rain")) return 61;
  if (symbol.startsWith("fog")) return 45;
  if (symbol.startsWith("clearsky")) return 0;
  if (symbol.startsWith("fair") || symbol.startsWith("partlycloudy")) return 2;
  return symbol.startsWith("cloudy") ? 3 : null;
}

function valuesOf(entry: unknown): (Values & { at: number }) | null {
  const { time, data } = record(entry);
  const at = typeof time === "string" ? Date.parse(time) : Number.NaN;
  const { instant, next_1_hours: one, next_6_hours: six } = record(data);
  const now = record(record(instant).details);
  const temperature = number(now.air_temperature);
  const speed = number(now.wind_speed);
  const direction = number(now.wind_from_direction);
  if (Number.isNaN(at) || temperature === null || speed === null || direction === null) return null;
  const next = record(one ?? six);
  const details = record(next.details);
  const amount = number(details.precipitation_amount);
  const gust = number(now.wind_speed_of_gust);
  return {
    at,
    temperature_2m: temperature,
    precipitation_probability: number(details.probability_of_precipitation),
    // Die späten Tage nennen nur die Menge für sechs Stunden.
    precipitation: amount === null ? null : round(one ? amount : amount / 6, 2),
    weather_code: weatherCode(record(next.summary).symbol_code),
    wind_speed_10m: round(speed * 3.6),
    wind_direction_10m: direction,
    wind_gusts_10m: gust === null ? null : round(gust * 3.6),
    relative_humidity_2m: number(now.relative_humidity),
  };
}

/** Antwort von MET Norway → eine Zeile je Stunde; `null`, wenn sie nicht passt. Lücken von sechs Stunden werden gefüllt. */
export function hourlyForecast(body: unknown): HourlyForecast | null {
  const series = record(record(body).properties).timeseries;
  if (!Array.isArray(series)) return null;
  const entries = series.map(valuesOf).filter((entry) => entry !== null);
  if (entries.length === 0) return null;
  const hourly = { time: [] as string[] } as HourlyForecast["hourly"];
  for (const key of SERIES) hourly[key] = [];
  const push = (at: number, values: Values) => {
    hourly.time.push(new Date(at).toISOString());
    for (const key of SERIES) hourly[key].push(values[key]);
  };
  entries.forEach((entry, index) => {
    push(entry.at, entry);
    const next = entries[index + 1];
    if (!next || next.at - entry.at > 6 * HOUR) return;
    for (let at = entry.at + HOUR; at < next.at; at += HOUR) {
      const share = (at - entry.at) / (next.at - entry.at);
      const between = (key: (typeof SERIES)[number]) => {
        const from = entry[key];
        const to = next[key];
        return from === null || to === null ? from : round(from + (to - from) * share);
      };
      push(at, {
        ...entry,
        temperature_2m: between("temperature_2m"),
        wind_speed_10m: between("wind_speed_10m"),
        relative_humidity_2m: between("relative_humidity_2m"),
      });
    }
  });
  return { hourly };
}

/** Ort auf 0,01° gerundet oder eine Fehlermeldung. */
export function parsePlace(params: URLSearchParams): { lat: number; lon: number } | string {
  const lat = Number.parseFloat(params.get("lat") ?? "");
  const lon = Number.parseFloat(params.get("lon") ?? "");
  if (!Number.isFinite(lat) || !Number.isFinite(lon)) return "lat und lon fehlen";
  if (Math.abs(lat) > 90 || Math.abs(lon) > 180) return "Ort außerhalb des gültigen Bereichs";
  return { lat: round(lat, 2), lon: round(lon, 2) };
}

export async function handleForecast(
  request: Request,
  { deps, cache, env }: WeatherContext & { env: Env },
): Promise<Response> {
  if (request.method !== "GET") return json(405, { error: "Nur GET" });
  const place = parsePlace(new URL(request.url).searchParams);
  if (typeof place === "string") return json(400, { error: place });
  const contact = env.OPERATOR_EMAIL?.trim();
  if (!contact) return json(503, { error: "Wetterdienst nicht eingerichtet", code: "not_configured" });

  const cacheKey = new Request(`https://weather.cache/forecast/${place.lat}/${place.lon}`);
  const cached = await cache?.match(cacheKey);
  if (cached) return json(200, await cached.json());

  let body: unknown;
  let expires = 0;
  try {
    const response = await deps.fetch(`${SOURCE}?lat=${place.lat}&lon=${place.lon}`, {
      headers: { accept: "application/json", "user-agent": `coach-worker/1.0 ${contact}` },
      signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
    });
    if (response.status === 429)
      return json(429, { error: "Wetterdienst ausgelastet", code: "rate_limited" });
    if (!response.ok) {
      deps.log(`MET Norway: HTTP ${response.status}`);
      return json(502, { error: "Wetterdienst antwortet nicht", code: "upstream" });
    }
    expires = Date.parse(response.headers.get("expires") ?? "") || 0;
    body = await response.json();
  } catch {
    return json(502, { error: "Wetterdienst nicht erreichbar", code: "upstream" });
  }
  const forecast = hourlyForecast(body);
  if (!forecast) return json(502, { error: "Antwort des Wetterdienstes ungültig", code: "upstream" });
  const seconds = Math.min(
    MAX_CACHE_SECONDS,
    Math.max(MIN_CACHE_SECONDS, Math.round((expires - deps.now()) / 1000)),
  );
  await cache?.put(
    cacheKey,
    new Response(JSON.stringify(forecast), {
      headers: { "content-type": "application/json", "cache-control": `public, max-age=${seconds}` },
    }),
  );
  return json(200, forecast);
}
