#!/usr/bin/env node
// Runs every gate's fixtures: each red must trip exactly its rule with the registry's fix, and each green must pass.
// Usage: node test-gates.mjs --out DIR [--only registry,vendored,tables,entry,ablation,static,source,tokens,system,outtrue,app,deck,routes,drive,baseline,diversity,primitives]
// UI_GATES_TW3 names any Tailwind 3 project. UI_GATES_TW4 names a Tailwind 4 project with React 19, TypeScript and Vite,
// which also builds the primitives demo. UI_GATES_OUTTRUE names a project with outtrue, oxlint, eslint and
// @typescript-eslint/parser. The browser parts need 1 headless Chrome; run them 1 at a time on a shared machine.
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { openBrowser } from './lib/cdp.mjs';
import { DRIVE_RULES } from './lib/drive.mjs';
import { loadRules } from './lib/registry.mjs';
import { serve } from './lib/serve.mjs';
import { declarations } from './lib/tokens.mjs';
import { runBaseline, runCases, runDiversity, runDrive, runPrimitives, runRoutes, runtimeIds } from './lib/test-browser.mjs';
import { call } from './audit.mjs';
import * as routeCases from '../fixtures/route-cases.mjs';
import deckCases from '../fixtures/deck-cases.mjs';
import appCases from '../fixtures/app-cases.mjs';
import textCases from '../fixtures/text-cases.mjs';
import layoutCases from '../fixtures/layout-cases.mjs';
import driveCases from '../fixtures/drive-cases.mjs';
import designCases from '../fixtures/design-cases.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const SKILL = join(HERE, '..');
const PARTS = ['registry', 'vendored', 'tables', 'entry', 'ablation', 'static', 'source', 'tokens', 'system', 'outtrue', 'app', 'deck', 'routes', 'drive', 'baseline', 'diversity', 'primitives'];
const BROWSER = ['registry', 'app', 'deck', 'routes', 'drive', 'baseline', 'diversity', 'primitives'];
const results = [];
const report = (pass, what, detail = '') => {
  results.push(pass);
  console.log(`${pass ? 'PASS' : 'FAIL'} ${what}${detail && !pass ? `\n     ${detail}` : ''}`);
};

function parseArgs(argv) {
  const args = { only: null, out: null };
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === '--out') args.out = argv[++i];
    else if (argv[i] === '--only') args.only = new Set(argv[++i].split(','));
    else throw new Error(`unknown argument ${argv[i]}; usage: node test-gates.mjs --out DIR [--only ${PARTS.join(',')}]`);
  }
  if (!args.out) throw new Error('pass --out DIR, a scratch folder for the fixture pages and the browser profile');
  args.out = resolve(args.out);
  const unknown = [...(args.only ?? [])].filter((p) => !PARTS.includes(p));
  if (unknown.length) throw new Error(`unknown part ${unknown.join(', ')}; parts are ${PARTS.join(', ')}`);
  return args;
}

const tokenReds = () => readdirSync(join(SKILL, 'fixtures', 'tokens', 'red')).map((f) => f.replace(/\.css$/, '').split('--')[0]);
const owns = (r, checker) => r.checker === checker || r.second?.checker === checker;

function checkRegistry(rules, declared) {
  for (const profile of ['app', 'deck']) {
    const want = runtimeIds(rules, profile).sort();
    const have = declared[profile].slice().sort();
    const missing = want.filter((id) => !have.includes(id));
    const extra = have.filter((id) => !want.includes(id));
    report(!missing.length && !extra.length, `registry: check-ui's ${profile} checks match the rows that name check-ui for ${profile}`,
      `rows with no check: ${missing.join(', ') || 'none'}; checks with no row: ${extra.join(', ') || 'none'}; add the check or fix the row's profile`);
  }
  const driverRows = rules.filter((r) => owns(r, 'audit') && r.profile === 'app').map((r) => r.id).sort();
  report(driverRows.join() === [...DRIVE_RULES].sort().join(), 'registry: the driver checks the app rows that name audit',
    `rows: ${driverRows.join(', ')}; driver: ${DRIVE_RULES.join(', ')}`);
  const cases = [...deckCases, ...appCases, ...textCases, ...layoutCases, ...driveCases, ...designCases];
  const reds = new Set([...cases.filter((c) => c.kind === 'red').map((c) => c.rule), ...tokenReds()]);
  for (const r of rules.filter((x) => ['check-ui', 'audit', 'prose-lint', 'check-tokens', 'diversity'].some((k) => owns(x, k)))) {
    report(reds.has(r.id), `registry: ${r.id} has a red fixture`, `add a red case for ${r.id} under fixtures/`);
  }
  for (const r of rules.filter((x) => x.layer === 'shape')) {
    const found = ['tsx', 'ts'].some((ext) => existsSync(join(SKILL, 'primitives', `${r.primitive}.${ext}`)));
    report(found, `registry: ${r.id} names primitives/${r.primitive}, which exists`, `add primitives/${r.primitive}.tsx or fix the row's primitive`);
  }
}

function runNode(script, args, what) {
  if (!existsSync(join(HERE, script))) return report(false, what, `scripts/${script} is missing`);
  const r = spawnSync(process.execPath, [join(HERE, script), ...args], { encoding: 'utf8' });
  const out = `${r.stdout}${r.stderr}`.trim();
  console.log(out.split('\n').map((l) => `  ${l}`).join('\n'));
  return report(r.status === 0, what, `exit ${r.status}`);
}

function runTokens(rules) {
  for (const kind of ['red', 'green']) {
    for (const name of readdirSync(join(SKILL, 'fixtures', 'tokens', kind)).sort()) {
      const r = spawnSync(process.execPath, [join(HERE, 'check-tokens.mjs'), join(SKILL, 'fixtures', 'tokens', kind, name), '--json'], { encoding: 'utf8' });
      const findings = r.status === 2 ? [] : JSON.parse(r.stdout || '[]');
      const rule = name.replace(/\.css$/, '').split('--')[0];
      const exempts = (readFileSync(join(SKILL, 'fixtures', 'tokens', kind, name), 'utf8').match(/^\s*--lightness-exempt-/gm) ?? []).length;
      const printed = (r.stderr.match(/: exempt --/g) ?? []).length;
      const decision = rules.find((x) => x.id === rule)?.exemptions?.decision;
      const names = !name.includes('--exempt-unruled') || findings.some((f) => decision && f.found.includes(`decision ${decision}`));
      const ok = kind === 'green' ? r.status === 0 && printed === exempts : r.status === 1 && names && findings.length > 0 && findings.every((f) => f.rule === rule && f.fix);
      report(ok, `tokens ${rule} ${kind}: ${name}`, `exit ${r.status}: ${r.stderr.trim()} ${findings.map((f) => f.found).join(' | ')}`);
    }
  }
  for (const [name, why] of Object.entries(TOKEN_REFUSALS)) {
    const r = spawnSync(process.execPath, [join(HERE, 'check-tokens.mjs'), join(SKILL, 'fixtures', 'tokens', 'refused', name)], { encoding: 'utf8' });
    report(r.status === 2 && why.test(r.stderr), `tokens refused: ${name}`, `exit ${r.status}: ${r.stderr.trim()}`);
  }
  for (const [name, want] of Object.entries(DECLARED)) {
    const got = declarations(readFileSync(join(SKILL, 'fixtures', 'tokens', 'green', name), 'utf8')).map((d) => `${d.name}:${d.line}`).join(' ');
    report(got === want, `tokens lines: ${name} reads every declaration at the line it starts on`, `read ${got}; want ${want}`);
  }
}

// Each declaration a green fixture writes, as name:line, in order. A form the reader misreads hides the ones after it or shifts their lines.
const DECLARED = {
  'colour.status-lightness--css-syntax.css': '--status-ok:5 --a:6 --status-warn:9 --status-danger:10 --n:11 --m:11 --o:11 --status-failed:12 '
    + '--z:14 --bg:15 --bg2:15 --bg3:15 --e:16 --f:16 --g:16 --status-info:17',
};

// Token files check-tokens cannot judge, and the token or count its refusal must name.
const TOKEN_REFUSALS = {
  'one-token.css': /holds 1 status colour, so no 2 were compared/,
  'one-per-family.css': /holds 2 status colours, so no 2 were compared/,
  'named-colour.css': /:4: cannot read --status-ok: seagreen/,
  'mixed-colour.css': /:4: cannot read --status-ok: color-mix\(/,
  'relative-colour.css': /:4: cannot read --status-ok: rgb\(from/,
  'unknown-variable.css': /:4: cannot read --status-ok: var\(--green-600\)/,
};

// The 2 registry forms: a full row must cite sources, only a file with the vendored header may drop them, and neither names a local path.
const FORM_REDS = { 'full-no-sources.jsonl': /sources must list/, 'vendored-with-sources.jsonl': /carries sources/, 'unknown-form.jsonl': /form 'sanitized' is unknown/,
  'local-path.jsonl': /'\/Users\/me\/notes\/paste\.md' names a local path/ };

function runVendored(rules, out) {
  const dir = join(SKILL, 'fixtures', 'registry');
  const error = (file) => { try { loadRules(file); return ''; } catch (e) { return e.message; } };
  for (const [name, why] of Object.entries(FORM_REDS)) {
    const message = error(join(dir, 'red', name));
    report(why.test(message), `vendored red: ${name} is refused for its reason`, message || 'loaded without an error');
  }
  for (const name of readdirSync(join(dir, 'green'))) report(!error(join(dir, 'green', name)), `vendored green: ${name} loads`, error(join(dir, 'green', name)));
  const file = join(out, 'vendored-rules.jsonl');
  const r = spawnSync(process.execPath, [join(HERE, 'export-registry.mjs'), '--out', file], { encoding: 'utf8' });
  const text = r.status === 0 ? readFileSync(file, 'utf8') : '';
  const message = r.status === 0 ? error(file) : r.stderr;
  const same = !message && loadRules(file).map((x) => x.id).join() === rules.map((x) => x.id).join();
  report(same, 'vendored: export-registry writes every rule in a form the reader loads', message);
  const leaks = ['"sources"', '"why_not_stronger"', '"proposed"', '"status"', '/Users/', '.md'].filter((s) => text.includes(s));
  report(r.status === 0 && !leaks.length, 'vendored: the export carries no sources, reasons, statuses or paths', `found ${leaks.join(', ')}`);
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const want = (part) => !args.only || args.only.has(part);
  mkdirSync(args.out, { recursive: true });
  const rules = loadRules();
  report(true, `registry: rules.jsonl loads, ${rules.length} rows`);
  if (want('tables')) runNode('gen-tables.mjs', ['--check'], 'tables: SKILL.md, references/rules.md and evals/ablation.patch match their sources');
  if (want('tables')) runNode('rules-index.mjs', [SKILL, '--system', 'primitives', '--out', 'SKILL.md', '--check'], 'tables: SKILL.md lists each primitive with the summary in its rules file');
  if (want('entry')) runNode('test-entry.mjs', ['--out', join(args.out, 'entry')], 'entry: each guarded script runs through a symlink');
  if (want('ablation')) runNode('test-ablation.mjs', ['--out', join(args.out, 'ablation')], 'ablation: each eval case loses the rows it grades');
  if (want('static')) runNode('test-static.mjs', ['--out', join(args.out, 'static')], 'static: ui-lint fixtures');
  if (want('source')) runNode('test-source.mjs', ['--out', join(args.out, 'source')], 'source: source-lint fixtures and the primitives type-check');
  if (want('system')) runNode('test-system.mjs', ['--out', join(args.out, 'system')], 'system: rules-drift, rules-index and the scaffold');
  if (want('outtrue')) runNode('test-outtrue.mjs', ['--out', join(args.out, 'outtrue')], 'outtrue: the lint template under Oxlint and ESLint');
  if (want('vendored')) runVendored(rules, args.out);
  if (want('tokens')) runTokens(rules);
  if (BROWSER.some(want)) {
    const server = await serve(args.out);
    let page;
    try {
      page = await openBrowser({ scratch: args.out });
      const ctx = { page, server, out: args.out, rules, report };
      await page.open('about:blank', { settle: 0 });
      const declared = {};
      for (const profile of ['app', 'deck']) declared[profile] = (await page.evaluate(call({ profile, list: true }))).checks;
      if (want('registry')) checkRegistry(rules, declared);
      if (want('deck')) await runCases(ctx, deckCases, 'deck');
      if (want('app')) await runCases(ctx, [...appCases, ...textCases, ...layoutCases], 'app');
      if (want('routes')) await runRoutes(ctx, routeCases);
      if (want('drive')) await runDrive(ctx, driveCases);
      if (want('baseline')) await runBaseline(ctx);
      if (want('diversity')) await runDiversity(ctx, designCases);
      if (want('primitives')) await runPrimitives(ctx);
    } finally {
      try { await page?.close(); } finally { await server.close(); }
    }
  }
  const failed = results.filter((p) => !p).length;
  console.log(`\n${results.length - failed} of ${results.length} passed`);
  process.exitCode = failed ? 1 : 0;
}

main().catch((e) => { console.error(e.stack || e.message); process.exitCode = 2; });
