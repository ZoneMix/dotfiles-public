#!/usr/bin/env node
// Writes the rule tables in SKILL.md and references/rules.md from rules.jsonl and source-lint's checks, then
// evals/ablation.patch from the result, or with --check fails when any of them differ.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { PATCH, ablationPatch, repoPrefix } from './lib/ablation.mjs';
import { loadRules } from './lib/registry.mjs';
import { DATA_CHECKS } from './lib/source-lint-data.mjs';
import { MARKUP_CHECKS } from './lib/source-lint-markup.mjs';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const SKILL = join(ROOT, 'SKILL.md');
const REF = join(ROOT, 'references', 'rules.md');
const START = '<!-- generated from rules.jsonl by scripts/gen-tables.mjs; edit the registry, not this table -->';
const END = '<!-- end of generated table -->';
const GATES = ['ui-lint', 'source-lint', 'check-tokens', 'rules-drift', 'rules-index', 'check-ui', 'audit', 'diversity', 'prose-lint'];

const cell = (text) => text.replace(/([·•∙⋅—–⌘✨✦✧⚠¶§†※]+)/gu, '`$1`').replace(/\|/g, '\\|');
const gate = (r) => (r.second ? `${r.checker}, ${r.second.checker}` : r.checker);
const gated = (r) => GATES.includes(r.checker);
const ids = (list) => list.map((r) => `\`${r.id}\``).join(', ') || 'none';
const why = (r) => r.why_not_stronger ?? `Rung 1: primitives/${r.primitive} owns it, and ${r.checker} keeps callers on it.`;

function skillTable(rules) {
  const rows = GATES.map((g) => {
    const layers = [...new Set(rules.filter((r) => r.checker === g).map((r) => r.layer))].join(', ');
    return `| \`${g}\` | ${layers} | ${ids(rules.filter((r) => r.checker === g))} | ${ids(rules.filter((r) => r.second?.checker === g))} |`;
  });
  return ['| Gate | Layer | Owns | Second owner of |', '| --- | --- | --- | --- |', ...rows, '', svelteLine(rules)].join('\n');
}

const listed = (items) => (items.length < 2 ? items.join('') : `${items.slice(0, -1).join(', ')} and ${items.at(-1)}`);

// What source-lint checks in Svelte, where it parses only the <script> blocks, so its JSX markup checks find nothing.
function svelteLine(rules) {
  const byId = new Map(rules.map((r) => [r.id, r]));
  const markup = MARKUP_CHECKS.map((c) => byId.get(c.id)).filter((r) => r.checker === 'source-lint');
  const code = (r) => `\`${r.id}\``;
  const clauses = [...new Set(markup.filter((r) => r.second).map((r) => r.second.checker))]
    .map((g) => `\`${g}\` holds ${listed(markup.filter((r) => r.second?.checker === g).map(code))}`);
  const bare = markup.filter((r) => !r.second).map(code);
  if (bare.length) clauses.push(`${listed(bare)} ${bare.length === 1 ? 'goes' : 'go'} unchecked`);
  const joined = clauses.length < 2 ? clauses.join('') : `${clauses.slice(0, -1).join(', ')}, and ${clauses.at(-1)}`;
  return `In a Svelte file source-lint parses only the \`<script>\` blocks, so it runs ${listed(DATA_CHECKS.map(code))} there. `
    + `Its markup rules read JSX, so in Svelte ${joined}.`;
}

function refTables(rules) {
  const section = (title, list, head, cols) => (list.length ? [`## ${title}`, '', `| ${head.join(' | ')} |`, `|${head.map(() => ' --- |').join('')}`,
    ...list.map((r) => `| \`${r.id}\` | ${cols.map((c) => cell(c(r))).join(' | ')} |`), ''] : []);
  return [
    ...section('Judgment, each with an eval case', rules.filter((r) => r.layer === 'judgment'), ['Rule', 'Profile', 'Eval case', 'What it says'], [(r) => r.profile, (r) => r.checker.replace(/^eval:/, ''), (r) => r.rule]),
    ...section('Planned, with the layer each will move to', rules.filter((r) => r.layer === 'planned'), ['Rule', 'Profile', 'Target layer', 'What it says'], [(r) => r.profile, (r) => r.target, (r) => r.rule]),
    ...section('Gated, with the reason no stronger layer holds it', rules.filter(gated), ['Rule', 'Profile', 'Gate', 'Why no stronger layer', 'What it says'], [(r) => r.profile, gate, why, (r) => r.rule]),
  ].join('\n').trimEnd();
}

function splice(file, body) {
  const text = readFileSync(file, 'utf8');
  const a = text.indexOf(START);
  const b = text.indexOf(END);
  if (a < 0 || b < a) throw new Error(`${file} has no generated block; add the 2 marker lines where the table goes:\n${START}\n${END}`);
  return text.slice(0, a + START.length) + '\n' + body + '\n' + text.slice(b);
}

const rules = loadRules();
const strays = rules.filter((r) => r.layer !== 'judgment' && r.layer !== 'planned' && !gated(r));
if (strays.length) throw new Error(`${strays.map((r) => r.id).join(', ')} name a checker with no table; add it to GATES in gen-tables.mjs`);
const tables = new Map([[SKILL, splice(SKILL, skillTable(rules))], [REF, splice(REF, refTables(rules))]]);
const read = (file) => tables.get(join(ROOT, file)) ?? readFileSync(join(ROOT, file), 'utf8');
const want = [...tables, [join(ROOT, PATCH), ablationPatch(read, repoPrefix(ROOT))]];
if (process.argv.includes('--check')) {
  const stale = want.filter(([f, text]) => !existsSync(f) || readFileSync(f, 'utf8') !== text).map(([f]) => f);
  if (stale.length) {
    console.error(`${stale.join(' and ')} differ from rules.jsonl, source-lint's checks or SKILL.md; run node scripts/gen-tables.mjs to regenerate, and edit rows only in the registry`);
    process.exitCode = 1;
  } else console.log('tables and the ablation patch match rules.jsonl, source-lint and SKILL.md');
} else want.forEach(([f, text]) => writeFileSync(f, text));
