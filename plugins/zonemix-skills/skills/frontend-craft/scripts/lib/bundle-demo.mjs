// Builds the primitives demo with the vite from UI_GATES_TW4's node_modules, downloading nothing.
import { cpSync, existsSync, mkdirSync, rmSync, symlinkSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { LoadError, projectResolver } from './tailwind.mjs';

const SKILL = fileURLToPath(new URL('../..', import.meta.url));

export function gatesInstall() {
  const dir = process.env.UI_GATES_TW4;
  if (!dir || !existsSync(join(dir, 'node_modules'))) {
    throw new LoadError('UI_GATES_TW4 must name a project dir with node_modules that holds react 19, @types/react, typescript and vite, such as UI_GATES_TW4=<a Tailwind 4 project>');
  }
  return dir;
}

// Copies the primitives and the demo into `<outDir>/src`, laid out as in the skill, with node_modules linked. Returns that dir.
export function stageDemo(outDir) {
  const src = join(outDir, 'src');
  rmSync(src, { recursive: true, force: true });
  mkdirSync(src, { recursive: true });
  cpSync(join(SKILL, 'primitives'), join(src, 'primitives'), { recursive: true });
  cpSync(join(SKILL, 'fixtures', 'primitives'), join(src, 'fixtures', 'primitives'), { recursive: true });
  cpSync(join(SKILL, 'scaffold', 'src', 'design-system', 'styles.css'), join(src, 'fixtures', 'primitives', 'styles.css'));
  symlinkSync(join(gatesInstall(), 'node_modules'), join(src, 'node_modules'));
  return src;
}

// Builds the demo into `<outDir>/dist` and returns the built index.html's path.
export async function bundleDemo(outDir) {
  const src = stageDemo(outDir);
  const vite = projectResolver(gatesInstall()).find('vite');
  const { build } = await import(pathToFileURL(vite.req.resolve('vite')).href);
  const dist = join(outDir, 'dist');
  await build({
    configFile: false,
    root: join(src, 'fixtures', 'primitives'),
    base: './',
    logLevel: 'warn',
    esbuild: { jsx: 'automatic' },
    build: { outDir: dist, emptyOutDir: true },
  });
  return join(dist, 'index.html');
}
