/**
 * Einfache Webseiten hinter geteilten Links (Mahlzeit, Kochen, Einladung, Squad, WHOOP). Sie nennen bewusst keinen
 * App-Namen: Private App und Store-Fassung nutzen denselben Worker. Deutsch oder Englisch je nach Browser.
 */
export type PageLanguage = "de" | "en";

export function pageLanguage(request: Request): PageLanguage {
  const wanted = new URL(request.url).searchParams.get("lang");
  if (wanted === "de" || wanted === "en") return wanted;
  const first = (request.headers.get("accept-language") ?? "de").split(",")[0]?.trim().toLowerCase() ?? "de";
  return first === "" || first === "*" || first.startsWith("de") ? "de" : "en";
}

export function escapeHtml(text: string): string {
  return text.replace(/[&<>"']/g, (char) => `&#${char.charCodeAt(0)};`);
}

interface PageContent {
  title: string;
  /** Fertiges HTML je Absatz; Werte von außen vorher mit `escapeHtml` behandeln. */
  before?: string[];
  links: { label: string; target: string }[];
  after?: string[];
  /** Ziel, das die Seite sofort öffnet. */
  open?: string;
}

export function page(language: PageLanguage, content: PageContent): Response {
  const paragraphs = (items: string[] = []) => items.map((item) => `<p>${item}</p>`).join("\n");
  const refresh = content.open
    ? `<meta http-equiv="refresh" content="0;url=${escapeHtml(content.open)}">`
    : "";
  const links = content.links
    .map(({ label, target }) => `<p><a class="open" href="${escapeHtml(target)}">${label}</a></p>`)
    .join("\n");
  const html = `<!doctype html><html lang="${language}"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>${escapeHtml(content.title)}</title>
${refresh}<style>:root{color-scheme:light dark}body{font:17px/1.5 -apple-system,system-ui,sans-serif;padding:24px;max-width:560px;margin:0 auto}
h1{font-size:22px}h2{font-size:18px;margin-top:28px}li{margin:6px 0}a.open{font-size:18px;display:inline-block;padding:10px 0}</style></head><body>
<h1>${escapeHtml(content.title)}</h1>
${paragraphs(content.before)}
${links}
${paragraphs(content.after)}
</body></html>`;
  return new Response(html, {
    status: 200,
    headers: {
      "content-type": "text/html; charset=utf-8",
      "cache-control": "no-store",
      "x-robots-tag": "noindex",
    },
  });
}
