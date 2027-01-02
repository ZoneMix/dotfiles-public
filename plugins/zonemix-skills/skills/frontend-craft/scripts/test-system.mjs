#!/usr/bin/env node
// Runs rules-drift and rules-index over the green design system, over a copy of it per planted violation, over the shipped
// primitives, and over the scaffold as a project would take it.
// Usage: node test-system.mjs --out DIR, with UI_GATES_TW4 set as for test-source.mjs
import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { gatesInstall } from './lib/bundle-demo.mjs';
import { rulesFor } from './lib/registry.mjs';
import { driftRefusals, driftReds } from '../fixtures/system-cases.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const SKILL = join(HERE, '..');
const DS = 'src/design-system';
const RULES = rulesFor('rules-drift');
let failed = 0;

function report(ok, label, why) {
  if (!ok) failed++;
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}${ok || !why ? '' : `: ${why}`}`);
}

const run = (script, ...args) => spawnSync(process.execPath, [join(HERE, script), ...args], { encoding: 'utf8' });
const says = (r) => `exit ${r.status}: ${(r.stdout + r.stderr).trim().slice(0, 600)}`;
const change = (file, fn) => writeFileSync(file, fn(readFileSync(file, 'utf8')));

function project(out, name, from) {
  const dir = join(out, name);
  rmSync(dir, { recursive: true, force: true });
  mkdirSync(dir, { recursive: true });
  for (const [source, target] of from) cpSync(source, join(dir, target), { recursive: true });
  if (!existsSync(join(dir, 'package.json'))) writeFileSync(join(dir, 'package.json'), '{ "name": "system", "private": true, "dependencies": { "tailwindcss": "4", "typescript": "5" } }\n');
  symlinkSync(join(gatesInstall(), 'node_modules'), join(dir, 'node_modules'));
  return dir;
}

function plant(dir, { edits = [], add = {}, remove = [] }) {
  for (const [file, from, to] of edits) {
    change(join(dir, file), (text) => {
      const next = text.replace(from, () => to);
      if (next === text) throw new Error(`fixtures/system-cases.mjs: ${file} holds no ${from}`);
      return next;
    });
  }
  for (const [file, text] of Object.entries(add)) { mkdirSync(dirname(join(dir, file)), { recursive: true }); writeFileSync(join(dir, file), text); }
  for (const file of remove) rmSync(join(dir, file), { recursive: true });
}

const green = (out, name) => project(out, name, [[join(SKILL, 'fixtures', 'system', 'green'), '.']]);

const sameList = (a, b) => [...new Set(a)].sort().join() === [...b].sort().join();

function checkDrift(out) {
  const clean = run('rules-drift.mjs', green(out, 'green'));
  report(clean.status === 0 && !clean.stdout.trim(), 'drift green: the clean design system', says(clean));
  driftReds.forEach((c, i) => {
    const dir = green(out, `red-${i}`);
    plant(dir, c);
    const r = run('rules-drift.mjs', dir, '--json');
    const all = r.status === 1 ? JSON.parse(r.stdout) : [];
    const mine = all.filter((f) => f.rule === c.rule);
    const stray = all.filter((f) => f.rule !== c.rule && !(c.also ?? []).includes(f.rule));
    const ok = mine.length > 0 && !stray.length && mine.every((f) => f.fix === RULES.get(c.rule).fix && c.found.test(f.found)) && sameList(mine.map((f) => `${f.file}:${f.line}`), [c.at].flat());
    report(ok, `drift ${c.rule} red: ${c.name}`, all.length ? all.map((f) => `${f.file}:${f.line} ${f.rule}: ${f.found}`).join(' | ') : says(r));
  });
  for (const id of RULES.keys()) report(driftReds.some((c) => c.rule === id), `drift ${id} has a red case`, 'add one to fixtures/system-cases.mjs');
  driftRefusals.forEach((c, i) => {
    const dir = green(out, `refusal-${i}`);
    plant(dir, c);
    const r = run('rules-drift.mjs', dir, ...(c.args ?? []));
    report(r.status === 2 && c.says.test(r.stderr), `drift refuses: ${c.name}`, says(r));
  });
}

function checkDriftBaseline(out) {
  const dir = green(out, 'baseline');
  plant(dir, driftReds.find((c) => c.name === 'a component with no rules file'));
  const file = join(dir, 'rules-drift-baseline.json');
  const before = readdirSync(join(dir, DS), { recursive: true }).map(String).sort().join();
  const first = run('rules-drift.mjs', dir, '--baseline', file, '--write-baseline');
  const held = run('rules-drift.mjs', dir, '--baseline', file);
  report(first.status === 0 && held.status === 0, 'drift baseline holds what a project already has', `${says(first)} then ${says(held)}`);
  plant(dir, driftReds.find((c) => c.name === 'a hook with no rules file'));
  const over = run('rules-drift.mjs', dir, '--baseline', file);
  report(over.status === 1 && /useSort has no rules file/.test(over.stdout) && !/badge has no/.test(over.stdout), 'drift baseline fails only on what is new', says(over));
  rmSync(join(dir, `${DS}/components/useSort.ts`));
  report(readdirSync(join(dir, DS), { recursive: true }).map(String).sort().join() === before, 'drift writes nothing in the design system', 'its files changed');
}

const START = '<!-- generated from each rules file\'s summary by rules-index.mjs; edit the summary, not this list -->';
const END = '<!-- end of generated index -->';

function checkIndex(out) {
  const dir = green(out, 'index');
  const file = join(dir, DS, 'ui-skill.md');
  writeFileSync(file, `# UI\n\n${START}\n${END}\n\nAfter.\n`);
  const empty = run('rules-index.mjs', dir, '--check');
  report(empty.status === 1 && /ui-skill\.md:4: system\.index-current: .*; fix: /.test(empty.stdout), 'index red: an index never written', says(empty));
  const wrote = run('rules-index.mjs', dir);
  const text = readFileSync(file, 'utf8');
  const wanted = ['- [Tooltip](components/tooltip/tooltip.rules.md): 1 short hint on hover. Nothing to press, nothing essential.', '- [useFilter](components/useFilter.rules.md): ', '- [Dates](patterns/dates.rules.md): Anywhere a date is shown.', '- [Hints over labels](decisions/hints-over-labels.decision.md): ', 'After.'];
  report(wrote.status === 0 && wanted.every((w) => text.includes(w)) && !text.includes('dates-in-full'), 'index writes every component, pattern and accepted decision, and no pending one', `${says(wrote)}\n${text}`);
  const current = run('rules-index.mjs', dir, '--check');
  report(current.status === 0 && readFileSync(file, 'utf8') === text, 'index green: a current index', says(current));
  change(join(dir, DS, 'components/tooltip/tooltip.rules.md'), (t) => t.replace('1 short hint', '1 tiny hint'));
  const stale = run('rules-index.mjs', dir, '--check');
  report(stale.status === 1 && /where the rules files give '- \[Tooltip\].*1 tiny hint/.test(stale.stdout) && readFileSync(file, 'utf8') === text, 'index red: a summary changed, and --check wrote nothing', says(stale));
  plant(dir, driftReds.find((c) => c.name === 'a component with no rules file'));
  run('rules-index.mjs', dir);
  report(/No rules yet, so ask before using: `badge`\./.test(readFileSync(file, 'utf8')), 'index names a component with no rules yet', readFileSync(file, 'utf8'));
  writeFileSync(file, '# UI\n');
  const unmarked = run('rules-index.mjs', dir, '--check');
  report(unmarked.status === 2 && unmarked.stderr.includes(START), 'index refuses a file with no index block', says(unmarked));
}

// Reads each unconfirmed rules file's line from the drift check and writes it in, as its owner would after reading.
function confirmAll(dir, ...args) {
  const r = run('rules-drift.mjs', dir, ...args, '--json');
  const asked = r.status === 1 ? JSON.parse(r.stdout).filter((f) => f.rule === 'system.rules-confirmed') : [];
  for (const f of asked) change(resolve(dir, f.file), (t) => t.replace(/^confirmed:.*$/m, () => f.found.slice(f.found.lastIndexOf('confirmed: '))));
  return asked;
}

function checkPrimitives(out) {
  const dir = project(out, 'primitives', [[join(SKILL, 'primitives'), 'primitives'], [join(SKILL, 'fixtures', 'primitives', 'demo.tsx'), 'src/demo.tsx']]);
  const shipped = readdirSync(join(SKILL, 'primitives')).filter((f) => f.endsWith('.rules.md')).length;
  const asked = confirmAll(dir, '--system', 'primitives');
  report(shipped > 0 && asked.length === shipped && asked.every((f) => f.found.includes('never confirmed')), `each of the ${shipped} shipped rules files asks its new owner to confirm it`, JSON.stringify(asked));
  const r = run('rules-drift.mjs', dir, '--system', 'primitives');
  report(r.status === 0, 'the shipped primitives and their rules files agree', says(r));
}

const PAGE_CSS = `@import "tailwindcss";
@import "./design-system/styles.css";

@theme inline {
  --color-*: initial;
  --color-surface-card: var(--surface-card);
  --color-primary: var(--text-primary);
  --color-secondary: var(--text-secondary);
}
`;

function checkScaffold(out) {
  const dir = project(out, 'scaffold', [[join(SKILL, 'scaffold'), '.'], [join(SKILL, 'primitives'), `${DS}/components`]]);
  rmSync(join(dir, DS, 'components', 'index.ts'));
  confirmAll(dir);
  const blanks = [`${DS}/ui-skill.md`, `${DS}/components/component-name/component-name.rules.md`, `${DS}/patterns/pattern-name.rules.md`]
    .reduce((n, f) => n + readFileSync(join(dir, f), 'utf8').split('[YOU WRITE').length - 1, 0);
  writeFileSync(join(dir, DS, 'components/component-name/component-name.tsx'), 'export const ComponentName = () => null;\n');
  const drafts = run('rules-drift.mjs', dir, '--json');
  const found = drafts.status === 1 ? JSON.parse(drafts.stdout) : [];
  report(blanks > 9 && found.filter((f) => /still holds the blank/.test(f.found)).length === blanks && found.every((f) => f.rule === 'system.rules-file'), `scaffold: each of its ${blanks} blanks is reported until a person fills it`, says(drafts));
  rmSync(join(dir, DS, 'components/component-name'), { recursive: true });
  rmSync(join(dir, DS, 'patterns/pattern-name.rules.md'));
  change(join(dir, DS, 'ui-skill.md'), (t) => t.replace(/\[YOU WRITE[^\]]*\]/g, 'Settled.'));
  const steps = [['rules-drift.mjs', dir], ['rules-index.mjs', dir], ['rules-index.mjs', dir, '--check'], ['check-tokens.mjs', join(dir, DS, 'styles.css')]];
  for (const [script, ...args] of steps) { const r = run(script, ...args); report(r.status === 0, `scaffold: ${script}${args.includes('--check') ? ' --check' : ''} passes once it is filled in`, says(r)); }
  writeFileSync(join(dir, 'src/app.css'), PAGE_CSS);
  writeFileSync(join(dir, 'src/page.tsx'), 'export const Page = () => <p className="bg-surface-card p-4 text-secondary">Paid</p>;\n');
  const good = run('ui-lint.mjs', dir);
  report(good.status === 0, 'scaffold: ui-lint passes a page on its tokens', says(good));
  change(join(dir, DS, 'styles.css'), (t) => t.replace('--text-secondary: light-dark(#525862, #a8aeb8)', '--text-secondary: light-dark(#525862, #525862)'));
  const dim = run('ui-lint.mjs', dir);
  report(dim.status === 1 && /colour\.pair-contrast: .* in :root in dark/.test(dim.stdout), 'scaffold: ui-lint fails a token too dim only on its dark side', says(dim));
}

const { values } = parseArgs({ options: { out: { type: 'string' } } });
if (!values.out) { console.error('usage: test-system.mjs --out <scratch-dir>'); process.exit(2); }
try { gatesInstall(); } catch (e) { console.error(e.message); process.exit(2); }
const out = resolve(values.out);
mkdirSync(out, { recursive: true });
checkDrift(out);
checkDriftBaseline(out);
checkIndex(out);
checkPrimitives(out);
checkScaffold(out);
process.exitCode = failed ? 1 : 0;
