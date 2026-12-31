#!/usr/bin/env node
// Writes the index of a design system, 1 line per component, pattern and accepted decision from its summary, between 2 markers
// in the file agents read first. With --check it writes nothing and fails when the index is stale.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { isEntry } from './lib/entry.mjs';
import { rulesFor } from './lib/registry.mjs';
import { undescribed } from './lib/rules-drift-checks.mjs';
import { loadSystem, summaryOf } from './lib/rules-files.mjs';
import { LoadError } from './lib/tailwind.mjs';

const USAGE = 'usage: rules-index.mjs <project-dir> [--system <dir>] [--out <file>] [--check]';
const RULE = 'system.index-current';
const START = '<!-- generated from each rules file\'s summary by rules-index.mjs; edit the summary, not this list -->';
const END = '<!-- end of generated index -->';

class UsageError extends Error {}

function cli(argv) {
  let parsed;
  try {
    parsed = parseArgs({ args: argv, allowPositionals: true, options: { system: { type: 'string' }, out: { type: 'string' }, check: { type: 'boolean' } } });
  } catch (e) { throw new UsageError(`${e.message}\n${USAGE}`); }
  const { positionals, values } = parsed;
  if (positionals.length !== 1) throw new UsageError(USAGE);
  const project = resolve(positionals[0]);
  const system = (values.system ?? 'src/design-system').replace(/\/+$/, '');
  return { project, system, out: values.out ?? join(system, 'ui-skill.md'), check: values.check };
}

export function indexLines({ project, system, out }) {
  const { components, patterns, decisions, dir } = loadSystem(project, system);
  const line = (kind) => ({ name, rules }) => `- [${rules.front.get(kind)?.value || name}](${relative(dirname(out), rules.file)}): ${summaryOf(rules)}`;
  const listed = components.filter((c) => c.code.length && summaryOf(c.rules)).map(line('component'));
  const written = patterns.filter((p) => summaryOf(p.rules)).map(line('pattern'));
  const settled = decisions.filter((d) => d.rules.front.get('status')?.value === 'accepted' && summaryOf(d.rules)).map(line('decision'));
  if (!listed.length) throw new LoadError(`no component in ${join(project, dir)} has a rules file with a summary, so there is nothing to index; write the first one`);
  const bare = undescribed(components.filter((c) => c.code.length));
  return [
    ...(written.length || settled.length ? ['Components:', ''] : []), ...listed,
    ...(bare.length ? ['', `No rules yet, so ask before using: ${bare.map((n) => `\`${n}\``).join(', ')}.`] : []),
    ...(written.length ? ['', 'Patterns:', '', ...written] : []),
    ...(settled.length ? ['', 'Decisions, with their reasons:', '', ...settled] : []),
  ];
}

// The first line of the current index that differs from the wanted one, counted in the whole file.
function firstDifference(text, at, want) {
  const have = text.slice(at).split('\n').slice(1);
  const i = want.findIndex((line, k) => line !== have[k]);
  const k = i < 0 ? want.length : i;
  return { line: text.slice(0, at).split('\n').length + 1 + k, found: `the index reads '${have[k] ?? ''}' where the rules files give '${want[k] ?? 'nothing more'}'` };
}

function run(opts) {
  const row = rulesFor('rules-index').get(RULE);
  if (!row) throw new LoadError(`rules.jsonl gives no row ${RULE} to rules-index; add it or drop this check`);
  const file = join(opts.project, opts.out);
  const text = existsSync(file) ? readFileSync(file, 'utf8') : '';
  const [a, b] = [text.indexOf(START), text.indexOf(END)];
  if (a < 0 || b < a) throw new LoadError(`${file} has no index block; add these 2 lines where the index goes:\n${START}\n${END}`);
  const want = indexLines(opts);
  const next = `${text.slice(0, a + START.length)}\n${want.join('\n')}\n${text.slice(b)}`;
  if (next === text) { console.log(`${opts.out}: the index matches the rules files`); return 0; }
  if (!opts.check) { writeFileSync(file, next); console.log(`wrote the index in ${opts.out}`); return 0; }
  const { line, found } = firstDifference(text, a, want);
  console.log(`${opts.out}:${line}: ${RULE}: ${found}; fix: ${row.fix}`);
  return 1;
}

function main() {
  try { process.exitCode = run(cli(process.argv.slice(2))); } catch (e) {
    const known = e instanceof UsageError || e instanceof LoadError || e.code === 'ENOENT';
    console.error(e.message.startsWith('usage: ') ? e.message : `rules-index: ${known ? e.message : e.stack}`);
    process.exitCode = 2;
  }
}

if (isEntry(import.meta.url)) main();
