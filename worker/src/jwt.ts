/** Signierte Tokens (JWT), mit denen sich der Worker bei Apple und Google ausweist (purchases.ts, sso.ts). */
const base64url = (bytes: Uint8Array): string =>
  btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
const encode = (value: unknown): string => base64url(new TextEncoder().encode(JSON.stringify(value)));

export async function signedToken(
  header: { alg: "ES256" | "RS256"; kid?: string },
  claims: object,
  pem: string,
) {
  const der = Uint8Array.from(atob(pem.replace(/\\n/g, "\n").replace(/-----[^-]+-----|\s/g, "")), (char) =>
    char.charCodeAt(0),
  );
  const algorithm =
    header.alg === "ES256"
      ? { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" }
      : { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
  const key = await crypto.subtle.importKey("pkcs8", der, algorithm, false, ["sign"]);
  const text = `${encode({ ...header, typ: "JWT" })}.${encode(claims)}`;
  const signature = await crypto.subtle.sign(algorithm, key, new TextEncoder().encode(text));
  return `${text}.${base64url(new Uint8Array(signature))}`;
}
