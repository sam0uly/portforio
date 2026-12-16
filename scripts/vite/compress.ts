import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { extname, join, resolve } from 'node:path';
import { brotliCompressSync, constants as zlibConstants, gzipSync } from 'node:zlib';
import type { Plugin } from 'vite';

const COMPRESSIBLE_EXTS = new Set(['.html', '.css', '.js', '.mjs', '.json', '.svg', '.xml', '.txt']);

export function staticCompressionPlugin(): Plugin {
  return {
    name: 'vite-plugin-static-compression',
    closeBundle() {
      const distDir = resolve(process.cwd(), 'dist');
      if (!existsSync(distDir)) return;

      let brCount = 0;
      let gzCount = 0;
      let rawBytes = 0;
      let brBytes = 0;

      const walk = (dir: string): void => {
        for (const entry of readdirSync(dir)) {
          const fullPath = join(dir, entry);
          if (statSync(fullPath).isDirectory()) {
            walk(fullPath);
            continue;
          }
          if (!COMPRESSIBLE_EXTS.has(extname(fullPath))) continue;
          const raw = readFileSync(fullPath);
          if (raw.length < 128) continue;

          rawBytes += raw.length;
          const br = brotliCompressSync(raw, {
            params: {
              [zlibConstants.BROTLI_PARAM_QUALITY]: 11,
              [zlibConstants.BROTLI_PARAM_MODE]: zlibConstants.BROTLI_MODE_TEXT,
              [zlibConstants.BROTLI_PARAM_SIZE_HINT]: raw.length,
            },
          });
          if (br.length < raw.length) {
            writeFileSync(`${fullPath}.br`, br);
            brCount++;
            brBytes += br.length;
          } else {
            brBytes += raw.length;
          }

          const gz = gzipSync(raw, { level: 9 });
          if (gz.length < raw.length) {
            writeFileSync(`${fullPath}.gz`, gz);
            gzCount++;
          }
        }
      };

      walk(distDir);
      console.log(`Precompressed ${brCount} .br & ${gzCount} .gz files (${rawBytes} -> ${brBytes} bytes Brotli)`);
    },
  };
}
