import './styles.css';
import blogPosts from 'virtual:blog-posts';
import components from 'virtual:components';
import twigDocs from 'virtual:twig-docs';
import { Elm } from './elm/Main.elm';
import type { HeadingId, SeoMeta, ThemeName } from './types/elm';
import { registerGrainientElement } from './web/grainient';
import { createScrollController, type ScrollController } from './web/scroll';
import { initControlsPill } from './web/controlsPill';
import { initHomeCraft } from './web/homeCraft';
import { initWorkPill } from './web/workPill';

registerGrainientElement();

const locale =
  (Array.isArray(navigator.languages) && navigator.languages[0]) || navigator.language || 'en-US';
const reducedMotionQuery = window.matchMedia('(prefers-reduced-motion: reduce)');
initWorkPill(reducedMotionQuery);
initControlsPill(reducedMotionQuery);

let hydratedBlogPosts = blogPosts;
let hydratedTwigDocs = twigDocs;

const initialDataEl = document.getElementById('__INITIAL_DATA__');
if (initialDataEl?.textContent) {
  try {
    const parsed: unknown = JSON.parse(initialDataEl.textContent);
    if (parsed && typeof parsed === 'object') {
      const data = parsed as {
        kind?: unknown;
        slug?: unknown;
        dataKey?: unknown;
        blocks?: unknown;
      };
      if (data.kind === 'blog' && typeof data.slug === 'string' && Array.isArray(data.blocks)) {
        const blocks = data.blocks;
        hydratedBlogPosts = blogPosts.map((post) =>
          post.slug === data.slug ? { ...post, blocks } : post
        );
      } else if (
        data.kind === 'twig' &&
        typeof data.dataKey === 'string' &&
        Array.isArray(data.blocks)
      ) {
        const blocks = data.blocks;
        hydratedTwigDocs = twigDocs.map((doc) =>
          doc.dataKey === data.dataKey ? { ...doc, blocks } : doc
        );
      }
    }
  } catch {
    // Ignore malformed initial data
  }
}

const app = Elm.Main.init({
  flags: {
    currentYear: new Intl.DateTimeFormat(locale, { year: 'numeric', timeZone: 'UTC' }).format(new Date()),
    diveDepthMeters: new Intl.NumberFormat(locale, { maximumFractionDigits: 0 }).format(35),
    prefersReducedMotion: reducedMotionQuery.matches,
    blogPosts: hydratedBlogPosts,
    components,
    twigDocs: hydratedTwigDocs,
  },
});

initHomeCraft(reducedMotionQuery, app.ports);

const setMeta = (selector: string, value: string): void => {
  document.querySelector(selector)?.setAttribute('content', value);
};

app.ports?.syncMeta?.subscribe((meta: SeoMeta) => {
  document.querySelector('link[rel="canonical"]')?.setAttribute('href', meta.canonical);
  setMeta('meta[name="description"]', meta.description);
  setMeta('meta[property="og:type"]', meta.ogType);
  setMeta('meta[property="og:url"]', meta.canonical);
  setMeta('meta[property="og:title"]', meta.title);
  setMeta('meta[property="og:description"]', meta.description);
  setMeta('meta[property="og:image"]', meta.ogImage);
  setMeta('meta[property="og:image:secure_url"]', meta.ogImage);
  setMeta('meta[property="og:image:alt"]', meta.ogImageAlt);
  setMeta('meta[name="twitter:url"]', meta.canonical);
  setMeta('meta[name="twitter:title"]', meta.title);
  setMeta('meta[name="twitter:description"]', meta.description);
  setMeta('meta[name="twitter:image"]', meta.ogImage);
  setMeta('meta[name="twitter:image:alt"]', meta.ogImageAlt);
  const isCustomFavicon = Boolean(meta.favicon && meta.favicon !== '/favicon.ico');
  document.querySelectorAll('link[rel="icon"]').forEach((el) => {
    const link = el as HTMLLinkElement;
    if (isCustomFavicon) {
      link.href = meta.favicon;
    } else if (link.getAttribute('sizes') === 'any') {
      link.href = '/favicon.ico';
    } else {
      link.href = '/images/sam0-avatar.png';
    }
  });
  const appleIcon = document.querySelector('link[rel="apple-touch-icon"]') as HTMLLinkElement | null;
  if (appleIcon) {
    appleIcon.href = isCustomFavicon ? meta.favicon : '/images/sam0-avatar.png';
  }
});

app.ports?.setTheme?.subscribe((themeName: ThemeName) => {
  const isLight = themeName === 'light';
  const root = document.documentElement;
  root.classList.toggle('light', isLight);
  root.classList.toggle('dark', !isLight);
  root.style.colorScheme = isLight ? 'light' : 'dark';
  setMeta('meta[name="theme-color"]', isLight ? '#f5f4f0' : '#050505');
});

app.ports?.copyToClipboard?.subscribe(async (value: string) => {
  try {
    await navigator.clipboard.writeText(value);
    app.ports?.clipboardResult?.send(true);
  } catch {
    app.ports?.clipboardResult?.send(false);
  }
});

reducedMotionQuery.addEventListener('change', (e: MediaQueryListEvent) => {
  app.ports?.reducedMotionChanged?.send(e.matches);
});

let scrollCtrl: ScrollController | null = null;
const ensureScroll = (): ScrollController | null => {
  if (!scrollCtrl) {
    scrollCtrl = createScrollController(app.ports, reducedMotionQuery);
  }
  return scrollCtrl;
};

const initScrollWhenReady = (attemptsLeft: number): void => {
  if (ensureScroll() || attemptsLeft <= 0) return;
  requestAnimationFrame(() => initScrollWhenReady(attemptsLeft - 1));
};
requestAnimationFrame(() => initScrollWhenReady(10));

app.ports?.resetScroll?.subscribe(() => ensureScroll()?.reset());
app.ports?.scrollToHeading?.subscribe((id: HeadingId) => ensureScroll()?.scrollTo(id));
