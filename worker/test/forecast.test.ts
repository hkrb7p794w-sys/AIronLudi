import { describe, expect, it } from "vitest";
import { hourlyForecast, parsePlace, weatherCode } from "../src/forecast";
import { handle } from "../src/index";
import type { WeatherCache } from "../src/weather";
import { env, fakeDeps, jsonResponse, textResponse } from "./helpers";

function entry(time: string, temperature: number, next: Record<string, unknown>) {
  return {
    time,
    data: {
      instant: {
        details: {
          air_temperature: temperature,
          wind_speed: 5,
          wind_from_direction: 218,
          wind_speed_of_gust: 10,
          relative_humidity: 80,
        },
      },
      ...next,
    },
  };
}
const hour = {
  next_1_hours: {
    summary: { symbol_code: "lightrainshowers_day" },
    details: { precipitation_amount: 0.4, probability_of_precipitation: 60 },
  },
  next_6_hours: { summary: { symbol_code: "rain" }, details: { precipitation_amount: 6 } },
};
const sixHours = { next_6_hours: { summary: { symbol_code: "rain" }, details: { precipitation_amount: 6 } } };
const answer = {
  properties: {
    timeseries: [
      entry("2026-07-12T10:00:00Z", 10, hour),
      entry("2026-07-12T11:00:00Z", 12, hour),
      entry("2026-07-12T12:00:00Z", 12, sixHours),
      entry("2026-07-12T18:00:00Z", 18, sixHours),
    ],
  },
};

function memoryCache(): WeatherCache & { entries: Map<string, Response> } {
  const entries = new Map<string, Response>();
  return {
    entries,
    match: async (request) => entries.get(request.url)?.clone(),
    put: async (request, response) => {
      entries.set(request.url, response.clone());
    },
  };
}
const get = (query: string) => new Request(`https://x/v1/weather/forecast?${query}`);
const configured = { ...env, OPERATOR_EMAIL: "kontakt@example.com" };

describe("hourlyForecast", () => {
  it("rechnet in km/h um und füllt die Sechs-Stunden-Schritte", () => {
    const { hourly } = hourlyForecast(answer) as NonNullable<ReturnType<typeof hourlyForecast>>;
    expect(hourly.time).toHaveLength(9);
    expect(hourly.wind_speed_10m[0]).toBe(18);
    expect(hourly.wind_gusts_10m[0]).toBe(36);
    expect(hourly.precipitation[0]).toBe(0.4);
    expect(hourly.precipitation_probability[0]).toBe(60);
    expect(hourly.weather_code[0]).toBe(51);
    expect(hourly.time[3]).toBe("2026-07-12T13:00:00.000Z");
    expect(hourly.temperature_2m.slice(2)).toEqual([12, 13, 14, 15, 16, 17, 18]);
    expect(hourly.precipitation[3]).toBe(1);
  });

  it("lehnt Unbekanntes ab", () => {
    expect(hourlyForecast(null)).toBeNull();
    expect(hourlyForecast({ properties: { timeseries: [{ time: "x" }] } })).toBeNull();
  });
});

describe("weatherCode", () => {
  it("ordnet die Symbole den Worten der App zu", () => {
    const codes = [
      "clearsky_day",
      "fair_night",
      "cloudy",
      "fog",
      "rain",
      "heavyrain",
      "lightsnow",
      "rainandthunder",
    ];
    expect(codes.map(weatherCode)).toEqual([0, 2, 3, 45, 61, 65, 73, 95]);
    expect(weatherCode(undefined)).toBeNull();
  });
});

describe("GET /v1/weather/forecast", () => {
  it("nennt den Kontakt, rundet den Ort und fragt je Ort nur einmal", async () => {
    const cache = memoryCache();
    const deps = fakeDeps([() => jsonResponse(200, answer)]);
    const first = await handle(get("lat=53.55123&lon=9.98765"), configured, deps, cache);
    expect(first.status).toBe(200);
    expect(deps.calls[0]?.url).toBe(
      "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=53.55&lon=9.99",
    );
    expect(new Headers(deps.calls[0]?.init?.headers).get("user-agent")).toContain("kontakt@example.com");
    expect([...cache.entries.values()][0]?.headers.get("cache-control")).toBe("public, max-age=1800");
    const second = await handle(get("lat=53.549&lon=9.991"), configured, deps, cache);
    expect(await second.json()).toEqual(await first.json());
    expect(deps.calls).toHaveLength(1);
  });

  it("bleibt ohne Kontaktadresse zu und meldet Störungen", async () => {
    const deps = fakeDeps([() => textResponse(500, "kaputt")]);
    expect((await handle(get("lat=53&lon=9"), env, deps)).status).toBe(503);
    expect(deps.calls).toHaveLength(0);
    expect((await handle(get("lat=53&lon=9"), configured, deps)).status).toBe(502);
    expect((await handle(get("lat=53"), configured, deps)).status).toBe(400);
  });

  it("prüft den Ort", () => {
    expect(parsePlace(new URLSearchParams("lat=91&lon=0"))).toBe("Ort außerhalb des gültigen Bereichs");
  });
});
