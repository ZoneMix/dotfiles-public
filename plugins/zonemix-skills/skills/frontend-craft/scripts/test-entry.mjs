#!/usr/bin/env node
// Runs each script that guards its entry through a symlinked copy of the skill, as ~/.agents/skills links it,
// and expects its usage line and exit 2. Also fails on the old guard, which compares import.meta.url with
// process.argv[1] and so never matches through a symlink, leaving the script to exit 0 having done nothing.
// Usage: node test-entry.mjs --out DIR
import { spawnSync } from 'node:child_process';
import { mkdirSync, readFileSync, readdirSync, rmSync, symlinkSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';

const SKILL = fileURLToPath(new URL('..', import.meta.url));
const SCRIPTS = join(SKILL, 'scripts');
const OLD_GUARD = /import\.meta\.url\s*===|process\.argv\[1\]\s*\)?\.href|===\s*import\.meta\.url/;
let failed = 0;

function report(ok, label, why) {
  if (!ok) failed++;
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}${ok || !why ? '' : `: ${why}`}`);
}

const scriptFiles = (dir, sub = '') => readdirSync(join(dir, sub), { withFileTypes: true }).flatMap((e) =>
  (e.isDirectory() ? scriptFiles(dir, join(sub, e.name)) : /\.(mjs|js)$/.test(e.name) ? [join(sub, e.name)] : []));

const { values } = parseArgs({ options: { out: { type: 'string' } } });
if (!values.out) { console.error('usage: test-entry.mjs --out <scratch-dir>'); process.exit(2); }
const out = resolve(values.out);
rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
const link = join(out, 'frontend-craft');
symlinkSync(SKILL, link, 'dir');

const files = scriptFiles(SCRIPTS).filter((f) => f !== 'test-entry.mjs');
const texts = new Map(files.map((f) => [f, readFileSync(join(SCRIPTS, f), 'utf8')]));
for (const [f, text] of texts) {
  report(!OLD_GUARD.test(text), `scripts/${f} has no import.meta.url guard of its own`, 'guard the entry with isEntry(import.meta.url) from scripts/lib/entry.mjs, which compares real paths');
}
const guarded = files.filter((f) => !f.startsWith('lib/') && (OLD_GUARD.test(texts.get(f)) || texts.get(f).includes('isEntry(import.meta.url)')));
report(guarded.length > 0, 'at least 1 script guards its entry', 'none found; the symlink check below tested nothing');
for (const f of guarded) {
  const r = spawnSync(process.execPath, [join(link, 'scripts', f)], { encoding: 'utf8' });
  const usage = /^usage: /im.test(r.stderr);
  report(r.status === 2 && usage, `scripts/${f} run through a symlink prints its usage and exits 2`,
    `exit ${r.status}, stderr '${r.stderr.trim().split('\n')[0] ?? ''}'; a guard that compares the symlinked argv path with the real module path skips main`);
}
process.exitCode = failed ? 1 : 0;
