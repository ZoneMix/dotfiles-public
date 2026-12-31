#!/usr/bin/env node
// Runs source-lint over the red and green fixtures, checks its baseline and load error, type-checks the primitives and builds their demo.
import { spawnSync } from 'node:child_process';
import { copyFileSync, cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { bundleDemo, gatesInstall, stageDemo } from './lib/bundle-demo.mjs';
import { rulesFor } from './lib/registry.mjs';
import { projectResolver } from './lib/tailwind.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const SOURCE_LINT = join(HERE, 'source-lint.mjs');
const FIXTURES = join(HERE, '..', 'fixtures', 'source');
const RULES = rulesFor('source-lint');
const RED_MARK = /\/[/*] red\b/;
let failed = 0;

function report(ok, label, why) {
  if (!ok) failed++;
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}${ok || !why ? '' : `: ${why}`}`);
}

function scratchProject(out, linked) {
  const dir = join(out, linked ? 'source' : 'source-unlinked');
  rmSync(dir, { recursive: true, force: true });
  cpSync(FIXTURES, dir, { recursive: true });
  mkdirSync(join(dir, 'box', 'primitives'));
  copyFileSync(join(HERE, '..', 'primitives', 'Box.tsx'), join(dir, 'box', 'primitives', 'Box.tsx'));
  if (linked) symlinkSync(join(gatesInstall(), 'node_modules'), join(dir, 'node_modules'));
  return dir;
}

const lint = (dir, ...args) => spawnSync(process.execPath, [SOURCE_LINT, dir, ...args], { encoding: 'utf8' });

const ruleOf = (file) => basename(file).replace(/\.[a-z]+$/, '').split('--')[0];

function filesUnder(root, dir) {
  return readdirSync(join(root, dir), { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))
    .flatMap((e) => (e.isDirectory() ? filesUnder(root, join(dir, e.name)) : [join(dir, e.name)]));
}

// The 1-based lines a red fixture marks with a `red` comment: where its findings must point.
function markedLines(dir, file) {
  return readFileSync(join(dir, file), 'utf8').split('\n').flatMap((line, i) => (RED_MARK.test(line) ? [i + 1] : []));
}

const sameSet = (a, b) => a.length === b.length && a.every((x) => b.includes(x));
const describe = (list) => list.map((f) => `${f.file}:${f.line} ${f.rule}: ${f.found}`).join(' | ');

function checkFile(dir, file, kind, findings) {
  const rule = ruleOf(file);
  const mine = findings.filter((f) => f.file === file);
  const label = `${rule} ${kind} ${file}`;
  if (!RULES.has(rule)) return report(false, label, `no source-lint rule ${rule} in rules.jsonl`);
  if (kind === 'green') return report(mine.length === 0, label, describe(mine));
  const wrong = mine.filter((f) => f.rule !== rule || f.fix !== RULES.get(rule).fix);
  const lines = [...new Set(mine.map((f) => f.line))];
  const marked = markedLines(dir, file);
  const why = !mine.length ? 'no finding' : wrong.length ? describe(wrong) : `found lines ${lines.join(', ')}, marked lines ${marked.join(', ')}`;
  report(mine.length > 0 && wrong.length === 0 && marked.length > 0 && sameSet(lines, marked), label, why);
}

// The fixture trees: the plain one has no Box, and the box one holds the shipped Box, whose presence turns layout.box on.
const TREES = [{ base: '', primitives: 'green/primitives' }, { base: 'box', primitives: 'box/primitives' }];

function checkFixtures(out) {
  const dir = scratchProject(out, true);
  const seen = { red: new Set(), green: new Set() };
  for (const { base, primitives } of TREES) {
    const run = lint(dir, '--src', join(base, 'red'), '--src', join(base, 'green'), '--primitives', primitives, '--json');
    if (run.status !== 1) return report(false, `fixtures run ${base}`, `exit ${run.status}: ${run.stderr.trim()}`);
    const findings = JSON.parse(run.stdout);
    for (const kind of ['red', 'green']) {
      for (const file of filesUnder(dir, join(base, kind))) {
        seen[kind].add(ruleOf(file));
        checkFile(dir, file, kind, findings);
      }
    }
  }
  for (const rule of RULES.keys()) for (const kind of ['red', 'green']) if (!seen[kind].has(rule)) report(false, `${rule} ${kind}`, 'no fixture file');
  const text = lint(dir, '--src', 'red').stdout.trim().split('\n')[0] ?? '';
  report(/^red\/\S+:\d+: [a-z.-]+: .+; fix: .+$/.test(text), 'text output format', text);
}

function checkBaseline(out) {
  const dir = join(out, 'source');
  const base = (name) => join(dir, 'baseline', name);
  const withBaseline = (file, ...extra) => lint(dir, '--src', 'baseline/src', '--baseline', file, ...extra);
  const counted = (file) => JSON.parse(readFileSync(file, 'utf8'))['baseline/src/status.tsx']['colour.status-word'];
  const at = withBaseline(base('at.json'));
  report(at.status === 0 && !at.stdout.trim(), 'baseline at', `exit ${at.status}`);
  const above = withBaseline(base('above.json'));
  report(above.status === 1 && above.stdout.trim().split('\n').length === 2 && /over the 1/.test(above.stderr), 'baseline above', `exit ${above.status}: ${above.stderr.trim()}`);
  const below = withBaseline(base('below.json'));
  report(below.status === 1 && /lower it in .* to 2/.test(below.stderr), 'baseline below', `exit ${below.status}: ${below.stderr.trim()}`);
  copyFileSync(base('above.json'), base('refuse.json'));
  const refuse = withBaseline(base('refuse.json'), '--write-baseline');
  report(refuse.status === 1 && counted(base('refuse.json')) === 1, 'baseline write-refuses-rise', `exit ${refuse.status}, count ${counted(base('refuse.json'))}`);
  copyFileSync(base('below.json'), base('shrink.json'));
  const shrink = withBaseline(base('shrink.json'), '--write-baseline');
  report(shrink.status === 0 && counted(base('shrink.json')) === 2, 'baseline write-shrinks', `exit ${shrink.status}, count ${counted(base('shrink.json'))}`);
}

function checkLoadError(out) {
  const dir = scratchProject(out, false);
  const run = lint(dir, '--src', 'red');
  report(run.status === 2 && /typescript/.test(run.stderr) && /install/.test(run.stderr) && run.stderr.includes(dir), 'missing-typescript exit-2', `exit ${run.status}: ${run.stderr.trim()}`);
}

function checkBoxList(out) {
  const dir = scratchProject(out, true);
  const box = join(dir, 'box', 'primitives', 'Box.tsx');
  const text = readFileSync(box, 'utf8');
  const run = (list) => {
    writeFileSync(box, text.replace(/BOX_ELEMENTS = \[/, `BOX_ELEMENTS = ${list}`));
    return lint(dir, '--src', 'box/green', '--primitives', 'box/primitives');
  };
  const wider = run("['span', ");
  report(wider.status === 1 && /is a raw span/.test(wider.stdout), 'an element added to BOX_ELEMENTS is banned raw', `exit ${wider.status}: ${wider.stdout.trim()}`);
  const unread = run("Object.keys({ div: 1 }) || [");
  report(unread.status === 2 && /declares BOX_ELEMENTS/.test(unread.stderr), 'a BOX_ELEMENTS list it cannot read exits 2', `exit ${unread.status}: ${unread.stderr.trim()}`);
}

const SHARED = 'src/design-system/components';
const PAGE = { 'src/page.tsx': "import { Badge } from './design-system/components/Badge';\n\nexport const Page = () => <div><Badge className=\"bg-card\">Paid</Badge></div>;\n" };
const BADGE = { [`${SHARED}/Badge.tsx`]: 'export const Badge = (p: { className?: string; children: string }) => <b {...p} />;\n' };
const BOX = { [`${SHARED}/Box.tsx`]: readFileSync(join(HERE, '..', 'primitives', 'Box.tsx'), 'utf8') };

// What source-lint does by itself with the folders a project has: which it takes for the shared components, and what it refuses.
const FOLDERS = [
  { name: "the scaffold's components folder is found with no --primitives", files: { ...PAGE, ...BADGE, ...BOX }, status: 1, out: /layout\.box: .*raw div[\s\S]*system\.no-restyle: .*restyles Badge/, err: /^$/ },
  { name: 'a components folder with no Box says layout.box did not run', files: { ...PAGE, ...BADGE }, status: 1, out: /^(?!.*layout\.box).*system\.no-restyle/, err: /layout\.box did not run, since no component in src\/design-system\/components declares BOX_ELEMENTS/ },
  { name: 'a project with no shared components says which 2 rules did not run', files: PAGE, status: 0, out: /^$/, err: /system\.no-restyle and layout\.box did not run, since the project has no src\/primitives or src\/design-system\/components/ },
  { name: 'a --primitives folder that is not there exits 2', files: { ...PAGE, ...BADGE }, args: ['--primitives', 'src/primitves'], status: 2, out: /^$/, err: /has no src\/primitves, so --primitives names no components/ },
  { name: 'an empty folder exits 2', files: { 'src/.keep': '' }, status: 2, out: /^$/, err: /src in .* holds 0 scripts, so nothing was checked/ },
  { name: 'a folder of files it cannot read exits 2', files: { 'src/App.vue': '<template><p>Paid</p></template>\n', 'src/app.css': 'p { color: red }\n' }, status: 2, out: /^$/, err: /holds 0 scripts/ },
];

function checkFolders(out) {
  FOLDERS.forEach((c, i) => {
    const dir = join(out, `folders-${i}`);
    rmSync(dir, { recursive: true, force: true });
    for (const [file, text] of Object.entries(c.files)) { mkdirSync(dirname(join(dir, file)), { recursive: true }); writeFileSync(join(dir, file), text); }
    copyFileSync(join(FIXTURES, 'package.json'), join(dir, 'package.json'));
    symlinkSync(join(gatesInstall(), 'node_modules'), join(dir, 'node_modules'));
    const r = lint(dir, ...(c.args ?? []));
    report(r.status === c.status && c.out.test(r.stdout.trim()) && c.err.test(r.stderr.trim()), `folders: ${c.name}`, `exit ${r.status}: ${r.stdout.trim()} ${r.stderr.trim()}`);
  });
}

function checkTypes(out) {
  const src = stageDemo(join(out, 'types'));
  const tsc = join(projectResolver(gatesInstall()).find('typescript').dir, 'bin', 'tsc');
  const files = [...filesUnder(src, 'primitives').filter((f) => !f.endsWith('.md')), 'fixtures/primitives/demo.tsx', 'fixtures/primitives/box-types.tsx'];
  const run = spawnSync(process.execPath, [tsc, '--noEmit', '--strict', '--jsx', 'react-jsx', '--target', 'es2022', '--module', 'esnext',
    '--moduleResolution', 'bundler', '--lib', 'es2022,dom,dom.iterable', ...files], { cwd: src, encoding: 'utf8' });
  report(run.status === 0, 'primitives and demo type-check strict, and Box refuses every value off its tokens', `exit ${run.status}: ${(run.stdout + run.stderr).trim()}`);
}

async function checkDemo(out) {
  const html = await bundleDemo(join(out, 'demo'));
  const dist = join(out, 'demo', 'dist');
  const scripts = existsSync(html) ? [...readFileSync(html, 'utf8').matchAll(/<script[^>]+src="\.\/([^"]+)"/g)].map((m) => join(dist, m[1])) : [];
  report(scripts.length === 1 && existsSync(scripts[0]), 'demo builds with relative assets', `${relative(out, html)}: scripts ${scripts.join(', ') || 'none'}`);
  const bundle = scripts.length ? readFileSync(scripts[0], 'utf8') : '';
  const fix = RULES.get('behavior.no-nested-modals').fix;
  report(bundle.includes(fix), 'demo Dialog refusal names the registry fix', 'the built bundle lacks the no-nested-modals fix');
}

const { values } = parseArgs({ options: { out: { type: 'string' } } });
if (!values.out) { console.error('usage: test-source.mjs --out <scratch-dir>'); process.exit(2); }
try { gatesInstall(); } catch (e) { console.error(e.message); process.exit(2); }
const out = resolve(values.out);
mkdirSync(out, { recursive: true });
checkFixtures(out);
checkBaseline(out);
checkLoadError(out);
checkBoxList(out);
checkFolders(out);
checkTypes(out);
await checkDemo(out);
process.exitCode = failed ? 1 : 0;
