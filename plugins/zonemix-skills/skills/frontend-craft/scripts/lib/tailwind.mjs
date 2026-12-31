// Loads the target project's own Tailwind and postcss and compiles a candidate list with them.
import { existsSync, readFileSync, realpathSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';

export class LoadError extends Error {}

function tryResolve(req, spec) {
  try { return req.resolve(spec); } catch { return null; }
}

function packageDir(req, name) {
  const pkg = tryResolve(req, `${name}/package.json`);
  if (pkg) return dirname(pkg);
  let dir = tryResolve(req, name);
  while (dir && dirname(dir) !== dir) {
    dir = dirname(dir);
    const file = join(dir, 'package.json');
    if (existsSync(file) && JSON.parse(readFileSync(file, 'utf8')).name === name) return dir;
  }
  return null;
}

function directDependencies(projectDir) {
  const pkg = JSON.parse(readFileSync(join(projectDir, 'package.json'), 'utf8'));
  return Object.keys({ ...pkg.dependencies, ...pkg.devDependencies });
}

// A require rooted at the project, then at the real path of each direct dependency, which is
// where a pnpm project's own toolchain finds packages it does not list.
function requirers(projectDir) {
  const root = createRequire(join(projectDir, 'package.json'));
  const deps = directDependencies(projectDir)
    .map((name) => packageDir(root, name))
    .filter(Boolean)
    .map((dir) => createRequire(join(realpathSync(dir), 'package.json')));
  return [root, ...deps];
}

export function projectResolver(projectDir) {
  if (!existsSync(join(projectDir, 'package.json'))) throw new LoadError(`${projectDir} has no package.json`);
  const reqs = requirers(projectDir);
  const find = (name) => {
    for (const req of reqs) {
      const dir = packageDir(req, name);
      if (dir) return { dir: realpathSync(dir), req: createRequire(join(realpathSync(dir), 'package.json')) };
    }
    throw new LoadError(`cannot find ${name} in ${projectDir} or its direct dependencies; install the project's packages there`);
  };
  return { find, load: (name) => find(name).req(name) };
}

const readJson = (file) => JSON.parse(readFileSync(file, 'utf8'));

export function tailwindMajor(resolver) {
  const { dir } = resolver.find('tailwindcss');
  return Number(readJson(join(dir, 'package.json')).version.split('.')[0]);
}

const CONFIG_NAMES = ['tailwind.config.js', 'tailwind.config.cjs', 'tailwind.config.mjs', 'tailwind.config.ts'];

function v3Palette(colors) {
  const out = [];
  const walk = (obj) => {
    for (const key of Object.keys(obj)) {
      const desc = Object.getOwnPropertyDescriptor(obj, key);
      if (desc.get) continue;
      if (typeof desc.value === 'string') out.push(desc.value);
      else if (desc.value && typeof desc.value === 'object') walk(desc.value);
    }
  };
  walk(colors);
  return out;
}

async function compilerV3(projectDir, resolver) {
  const tw = resolver.find('tailwindcss');
  const postcss = resolver.load('postcss');
  const configFile = CONFIG_NAMES.map((n) => join(projectDir, n)).find(existsSync);
  if (!configFile) throw new LoadError(`Tailwind 3 project ${projectDir} has no ${CONFIG_NAMES.join(' or ')}`);
  const config = tw.req('tailwindcss/loadConfig')(configFile);
  const plugin = tw.req('tailwindcss');
  const build = async (candidates) => {
    const content = [{ raw: candidates.join('\n'), extension: 'html' }];
    const out = await postcss([plugin({ ...config, content })]).process('@tailwind components; @tailwind utilities;', { from: undefined });
    return out.css;
  };
  const theme = v3Palette(tw.req('tailwindcss/resolveConfig')(config).theme.colors ?? {});
  return { major: 3, postcss, build, palette: { kind: 'literal', defaults: v3Palette(tw.req('tailwindcss/colors')), theme } };
}

function v4DefaultColours(postcss, twDir) {
  const names = new Set();
  postcss.parse(readFileSync(join(twDir, 'theme.css'), 'utf8')).walkDecls(/^--color-/, (d) => { names.add(d.prop); });
  return names;
}

async function compilerV4(resolver, entry) {
  const tw = resolver.find('tailwindcss');
  const postcss = resolver.load('postcss');
  const node = await import(pathToFileURL(resolver.find('@tailwindcss/node').req.resolve('@tailwindcss/node')).href);
  const compiler = await node.compile(readFileSync(entry, 'utf8'), { base: dirname(entry), onDependency: () => {} });
  const passthrough = compiler.build([]);
  const build = async (candidates) => compiler.build(candidates);
  return { major: 4, postcss, build, passthrough, palette: { kind: 'theme', names: v4DefaultColours(postcss, tw.dir) } };
}

// Compiles with the project's Tailwind. `findEntry(postcss)` returns the v4 CSS entry file.
export async function loadCompiler(projectDir, findEntry) {
  const resolver = projectResolver(projectDir);
  const major = tailwindMajor(resolver);
  if (major === 3) return compilerV3(projectDir, resolver);
  if (major === 4) {
    const entry = findEntry(resolver.load('postcss'));
    if (!entry) throw new LoadError(`Tailwind 4 project ${projectDir} has no CSS file under its src dirs that imports tailwindcss`);
    return compilerV4(resolver, entry);
  }
  throw new LoadError(`tailwindcss ${major} in ${projectDir} is not supported; ui-lint reads Tailwind 3 and 4`);
}
