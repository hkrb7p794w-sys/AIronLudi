import { describe, expect, it } from "vitest";
import { handle } from "../src/index";
import { type ReleaseStore, sidestoreKey } from "../src/sidestore";
import { env, fakeDeps } from "./helpers";

const info = {
  version: "0.5.30",
  buildVersion: "30",
  date: "2026-10-26T13:00:00Z",
  notes: "feat: x",
  size: 3,
};

function store(values: Record<string, unknown>): ReleaseStore {
  return {
    get: (async (key: string, type: string) => {
      const value = values[key];
      if (value === undefined) return null;
      if (type === "stream") return new Response(value as string).body;
      return typeof value === "string" ? JSON.parse(value) : value;
    }) as ReleaseStore["get"],
  };
}

describe("sidestore", () => {
  it("liefert Quelle, IPA und Icon nur unter dem geheimen Pfad", async () => {
    const key = await sidestoreKey(env.COACH_APP_TOKEN ?? "");
    expect(key).toMatch(/^[0-9a-f]{32}$/);
    // Gleicher Wert wie in der App (NetworkClientTests.sideStoreSourceMatchesWorker).
    expect(await sidestoreKey("app-token-123")).toBe("ee99266b889655b045c7352ceb212936");
    const releases = store({ "release.json": info, "Coach.ipa": "ipa", "icon.png": "png" });
    const withKV = { ...env, RELEASES: releases as unknown as KVNamespace };
    const base = `https://coach-ai.example.workers.dev/sidestore/${key}`;

    const source = await handle(new Request(`${base}/source.json`), withKV, fakeDeps([]));
    expect(source.status).toBe(200);
    const body = (await source.json()) as {
      apps: { versions: { version: string; downloadURL: string }[] }[];
    };
    expect(body.apps[0]?.versions[0]?.version).toBe("0.5.30");
    expect(body.apps[0]?.versions[0]?.downloadURL).toBe(`${base}/Coach.ipa`);

    const ipa = await handle(new Request(`${base}/Coach.ipa`), withKV, fakeDeps([]));
    expect(await ipa.text()).toBe("ipa");
    expect(ipa.headers.get("content-type")).toBe("application/octet-stream");

    const wrong = await handle(
      new Request(`https://x/sidestore/${"0".repeat(32)}/Coach.ipa`),
      withKV,
      fakeDeps([]),
    );
    expect(wrong.status).toBe(404);
  });

  it("nennt die Store-Testversion erst, wenn sie hochgeladen ist, und liefert sie nur mit dem Schlüssel", async () => {
    const key = await sidestoreKey(env.COACH_APP_TOKEN ?? "");
    const base = `https://coach-ai.example.workers.dev/sidestore/${key}`;
    const storeInfo = { ...info, version: "1.0.31", name: "Probe", bundleIdentifier: "app.probe.coach" };
    const privateOnly = { "release.json": info, "Coach.ipa": "ipa", "icon.png": "png" };
    const get = (values: Record<string, unknown>, url: string) =>
      handle(new Request(url), { ...env, RELEASES: store(values) as unknown as KVNamespace }, fakeDeps([]));
    const both = {
      ...privateOnly,
      "store-release.json": storeInfo,
      "Store.ipa": "store-ipa",
      "store-icon.png": "store-png",
    };

    const before = (await (await get(privateOnly, `${base}/source.json`)).json()) as { apps: unknown[] };
    expect(before.apps).toHaveLength(1);
    const incomplete = { ...privateOnly, "store-release.json": info };
    expect(await (await get(incomplete, `${base}/source.json`)).json()).toEqual(before);
    const broken = [
      '{"version": "1.0.3',
      "kaputt",
      "",
      { ...storeInfo, notes: 5 },
      { ...storeInfo, name: 5 },
      { ...storeInfo, bundleIdentifier: 5 },
    ];
    for (const value of broken) {
      const answer = await get({ ...privateOnly, "store-release.json": value }, `${base}/source.json`);
      expect(answer.status).toBe(200);
      expect(await answer.json()).toEqual(before);
    }
    const { notes: _, ...withoutNotes } = storeInfo;
    const silent = await get({ ...privateOnly, "store-release.json": withoutNotes }, `${base}/source.json`);
    expect(((await silent.json()) as { apps: unknown[] }).apps).toHaveLength(2);
    expect((await get(privateOnly, `${base}/Store.ipa`)).status).toBe(404);

    const after = (await (await get(both, `${base}/source.json`)).json()) as { apps: unknown[] };
    expect(after.apps).toHaveLength(2);
    expect(after.apps[0]).toEqual(before.apps[0]);
    expect(after.apps[1]).toMatchObject({
      name: "Probe",
      bundleIdentifier: "app.probe.coach",
      iconURL: `${base}/store-icon.png`,
      versions: [{ version: "1.0.31", downloadURL: `${base}/Store.ipa`, size: 3 }],
    });

    const ipa = await get(both, `${base}/Store.ipa`);
    expect(await ipa.text()).toBe("store-ipa");
    expect(ipa.headers.get("content-type")).toBe("application/octet-stream");
    const icon = await get(both, `${base}/store-icon.png`);
    expect(await icon.text()).toBe("store-png");
    expect(icon.headers.get("content-type")).toBe("image/png");
    for (const file of ["source.json", "Store.ipa", "store-icon.png", "store-release.json"]) {
      const wrong = await get(both, `https://x/sidestore/${"0".repeat(32)}/${file}`);
      expect(wrong.status).toBe(404);
    }
    expect((await get(both, `${base}/store-release.json`)).status).toBe(404);
  });

  it("meldet fehlende Version und fehlenden Speicher", async () => {
    const key = await sidestoreKey(env.COACH_APP_TOKEN ?? "");
    const url = `https://x/sidestore/${key}/source.json`;
    const empty = { ...env, RELEASES: store({}) as unknown as KVNamespace };
    expect((await handle(new Request(url), empty, fakeDeps([]))).status).toBe(503);
    expect((await handle(new Request(url), env, fakeDeps([]))).status).toBe(404);
  });
});
