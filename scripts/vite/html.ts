import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { serializeInitialData } from '../renderStaticHtml.mjs';

export const SITE_ORIGIN = 'https://samouly.dev';

export interface RouteMeta {
  readonly title: string;
  readonly description: string;
  readonly canonicalUrl: string;
  readonly ogType: 'website' | 'article';
  readonly ogImage: string;
  readonly ogImageAlt: string;
  readonly favicon?: string;
  readonly mainHtml?: string;
  readonly initialData?: unknown;
  readonly jsonLd?: Record<string, unknown>;
}

function escapeHtmlAttr(value: string): string {
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/"/g, '&quot;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

export function breadcrumbsJsonLd(items: ReadonlyArray<readonly [name: string, url: string]>): Record<string, unknown> {
  return {
    '@type': 'BreadcrumbList',
    itemListElement: items.map(([name, item], idx) => ({
      '@type': 'ListItem',
      position: idx + 1,
      name,
      item,
    })),
  };
}

export function buildRouteHtml(template: string, meta: RouteMeta): string {
  const esc = escapeHtmlAttr;
  const replaceMeta =
    (attrName: string, attrValue: string, content: string) =>
    (html: string): string =>
      html.replace(
        new RegExp(`(<meta\\b[^>]*\\b${attrName}="${attrValue}"[^>]*\\bcontent=")[^"]*("[^>]*>)`, 'i'),
        `$1${esc(content)}$2`
      );

  let html = template
    .replace(/\s*<link\b[^>]*href="\/images\/sam0-avatar\.png"[^>]*rel="preload"[^>]*>|\s*<link\b[^>]*rel="preload"[^>]*href="\/images\/sam0-avatar\.png"[^>]*>/gi, '')
    .replace(/<title>[^<]*<\/title>/i, `<title>${esc(meta.title)}</title>`)
    .replace(/(<link\b[^>]*\brel="canonical"[^>]*\bhref=")[^"]*("[^>]*>)/i, `$1${esc(meta.canonicalUrl)}$2`);

  for (const step of [
    replaceMeta('name', 'description', meta.description),
    replaceMeta('property', 'og:type', meta.ogType),
    replaceMeta('property', 'og:url', meta.canonicalUrl),
    replaceMeta('property', 'og:title', meta.title),
    replaceMeta('property', 'og:description', meta.description),
    replaceMeta('property', 'og:image', meta.ogImage),
    replaceMeta('property', 'og:image:secure_url', meta.ogImage),
    replaceMeta('property', 'og:image:alt', meta.ogImageAlt),
    replaceMeta('name', 'twitter:url', meta.canonicalUrl),
    replaceMeta('name', 'twitter:title', meta.title),
    replaceMeta('name', 'twitter:description', meta.description),
    replaceMeta('name', 'twitter:image', meta.ogImage),
    replaceMeta('name', 'twitter:image:alt', meta.ogImageAlt),
  ]) {
    html = step(html);
  }

  if (meta.favicon) {
    html = html.replace(
      /(<link\b[^>]*\brel="(?:icon|apple-touch-icon)"[^>]*\bhref=")[^"]*("[^>]*>)/gi,
      `$1${esc(meta.favicon)}$2`
    );
  }
  if (meta.mainHtml) {
    const mainBlock = `<main class="ssr-shell">\n${meta.mainHtml}\n</main>`;
    html = html.replace(/<main[\s\S]*?<\/main>/i, () => mainBlock);
  }
  if (meta.jsonLd !== undefined) {
    const ldTag = `<script type="application/ld+json">${serializeInitialData(meta.jsonLd)}</script>`;
    html = html.replace(/<\/head>/i, () => `    ${ldTag}\n  </head>`);
  }
  if (meta.initialData !== undefined) {
    const scriptTag = `<script id="__INITIAL_DATA__" type="application/json">${serializeInitialData(meta.initialData)}</script>`;
    html = html.replace(/<\/body>/i, () => `${scriptTag}\n  </body>`);
  }
  return html;
}

export function writeRouteHtml(outDir: string, template: string, meta: RouteMeta): void {
  mkdirSync(outDir, { recursive: true });
  writeFileSync(join(outDir, 'index.html'), buildRouteHtml(template, meta), 'utf8');
}
