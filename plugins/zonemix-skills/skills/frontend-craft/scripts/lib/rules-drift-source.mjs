// The drift checks that need the project around the design system: the examples in the rules files, run through the gates,
// and the looks and formats the project repeats with no rule written for them.
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { attr, openingOf, tagName, walk } from './source-lint-ast.mjs';
import { LoadError, projectResolver } from './tailwind.mjs';
import { reach, siteTokens, switchesIn } from './ui-lint-classes.mjs';
import { classSites, svelteCompiler } from './ui-lint-markup.mjs';
import { sourceFiles } from './ui-lint-sources.mjs';

const SCRIPTS = fileURLToPath(new URL('..', import.meta.url));
const EXAMPLE = new Set(['tsx', 'jsx', 'ts', 'js', 'svelte', 'html', 'css']);

const LONG_NAMES = { typescript: 'tsx', javascript: 'jsx' };

// A fence marked bad shows what not to write, so no gate judges it.
const shown = (rules) => rules.fences.map((f) => ({ ...f, lang: LONG_NAMES[f.lang] ?? f.lang })).filter((f) => EXAMPLE.has(f.lang) && !/\bbad\b/.test(f.info));

function gate(script, args) {
  const r = spawnSync(process.execPath, [join(SCRIPTS, script), ...args, '--json'], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  if (r.status !== 0 && r.status !== 1) throw new LoadError(`the examples in the rules files went unchecked, since ${script} could not run: ${r.stderr.trim()}`);
  return JSON.parse(r.stdout || '[]');
}

const styled = ({ fence }) => fence.lang === 'css' || /\bclass(Name)?\b/.test(fence.code.join('\n'));
const scripted = ({ fence }) => /^[jt]sx?$/.test(fence.lang) || (fence.lang === 'svelte' && fence.code.join('\n').includes('<script'));
const hasTailwind = (project) => { try { projectResolver(project).find('tailwindcss'); return true; } catch { return false; } };

// Writes each example to a scratch file with its code on the lines it has in the rules file, and runs the gates over them.
export function brokenExamples(project, src, primitives, { components, patterns, decisions }) {
  const settled = decisions.filter((d) => d.rules.front.get('status')?.value === 'accepted');
  const examples = [...components, ...patterns, ...settled].filter((c) => c.rules).flatMap((c) => shown(c.rules).map((fence) => ({ file: c.rules.file, fence })));
  if (!examples.length) return [];
  const root = realpathSync(project);
  const work = realpathSync(mkdtempSync(join(tmpdir(), 'frontend-craft-examples-')));
  try {
    const dir = relative(root, work);
    const byFile = new Map(examples.map(({ file, fence }, i) => {
      const name = `example-${i}.${fence.lang}`;
      writeFileSync(join(work, name), `${'\n'.repeat(fence.line)}${fence.code.join('\n')}\n`);
      return [join(dir, name), file];
    }));
    const found = examples.some(scripted) ? gate('source-lint.mjs', [root, '--src', dir, '--primitives', primitives]) : [];
    if (examples.some(styled) && hasTailwind(root)) found.push(...gate('ui-lint.mjs', [root, ...src.flatMap((s) => ['--src', s]), '--src', dir]));
    return found.filter((f) => byFile.has(f.file)).map((f) => ({ rule: 'system.example-passes', file: byFile.get(f.file), line: f.line, found: `the example breaks ${f.rule}: ${f.found}` }));
  } finally { rmSync(work, { recursive: true, force: true }); }
}

const LOOK = 4;
const FORMATS = /\.(toLocale(?:Date|Time)?String)\s*\(|\b(Intl\.\w+Format)\b/g;
const TOKEN_PROPS = new Set(['direction', 'align', 'justify', 'wrap', 'grow', 'gap', 'padding', 'paddingX', 'paddingY', 'surface', 'radius', 'border', 'width']);

const fixedClasses = (site) => (switchesIn(site.ir).length || reach(site.ir).opaque ? [] : [...siteTokens(site)].sort());

function classLooks(file, text, parsers) {
  return classSites(file, text, parsers).flatMap((site) => {
    const classes = fixedClasses(site);
    return classes.length >= LOOK ? [{ sign: classes.join(' '), line: site.tree?.lineOf(classes[0]) ?? 1 }] : [];
  });
}

function boxLooks(file, text, parsers) {
  if (!/\.[jt]sx$/.test(file) || !text.includes('<Box')) return [];
  const ts = parsers.ts();
  const sf = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  const out = [];
  walk(ts, sf, (node) => {
    const opening = openingOf(ts, node);
    if (!opening || tagName(sf, opening) !== 'Box') return;
    const props = [...TOKEN_PROPS].flatMap((p) => { const v = attr(ts, sf, opening, p); return v === undefined ? [] : [v ? `${p}=${v}` : p]; });
    if (props.length >= LOOK) out.push({ sign: `Box ${props.sort().join(' ')}`, line: sf.getLineAndCharacterOfPosition(opening.getStart(sf)).line + 1 });
  });
  return out;
}

const formats = (text) => [...text.matchAll(FORMATS)].map((m) => ({ sign: m[1] ?? m[2], line: text.slice(0, m.index).split('\n').length }));

function parsersOf(project) {
  const resolver = projectResolver(project);
  let ts;
  let svelte;
  return { ts: () => (ts ??= resolver.load('typescript')), svelte: () => (svelte ??= svelteCompiler(resolver)) };
}

const spans = (rules) => (rules.sections.get('COVERS')?.bullets ?? []).flatMap((b) => [...b.text.matchAll(/`([^`]+)`/g)].map((m) => m[1]));
const signKey = (sign) => sign.split(/\s+/).sort().join(' ');

// Each look or format that `repeat` or more files outside the components share, and that no pattern's COVERS lists.
export function unwrittenPatterns(project, src, primitives, { patterns }, repeat) {
  const covered = new Set(patterns.flatMap((p) => spans(p.rules)).map(signKey));
  const parsers = parsersOf(project);
  const uses = new Map();
  for (const { file, text } of sourceFiles(project, src)) {
    if (file.startsWith(`${primitives}/`) || /\.(test|spec|stories)\.|\.css$/.test(file)) continue;
    for (const { sign, line } of [...classLooks(file, text, parsers), ...boxLooks(file, text, parsers), ...formats(text)]) {
      if (!uses.has(sign)) uses.set(sign, new Map());
      if (!uses.get(sign).has(file)) uses.get(sign).set(file, line);
    }
  }
  return [...uses].filter(([sign, files]) => files.size >= repeat && !covered.has(signKey(sign))).map(([sign, files]) => {
    const [[file, line], ...rest] = files;
    return { rule: 'system.pattern-written', file, line, found: `\`${sign}\` repeats in ${files.size} files, also ${rest.map(([f, n]) => `${f}:${n}`).join(' and ')}, and no pattern covers it` };
  });
}
