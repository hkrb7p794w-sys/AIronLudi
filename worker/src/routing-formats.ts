import type { Operation } from "./routing";

export const invalid = Symbol("invalid");

export interface Checked {
  query?: Record<string, string>;
  body?: string;
  contentType?: string;
}

type Point = [lat: number, lon: number];
type Json = Record<string, unknown>;

const MAX_LOCATIONS = 10;
const MAX_HEIGHT_POINTS = 400;
const MAX_TRACE_POINTS = 16_000;
const MAX_SHORE_POINTS = 3_000;
const MAX_BOX_DEGREES = 2;
const MAX_PLACES = 6;
const LANGUAGE = /^(de-DE|en-US|en-GB)$/;
const BICYCLES = new Set(["Road", "Hybrid", "Cross", "Mountain"]);
const COSTING_OPTIONS: Record<string, ReadonlySet<string>> = {
  pedestrian: new Set([
    "use_hills",
    "use_tracks",
    "use_living_streets",
    "walkway_factor",
    "sidewalk_factor",
    "alley_factor",
    "driveway_factor",
    "use_ferry",
  ]),
  bicycle: new Set([
    "bicycle_type",
    "use_roads",
    "use_hills",
    "avoid_bad_surfaces",
    "use_living_streets",
    "use_ferry",
  ]),
};
const EDGE_FIELDS = ["length", "surface", "use", "road_class", "cycle_lane", "sac_scale"] as const;
const PLACE_FIELDS = [
  "name",
  "street",
  "housenumber",
  "postcode",
  "city",
  "town",
  "village",
  "district",
  "state",
  "country",
  "countrycode",
] as const;

const isJson = (value: unknown): value is Json =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const record = (value: unknown): Json => (isJson(value) ? value : {});
const list = (value: unknown): unknown[] => (Array.isArray(value) ? value : []);
const isNumber = (value: unknown, min: number, max: number): value is number =>
  typeof value === "number" && Number.isFinite(value) && value >= min && value <= max;
const isPlace = (lat: unknown, lon: unknown) => isNumber(lat, -90, 90) && isNumber(lon, -180, 180);
const pick = (source: Json, fields: readonly string[]): Json =>
  Object.fromEntries(
    fields.filter((field) => source[field] !== undefined).map((field) => [field, source[field]]),
  );
const digits = (value: number, count: number) => Number(value.toFixed(count));

function pointOf(value: unknown): Point | null {
  if (!Array.isArray(value) || value.length !== 2) return null;
  const [lat, lon] = value as unknown[];
  return isPlace(lat, lon) ? [lat as number, lon as number] : null;
}

const degrees = (points: Point[]) =>
  points.map(([lat, lon]) => `${lat.toFixed(5)},${lon.toFixed(5)}`).join(",");

export function polylinePoints(text: string, max: number): number | null {
  let index = 0;
  let count = 0;
  const position = [0, 0];
  while (index < text.length) {
    for (const axis of [0, 1]) {
      let shift = 0;
      let value = 0;
      let part: number;
      do {
        part = text.charCodeAt(index++) - 63;
        if (!(part >= 0 && part <= 63) || shift > 30) return null;
        value += (part & 31) * 2 ** shift;
        shift += 5;
      } while (part >= 32);
      position[axis] = (position[axis] ?? 0) + (value % 2 === 1 ? -(value + 1) / 2 : value / 2);
    }
    const [lat = 0, lon = 0] = position;
    if (!isPlace(lat / 1e6, lon / 1e6) || ++count > max) return null;
  }
  return count;
}

const post = (body: unknown): Checked => ({
  body: JSON.stringify(body),
  contentType: "application/json",
});

function routeRequest(input: Json): Checked | null {
  const locations = list(input.locations).map(record);
  if (locations.length < 2 || locations.length > MAX_LOCATIONS) return null;
  if (!locations.every(({ lat, lon }) => isPlace(lat, lon))) return null;
  const costing = String(input.costing);
  const allowed = Object.hasOwn(COSTING_OPTIONS, costing) ? COSTING_OPTIONS[costing] : undefined;
  if (!allowed) return null;
  const options = Object.entries(record(record(input.costing_options)[costing]));
  const valid = options.every(
    ([name, value]) =>
      allowed.has(name) && (name === "bicycle_type" ? BICYCLES.has(String(value)) : isNumber(value, 0, 10)),
  );
  if (!valid) return null;
  return post({
    locations: locations.map(({ lat, lon }, index) => ({
      lat: digits(lat as number, 6),
      lon: digits(lon as number, 6),
      type: index === 0 || index === locations.length - 1 ? "break" : "through",
      radius: 150,
    })),
    costing,
    costing_options: { [costing]: Object.fromEntries(options) },
    directions_type: "none",
    units: "kilometers",
  });
}

function lineOf(input: Json, max: number): string | null {
  const line = input.encoded_polyline;
  if (typeof line !== "string" || input.shape_format !== "polyline6") return null;
  const count = polylinePoints(line, max);
  return count !== null && count >= 1 ? line : null;
}

function heightRequest(input: Json): Checked | null {
  const line = lineOf(input, MAX_HEIGHT_POINTS);
  return line === null ? null : post({ encoded_polyline: line, shape_format: "polyline6", range: false });
}

function traceRequest(input: Json, extra: Json): Checked | null {
  const line = lineOf(input, MAX_TRACE_POINTS);
  const { costing } = input;
  if (line === null || (costing !== "pedestrian" && costing !== "bicycle")) return null;
  return post({
    encoded_polyline: line,
    shape_format: "polyline6",
    costing,
    shape_match: "map_snap",
    ...(costing === "pedestrian" ? { costing_options: { pedestrian: { max_hiking_difficulty: 6 } } } : {}),
    units: "kilometers",
    ...extra,
  });
}

const surfaceRequest = (input: Json) =>
  traceRequest(input, {
    filters: { attributes: EDGE_FIELDS.map((field) => `edge.${field}`), action: "include" },
  });

const directionsRequest = (input: Json) =>
  typeof input.language === "string" && LANGUAGE.test(input.language)
    ? traceRequest(input, { language: input.language })
    : null;

function placesRequest({ query, language, near }: Json): Checked | null {
  const text = typeof query === "string" ? query.replace(/[\s\p{Cc}]+/gu, " ").trim() : "";
  if (text.length < 3 || text.length > 120 || (language !== "de" && language !== "en")) return null;
  const point = near === undefined ? undefined : pointOf(near);
  if (point === null) return null;
  return {
    query: {
      q: text,
      lang: language,
      limit: String(MAX_PLACES),
      ...(point ? { lat: point[0].toFixed(2), lon: point[1].toFixed(2) } : {}),
    },
  };
}

const overpass = (query: string): Checked => ({
  body: `data=${encodeURIComponent(query)}`,
  contentType: "application/x-www-form-urlencoded; charset=UTF-8",
});
const OVERPASS_SETTINGS = "[out:json][timeout:25][maxsize:67108864];";
const SMALL_WATER = "pond|basin|wastewater|reflecting_pool|fountain|swimming_pool|ditch|drain|moat";
const SHORE_WAYS =
  "path|track|footway|cycleway|bridleway|pedestrian|service|living_street|residential|unclassified";
const MAX_NODES = 16_000;
const WAY_WISHES: Record<string, (around: string) => string> = {
  nature: (around) =>
    `(way["highway"~"^(path|track|bridleway)$"]["surface"!~"^(asphalt|paved|concrete)$"]${around};way["leisure"="park"]${around};)`,
  paved: (around) => `way["highway"="cycleway"]${around}`,
  dogPark: (around) => `way["leisure"="dog_park"]${around}`,
};
const POI_FILTERS: Record<string, readonly string[]> = {
  water: ['node["amenity"="drinking_water"]'],
  dogPark: ['way["leisure"="dog_park"]', 'node["leisure"="dog_park"]'],
  bags: ['node["vending"="excrement_bags"]', 'node["amenity"="dog_toilet"]'],
};

function chosen(value: unknown, known: readonly string[]): string[] | null {
  const items = list(value);
  if (items.length === 0 || !items.every((item) => known.includes(item as string))) return null;
  return known.filter((item) => items.includes(item));
}

function areaQuery(input: Json): string | null {
  const center = pointOf(input.center);
  const wishes = chosen(input.wishes, ["water", ...Object.keys(WAY_WISHES)]);
  if (!center || !wishes || !isNumber(input.radius, 1, 100_000)) return null;
  const around = `(around:${Math.round(Math.min(Math.max(input.radius, 500), 12_000))},${degrees([center])})`;
  const forest = ['way["landuse"="forest"]', 'way["natural"="wood"]'].flatMap((way) => [
    `${way}${around};`,
    `${way.replace("way", "relation")}${around};`,
  ]);
  const ways = wishes.flatMap((wish) => WAY_WISHES[wish]?.(around) ?? []);
  const lakes = `["natural"="water"]["water"!~"^(${SMALL_WATER})$"]${around}`;
  return [
    OVERPASS_SETTINGS,
    wishes.includes("water")
      ? `(way["waterway"~"^(canal|river)$"]${around};way${lakes};)->.wa;relation${lakes}->.wr;way(r.wr)${around}->.wm;(.wa;.wm;)->.w;`
      : "",
    wishes.includes("nature") ? `(${forest.join("")})->.f;` : "",
    ...ways.map((way, index) => `${way}->.x${index};node(w.x${index})->.n${index};`),
    ways.length > 0 ? `(${ways.map((_, index) => `.n${index};`).join("")});out skel ${MAX_NODES};` : "",
    wishes.includes("nature") ? ".f out geom;" : "",
    wishes.includes("water") ? ".w out geom;" : "",
  ].join("");
}

function shoreQuery(input: Json): string | null {
  const lines = list(input.lines).map((line) => list(line).map(pointOf));
  const count = lines.reduce((sum, line) => sum + line.length, 0);
  if (lines.length === 0 || count > MAX_SHORE_POINTS) return null;
  if (lines.some((line) => line.length < 2 || line.includes(null))) return null;
  const near = lines.map((line) => `node(around:70,${degrees(line as Point[])});`).join("");
  return `${OVERPASS_SETTINGS}(${near})->.s;way["highway"~"^(${SHORE_WAYS})$"][!"bridge"]["service"!~"^(parking_aisle|driveway)$"](bn.s)->.ws;node.s(w.ws);out skel ${MAX_NODES};`;
}

function poiQuery(input: Json): string | null {
  const kinds = chosen(input.kinds, Object.keys(POI_FILTERS));
  const corners = list(input.box);
  const southWest = pointOf(corners.slice(0, 2));
  const northEast = pointOf(corners.slice(2));
  if (!kinds || !southWest || !northEast) return null;
  const [height, width] = [northEast[0] - southWest[0], northEast[1] - southWest[1]];
  if (!isNumber(height, 0, MAX_BOX_DEGREES) || !isNumber(width, 0, MAX_BOX_DEGREES)) return null;
  const box = `(${degrees([southWest, northEast])})`;
  const filters = kinds.flatMap((kind) => POI_FILTERS[kind] ?? []);
  return `[out:json][timeout:20];(${filters.map((filter) => `${filter}${box};`).join("")});out center tags 300;`;
}

function featuresRequest(input: Json): Checked | null {
  const query =
    input.kind === "area"
      ? areaQuery(input)
      : input.kind === "shore"
        ? shoreQuery(input)
        : input.kind === "pois"
          ? poiQuery(input)
          : null;
  return query === null ? null : overpass(query);
}

const REQUESTS: Record<Operation, (input: Json) => Checked | null> = {
  route: routeRequest,
  height: heightRequest,
  surface: surfaceRequest,
  directions: directionsRequest,
  places: placesRequest,
  features: featuresRequest,
};

export function parseRequest(operation: Operation, raw: string): Checked | typeof invalid {
  try {
    const input: unknown = JSON.parse(raw);
    return (isJson(input) && REQUESTS[operation](input)) || invalid;
  } catch {
    return invalid;
  }
}

const ANSWERS: Record<Exclude<Operation, "features">, (answer: Json, provider: string) => Json | null> = {
  route: ({ trip }, provider) => {
    const { legs, summary } = record(trip);
    if (!Array.isArray(legs)) return null;
    return {
      engine: provider,
      trip: {
        legs: legs.map((leg) => pick(record(leg), ["shape"])),
        summary: pick(record(summary), ["length", "has_ferry"]),
      },
    };
  },
  height: ({ height }) => (Array.isArray(height) ? { height } : null),
  surface: ({ edges }) =>
    Array.isArray(edges) ? { edges: edges.map((edge) => pick(record(edge), EDGE_FIELDS)) } : null,
  directions: ({ trip }) => {
    const { legs } = record(trip);
    if (!Array.isArray(legs)) return null;
    return {
      trip: {
        legs: legs.map((leg) => ({
          maneuvers: list(record(leg).maneuvers).map((maneuver) =>
            pick(record(maneuver), ["type", "length", "street_names", "roundabout_exit_count"]),
          ),
        })),
      },
    };
  },
  places: ({ features }) =>
    Array.isArray(features)
      ? {
          features: features.slice(0, MAX_PLACES).map((feature) => ({
            geometry: pick(record(record(feature).geometry), ["coordinates"]),
            properties: pick(record(record(feature).properties), PLACE_FIELDS),
          })),
        }
      : null,
};

export function tidyAnswer(
  operation: Operation,
  status: number,
  text: string,
  provider: string,
): { found: boolean; text: string } | null {
  if (operation === "features") {
    const complete = status === 200 && text.trimStart().startsWith("{") && !/"remark":[^\n]*error/.test(text);
    return complete ? { found: true, text } : null;
  }
  let answer: Json;
  try {
    answer = record(JSON.parse(text));
  } catch {
    return null;
  }
  const code = answer.error_code;
  if (status === 400 && isNumber(code, 100, 499)) {
    return {
      found: false,
      text: JSON.stringify({ error: "Hier gibt es keinen passenden Weg.", code: "no_route" }),
    };
  }
  const tidy = status === 200 ? ANSWERS[operation](answer, provider) : null;
  return tidy && { found: true, text: JSON.stringify(tidy) };
}
