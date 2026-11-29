import { describe, expect, it } from "vitest";
import { handle } from "../src/index";
import { gridPoints, openMeteoUrl, packWind, parseWindQuery, type WeatherCache } from "../src/weather";
import { env, fakeDeps, jsonResponse, textResponse } from "./helpers";

/** Cache im Speicher wie `caches.default`. */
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

/** Open-Meteo-Antwort für neun Orte: überall Wind aus Norden (0°) bzw. Westen (270°) mit 5 m/s. */
function openMeteo(direction = 0, hours = 3) {
  const time = Array.from({ length: hours }, (_, index) => 1_764_424_800 + index * 3600);
  return Array.from({ length: 9 }, () => ({
    hourly: {
      time,
      wind_speed_10m: time.map(() => 5),
      wind_direction_10m: time.map(() => direction),
    },
  }));
}

const wind = (query: string) => new Request(`https://x/v1/weather/wind?${query}`);

describe("parseWindQuery", () => {
  it("rundet auf 0,1° und prüft den Bereich", () => {
    expect(parseWindQuery(new URLSearchParams("lat=50.1234&lon=8.6789"))).toEqual({ lat: 50.1, lon: 8.7 });
    expect(parseWindQuery(new URLSearchParams("lat=50"))).toBe("lat und lon fehlen");
    expect(parseWindQuery(new URLSearchParams("lat=abc&lon=8"))).toBe("lat und lon fehlen");
    expect(parseWindQuery(new URLSearchParams("lat=89&lon=8"))).toBe("Ort außerhalb des gültigen Bereichs");
  });
});

describe("gridPoints", () => {
  it("legt ein 3×3-Raster von Süd nach Nord und West nach Ost", () => {
    const points = gridPoints(50, 8);
    expect(points).toHaveLength(9);
    expect(points[0]).toEqual([49.75, 7.6]);
    expect(points[4]).toEqual([50, 8]);
    expect(points[8]).toEqual([50.25, 8.4]);
  });

  it("bleibt an der Datumsgrenze im gültigen Bereich", () => {
    expect(gridPoints(0, 179.9)[2]?.[1]).toBeCloseTo(-179.7, 5);
  });

  it("fragt Wind in m/s und Unix-Zeit an", () => {
    const url = new URL(openMeteoUrl(gridPoints(50, 8)));
    expect(url.searchParams.get("hourly")).toBe("wind_speed_10m,wind_direction_10m");
    expect(url.searchParams.get("wind_speed_unit")).toBe("ms");
    expect(url.searchParams.get("latitude")?.split(",")).toHaveLength(9);
  });
});

describe("packWind", () => {
  it("rechnet Richtung und Stärke in den Strömungsvektor um (0,1 m/s)", () => {
    const pack = packWind(openMeteo(0), gridPoints(50, 8));
    expect(pack?.hours).toBe(3);
    expect(pack?.step).toBe(3600);
    // Wind aus Norden strömt nach Süden.
    expect(pack?.east[0]).toBe(0);
    expect(pack?.north[0]).toBe(-50);
    expect(pack?.east).toHaveLength(27);
    // Wind aus Westen strömt nach Osten.
    const west = packWind(openMeteo(270), gridPoints(50, 8));
    expect(west?.east[0]).toBe(50);
    expect(west?.north[0]).toBe(0);
  });

  it("verwirft unpassende Antworten", () => {
    expect(packWind({ error: true }, gridPoints(50, 8))).toBeNull();
    expect(packWind(openMeteo(0).slice(0, 3), gridPoints(50, 8))).toBeNull();
    expect(packWind(openMeteo(0, 1), gridPoints(50, 8))).toBeNull();
  });

  it("nimmt fehlende Werte als windstill", () => {
    const body = openMeteo(90);
    (body[0] as { hourly: { wind_speed_10m: unknown[] } }).hourly.wind_speed_10m[1] = null;
    const pack = packWind(body, gridPoints(50, 8));
    expect(pack?.east[1]).toBe(0);
    expect(pack?.east[0]).toBe(-50);
  });
});

describe("/v1/weather/wind", () => {
  it("braucht keine Anmeldung, schickt nur den gerundeten Ort und nutzt den Cache", async () => {
    const deps = fakeDeps([() => jsonResponse(200, openMeteo(0))]);
    const cache = memoryCache();
    const first = await handle(wind("lat=50.1234&lon=8.6789"), env, deps, cache);
    expect(first.status).toBe(200);
    const body = (await first.json()) as { lat: number[]; north: number[] };
    expect(body.lat[4]).toBe(50.1);
    expect(body.north[0]).toBe(-50);
    expect(deps.calls[0]?.url).toContain("api.open-meteo.com");
    expect(deps.calls[0]?.url).not.toContain("50.1234");
    // Zweite Anfrage aus derselben Zelle: aus dem Cache, kein weiterer Aufruf.
    const second = await handle(wind("lat=50.08&lon=8.71"), env, deps, cache);
    expect(second.status).toBe(200);
    expect(deps.calls).toHaveLength(1);
  });

  it("meldet Fehler des Wetterdienstes", async () => {
    expect(
      (await handle(wind("lat=50&lon=8"), env, fakeDeps([() => textResponse(500, "kaputt")]))).status,
    ).toBe(502);
    expect((await handle(wind("lat=50&lon=8"), env, fakeDeps([() => textResponse(429, "")]))).status).toBe(
      429,
    );
    expect(
      (await handle(wind("lat=50&lon=8"), env, fakeDeps([() => textResponse(200, "kein json")]))).status,
    ).toBe(502);
    expect((await handle(wind("lat=x"), env, fakeDeps([]))).status).toBe(400);
    expect((await handle(new Request("https://x/v1/weather/other"), env, fakeDeps([]))).status).toBe(404);
  });
});
