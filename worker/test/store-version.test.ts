import { describe, expect, it } from "vitest";
import { handle } from "../src/index";
import { env, fakeDeps } from "./helpers";

const read = async (extra: Record<string, string>) =>
  (await handle(new Request("https://x/v1/app/store"), { ...env, ...extra }, fakeDeps([]))).json();

describe("älteste passende Version der Store-Ausgabe", () => {
  it("ohne Angabe oder mit Tippfehler verlangt der Server kein Update", async () => {
    expect(await read({})).toEqual({ minBuild: 0, ios: "", android: "" });
    for (const value of ["abc", "-3", "1.5", ""])
      expect(await read({ STORE_MIN_BUILD: value })).toMatchObject({ minBuild: 0 });
  });

  it("nennt Version und Seiten der Stores", async () => {
    expect(await read({ STORE_MIN_BUILD: "42", STORE_URL_IOS: "https://apps.apple.com/app/id1" })).toEqual({
      minBuild: 42,
      ios: "https://apps.apple.com/app/id1",
      android: "",
    });
  });
});
