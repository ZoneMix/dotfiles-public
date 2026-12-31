// The audit driver: puts a page through load, hover, selection, tab and filter states, and reports what changed between them.
import { readFileSync } from 'node:fs';
import { setTimeout as sleep } from 'node:timers/promises';

const RECORD = readFileSync(new URL('../record.js', import.meta.url), 'utf8');
export const DRIVE_RULES = ['layout.no-shift', 'behavior.one-skeleton', 'behavior.url-state', 'speed.budgets'];
export const BUDGET = { lcpMs: 1200, scriptBytes: 300 * 1024, eventMs: 100 };
const HOVER_LIMIT = 20;
const SELECT_LIMIT = 6;
const TRANSITION_MS = 350;

// Boxes of window.__uiGatesTargets[i] and its siblings, as [x, y, width, height] rounded to 0.1 px.
const boxesOf = (i) => `(() => {
  const el = window.__uiGatesTargets[${i}];
  const kin = el.parentElement ? [...el.parentElement.children] : [el];
  return kin.map((k) => { const r = k.getBoundingClientRect(); return [r.x, r.y, r.width, r.height].map((v) => Math.round(v * 10) / 10); });
})()`;

const pick = (selector, limit) => `(() => {
  const shown = (el) => el.getClientRects().length > 0 && getComputedStyle(el).visibility === 'visible';
  const all = [...document.querySelectorAll(${JSON.stringify(selector)})].filter((el) => shown(el) && !el.closest('[data-key-list]'));
  const inView = all.filter((el) => { const r = el.getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight && r.left >= 0 && r.right <= innerWidth; });
  window.__uiGatesTargets = inView.slice(0, ${limit});
  return window.__uiGatesTargets.map((el) => {
    const r = el.getBoundingClientRect();
    const cls = (el.getAttribute('class') || '').trim().split(/\\s+/).filter(Boolean).slice(0, 2).map((c) => '.' + c).join('');
    return { x: r.x + r.width / 2, y: r.y + r.height / 2, name: el.tagName.toLowerCase() + cls, text: el.textContent.trim().replace(/\\s+/g, ' ').slice(0, 30) };
  });
})()`;

const moved = (a, b) => a.length !== b.length || a.some((box, i) => box.some((v, j) => Math.abs(v - b[i][j]) > 0.5));

// Loads url with every response matching opts.api held to each delay, and reports shifts, skeleton chains,
// empty-state flashes and, at the first delay, the paint and script budgets.
export async function loadPass(page, url, opts, at) {
  const findings = [];
  for (const [n, delay] of (opts.delays ?? [100, 1500]).entries()) {
    const removeInit = await page.addInitScript(RECORD);
    const release = await page.holdResponses(opts.api ?? '/api/', delay);
    try {
      await page.open(url, { ...opts, settle: Math.max(delay, BUDGET.lcpMs) + (opts.settle ?? 800) });
      const rec = await page.evaluate('(window.__uiGates.sample(), { shifts: window.__uiGates.shifts, lcp: window.__uiGates.lcp, chain: window.__uiGates.chain, emptySeen: window.__uiGates.emptySeen, emptyNow: window.__uiGates.emptyNow() })');
      const where = `${at} load at ${delay} ms`;
      for (const s of rec.shifts.filter((x) => x.value > 0)) findings.push({ at: where, rule: 'layout.no-shift', found: `layout shift of ${s.value.toPrecision(2)} at ${s.at} ms that moved a box ${s.moved} px${s.recent ? ' (after input)' : ''}`, element: s.from[0] ?? null });
      if (rec.chain) findings.push({ at: where, rule: 'behavior.one-skeleton', found: `a second skeleton appeared at ${rec.chain.at} ms after the first was removed`, element: rec.chain.element });
      if (rec.emptySeen && !rec.emptyNow) findings.push({ at: where, rule: 'behavior.one-skeleton', found: `an empty state showed at ${rec.emptySeen.at} ms, then data replaced it`, element: rec.emptySeen.element });
      if (n === 0) {
        const bytes = await page.evaluate("performance.getEntriesByType('resource').filter((e) => e.initiatorType === 'script').reduce((s, e) => s + (e.encodedBodySize || 0), 0)");
        if (rec.lcp > BUDGET.lcpMs) findings.push({ at: where, rule: 'speed.budgets', found: `largest contentful paint at ${rec.lcp} ms, over ${BUDGET.lcpMs} ms` });
        if (bytes > BUDGET.scriptBytes) findings.push({ at: where, rule: 'speed.budgets', found: `${Math.round(bytes / 1024)} KB of script, over ${BUDGET.scriptBytes / 1024} KB` });
      }
    } finally {
      await release();
      await removeInit();
    }
  }
  return findings;
}

async function boxDiffs(page, targets, act, label, at) {
  const findings = [];
  for (const [i, t] of targets.entries()) {
    const before = await page.evaluate(boxesOf(i));
    await act(t);
    await sleep(TRANSITION_MS);
    const after = await page.evaluate(boxesOf(i));
    if (moved(before, after)) findings.push({ at: `${at} ${label}`, rule: 'layout.no-shift', found: `${label} ${t.name} "${t.text}" moved or resized it or a sibling`, element: t.name });
  }
  return findings;
}

const TAB = "[role=tab]:not([aria-selected=true])";
const FILTER = ['select', 'input[type=checkbox]', 'input[type=radio]', '[aria-pressed]', '[role=radio]', '[role=checkbox]']
  .flatMap((c) => [`[role=search] ${c}`, `[data-filter] ${c}`]).join(', ');

// The state of the first tab or filter: a label to find it again after a reload, and its chosen value.
const stateOf = (kind) => `(() => {
  const shown = (el) => el.getClientRects().length > 0;
  if (${JSON.stringify(kind)} === 'tab') { const t = [...document.querySelectorAll('[role=tab][aria-selected=true]')].find(shown); return t ? t.textContent.trim() : null; }
  const f = [...document.querySelectorAll(${JSON.stringify(FILTER)})].find(shown);
  if (!f) return null;
  return f.matches('select') ? f.value : f.matches('input') ? String(f.checked) : String(f.getAttribute('aria-pressed') ?? f.getAttribute('aria-checked'));
})()`;

const changeSelect = `(() => {
  const f = [...document.querySelectorAll(${JSON.stringify(FILTER)})].find((el) => el.getClientRects().length > 0);
  if (!f || !f.matches('select')) return false;
  const next = [...f.options].find((o) => !o.selected && !o.disabled);
  if (!next) return false;
  Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value').set.call(f, next.value);
  f.dispatchEvent(new Event('input', { bubbles: true }));
  f.dispatchEvent(new Event('change', { bubbles: true }));
  return true;
})()`;

async function urlState(page, url, opts, at, kind) {
  await page.open(url, opts);
  const targets = await page.evaluate(pick(kind === 'tab' ? TAB : FILTER, 1));
  if (!targets.length) return [];
  const before = await page.evaluate('location.href');
  if (!(kind === 'filter' && await page.evaluate(changeSelect))) await page.mouse('click', targets[0].x, targets[0].y);
  await sleep(TRANSITION_MS);
  const chosen = await page.evaluate(stateOf(kind));
  const after = await page.evaluate('location.href');
  const where = `${at} ${kind}`;
  if (after === before) return [{ at: where, rule: 'behavior.url-state', found: `changing the ${kind} ${targets[0].name} "${targets[0].text}" left the URL unchanged`, element: targets[0].name }];
  await page.open(after, opts);
  const restored = await page.evaluate(stateOf(kind));
  return restored === chosen ? [] : [{ at: where, rule: 'behavior.url-state', found: `after a reload the ${kind} shows "${restored}", not the chosen "${chosen}"`, element: targets[0].name }];
}

// Hovers and selects the page's items, then tests tabs and filters against the URL, and reports slow events.
export async function interactPass(page, url, opts, at) {
  const removeInit = await page.addInitScript(RECORD);
  try {
    await page.open(url, opts);
    const hoverable = await page.evaluate(pick('li, tr, [role=row], [role=listitem], a[href], button, [role=tab], [role=option], [role=menuitem]', HOVER_LIMIT));
    const findings = await boxDiffs(page, hoverable, (t) => page.mouse('move', t.x, t.y), 'hovering', at);
    await page.mouse('move', 0, 0);
    const selectable = await page.evaluate(pick('[role=tab]:not([aria-selected=true]), [role=option]:not([aria-selected=true]), [aria-pressed=false]', SELECT_LIMIT));
    findings.push(...await boxDiffs(page, selectable, (t) => page.mouse('click', t.x, t.y), 'selecting', at));
    const events = await page.evaluate('window.__uiGates.events');
    const slow = [...new Map(events.filter((x) => x.duration > BUDGET.eventMs).map((e) => [`${e.target} ${e.duration}`, e])).values()];
    for (const e of slow) findings.push({ at: `${at} input`, rule: 'speed.budgets', found: `${e.name} took ${e.duration} ms, over ${BUDGET.eventMs} ms`, element: e.target });
    for (const kind of ['tab', 'filter']) findings.push(...await urlState(page, url, opts, at, kind));
    return findings;
  } finally { await removeInit(); }
}
