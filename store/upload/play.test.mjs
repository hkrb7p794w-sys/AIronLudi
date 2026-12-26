import assert from "node:assert/strict";
import { createVerify, generateKeyPairSync } from "node:crypto";
import test from "node:test";
import { assertion, upload } from "./play.mjs";

const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const key = {
  client_email: "store@example.iam.gserviceaccount.com",
  private_key: privateKey.export({ type: "pkcs8", format: "pem" }),
};

test("Zugriff: signiert, eine Stunde gültig, nur für die Play Console", () => {
  const [head, body, signature] = assertion(key, 1000).split(".");
  assert.ok(createVerify("RSA-SHA256").update(`${head}.${body}`).verify(publicKey, signature, "base64url"));
  const claims = JSON.parse(Buffer.from(body, "base64url").toString());
  assert.equal(claims.exp - claims.iat, 3600);
  assert.equal(claims.scope, "https://www.googleapis.com/auth/androidpublisher");
});

test("legt nur einen Entwurf im internen Test an, nie eine Veröffentlichung", async () => {
  const calls = [];
  const answers = [{ access_token: "t" }, { id: "e1" }, { versionCode: 42 }, {}, {}];
  const call = async (url, init) => {
    calls.push({ url, ...init });
    return new Response(JSON.stringify(answers[calls.length - 1]));
  };
  assert.equal(await upload({ key, bundle: Buffer.from("aab"), packageName: "app.test.coach", call }), 42);
  const track = calls.find(({ url }) => url.includes("/tracks/"));
  assert.match(track.url, /\/edits\/e1\/tracks\/internal$/);
  assert.deepEqual(JSON.parse(track.body).releases, [{ versionCodes: ["42"], status: "draft" }]);
  assert.match(calls.at(-1).url, /e1:commit$/);
});

test("Fehler der Play Console bricht ab und schließt den Vorgang nicht ab", async () => {
  const calls = [];
  const call = async (url) => {
    calls.push(url);
    return calls.length < 3 ? new Response('{"access_token":"t","id":"e1"}') : new Response("zu groß", { status: 413 });
  };
  await assert.rejects(upload({ key, bundle: Buffer.from(""), packageName: "a.b", call }), /413 zu groß/);
  assert.ok(!calls.some((url) => url.endsWith(":commit")));
});
