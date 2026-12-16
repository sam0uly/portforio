import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, unlinkSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import type { Plugin } from 'vite';

export function elmPlugin(): Plugin {
  let isProduction = false;

  function compileElm(entryPath: string): string {
    const tempDir = mkdtempSync(join(tmpdir(), 'elm-vite-'));
    const outputFile = join(tempDir, 'elm.js');
    const args = ['make', entryPath, `--output=${outputFile}`];
    if (isProduction) args.push('--optimize');

    try {
      execFileSync('elm', args, { cwd: process.cwd(), stdio: ['ignore', 'pipe', 'pipe'], encoding: 'utf8' });
      let compiled = readFileSync(outputFile, 'utf8').replace(/\}\(this\)\);\s*$/, '}(elmScope));');
      if (isProduction) {
        compiled = compiled.replace(/(?<!function )\b([FA][2-9])\(/g, '/*#__PURE__*/$1(');
      }
      return `const elmScope = {};\n${compiled}\nexport const Elm = elmScope.Elm;\nexport default elmScope.Elm;\n`;
    } finally {
      try {
        unlinkSync(outputFile);
      } catch {
        // Ignore temp file cleanup errors
      }
    }
  }

  return {
    name: 'vite-plugin-elm-custom',
    configResolved(config) {
      isProduction = config.command === 'build';
    },
    resolveId(id) {
      return id.endsWith('.elm') ? resolve(process.cwd(), id.replace(/^\//, '')) : null;
    },
    load(id) {
      return id.endsWith('.elm') ? compileElm(id) : null;
    },
    handleHotUpdate({ file, server }) {
      if (!file.endsWith('.elm')) return undefined;
      const mainModule = server.moduleGraph.getModuleById(resolve(process.cwd(), 'src/elm/Main.elm'));
      if (mainModule) server.moduleGraph.invalidateModule(mainModule);
      server.ws.send({ type: 'full-reload' });
      return [];
    },
  };
}
