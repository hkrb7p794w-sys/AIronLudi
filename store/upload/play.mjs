// Lädt das Android-Bundle in die Play Console, immer nur als Entwurf im internen Test: Freigeben muss es dort eine Person.
//
//   GOOGLE_PLAY_KEY='{…}' node store/upload/play.mjs <bundle.aab> <package-name>
//
// Die App muss in der Play Console schon angelegt sein, und das allererste Bundle nimmt sie nur von Hand an.
import { createSign } from "node:crypto";
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const HOST = "https://androidpublisher.googleapis.com";
const base64 = (value) => Buffer.from(value).toString("base64url");

/** Signierte Anfrage für ein Zugriffstoken (RFC 7523). */
export function assertion(key, now = Math.floor(Date.now() / 1000)) {
  const head = base64(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const body = base64(
    JSON.stringify({
      iss: key.client_email,
      scope: "https://www.googleapis.com/auth/androidpublisher",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    }),
  );
  return `${head}.${body}.${createSign("RSA-SHA256").update(`${head}.${body}`).sign(key.private_key, "base64url")}`;
}

async function json(call, url, init) {
  const response = await call(url, init);
  const text = await response.text();
  if (!response.ok) throw new Error(`${init?.method ?? "GET"} ${new URL(url).pathname}: ${response.status} ${text}`);
  return text ? JSON.parse(text) : {};
}

/** Bundle hochladen und als Entwurf in den internen Test legen; liefert den Versionscode. */
export async function upload({ key, bundle, packageName, call = fetch }) {
  const { access_token: token } = await json(call, "https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: assertion(key),
    }).toString(),
  });
  const headers = { authorization: `Bearer ${token}`, "content-type": "application/json" };
  const app = `androidpublisher/v3/applications/${encodeURIComponent(packageName)}/edits`;
  const { id } = await json(call, `${HOST}/${app}`, { method: "POST", headers, body: "{}" });
  const { versionCode } = await json(call, `${HOST}/upload/${app}/${id}/bundles?uploadType=media`, {
    method: "POST",
    headers: { ...headers, "content-type": "application/octet-stream" },
    body: bundle,
  });
  await json(call, `${HOST}/${app}/${id}/tracks/internal`, {
    method: "PUT",
    headers,
    body: JSON.stringify({ track: "internal", releases: [{ versionCodes: [`${versionCode}`], status: "draft" }] }),
  });
  await json(call, `${HOST}/${app}/${id}:commit`, { method: "POST", headers });
  return versionCode;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const [path, packageName] = process.argv.slice(2);
  if (!path || !packageName || !process.env.GOOGLE_PLAY_KEY) {
    console.error("Aufruf: GOOGLE_PLAY_KEY=… node store/upload/play.mjs <bundle.aab> <package-name>");
    process.exit(1);
  }
  const code = await upload({ key: JSON.parse(process.env.GOOGLE_PLAY_KEY), bundle: readFileSync(path), packageName });
  console.log(`Version ${code} liegt als Entwurf im internen Test der Play Console.`);
}
