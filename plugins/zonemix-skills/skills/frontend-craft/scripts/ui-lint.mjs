#!/usr/bin/env node
// Lints a project's Tailwind classes, compiled by the project's own Tailwind, its own CSS, and the classes its conditions switch,
// read with its own svelte and typescript, against the ui-lint rules in rules.jsonl.
import { resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { reportFindings } from './lib/baseline.mjs';
import { rulesFor } from './lib/registry.mjs';
import { LoadError, loadCompiler, projectResolver } from './lib/tailwind.mjs';
import { siteTokens, switchedGroups } from './lib/ui-lint-classes.mjs';
import { themes } from './lib/tokens.mjs';
import { classSites, svelteCompiler } from './lib/ui-lint-markup.mjs';
import { pairHits } from './lib/ui-lint-pairs.mjs';
import { RULE_IDS, clipsToNothing, gradientIn, isSpacingProp, literalsIn, offScale, paletteMatcher, rootSizeIn, stateCue, tokenMatcher } from './lib/ui-lint-rules.mjs';
import { candidates, isArbitrary, projectCss, selectorClasses, sourceFiles } from './lib/ui-lint-sources.mjs';

const USAGE = 'usage: ui-lint.mjs <project-dir> [--src <dir>]... [--baseline <file>] [--write-baseline] [--json]';

class UsageError extends Error {}

function cli(argv) {
  let parsed;
  try {
    parsed = parseArgs({ args: argv, allowPositionals: true, options: {
      src: { type: 'string', multiple: true }, baseline: { type: 'string' }, 'write-baseline': { type: 'boolean' }, json: { type: 'boolean' },
    } });
  } catch (e) { throw new UsageError(`${e.message}\n${USAGE}`); }
  const { positionals, values } = parsed;
  if (positionals.length !== 1) throw new UsageError(USAGE);
  if (values['write-baseline'] && !values.baseline) throw new UsageError(`--write-baseline needs --baseline <file>\n${USAGE}`);
  return { project: resolve(positionals[0]), src: values.src ?? ['src'], baseline: values.baseline && resolve(values.baseline), write: values['write-baseline'], json: values.json };
}

function registryFixes() {
  const rows = rulesFor('ui-lint');
  const missing = RULE_IDS.filter((id) => !rows.has(id));
  const unknown = [...rows.keys()].filter((id) => !RULE_IDS.includes(id));
  if (missing.length) throw new LoadError(`ui-lint checks ${missing.join(', ')}, which rules.jsonl does not give to ui-lint; add the row or drop the check`);
  if (unknown.length) throw new LoadError(`rules.jsonl gives ${unknown.join(', ')} to ui-lint, which ui-lint does not check; write the check or move the row`);
  return new Map([...rows].map(([id, row]) => [id, row.fix]));
}

function parseBlock(postcss, block) {
  try { return postcss.parse(block.css, { from: block.file }); } catch (e) {
    throw new LoadError(`${block.file}:${(e.line ?? 0) + block.lineOffset}: cannot parse CSS: ${e.reason ?? e.message}`);
  }
}

const importsTailwind = (root) => root.nodes.some((n) => n.type === 'atrule' && n.name === 'import' && /^["']tailwindcss["'/]/.test(n.params));

const ruleOf = (node) => { let n = node.parent; while (n && n.type !== 'rule') n = n.parent; return n; };
const within = (node, name) => { for (let n = node.parent; n; n = n.parent) if (n.type === 'atrule' && n.name === name) return n; return null; };

function themeEnv(root) {
  const env = new Map();
  root.walkAtRules('layer', (layer) => { if (layer.params === 'theme') layer.walkDecls(/^--/, (d) => { env.set(d.prop, d.value); }); });
  return env;
}

function utilityScope(root, major) {
  if (major === 3) return [root];
  const scopes = [];
  root.walkAtRules('layer', (l) => { if (l.params === 'utilities' && l.nodes) scopes.push(l); });
  return scopes;
}

function keyframesIn(root) {
  const frames = new Map();
  root.walkAtRules(/keyframes$/, (at) => {
    const props = frames.get(at.params) ?? new Set();
    at.walkDecls((d) => { props.add(d.prop); });
    frames.set(at.params, props);
  });
  return frames;
}

// Generated declarations grouped by the candidate whose class selector produced them, and the keyframes animations run.
function declsByCandidate(compiler, css, cands) {
  const root = compiler.postcss.parse(css);
  const passthrough = new Set();
  if (compiler.passthrough) compiler.postcss.parse(compiler.passthrough).walkRules((r) => { passthrough.add(r.selector); });
  const env = themeEnv(root);
  const out = new Map();
  for (const scope of utilityScope(root, compiler.major)) {
    scope.walkDecls((decl) => {
      const rule = ruleOf(decl);
      if (!rule || passthrough.has(rule.selector)) return;
      const cand = selectorClasses(rule.selector).filter((c) => cands.has(c)).sort((a, b) => b.length - a.length)[0];
      if (!cand) return;
      const local = new Map(env);
      rule.each((d) => { if (d.type === 'decl' && d.prop.startsWith('--')) local.set(d.prop, d.value); });
      if (!out.has(cand)) out.set(cand, []);
      out.get(cand).push({ prop: decl.prop, value: decl.value, env: local });
    });
  }
  return { decls: out, env, keyframes: keyframesIn(root) };
}

function projectParsers(project) {
  const resolver = projectResolver(project);
  let ts;
  let svelte;
  return { ts: () => (ts ??= resolver.load('typescript')), svelte: () => (svelte ??= svelteCompiler(resolver)) };
}

const NO_OP_CLASS = /^(group|peer)(\/[\w-]+)?$/;

// What a class shows when a condition switches it. A class with no CSS ui-lint can see is 'unknown', so the check stays quiet.
function classCue(cls, decls, keyframes) {
  const list = decls.get(cls);
  if (!list) return NO_OP_CLASS.test(cls) ? 'neutral' : 'unknown';
  const cues = new Set(list.map((d) => stateCue(d, keyframes)));
  return cues.has('shape') ? 'shape' : cues.has('colour') ? 'colour' : 'neutral';
}

function colourOnlyHit(group, decls, keyframes) {
  const cues = [...group.on, ...group.off].map((c) => classCue(c, decls, keyframes));
  if (!cues.includes('colour') || cues.some((c) => c === 'shape' || c === 'unknown')) return null;
  const side = (classes) => classes.join(' ') || 'nothing';
  return { rule: 'colour.not-alone', found: `${group.cond.raw} switches only colour: ${side(group.on)} when true, ${side(group.off)} when false` };
}

// Classes the project's own CSS gives a text colour or background, directly or through @apply, which the pair check cannot read.
function paintedByCss(blocks) {
  const out = new Set();
  for (const b of blocks) {
    b.root.walkRules((rule) => {
      if (rule.some((n) => (n.type === 'decl' && /^(color|background(-color)?)$/.test(n.prop)) || (n.type === 'atrule' && n.name === 'apply'))) {
        selectorClasses(rule.selector).forEach((c) => out.add(c));
      }
    });
  }
  return out;
}

const firstOf = (items, fn) => { for (const it of items) { const r = fn(it); if (r) return r; } return null; };

function colourChecks(palette, blocks, env) {
  const defined = new Set();
  const values = new Set(env.values());
  for (const b of blocks) b.root.walkDecls(/^--/, (d) => { defined.add(d.prop); values.add(d.value); });
  return { palette: paletteMatcher(palette, defined), isToken: tokenMatcher(palette, values) };
}

function candidateHits(cand, decls, { palette, isToken }) {
  const hits = [];
  const spacing = decls.some((d) => clipsToNothing(d.prop, d.value)) ? [] : decls.filter((d) => isSpacingProp(d.prop));
  if (spacing.length && isArbitrary(cand)) hits.push({ rule: 'spacing.arbitrary', found: `${cand} sets ${spacing[0].prop}: ${spacing[0].value}` });
  else {
    const off = firstOf(spacing, (d) => offScale(d.prop, d.value, d.env));
    if (off) hits.push({ rule: 'spacing.scale', found: `${cand} sets ${off}` });
  }
  const ctx = { utility: true, isToken };
  const paletteHit = firstOf(decls, (d) => { const c = palette(d.prop, d.value); return c && `${cand} sets ${d.prop} from the default palette: ${c}`; });
  const literal = firstOf(decls, (d) => { const c = literalsIn(d.prop, d.value, ctx)[0]; return c && `${cand} sets ${d.prop}: ${c.text}`; });
  if (paletteHit) hits.push({ rule: 'colour.default-palette', found: paletteHit });
  else if (literal) hits.push({ rule: 'colour.literal', found: literal });
  const gradient = decls.find((d) => gradientIn(d.prop, d.value));
  if (gradient) hits.push({ rule: 'less.gradient', found: `${cand} sets ${gradient.prop}: ${gradient.value}` });
  return hits;
}

function cssHits(decl, env, { isToken }) {
  const where = ruleOf(decl)?.selector.replace(/\s+/g, ' ') ?? `@${decl.parent?.name ?? 'root'}`;
  const hits = [];
  const off = offScale(decl.prop, decl.value, env);
  if (off) hits.push({ rule: 'spacing.scale', found: `${off} in ${where}` });
  const literal = literalsIn(decl.prop, decl.value, { utility: false, isToken })[0];
  if (literal) hits.push({ rule: 'colour.literal', found: `${decl.prop}: ${literal.text} in ${where}` });
  if (gradientIn(decl.prop, decl.value)) hits.push({ rule: 'less.gradient', found: `${decl.prop}: ${decl.value} in ${where}` });
  if (rootSizeIn(ruleOf(decl)?.selectors ?? [], decl.prop, decl.value)) hits.push({ rule: 'type.root-size', found: `${decl.prop}: ${decl.value} in ${where}` });
  return hits;
}

function writesCss(root) {
  let found = false;
  root.walk((n) => { found ||= n.type === 'rule' || n.type === 'decl'; });
  return found;
}

async function lint(opts) {
  const fixes = registryFixes();
  const files = sourceFiles(opts.project, opts.src);
  const nothing = (what) => new LoadError(`${opts.src.join(' and ')} in ${opts.project} holds ${what}, so nothing was checked; it reads .svelte, .tsx, .jsx, .ts, .js, .html and .css files, so name their folder with --src`);
  if (!files.length) throw nothing('0 files ui-lint reads');
  const blocks = projectCss(files);
  let parsed;
  const parseAll = (postcss) => (parsed ??= blocks.map((b) => ({ ...b, root: parseBlock(postcss, b) })));
  const compiler = await loadCompiler(opts.project, (postcss) => {
    const entry = parseAll(postcss).find((b) => b.lineOffset === 0 && b.file.endsWith('.css') && importsTailwind(b.root));
    return entry && files.find((f) => f.file === entry.file).abs;
  });
  if (files.every((f) => f.file.endsWith('.css')) && !parseAll(compiler.postcss).some((b) => writesCss(b.root))) throw nothing('no markup, script or CSS declaration');
  const cands = candidates(files);
  const parsers = projectParsers(opts.project);
  const sites = files.map((f) => ({ file: f.file, sites: classSites(f.file, f.text, parsers) }));
  const names = new Set([...cands.keys(), ...sites.flatMap((f) => f.sites.flatMap((s) => [...siteTokens(s)]))]);
  const { decls, env, keyframes } = declsByCandidate(compiler, await compiler.build([...names]), names);
  const colour = colourChecks(compiler.palette, parseAll(compiler.postcss), env);
  const findings = [];
  const add = (file, line, hit) => findings.push({ file, line, rule: hit.rule, found: hit.found, fix: fixes.get(hit.rule) });
  for (const [cand, list] of decls) for (const hit of candidateHits(cand, list, colour)) for (const o of cands.get(cand) ?? []) add(o.file, o.line, hit);
  const pairs = { decls, paints: paintedByCss(parseAll(compiler.postcss)) };
  const tokenThemes = themes(blocks.filter((b) => b.file.endsWith('.css')).map((b) => b.css));
  for (const f of sites) {
    for (const group of f.sites.flatMap(switchedGroups)) {
      const hit = colourOnlyHit(group, decls, keyframes);
      if (hit) add(f.file, group.cond.line, hit);
    }
    for (const hit of pairHits(f.sites, pairs, tokenThemes)) add(f.file, hit.line, hit);
  }
  for (const b of parseAll(compiler.postcss)) {
    b.root.walkDecls((d) => { if (!within(d, 'utility')) for (const hit of cssHits(d, env, colour)) add(b.file, d.source.start.line + b.lineOffset, hit); });
  }
  return findings.sort((a, b) => a.file.localeCompare(b.file) || a.line - b.line || a.rule.localeCompare(b.rule));
}

try {
  const opts = cli(process.argv.slice(2));
  process.exitCode = reportFindings(await lint(opts), opts, 'ui-lint', RULE_IDS);
} catch (e) {
  const known = e instanceof UsageError || e instanceof LoadError || e.code === 'ENOENT';
  console.error(`ui-lint: ${known ? e.message : e.stack}`);
  process.exitCode = 2;
}
