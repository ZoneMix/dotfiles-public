#!/usr/bin/env node
// Runs ui-lint over the red and green fixture projects for Tailwind 3 and 4 and checks each file trips exactly its rule, or nothing.
import { spawnSync } from 'node:child_process';
import { copyFileSync, cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { basename, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { rulesFor } from './lib/registry.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const UI_LINT = join(HERE, 'ui-lint.mjs');
const FIXTURES = join(HERE, '..', 'fixtures', 'static');
const INSTALLS = {
  3: ['UI_GATES_TW3', '<a Tailwind 3 project>'],
  4: ['UI_GATES_TW4', '<a Tailwind 4 project>'],
};
const RULES = rulesFor('ui-lint');
let failed = 0;

function report(ok, label, why) {
  if (!ok) failed++;
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}${ok || !why ? '' : `: ${why}`}`);
}

function installs() {
  const problems = Object.values(INSTALLS).filter(([name]) => !process.env[name] || !existsSync(join(process.env[name], 'node_modules')))
    .map(([name, example]) => `${name} must name a project dir with node_modules, such as ${name}=${example}`);
  if (problems.length) { console.error(problems.join('\n')); process.exit(2); }
}

function scratchProject(out, major, linked) {
  const dir = join(out, `v${major}${linked ? '' : '-unlinked'}`);
  rmSync(dir, { recursive: true, force: true });
  cpSync(join(FIXTURES, `v${major}`), dir, { recursive: true });
  if (linked) symlinkSync(join(process.env[INSTALLS[major][0]], 'node_modules'), join(dir, 'node_modules'));
  return dir;
}

const lint = (dir, ...args) => spawnSync(process.execPath, [UI_LINT, dir, ...args], { encoding: 'utf8' });

const ruleOf = (file) => basename(file).replace(/\.[a-z]+$/, '').split('--')[0];

// A red finding points at the line that holds what it names: the candidate or the property before its colon.
function pointsAtSource(dir, f) {
  const line = readFileSync(join(dir, f.file), 'utf8').split('\n')[f.line - 1] ?? '';
  return line.includes(f.found.split(/[\s:]/)[0]);
}

function checkFile(dir, major, file, kind, findings) {
  const rule = ruleOf(file);
  const mine = findings.filter((f) => f.file === file);
  const label = `${major} ${rule} ${kind} ${file}`;
  if (!RULES.has(rule)) return report(false, label, `no ui-lint rule ${rule} in rules.jsonl`);
  if (kind === 'green') return report(mine.length === 0, label, mine.map((f) => `${f.rule}: ${f.found}`).join(' | '));
  const wrong = mine.filter((f) => f.rule !== rule || f.fix !== RULES.get(rule).fix || !pointsAtSource(dir, f));
  report(mine.length > 0 && wrong.length === 0, label, mine.length ? wrong.map((f) => `${f.file}:${f.line} ${f.rule}: ${f.found}`).join(' | ') : 'no finding');
}

function checkProject(out, major) {
  const dir = scratchProject(out, major, true);
  const run = lint(dir, '--json');
  if (run.status !== 1) return report(false, `${major} run`, `exit ${run.status}: ${run.stderr.trim()}`);
  const findings = JSON.parse(run.stdout);
  const seen = { red: new Set(), green: new Set() };
  for (const kind of ['red', 'green']) {
    for (const name of readdirSync(join(dir, 'src', kind)).sort()) {
      const file = `src/${kind}/${name}`;
      seen[kind].add(ruleOf(file));
      checkFile(dir, major, file, kind, findings);
    }
  }
  const strays = findings.filter((f) => !/^src\/(red|green)\//.test(f.file));
  report(strays.length === 0, `${major} other-files green`, strays.map((f) => `${f.file}:${f.line} ${f.rule}: ${f.found}`).join(' | '));
  for (const rule of RULES.keys()) for (const kind of ['red', 'green']) if (!seen[kind].has(rule)) report(false, `${major} ${rule} ${kind}`, 'no fixture file');
}

function checkBaseline(out) {
  const dir = join(out, 'v3');
  const base = (name) => join(dir, 'baseline', name);
  const withBaseline = (file, ...extra) => lint(dir, '--src', 'baseline/src', '--baseline', file, ...extra);
  const at = withBaseline(base('at.json'));
  report(at.status === 0 && !at.stdout.trim(), '3 baseline at', `exit ${at.status}`);
  const above = withBaseline(base('above.json'));
  report(above.status === 1 && above.stdout.trim().split('\n').length === 2 && /over the 1/.test(above.stderr), '3 baseline above', `exit ${above.status}: ${above.stderr.trim()}`);
  const below = withBaseline(base('below.json'));
  report(below.status === 1 && /lower it in .* to 2/.test(below.stderr), '3 baseline below', `exit ${below.status}: ${below.stderr.trim()}`);
  copyFileSync(base('above.json'), base('refuse.json'));
  const refuse = withBaseline(base('refuse.json'), '--write-baseline');
  const kept = JSON.parse(readFileSync(base('refuse.json'), 'utf8'))['baseline/src/off-scale.html']['spacing.scale'];
  report(refuse.status === 1 && kept === 1, '3 baseline write-refuses-rise', `exit ${refuse.status}, count ${kept}`);
  copyFileSync(base('below.json'), base('shrink.json'));
  const shrink = withBaseline(base('shrink.json'), '--write-baseline');
  const lowered = JSON.parse(readFileSync(base('shrink.json'), 'utf8'))['baseline/src/off-scale.html']['spacing.scale'];
  report(shrink.status === 0 && lowered === 2, '3 baseline write-shrinks', `exit ${shrink.status}, count ${lowered}`);
  checkFirstCounts(dir, base);
}

// The $counted list: a rule it does not hold may start counting, and every rule it holds only shrinks.
function checkFirstCounts(dir, base) {
  const FILE = 'baseline/first/off-scale.html';
  const write = (name) => {
    const run = base(`${name}-run.json`);
    copyFileSync(base(`${name}.json`), run);
    const r = lint(dir, '--src', 'baseline/first', '--baseline', run, '--write-baseline');
    return { r, before: readFileSync(base(`${name}.json`), 'utf8'), after: readFileSync(run, 'utf8'), saved: JSON.parse(readFileSync(run, 'utf8')) };
  };
  const first = write('first-count');
  report(first.r.status === 0 && first.saved[FILE]['colour.default-palette'] === 1 && first.saved.$counted.includes('colour.default-palette')
    && /colour\.default-palette: first count 1 in 1 file\b/.test(first.r.stderr), '3 baseline first-count of an uncounted rule is written and printed', `exit ${first.r.status}: ${first.r.stderr.trim()}`);
  const rise = write('counted-rise');
  report(rise.r.status === 1 && rise.after === rise.before && !/first count/.test(rise.r.stderr), '3 baseline counted rise refuses and writes nothing', `exit ${rise.r.status}: ${rise.r.stderr.trim()}`);
  const restart = write('counted-restart');
  report(restart.r.status === 1 && restart.after === restart.before && /colour\.default-palette has 1, over the 0/.test(restart.r.stderr), '3 baseline counted rule cannot restart from 0', `exit ${restart.r.status}: ${restart.r.stderr.trim()}`);
  const drop = write('counted-drop');
  report(drop.r.status === 0 && drop.saved[FILE]['spacing.scale'] === 2 && !/first count/.test(drop.r.stderr), '3 baseline counted drop is written', `exit ${drop.r.status}: ${drop.r.stderr.trim()}`);
}

function checkLoadError(out) {
  const dir = scratchProject(out, 4, false);
  const run = lint(dir);
  report(run.status === 2 && /tailwindcss/.test(run.stderr) && run.stderr.includes(dir), '4 load-error exit-2', `exit ${run.status}: ${run.stderr.trim()}`);
}

const ENTRY = '@import "tailwindcss";\n';
// Folders that leave ui-lint nothing to check, and 1 near miss: a stylesheet with a declaration of its own.
const FOLDERS = [
  { name: 'an empty folder exits 2', major: 3, files: {}, status: 2, says: /src in .* holds 0 files ui-lint reads, so nothing was checked/ },
  { name: 'a folder of files it cannot read exits 2', major: 3, files: { 'App.vue': '<template><p class="p-[13px]">Paid</p></template>\n' }, status: 2, says: /holds 0 files ui-lint reads/ },
  { name: 'only a CSS entry with nothing of its own exits 2', files: { 'app.css': ENTRY, 'App.vue': '<template><p class="p-[13px]">Paid</p></template>\n' }, status: 2, says: /holds no markup, script or CSS declaration/ },
  { name: 'a file under 2 of the --src folders counts once', files: { 'app.css': `${ENTRY}p { margin: 13px; }\n` }, args: ['--src', 'src', '--src', './src/', '--json'], status: 1, says: /^$/, count: 1 },
  { name: 'a stylesheet with a declaration is checked', files: { 'app.css': `${ENTRY}p { margin: 13px; }\n` }, status: 1, says: /^$/ },
];

function checkFolders(out) {
  FOLDERS.forEach((c, i) => {
    const major = c.major ?? 4;
    const dir = join(out, `folders-${i}`);
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(join(dir, 'src'), { recursive: true });
    for (const name of readdirSync(join(FIXTURES, `v${major}`)).filter((n) => /^(?:package\.json|tailwind\.config\..+)$/.test(n))) copyFileSync(join(FIXTURES, `v${major}`, name), join(dir, name));
    for (const [file, text] of Object.entries(c.files)) writeFileSync(join(dir, 'src', file), text);
    symlinkSync(join(process.env[INSTALLS[major][0]], 'node_modules'), join(dir, 'node_modules'));
    const r = lint(dir, ...(c.args ?? []));
    report(r.status === c.status && c.says.test(r.stderr.trim()) && (!c.count || JSON.parse(r.stdout).length === c.count), `${major} folders: ${c.name}`, `exit ${r.status}: ${r.stdout.trim()} ${r.stderr.trim()}`);
  });
}

const { values } = parseArgs({ options: { out: { type: 'string' } } });
if (!values.out) { console.error('usage: test-static.mjs --out <scratch-dir>'); process.exit(2); }
installs();
const out = resolve(values.out);
mkdirSync(out, { recursive: true });
checkProject(out, 3);
checkProject(out, 4);
checkBaseline(out);
checkLoadError(out);
checkFolders(out);
process.exitCode = failed ? 1 : 0;
