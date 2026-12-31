#!/usr/bin/env node
// Applies evals/ablation.patch to a copy of the skill and checks that each behavior eval case loses the rows it grades.
// Usage: node test-ablation.mjs --out DIR
import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { PATCH, repoPrefix } from './lib/ablation.mjs';
import { loadRules } from './lib/registry.mjs';

const SKILL = fileURLToPath(new URL('..', import.meta.url));
let failed = 0;

function report(ok, label, why) {
  if (!ok) failed++;
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}${ok || !why ? '' : `: ${why}`}`);
}

// Every file of the skill at `dir` but its evals, which both arms share, joined into 1 text.
function skillText(dir, sub = '') {
  return readdirSync(join(dir, sub), { withFileTypes: true }).filter((e) => !(sub === '' && e.name === 'evals'))
    .map((e) => (e.isDirectory() ? skillText(dir, join(sub, e.name)) : readFileSync(join(dir, sub, e.name), 'utf8'))).join('\n');
}

// The ablated copy of the skill, or null when the committed patch does not apply.
function ablatedCopy(out) {
  const root = join(out, 'root');
  const copy = join(root, repoPrefix(SKILL));
  rmSync(root, { recursive: true, force: true });
  mkdirSync(dirname(copy), { recursive: true });
  cpSync(SKILL, copy, { recursive: true });
  const env = { ...process.env, GIT_CEILING_DIRECTORIES: out, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' };
  const r = spawnSync('git', ['apply', join(SKILL, PATCH)], { cwd: root, env, encoding: 'utf8' });
  report(r.status === 0, `${PATCH} applies to the skill`, `${r.stderr.trim()}; run node scripts/gen-tables.mjs to regenerate it`);
  return r.status === 0 ? copy : null;
}

const casesInPlan = () => [...readFileSync(join(SKILL, 'evals', 'plan.md'), 'utf8').matchAll(/^\| `([a-z0-9-]+)` \|/gm)].map((m) => m[1]);

function checkCases(rules, withText, withoutText) {
  const judged = rules.filter((r) => r.layer === 'judgment');
  const planned = casesInPlan();
  const named = [...new Set(judged.map((r) => r.checker.replace(/^eval:/, '')))];
  for (const c of named.filter((n) => !planned.includes(n))) report(false, `case ${c} is in evals/plan.md`, 'a judgment row names it; add its row to the behavior table');
  for (const c of planned) {
    const rows = judged.filter((r) => r.checker === `eval:${c}`);
    const missing = rows.filter((r) => !withText.includes(r.rule)).map((r) => r.id);
    const kept = rows.filter((r) => withoutText.includes(r.rule) || withoutText.includes(r.fix)).map((r) => r.id);
    const why = !rows.length ? 'no judgment row names this case; give it a row or drop the case'
      : missing.length ? `the skill lacks the words of ${missing.join(', ')}` : `the ablated copy still holds the words of ${kept.join(', ')}; cut them from the kept text, or make the ablation remove them`;
    report(rows.length > 0 && !missing.length && !kept.length, `case ${c}: the skill holds ${rows.map((r) => r.id).join(', ') || 'no row'} and the ablated copy none of it`, why);
  }
}

function checkKept(rules, copy) {
  const refs = readFileSync(join(copy, 'references', 'rules.md'), 'utf8');
  const lost = rules.filter((r) => r.layer !== 'judgment' && !refs.includes(`| \`${r.id}\` |`)).map((r) => r.id);
  report(!lost.length, 'the ablated copy keeps every gated and planned row in references/rules.md', `lost ${lost.join(', ')}`);
  const left = loadRules(join(copy, 'rules.jsonl'));
  report(left.length === rules.filter((r) => r.layer !== 'judgment').length && left.every((r) => r.layer !== 'judgment'),
    'the ablated rules.jsonl holds every row but the judgment rows', `it holds ${left.length} rows`);
}

const { values } = parseArgs({ options: { out: { type: 'string' } } });
if (!values.out) { console.error('usage: test-ablation.mjs --out <scratch-dir>'); process.exit(2); }
const out = resolve(values.out);
mkdirSync(out, { recursive: true });
const rules = loadRules();
const copy = existsSync(join(SKILL, PATCH)) ? ablatedCopy(out) : (report(false, `${PATCH} exists`, 'run node scripts/gen-tables.mjs'), null);
if (copy) {
  checkCases(rules, skillText(SKILL), skillText(copy));
  checkKept(rules, copy);
}
process.exitCode = failed ? 1 : 0;
