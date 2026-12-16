import tailwindcss from '@tailwindcss/vite';
import { defineConfig } from 'vite';
import { staticCompressionPlugin } from './scripts/vite/compress.ts';
import { blogPostsPlugin, componentsPlugin, spaFallbackPlugin, twigDocsPlugin } from './scripts/vite/content.ts';
import { elmPlugin } from './scripts/vite/elm.ts';

export default defineConfig({
  server: {
    proxy: {
      '/api': 'http://127.0.0.1:8080',
    },
  },
  build: {
    target: 'es2022',
    modulePreload: { polyfill: false },
  },
  plugins: [
    tailwindcss(),
    elmPlugin(),
    blogPostsPlugin(),
    componentsPlugin(),
    twigDocsPlugin(),
    spaFallbackPlugin(),
    staticCompressionPlugin(),
  ],
});
