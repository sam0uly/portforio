import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import type { Plugin } from 'vite';
import { buildBlogPosts } from '../buildBlogPosts.mjs';
import { buildComponents } from '../buildComponents.mjs';
import { buildTwigDocs } from '../buildTwigDocs.mjs';
import { generateSeoFiles } from '../generateSeo.mjs';
import {
  renderBlogIndexHtml,
  renderBlogPostHtml,
  renderTwigDocHtml,
  renderTwigLandingHtml,
} from '../renderStaticHtml.mjs';
import { breadcrumbsJsonLd, SITE_ORIGIN, writeRouteHtml } from './html.ts';

interface ContentPluginConfig<T> {
  readonly name: string;
  readonly virtualId: string;
  readonly contentDir: string;
  readonly dataRoutePrefix: string;
  readonly dataOutDir: string;
  readonly onBuildStart?: () => void;
  readonly loadAll: (dir: string) => Promise<readonly T[]>;
  readonly getKey: (item: T) => string;
  readonly stripForVirtual: (item: T) => unknown;
  readonly serializeData: (item: T) => unknown;
  readonly prerenderHtml?: (distDir: string, template: string, items: readonly T[]) => void;
}

function createContentPlugin<T>(cfg: ContentPluginConfig<T>): Plugin {
  const resolvedVirtualId = `\0${cfg.virtualId}`;
  const dir = resolve(process.cwd(), cfg.contentDir);
  const dataPattern = new RegExp(`^${cfg.dataRoutePrefix}([a-zA-Z0-9_-]+)\\.json(?:\\?.*)?$`);
  let cached: readonly T[] | null = null;

  const getAll = async (): Promise<readonly T[]> => {
    if (!cached) cached = await cfg.loadAll(dir);
    return cached;
  };

  return {
    name: cfg.name,
    buildStart() {
      cached = null;
      cfg.onBuildStart?.();
    },
    configureServer(server) {
      server.middlewares.use(async (req, res, next) => {
        const match = req.url?.match(dataPattern);
        if (!match) {
          next();
          return;
        }
        const key = match[1];
        const item = (await getAll()).find((entry) => cfg.getKey(entry) === key);
        if (!item) {
          res.statusCode = 404;
          res.end('Not found');
          return;
        }
        res.setHeader('Content-Type', 'application/json; charset=utf-8');
        res.end(JSON.stringify(cfg.serializeData(item)));
      });
    },
    resolveId(id) {
      return id === cfg.virtualId ? resolvedVirtualId : null;
    },
    async load(id) {
      if (id !== resolvedVirtualId) return null;
      return `export default ${JSON.stringify((await getAll()).map(cfg.stripForVirtual))};`;
    },
    async closeBundle() {
      const distDir = resolve(process.cwd(), 'dist');
      const dataDir = join(distDir, cfg.dataOutDir);
      mkdirSync(dataDir, { recursive: true });
      const items = await getAll();
      for (const item of items) {
        writeFileSync(join(dataDir, `${cfg.getKey(item)}.json`), JSON.stringify(cfg.serializeData(item)), 'utf8');
      }
      if (!cfg.prerenderHtml) return;
      const indexFile = join(distDir, 'index.html');
      if (!existsSync(indexFile)) return;
      cfg.prerenderHtml(distDir, readFileSync(indexFile, 'utf8'), items);
    },
    handleHotUpdate({ file, server }) {
      if (!file.startsWith(dir) || !file.endsWith('.md')) return undefined;
      cached = null;
      const mod = server.moduleGraph.getModuleById(resolvedVirtualId);
      if (mod) server.moduleGraph.invalidateModule(mod);
      server.ws.send({ type: 'full-reload' });
      return [];
    },
  };
}

export function blogPostsPlugin(): Plugin {
  return createContentPlugin({
    name: 'vite-plugin-blog-posts',
    virtualId: 'virtual:blog-posts',
    contentDir: 'content/blog',
    dataRoutePrefix: '/blog-data/',
    dataOutDir: 'blog-data',
    onBuildStart: () => generateSeoFiles(process.cwd()),
    loadAll: buildBlogPosts,
    getKey: (post) => post.slug,
    stripForVirtual: ({ blocks: _blocks, ...meta }) => ({ ...meta, blocks: [] }),
    serializeData: (post) => post.blocks,
  });
}

export function componentsPlugin(): Plugin {
  return createContentPlugin({
    name: 'vite-plugin-components',
    virtualId: 'virtual:components',
    contentDir: 'content/components',
    dataRoutePrefix: '/component-data/',
    dataOutDir: 'component-data',
    loadAll: buildComponents,
    getKey: (item) => item.slug,
    stripForVirtual: ({ frameworks: _fw, descriptionBlocks: _blocks, ...meta }) => ({
      ...meta,
      descriptionBlocks: [],
      frameworks: [],
    }),
    serializeData: (item) => ({
      description: item.description,
      descriptionBlocks: item.descriptionBlocks,
      frameworks: item.frameworks,
    }),
    prerenderHtml(distDir, template, list) {
      const compOutDir = join(distDir, 'components');
      writeRouteHtml(compOutDir, template, {
        title: 'Components | Alaa El-Samouly (Samouly)',
        description:
          'Interactive UI components crafted by Alaa El-Samouly with copy-paste Tailwind source code for Vue, React, and Elm.',
        canonicalUrl: `${SITE_ORIGIN}/components`,
        ogType: 'website',
        ogImage: `${SITE_ORIGIN}/og-image.jpg`,
        ogImageAlt: 'UI Components by Alaa El-Samouly (Samouly) for Vue, React, and Elm.',
      });
      for (const item of list) {
        writeRouteHtml(join(compOutDir, item.slug), template, {
          title: `${item.title} | Components · Samouly`,
          description: item.summary,
          canonicalUrl: `${SITE_ORIGIN}/components/${item.slug}`,
          ogType: 'article',
          ogImage: `${SITE_ORIGIN}/og-image.jpg`,
          ogImageAlt: `${item.title} component for Vue, React, and Elm by Alaa El-Samouly.`,
        });
      }
    },
  });
}

export function twigDocsPlugin(): Plugin {
  return createContentPlugin({
    name: 'vite-plugin-twig-docs',
    virtualId: 'virtual:twig-docs',
    contentDir: 'content/twig/docs',
    dataRoutePrefix: '/twig-data/',
    dataOutDir: 'twig-data',
    loadAll: buildTwigDocs,
    getKey: (doc) => doc.dataKey,
    stripForVirtual: ({ blocks: _blocks, ...meta }) => ({ ...meta, blocks: [] }),
    serializeData: (doc) => doc.blocks,
    prerenderHtml(distDir, template, docs) {
      const twigOutDir = join(distDir, 'twig');
      writeRouteHtml(twigOutDir, template, {
        title: 'twig | Live Terminal Diff Viewer · Samouly',
        description:
          'A live terminal diff viewer for working trees bigger than your screen. Watches while you edit, pages million-line diffs, and stages line-by-line in a single static Go binary.',
        canonicalUrl: `${SITE_ORIGIN}/twig`,
        ogType: 'website',
        ogImage: `${SITE_ORIGIN}/og/twig.jpg`,
        ogImageAlt: 'twig, a live terminal diff viewer written in Go by Alaa El-Samouly.',
        favicon: '/images/twig-logo.png',
        mainHtml: renderTwigLandingHtml(docs),
        jsonLd: {
          '@context': 'https://schema.org',
          '@graph': [
            {
              '@type': 'SoftwareApplication',
              '@id': `${SITE_ORIGIN}/twig#software`,
              name: 'twig',
              applicationCategory: 'DeveloperApplication',
              operatingSystem: 'Linux, macOS',
              url: `${SITE_ORIGIN}/twig`,
              codeRepository: 'https://github.com/sam0uly/twig',
              description:
                'A live terminal diff viewer for working trees bigger than your screen. Watches while you edit, pages million-line diffs, and stages line-by-line in a single static Go binary.',
              author: { '@id': `${SITE_ORIGIN}/#person` },
            },
            breadcrumbsJsonLd([
              ['Home', `${SITE_ORIGIN}/`],
              ['twig', `${SITE_ORIGIN}/twig`],
            ]),
          ],
        },
      });

      const docsOutDir = join(twigOutDir, 'docs');
      for (const doc of docs) {
        const isIndex = doc.slug === '';
        const targetDir = isIndex ? docsOutDir : join(docsOutDir, doc.slug);
        const docUrl = isIndex ? `${SITE_ORIGIN}/twig/docs` : `${SITE_ORIGIN}/twig/docs/${doc.slug}`;
        const docDesc = doc.description || doc.lead || `${doc.title} — twig documentation.`;
        writeRouteHtml(targetDir, template, {
          title: `${doc.title} | twig docs · Samouly`,
          description: docDesc,
          canonicalUrl: docUrl,
          ogType: 'article',
          ogImage: `${SITE_ORIGIN}/og/twig.jpg`,
          ogImageAlt: `${doc.title} — twig documentation by Alaa El-Samouly.`,
          favicon: '/images/twig-logo.png',
          mainHtml: renderTwigDocHtml(doc, docs),
          initialData: { kind: 'twig', dataKey: doc.dataKey, blocks: doc.blocks },
          jsonLd: {
            '@context': 'https://schema.org',
            '@graph': [
              {
                '@type': 'TechArticle',
                '@id': `${docUrl}#article`,
                headline: doc.title,
                description: docDesc,
                url: docUrl,
                image: `${SITE_ORIGIN}/og/twig.jpg`,
                isPartOf: `${SITE_ORIGIN}/twig`,
                author: { '@id': `${SITE_ORIGIN}/#person` },
              },
              breadcrumbsJsonLd([
                ['Home', `${SITE_ORIGIN}/`],
                ['twig', `${SITE_ORIGIN}/twig`],
                [doc.title, docUrl],
              ]),
            ],
          },
        });
      }
    },
  });
}

export function spaFallbackPlugin(): Plugin {
  return {
    name: 'vite-plugin-spa-404',
    async closeBundle() {
      const distDir = resolve(process.cwd(), 'dist');
      const indexFile = join(distDir, 'index.html');
      if (!existsSync(indexFile)) return;

      copyFileSync(indexFile, join(distDir, '404.html'));
      const template = readFileSync(indexFile, 'utf8');
      const posts = await buildBlogPosts(resolve(process.cwd(), 'content/blog'));

      const blogDirOut = join(distDir, 'blog');
      writeRouteHtml(blogDirOut, template, {
        title: 'Writing | Alaa El-Samouly (Samouly)',
        description:
          'Technical writing by Alaa El-Samouly (Samouly) on Go, Linux distributions, NixOS, terminal tooling, and software engineering.',
        canonicalUrl: `${SITE_ORIGIN}/blog`,
        ogType: 'website',
        ogImage: `${SITE_ORIGIN}/og/blog.jpg`,
        ogImageAlt: 'Writing by Alaa El-Samouly (Samouly) on Go, Linux, NixOS, and software engineering.',
        mainHtml: renderBlogIndexHtml(posts),
        jsonLd: {
          '@context': 'https://schema.org',
          '@graph': [
            {
              '@type': 'CollectionPage',
              '@id': `${SITE_ORIGIN}/blog#webpage`,
              url: `${SITE_ORIGIN}/blog`,
              name: 'Writing | Alaa El-Samouly (Samouly)',
              description:
                'Technical writing by Alaa El-Samouly (Samouly) on Go, Linux distributions, NixOS, terminal tooling, and software engineering.',
              isPartOf: { '@id': `${SITE_ORIGIN}/#website` },
              author: { '@id': `${SITE_ORIGIN}/#person` },
            },
            breadcrumbsJsonLd([
              ['Home', `${SITE_ORIGIN}/`],
              ['Writing', `${SITE_ORIGIN}/blog`],
            ]),
          ],
        },
      });

      for (const post of posts) {
        const postUrl = `${SITE_ORIGIN}/blog/${post.slug}`;
        const postDesc = post.summary || `Technical article "${post.title}" by Alaa El-Samouly (Samouly).`;
        writeRouteHtml(join(blogDirOut, post.slug), template, {
          title: `${post.title} | Samouly`,
          description: postDesc,
          canonicalUrl: postUrl,
          ogType: 'article',
          ogImage: `${SITE_ORIGIN}/og/blog-${post.slug}.jpg`,
          ogImageAlt: `${post.title} by Alaa El-Samouly (Samouly).`,
          mainHtml: renderBlogPostHtml(post),
          initialData: { kind: 'blog', slug: post.slug, blocks: post.blocks },
          jsonLd: {
            '@context': 'https://schema.org',
            '@graph': [
              {
                '@type': 'BlogPosting',
                '@id': `${postUrl}#article`,
                headline: post.title,
                description: postDesc,
                datePublished: post.dateIso || undefined,
                url: postUrl,
                image: `${SITE_ORIGIN}/og/blog-${post.slug}.jpg`,
                mainEntityOfPage: { '@type': 'WebPage', '@id': postUrl },
                author: { '@id': `${SITE_ORIGIN}/#person` },
                publisher: { '@id': `${SITE_ORIGIN}/#person` },
              },
              breadcrumbsJsonLd([
                ['Home', `${SITE_ORIGIN}/`],
                ['Writing', `${SITE_ORIGIN}/blog`],
                [post.title, postUrl],
              ]),
            ],
          },
        });
      }
    },
  };
}
