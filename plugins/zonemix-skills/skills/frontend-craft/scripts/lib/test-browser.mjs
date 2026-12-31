// The browser half of test-gates: runs the app, deck, driver, baseline, diversity and primitive fixtures in 1 page.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { auditOnce, applyBaseline, call, collect, drive, format } from '../audit.mjs';
import { compareAll, fingerprint } from '../diversity.mjs';
import { DRIVE_RULES } from './drive.mjs';
import { inProfile } from './registry.mjs';
import { appPage, deckPage, drivePage } from '../../fixtures/page.mjs';

const VIEW = { width: 1280, height: 800 };
const runtimeOwned = (r) => r.checker === 'check-ui' || r.second?.checker === 'check-ui';
export const runtimeIds = (rules, profile) => rules.filter((r) => runtimeOwned(r) && inProfile(r, profile)).map((r) => r.id);

// Checks a case's findings: a green has none, and a red has only its rule, each line ending in the case's fix or else the
// registry's, and each saying what the case's found pattern says when it has one.
function judge(report, label, c, findings, rules) {
  const fix = c.fix ?? rules.find((r) => r.id === c.rule)?.fix;
  const lines = findings.map(format);
  if (c.kind === 'green') return report(!findings.length, `${label} ${c.rule} green: ${c.name}`, lines.join('\n     '));
  const wrong = findings.filter((f) => f.rule !== c.rule || (c.found && !c.found.test(f.found)));
  const named = findings.length > 0 && lines.every((l) => l.endsWith(`fix: ${fix}`));
  return report(findings.length > 0 && !wrong.length && named, `${label} ${c.rule} red: ${c.name}`, findings.length ? lines.join('\n     ') : 'no finding; the check missed its red fixture');
}

const write = (file, text) => { mkdirSync(dirname(file), { recursive: true }); writeFileSync(file, text); };

export async function runCases(ctx, cases, profile) {
  const { page, server, out, rules, report } = ctx;
  const ids = runtimeIds(rules, profile);
  for (const [i, c] of cases.entries()) {
    const file = join(out, 'fixtures', profile, `${String(i).padStart(2, '0')}-${c.rule}-${c.kind}.html`);
    write(file, profile === 'deck' ? deckPage(c) : appPage(c));
    const opts = { profile, ...VIEW, rules: ids, people: c.opts?.people, reducedMotion: c.opts?.reducedMotion };
    try {
      const findings = collect(await auditOnce(page, server.url(relative(out, file)), opts), { profile, terms: c.opts?.terms, rules });
      judge(report, profile, c, findings, rules);
    } catch (e) { report(false, `${profile} ${c.rule} ${c.kind}: ${c.name}`, e.message); }
  }
}

export async function runDrive(ctx, cases) {
  const { page, server, out, rules, report } = ctx;
  const dir = join(out, 'fixtures', 'drive');
  for (const [i, c] of cases.entries()) {
    const file = join(dir, `${String(i).padStart(2, '0')}-${c.rule}-${c.kind}.html`);
    write(file, drivePage(c, `api/${i}/`));
    for (const [name, data] of Object.entries(c.api ?? {})) write(join(dir, 'api', String(i), name), JSON.stringify(data));
    for (const [name, text] of Object.entries(c.files ?? {})) write(join(dir, name), text);
    try {
      const driven = await drive(page, server.url(relative(out, file)) + (c.hash ?? ''), { ...VIEW, rules: DRIVE_RULES });
      judge(report, 'drive', c, collect([], { profile: 'app', prose: false, rules, driven }), rules);
    } catch (e) { report(false, `drive ${c.rule} ${c.kind}: ${c.name}`, e.stack || e.message); }
  }
}

// Audits a hash-routed app route by route in 1 page: each route's findings come from its own page, and a route the app
// sends elsewhere fails naming the route instead of being audited as the page it landed on.
export async function runRoutes(ctx, { script, routes, redirect }) {
  const { page, server, out, rules, report } = ctx;
  const file = join(out, 'fixtures', 'routes', 'hash-routes.html');
  write(file, appPage({ rule: 'routes', kind: 'red', html: '', script }));
  const url = server.url(relative(out, file));
  const opts = { profile: 'app', ...VIEW, rules: routes.map((r) => r.rule) };
  for (const [i, { hash, rule }] of routes.entries()) {
    const what = `routes: ${hash} is audited as its own page${i ? `, after ${routes[i - 1].hash}` : ''}`;
    try {
      const findings = collect(await auditOnce(page, url + hash, opts), { profile: 'app', prose: false, rules });
      report(findings.length > 0 && findings.every((f) => f.rule === rule), what, findings.map(format).join('\n     ') || `no ${rule} finding`);
    } catch (e) { report(false, what, e.message); }
  }
  let threw = '';
  try { await auditOnce(page, url + redirect.hash, opts); } catch (e) { threw = e.message; }
  report(redirect.error.test(threw), `routes: ${redirect.hash}, which the app sends to another route, fails naming it`, threw || 'audited without an error');
}

// The runtime baseline: counts by route, viewport and rule, which may only shrink.
export async function runBaseline(ctx) {
  const { page, server, out, rules, report } = ctx;
  const file = join(out, 'fixtures', 'baseline', 'two-submits.html');
  write(file, appPage({ rule: 'baseline', kind: 'red', html: '<button>Submit</button><button>Submit</button>' }));
  const raw = await auditOnce(page, server.url(relative(out, file)), { profile: 'app', ...VIEW, rules: ['text.button-label'] });
  const findings = collect(raw, { profile: 'app', prose: false, rules });
  const key = raw[0].key;
  const base = (name, count) => { const p = join(out, 'fixtures', 'baseline', `${name}.json`); writeFileSync(p, JSON.stringify({ [key]: { 'text.button-label': count } })); return p; };
  const count = (p) => JSON.parse(readFileSync(p, 'utf8'))[key]?.['text.button-label'];
  const at = applyBaseline(findings, { baseline: base('at', 2) });
  report(at.exit === 0 && !at.shown.length, 'baseline: at its count passes', at.messages.join(' | '));
  const above = applyBaseline(findings, { baseline: base('above', 1) });
  report(above.exit === 1 && above.shown.length === 2 && /over the 1/.test(above.messages[0]), 'baseline: above its count fails and prints the findings', above.messages.join(' | '));
  const below = applyBaseline(findings, { baseline: base('below', 3) });
  report(below.exit === 1 && /lower it in .* to 2/.test(below.messages[0]), 'baseline: below its count fails until lowered', below.messages.join(' | '));
  const refuse = base('refuse', 1);
  const r = applyBaseline(findings, { baseline: refuse, write: true });
  report(r.exit === 1 && count(refuse) === 1, 'baseline: --write-baseline refuses a rise', `exit ${r.exit}, count ${count(refuse)}`);
  const shrink = base('shrink', 3);
  const s = applyBaseline(findings, { baseline: shrink, write: true });
  report(s.exit === 0 && count(shrink) === 2, 'baseline: --write-baseline lowers a count', `exit ${s.exit}, count ${count(shrink)}`);
  let threw = '';
  try { applyBaseline(findings, { baseline: join(out, 'fixtures', 'baseline', 'missing.json') }); } catch (e) { threw = e.message; }
  report(/--write-baseline/.test(threw), 'baseline: a missing file names --write-baseline', threw);
}

export async function runDiversity(ctx, cases) {
  const { page, server, out, rules, report } = ctx;
  const fix = rules.find((r) => r.id === 'design.diversity').fix;
  for (const [i, c] of cases.entries()) {
    const prints = [];
    for (const [j, html] of c.designs.entries()) {
      const file = join(out, 'fixtures', 'designs', `${i}-${String.fromCharCode(97 + j)}.html`);
      write(file, html);
      prints.push(await fingerprint(page, server.url(relative(out, file))));
    }
    const findings = compareAll(prints, 0.08, fix).map((f) => ({ ...f, at: 'designs' }));
    judge(report, 'diversity', c, findings, rules);
  }
}

// Clicks the first shown button whose text is label.
async function clickText(page, label) {
  const at = await page.evaluate(`(() => { const b = [...document.querySelectorAll('button')].find((x) => x.textContent.trim() === ${JSON.stringify(label)} && x.getClientRects().length); if (!b) return null; const r = b.getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 }; })()`);
  if (at) await page.mouse('click', at.x, at.y);
  await sleep(300);
  return Boolean(at);
}

// The reference primitives, built into a demo page: it must pass every runtime check and the driver, and refuse a nested modal.
// How the demo's Box is painted, or that the page is blank, which every other check would pass.
const BOX_STYLE = `(() => {
  const el = document.querySelector('[data-demo=box]');
  if (!el) return 'the page is blank';
  const s = getComputedStyle(el);
  const filled = s.backgroundColor === 'rgba(0, 0, 0, 0)' ? 'empty' : 'filled';
  return s.display + ' ' + s.flexDirection + ', gap ' + s.rowGap + ', padding ' + s.paddingLeft + ', border ' + s.borderTopWidth + ', ' + filled;
})()`;

export async function runPrimitives(ctx) {
  const { page, server, out, rules, report } = ctx;
  const bundler = new URL('./bundle-demo.mjs', import.meta.url);
  if (!existsSync(bundler)) return report(false, 'primitives: scripts/lib/bundle-demo.mjs builds the demo', 'missing');
  const { bundleDemo } = await import(bundler.href);
  const index = await bundleDemo(join(out, 'demo'));
  write(join(dirname(index), 'api', 'items.json'), JSON.stringify(['Scope', 'Hosts', 'Findings'].map((name, i) => ({ id: String(i), name }))));
  const url = server.url(relative(out, index));
  const opts = { profile: 'app', ...VIEW, rules: runtimeIds(rules, 'app') };
  const lines = (fs) => fs.map(format).join('\n     ');
  await page.open(url, VIEW);
  const box = await page.evaluate(BOX_STYLE);
  report(box === 'flex column, gap 8px, padding 16px, border 1px, filled', 'primitives: the demo renders, and Box paints its props from the tokens', box);
  const checked = collect(await auditOnce(page, url, opts), { profile: 'app', rules });
  report(!checked.length, 'primitives: the demo passes every app check', lines(checked));
  const driven = collect([], { profile: 'app', prose: false, rules, driven: await drive(page, url, { ...VIEW, rules: DRIVE_RULES }) });
  report(!driven.length, 'primitives: the demo passes the driver', lines(driven));
  await page.open(url, VIEW);
  const opened = await clickText(page, 'Open settings') && await clickText(page, 'Open details');
  const modals = await page.evaluate("[...document.querySelectorAll('dialog')].filter((d) => d.matches(':modal')).length");
  const nested = (await page.evaluate(call({ profile: 'app', rules: ['behavior.no-nested-modals'] }))).findings;
  report(opened && modals === 1 && !nested.length, 'primitives: Dialog refuses a second modal', `clicked both: ${opened}, open modals: ${modals}`);
  const labels = await page.evaluate("[...document.querySelectorAll('[data-severity]')].map((el) => el.textContent.trim())");
  report(labels.length >= 3 && labels.every((t) => /[^\p{L}\s]/u.test(t) && /\p{L}{3}/u.test(t)), 'primitives: Severity shows a symbol and a word', JSON.stringify(labels));
}
