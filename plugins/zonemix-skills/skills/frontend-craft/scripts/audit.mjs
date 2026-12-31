#!/usr/bin/env node
// Runs check-ui.js in 1 headless page at each viewport, drives the app through its states, adds prose-lint and the
// deck-wide checks, names each fix, and holds the counts to a baseline that may only shrink.
// Usage: node audit.mjs URL... [--profile app|deck] [--viewports 1512x860,390x844] [--people FILE] [--terms FILE]
//        [--rules id,id] [--api /api/] [--no-drive] [--no-reduced] [--no-prose] [--baseline FILE [--write-baseline]]
//        [--json] [--scratch DIR]
//        node audit.mjs --expression '{"profile":"app"}'   prints the expression to evaluate in any driver
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { setTimeout as sleep } from 'node:timers/promises';
import { compare, countBy, readBaseline, underMessage, writeBaseline } from './lib/baseline.mjs';
import { openBrowser } from './lib/cdp.mjs';
import { DRIVE_RULES, interactPass, loadPass } from './lib/drive.mjs';
import { isEntry } from './lib/entry.mjs';
import { loadRules, inProfile } from './lib/registry.mjs';

const read = (file) => readFileSync(new URL(`./${file}`, import.meta.url), 'utf8');
const SOURCE = read('check-ui.js');
const PLUGINS = ['check-deck.js', 'check-text.js', 'check-layout.js'].map(read);
const OWNED_ELSEWHERE = new Set(['emoji', 'middot']);

const route = (url) => (url.startsWith('file:') ? url.split('/').pop() : new URL(url).pathname + new URL(url).hash);
export const call = (opts) => `(${SOURCE})(${JSON.stringify(opts)}, ${PLUGINS.join(', ')})`;

function readList(file) {
  return file ? readFileSync(file, 'utf8').split('\n').map((l) => l.trim()).filter((l) => l && !l.startsWith('#')) : [];
}

// Each text's paragraphs, split at blank lines, with each paragraph's lines joined.
const paragraphs = (text) => text.split(/\n\s*\n/).map((p) => p.replace(/\s*\n\s*/g, ' ').trim()).filter(Boolean);

// Runs prose-lint's github profile over texts, each paragraph apart, and returns [index, rule, message] per problem.
export function proseLint(texts) {
  if (!texts.length) return [];
  const owner = texts.flatMap((t, i) => paragraphs(t).map(() => i));
  const input = texts.flatMap(paragraphs).join('\n\n') + '\n';
  const r = spawnSync('prose-lint', ['--profile', 'github', '--name', 'ui-strings.md'], { input, encoding: 'utf8' });
  if (r.error) throw new Error(`prose-lint did not run (${r.error.code}); put prose-lint on PATH, or pass --no-prose and say the strings went unchecked`);
  return r.stdout.split('\n').filter((line) => !line.endsWith(' [warn]')).map((line) => /^[^:]+:(\d+): ([\w-]+): (.*)$/.exec(line)).filter(Boolean)
    .map(([, n, rule, msg]) => [owner[Math.floor((Number(n) - 1) / 2)], rule, msg])
    .filter(([, rule]) => !OWNED_ELSEWHERE.has(rule));
}

async function auditDeck(page, url, opts) {
  const out = [];
  await page.open(url, { width: 1920, height: 1080, reducedMotion: opts.reducedMotion });
  const count = await page.evaluate(call({ profile: 'deck', rules: [] })).then((r) => r.slides ?? 0);
  if (!count) throw new Error(`${url}: no slides; mark each slide as section.slide or [data-slide]`);
  for (let i = 0; i < count; i += 1) {
    await page.evaluate(`(location.hash = '#${i + 1}', true)`);
    await sleep(opts.slideSettle ?? 600);
    const r = await page.evaluate(call({ ...opts, profile: 'deck', slideIndex: i }));
    if (r.error) throw new Error(`${url}: ${r.error}`);
    const key = `${route(url)}#${i + 1}`;
    out.push({ ...r, key, at: key + (opts.reducedMotion ? ' reduced' : ''), reduced: Boolean(opts.reducedMotion) });
  }
  return out;
}

// Audits 1 URL at 1 viewport and returns raw check-ui results, 1 per page or slide.
export async function auditOnce(page, url, opts) {
  if (opts.profile === 'deck') return auditDeck(page, url, opts);
  const key = `${route(url)}@${opts.width}x${opts.height}`;
  await page.open(url, opts);
  const r = await page.evaluate(call(opts));
  if (r.error) throw new Error(`${url}: ${r.error}`);
  return [{ ...r, key, at: key + (opts.reducedMotion ? ' reduced' : ''), reduced: Boolean(opts.reducedMotion) }];
}

// Drives 1 URL at 1 viewport through load, hover, selection, tab and filter states. rules limits the driver's rules.
export async function drive(page, url, opts) {
  const key = `${route(url)}@${opts.width}x${opts.height}`;
  const found = [...await loadPass(page, url, opts, key), ...await interactPass(page, url, opts, key)];
  return found.filter((f) => !opts.rules || opts.rules.includes(f.rule)).map((f) => ({ key, ...f }));
}

// Turns raw results and driver findings into findings that carry each rule's fix, adding the prose, title, term and note checks.
export function collect(all, { profile, terms = [], prose = true, rules = loadRules(), driven = [] }) {
  const fix = new Map(rules.map((r) => [r.id, r.fix]));
  const findings = [...all.flatMap((r) => r.findings.map((f) => ({ at: r.at, key: r.key, ...f }))), ...driven];
  const results = all.filter((r) => !r.reduced);
  const first = results[0] ?? {};
  if (prose && results.length) {
    const strings = [...new Set(results.flatMap((r) => r.strings))];
    for (const [i, rule, msg] of proseLint(strings)) findings.push({ at: first.at, key: first.key, rule: 'text.prose', text: strings[i]?.slice(0, 40), found: `prose-lint ${rule}: ${msg}` });
    const notes = results.filter((r) => r.note);
    for (const [i, rule, msg] of proseLint(notes.map((r) => r.note))) findings.push({ at: notes[i].at, key: notes[i].key, rule: 'deck.notes', found: `speaker note fails prose-lint ${rule}: ${msg}` });
  }
  if (profile === 'deck' && results.length) {
    const inks = [...new Set(results.map((r) => r.titleColour).filter(Boolean))];
    if (inks.length > 1) findings.push({ at: first.at, key: first.key, rule: 'deck.title-colour', found: `titles use ${inks.length} colours across slides: ${inks.join(', ')}` });
    const shownText = results.flatMap((r) => r.strings).join(' ');
    for (const term of terms) if (!shownText.includes(term)) findings.push({ at: first.at, key: first.key, rule: 'deck.terms', found: `term "${term}" is not shown on any slide` });
  }
  return findings.map((f) => ({ ...f, fix: fix.get(f.rule) ?? 'no rules.jsonl row names this rule; add one' }));
}

export const format = (f) => `${f.at}: ${f.rule}: ${f.found}${f.element ? ` [${f.element}${f.text ? ` "${f.text}"` : ''}${f.source ? ` ${f.source}` : ''}]` : ''}; fix: ${f.fix}`;

// Holds findings to a baseline keyed by route, viewport and rule. Returns the exit code, the messages and the findings to print.
export function applyBaseline(findings, { baseline, write }, rules = []) {
  const current = countBy(findings, (f) => f.key);
  if (write) {
    const { over, first } = writeBaseline(baseline, current, rules);
    const messages = over.map((p) => `${p.key}: ${p.rule} has ${p.count}, over the ${p.allowed} in ${baseline}; audit does not raise a baseline, fix these instead`);
    return { exit: over.length ? 1 : 0, messages: over.length ? messages : [...first, `wrote ${baseline}`], shown: findings.filter((f) => over.some((p) => p.key === f.key && p.rule === f.rule)) };
  }
  const saved = readBaseline(baseline);
  if (!saved) throw new Error(`no baseline at ${baseline}; create it with --write-baseline`);
  const { over, under } = compare(current, saved);
  const messages = [...over.map((p) => `${p.key}: ${p.rule} has ${p.count}, over the ${p.allowed} its baseline in ${baseline} allows`), ...under.map((p) => underMessage(p, baseline))];
  return { exit: over.length || under.length ? 1 : 0, messages, shown: findings.filter((f) => over.some((p) => p.key === f.key && p.rule === f.rule)) };
}

function parseArgs(argv) {
  const args = { urls: [], profile: 'app', viewports: null, reduced: true, prose: true, drive: true, json: false };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    const next = () => argv[++i];
    if (a === '--profile') args.profile = next();
    else if (a === '--viewports') args.viewports = next().split(',').map((v) => v.split('x').map(Number));
    else if (a === '--people') args.people = readList(next());
    else if (a === '--terms') args.terms = readList(next());
    else if (a === '--rules') args.rules = next().split(',');
    else if (a === '--api') args.api = next();
    else if (a === '--no-drive') args.drive = false;
    else if (a === '--no-reduced') args.reduced = false;
    else if (a === '--no-prose') args.prose = false;
    else if (a === '--baseline') args.baseline = resolve(next());
    else if (a === '--write-baseline') args.write = true;
    else if (a === '--json') args.json = true;
    else if (a === '--scratch') args.scratch = next();
    else if (a === '--expression') args.expression = JSON.parse(next());
    else if (a.startsWith('--')) throw new Error(`unknown option ${a}`);
    else args.urls.push(existsSync(a) ? pathToFileURL(resolve(a)).href : a);
  }
  if (args.expression) return args;
  if (!args.urls.length || !['app', 'deck'].includes(args.profile)) throw new Error('usage: node audit.mjs URL... [--profile app|deck] [--viewports WxH,...]');
  if (args.write && !args.baseline) throw new Error('--write-baseline needs --baseline FILE');
  args.viewports ??= args.profile === 'deck' ? [[1920, 1080]] : [[1512, 860], [390, 844]];
  return args;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  if (args.expression) { console.log(call(args.expression)); return; }
  const rules = loadRules();
  const ids = args.rules ?? rules.filter((r) => inProfile(r, args.profile) && (r.checker === 'check-ui' || r.second?.checker === 'check-ui')).map((r) => r.id);
  const drives = args.drive && args.profile === 'app' && (!args.rules || args.rules.some((id) => DRIVE_RULES.includes(id)));
  const page = await openBrowser({ scratch: args.scratch });
  const results = [];
  const driven = [];
  try {
    for (const url of args.urls) {
      const [width, height] = args.viewports[0];
      for (const [w, h] of args.viewports) results.push(...await auditOnce(page, url, { profile: args.profile, width: w, height: h, rules: ids, people: args.people }));
      if (args.reduced) results.push(...await auditOnce(page, url, { profile: args.profile, width, height, reducedMotion: true, rules: ['motion.reduced'] }));
      if (drives) driven.push(...await drive(page, url, { width, height, api: args.api, rules: args.rules }));
    }
  } finally { await page.close(); }
  const findings = collect(results, { profile: args.profile, terms: args.terms, prose: args.prose, rules, driven });
  const { exit, messages, shown } = args.baseline ? applyBaseline(findings, args, ids) : { exit: findings.length ? 1 : 0, messages: [], shown: findings };
  messages.forEach((m) => console.error(m));
  if (args.json) console.log(JSON.stringify(shown, null, 2));
  else { shown.forEach((f) => console.log(format(f))); console.log(`\n${findings.length} finding(s) on ${results.length} page or slide run(s)`); }
  process.exitCode = exit;
}

if (isEntry(import.meta.url)) main().catch((e) => { console.error(e.message); process.exitCode = 2; });
