#!/usr/bin/env node
// Lints a project's TS, JS and Svelte scripts, parsed by the project's own typescript, against the source-lint rules in rules.jsonl.
import { existsSync } from 'node:fs';
import { extname, join, normalize, resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { reportFindings } from './lib/baseline.mjs';
import { rulesFor } from './lib/registry.mjs';
import { boxElements } from './lib/source-lint-box.mjs';
import { themeColours } from './lib/source-lint-classes.mjs';
import { DATA_CHECKS } from './lib/source-lint-data.mjs';
import { MARKUP_CHECKS } from './lib/source-lint-markup.mjs';
import { LoadError, projectResolver } from './lib/tailwind.mjs';
import { sourceFiles } from './lib/ui-lint-sources.mjs';

const USAGE = 'usage: source-lint.mjs <project-dir> [--src <dir>]... [--primitives <dir>]... [--baseline <file>] [--write-baseline] [--json]';
const CHECKS = [...MARKUP_CHECKS, ...DATA_CHECKS];
const USUAL_PRIMITIVES = ['src/primitives', 'src/design-system/components'];

class UsageError extends Error {}

function cli(argv) {
  let parsed;
  try {
    parsed = parseArgs({ args: argv, allowPositionals: true, options: {
      src: { type: 'string', multiple: true }, primitives: { type: 'string', multiple: true },
      baseline: { type: 'string' }, 'write-baseline': { type: 'boolean' }, json: { type: 'boolean' },
    } });
  } catch (e) { throw new UsageError(`${e.message}\n${USAGE}`); }
  const { positionals, values } = parsed;
  if (positionals.length !== 1) throw new UsageError(USAGE);
  if (values['write-baseline'] && !values.baseline) throw new UsageError(`--write-baseline needs --baseline <file>\n${USAGE}`);
  return {
    project: resolve(positionals[0]), src: values.src ?? ['src'],
    primitives: values.primitives?.map((p) => normalize(p).replace(/\/+$/, '')),
    baseline: values.baseline && resolve(values.baseline), write: values['write-baseline'], json: values.json,
  };
}

function registryFixes() {
  const rows = rulesFor('source-lint');
  const ids = CHECKS.map((c) => c.id);
  const missing = ids.filter((id) => !rows.has(id));
  const unknown = [...rows.keys()].filter((id) => !ids.includes(id));
  if (missing.length) throw new LoadError(`source-lint checks ${missing.join(', ')}, which rules.jsonl does not give to source-lint; add the row or drop the check`);
  if (unknown.length) throw new LoadError(`rules.jsonl gives ${unknown.join(', ')} to source-lint, which source-lint does not check; write the check or move the row`);
  return new Map([...rows].map(([id, row]) => [id, row.fix]));
}

const lineOf = (text, index) => text.slice(0, index).split('\n').length;

// The parseable blocks of a file as [{ code, kind, lineOffset }]: the whole file, or each Svelte <script>.
function scriptBlocks(ts, file, text) {
  const kinds = { '.ts': ts.ScriptKind.TS, '.tsx': ts.ScriptKind.TSX, '.js': ts.ScriptKind.JSX, '.jsx': ts.ScriptKind.JSX };
  const ext = extname(file);
  if (kinds[ext] !== undefined) return [{ code: text, kind: kinds[ext], lineOffset: 0 }];
  if (ext !== '.svelte') return [];
  return [...text.matchAll(/<script(\s[^>]*)?>([\s\S]*?)<\/script>/g)].map((m) => {
    const start = m.index + m[0].indexOf('>') + 1;
    return { code: m[2], kind: ts.ScriptKind.TS, lineOffset: lineOf(text, start) - 1 };
  });
}

const IN_TESTS = /\.(?:test|spec)\.\w+$|(?:^|\/)__tests__\//;
const inPrimitives = (file, dirs) => dirs.some((dir) => file === dir || file.startsWith(`${dir}/`));

// The folders named by --primitives, each of which must exist, or whichever usual ones the project has.
function primitivesOf({ project, primitives }) {
  const there = (dir) => existsSync(join(project, dir));
  const missing = (primitives ?? []).filter((dir) => !there(dir));
  if (missing.length) throw new LoadError(`${project} has no ${missing.join(' or ')}, so --primitives names no components; name the folder that holds the shared ones`);
  return primitives ?? USUAL_PRIMITIVES.filter(there);
}

function sayWhatDidNotRun({ primitives, boxElements: box }) {
  if (!primitives.length) console.error(`source-lint: system.no-restyle and layout.box did not run, since the project has no ${USUAL_PRIMITIVES.join(' or ')}; name its shared components folder with --primitives`);
  else if (!box) console.error(`source-lint: layout.box did not run, since no component in ${primitives.join(' or ')} declares BOX_ELEMENTS`);
}

function lint(opts) {
  const fixes = registryFixes();
  const ts = projectResolver(opts.project).load('typescript');
  const findings = [];
  const primitives = primitivesOf(opts);
  const files = sourceFiles(opts.project, opts.src);
  const scripts = files.map((f) => ({ file: f.file, blocks: scriptBlocks(ts, f.file, f.text) })).filter((f) => f.blocks.length);
  if (!scripts.length) throw new LoadError(`${opts.src.join(' and ')} in ${opts.project} holds 0 scripts, so nothing was checked; it reads .ts, .tsx, .js and .jsx files and the script in a .svelte file, so name their folder with --src`);
  const context = { primitives, boxElements: boxElements(ts, opts.project, primitives), colours: themeColours(files) };
  sayWhatDidNotRun(context);
  for (const { file, blocks } of scripts) {
    const [inside, inTests] = [inPrimitives(file, primitives), IN_TESTS.test(file)];
    const checks = CHECKS.filter((c) => !(c.boundary && inside) && !(c.shippedOnly && inTests));
    for (const block of blocks) {
      const sf = ts.createSourceFile(file, block.code, ts.ScriptTarget.Latest, true, block.kind);
      for (const check of checks) {
        for (const h of check.run(ts, sf, context)) {
          const line = sf.getLineAndCharacterOfPosition(h.pos).line + 1 + block.lineOffset;
          findings.push({ file, line, rule: check.id, found: h.found, fix: fixes.get(check.id) });
        }
      }
    }
  }
  return findings.sort((a, b) => a.file.localeCompare(b.file) || a.line - b.line || a.rule.localeCompare(b.rule));
}

try {
  const opts = cli(process.argv.slice(2));
  process.exitCode = reportFindings(lint(opts), opts, 'source-lint', CHECKS.map((c) => c.id));
} catch (e) {
  const known = e instanceof UsageError || e instanceof LoadError || e.code === 'ENOENT';
  console.error(`source-lint: ${known ? e.message : e.stack}`);
  process.exitCode = 2;
}
