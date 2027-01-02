#!/usr/bin/env node
// Runs the scaffold's outtrue template under the real Oxlint and ESLint: it loads, passes the shipped primitives, fails what
// outtrue owns, and stays silent on what this skill's gates own, which those gates do report.
// Usage: node test-outtrue.mjs --out DIR, with UI_GATES_TW4 as for test-source.mjs and UI_GATES_OUTTRUE naming a project
// with outtrue, oxlint, eslint and @typescript-eslint/parser installed
import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';
import { gatesInstall } from './lib/bundle-demo.mjs';
import { loadRules } from './lib/registry.mjs';
import { OWNED_BY_GATES, OWNED_BY_OUTTRUE, PAGE_CSS } from '../fixtures/outtrue-cases.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const SKILL = join(HERE, '..');
const DS = 'src/design-system';
const COMPARED = 81;
let failed = 0;

function report(ok, label, why) {
  if (!ok) failed++;
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}${ok || !why ? '' : `: ${why}`}`);
}

function lintInstall() {
  const dir = process.env.UI_GATES_OUTTRUE;
  if (!dir || !existsSync(join(dir, 'node_modules', 'outtrue'))) {
    throw new Error('UI_GATES_OUTTRUE must name a project dir whose node_modules holds outtrue, oxlint, eslint and @typescript-eslint/parser');
  }
  return dir;
}

function project(out, name, install, files = {}) {
  const dir = join(out, name);
  rmSync(dir, { recursive: true, force: true });
  cpSync(join(SKILL, 'scaffold'), dir, { recursive: true });
  cpSync(join(SKILL, 'primitives'), join(dir, DS, 'components'), { recursive: true });
  rmSync(join(dir, DS, 'components', 'index.ts'));
  const all = { 'package.json': JSON.stringify({ name: 'outtrue-template', private: true, type: 'module', devDependencies: { vite: '*', tailwindcss: '4' } }), 'src/app.css': PAGE_CSS, ...files };
  for (const [file, text] of Object.entries(all)) { mkdirSync(dirname(join(dir, file)), { recursive: true }); writeFileSync(join(dir, file), text); }
  symlinkSync(join(install, 'node_modules'), join(dir, 'node_modules'));
  return dir;
}

const run = (dir, name, args, options = {}) => spawnSync(join(dir, 'node_modules', '.bin', name), args, { cwd: dir, encoding: 'utf8', ...options });

function reading(r, rulesOf) {
  try { return { status: r.status, raw: r.stdout, rules: rulesOf(JSON.parse(r.stdout)) }; } catch { return { status: 2, raw: '', rules: [], error: (r.stdout + r.stderr).slice(0, 500) }; }
}

// What each linter reports in a project's src, by rule, or why it could not run.
const LINTERS = {
  oxlint: (dir, env = {}) => reading(run(dir, 'oxlint', ['-f', 'json', 'src'], { env: { ...process.env, ...env } }),
    ({ diagnostics }) => diagnostics.map((d) => /^outtrue\((.+)\)$/.exec(d.code)?.[1] ?? d.code)),
  eslint: (dir) => reading(run(dir, 'eslint', ['-f', 'json', 'src']),
    (files) => files.flatMap((f) => f.messages.map((m) => m.ruleId?.replace('outtrue/', '') ?? m.message))),
};
const say = (r) => r.error ?? `exit ${r.status}, ${r.rules.join(', ') || 'nothing reported'}`;
const silent = (r) => r.status === 0 && !r.rules.length;

async function checkNames(install) {
  const { added, ownedElsewhere, undecided } = await import(pathToFileURL(join(SKILL, 'scaffold', 'lint', 'ui-rules.mjs')).href);
  const preset = JSON.parse(readFileSync(join(install, 'node_modules', 'outtrue', 'configs', 'all.json'), 'utf8'));
  const all = Object.keys(preset.rules).map((r) => r.replace('outtrue/', ''));
  const gone = [...Object.keys(added), ...Object.keys(ownedElsewhere), ...undecided].filter((r) => !all.includes(r));
  report(!gone.length, 'template: every rule it names exists in the installed outtrue', `${gone.join(', ')} missing there, and Oxlint loads nothing while 1 is`);
  report(all.length === COMPARED, `template: outtrue still has the ${COMPARED} rules it was compared with`, `it has ${all.length}; give each new rule 1 owner in ui-rules.mjs, then change COMPARED`);
  const ids = new Set(loadRules().map((r) => r.id));
  const orphans = Object.entries(ownedElsewhere).filter(([, owners]) => !owners.length || owners.some((id) => !ids.has(id)));
  report(!orphans.length, 'template: every rule it turns off has an owner in rules.jsonl', orphans.map(([r, o]) => `${r}: ${o}`).join('; '));
  for (const name of Object.keys(ownedElsewhere)) report(name in OWNED_BY_GATES, `template: ${name} has a case`, 'add one to fixtures/outtrue-cases.mjs');
}

function checkCases(out, install) {
  const clean = project(out, 'clean', install);
  for (const [name, lint] of Object.entries(LINTERS)) { const r = lint(clean); report(silent(r), `${name} green: the scaffold and the shipped primitives`, say(r)); }
  for (const [rule, { text, only }] of Object.entries(OWNED_BY_OUTTRUE)) {
    const dir = project(out, `red-${rule}`, install, { 'src/pages/page.tsx': text });
    for (const [name, lint] of Object.entries(LINTERS).filter(([n]) => !only || only === n)) {
      const r = lint(dir);
      report(r.status === 1 && r.rules.length > 0 && r.rules.every((x) => x === rule), `${name} red: ${rule}`, say(r));
    }
  }
}

const GATES = {
  'ui-lint': (dir) => ['ui-lint.mjs', dir],
  'source-lint': (dir) => ['source-lint.mjs', dir, '--primitives', `${DS}/components`],
  'rules-index': (dir) => ['rules-index.mjs', dir, '--check'],
};

function checkOwners(out, install) {
  for (const [rule, { files, gate, id }] of Object.entries(OWNED_BY_GATES)) {
    const dir = project(out, `owned-${rule}`, install, files);
    for (const [name, lint] of Object.entries(LINTERS)) { const r = lint(dir); report(silent(r), `${name} leaves ${rule} to ${id}`, say(r)); }
    if (!gate) continue;
    const [script, ...args] = GATES[gate](project(out, `gate-${rule}`, gatesInstall(), files));
    const r = spawnSync(process.execPath, [join(HERE, script), ...args], { encoding: 'utf8' });
    report(r.status === 1 && r.stdout.includes(`: ${id}: `), `${gate} reports that case as ${id}`, `exit ${r.status}: ${(r.stdout + r.stderr).slice(0, 400)}`);
  }
}

function checkBaseline(out, install) {
  const { text } = OWNED_BY_OUTTRUE['no-important'];
  const dir = project(out, 'baseline', install, { 'src/pages/old.tsx': text });
  const today = LINTERS.oxlint(dir, { OUTTRUE_BASELINE: 'off' });
  const record = run(dir, 'outtrue-baseline', ['lint/outtrue-baseline.json'], { input: today.raw });
  const held = LINTERS.oxlint(dir);
  report(today.status === 1 && record.status === 0 && held.status === 0, 'baseline holds what a project already has', `before: ${say(today)}; record: ${record.status} ${record.stderr}; after: ${say(held)}`);
  writeFileSync(join(dir, 'src/pages/new.tsx'), text);
  const added = LINTERS.oxlint(dir);
  report(added.status === 1 && added.rules.includes('no-important'), 'baseline fails what is new', say(added));
}

const { values } = parseArgs({ options: { out: { type: 'string' } } });
if (!values.out) { console.error('usage: test-outtrue.mjs --out <scratch-dir>'); process.exit(2); }
let install;
try { install = lintInstall(); gatesInstall(); } catch (e) { console.error(e.message); process.exit(2); }
const out = resolve(values.out);
mkdirSync(out, { recursive: true });
await checkNames(install);
checkCases(out, install);
checkOwners(out, install);
checkBaseline(out, install);
process.exitCode = failed ? 1 : 0;
