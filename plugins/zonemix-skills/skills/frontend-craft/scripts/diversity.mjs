#!/usr/bin/env node
// Fails when 2 designs share 1 structure: the same landmarks in the same places at 1440 by 900, and detail opening in the same place.
// A design whose detail placement it could not measure fails on its own and is compared with no other.
// Usage: node diversity.mjs URL URL... [--tolerance 0.08] [--json] [--scratch DIR]
import { existsSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';
import { setTimeout as sleep } from 'node:timers/promises';
import { openBrowser } from './lib/cdp.mjs';
import { isEntry } from './lib/entry.mjs';
import { rulesFor } from './lib/registry.mjs';

const RULE = 'design.diversity';
export const VIEWPORT = { width: 1440, height: 900 };

const UNMEASURED = {
  'no-row': {
    found: (url) => `no list row in main at ${url}, so where detail opens was not measured`,
    fix: 'pass a URL whose main shows a list, table or feed, such as the page that lists the records',
  },
  'no-change': {
    found: (url) => `clicking the first row of main's first list at ${url} showed nothing new, so where detail opens was not measured`,
    fix: "pass a URL where clicking the first row of main's first list opens that row's detail",
  },
};

const LAYOUT = `(() => {
  const LANDMARK = 'header, nav, main, aside, footer, [role=banner], [role=navigation], [role=main], [role=complementary], [role=contentinfo], [role=search], section[aria-label], [role=region][aria-label]';
  const ROLE = { header: 'banner', nav: 'navigation', main: 'main', aside: 'complementary', footer: 'contentinfo', section: 'region' };
  const shown = (el) => el.getClientRects().length > 0 && getComputedStyle(el).visibility === 'visible';
  const all = [...document.querySelectorAll('body *')];
  window.__fpShown = new Set(all.filter(shown));
  const regions = [...document.querySelectorAll(LANDMARK)].filter((el) => shown(el) && !el.parentElement.closest(LANDMARK)).map((el) => {
    const r = el.getBoundingClientRect();
    const top = Math.max(0, r.top), bottom = Math.min(innerHeight, r.bottom);
    return { role: el.getAttribute('role') || ROLE[el.tagName.toLowerCase()], left: r.left / innerWidth, top: top / innerHeight, width: r.width / innerWidth, height: Math.max(0, bottom - top) / innerHeight };
  }).sort((a, b) => Math.round(a.top * 50) - Math.round(b.top * 50) || a.left - b.left);
  const main = document.querySelector('main, [role=main]');
  const list = main && [...main.querySelectorAll('ul, ol, table, [role=list], [role=grid], [role=table], [role=feed]')].find(shown);
  const row = list && [...list.querySelectorAll('li, tbody tr, [role=row], [role=listitem], [role=article]')].find(shown);
  window.__fpList = list;
  const hit = row && (row.querySelector('a[href], button, [role=link], [role=button]') || row);
  const h = hit && hit.getBoundingClientRect();
  return { regions, click: h ? { x: h.x + h.width / 2, y: h.y + h.height / 2 } : null, url: location.href };
})()`;

const PLACEMENT = `(() => {
  const shown = (el) => el.getClientRects().length > 0 && getComputedStyle(el).visibility === 'visible';
  if ([...document.querySelectorAll('dialog, [aria-modal=true], [role=dialog]')].some((d) => shown(d) && (d.open || d.matches('[aria-modal=true], [role=dialog]')))) return 'overlay';
  const list = window.__fpList;
  const fresh = [...document.querySelectorAll('body *')].filter((el) => shown(el) && !window.__fpShown.has(el));
  if (!list || !list.isConnected || !shown(list)) return 'page';
  const box = list.getBoundingClientRect();
  if (fresh.some((el) => { const r = el.getBoundingClientRect(); return r.left >= box.right - 1 && r.height >= 0.4 * innerHeight; })) return 'side';
  if (fresh.some((el) => list.contains(el))) return 'inline';
  return fresh.length ? 'elsewhere' : null;
})()`;

// The structure of 1 design: its top-level landmarks as fractions of the viewport, and where detail opens,
// or why that went unmeasured.
export async function fingerprint(page, url) {
  await page.open(url, { ...VIEWPORT, settle: 800 });
  const { regions, click } = await page.evaluate(LAYOUT);
  if (!click) return { url, regions, detail: null, unmeasured: 'no-row' };
  await page.mouse('click', click.x, click.y);
  await sleep(600);
  const detail = await page.evaluate(PLACEMENT).catch(() => 'page');
  return detail ? { url, regions, detail } : { url, regions, detail: null, unmeasured: 'no-change' };
}

// True when a and b have the same landmarks in order, every edge and size within tolerance, and detail in 1 place.
export function within(a, b, tolerance = 0.08) {
  if (a.detail !== b.detail || a.regions.length !== b.regions.length) return false;
  return a.regions.every((r, i) => r.role === b.regions[i].role && ['left', 'top', 'width', 'height'].every((k) => Math.abs(r[k] - b.regions[i][k]) <= tolerance));
}

const name = (url) => url.split('/').pop() || url;

// 1 finding per unmeasured design, then 1 per pair of measured designs within tolerance.
export function compareAll(prints, tolerance, fix) {
  const findings = prints.filter((p) => p.unmeasured).map((p) => ({ rule: RULE, found: UNMEASURED[p.unmeasured].found(p.url), fix: UNMEASURED[p.unmeasured].fix }));
  const measured = prints.filter((p) => !p.unmeasured);
  for (let i = 0; i < measured.length; i += 1) {
    for (let j = i + 1; j < measured.length; j += 1) {
      const [a, b] = [measured[i], measured[j]];
      if (within(a, b, tolerance)) findings.push({ rule: RULE, found: `${name(a.url)} and ${name(b.url)} share ${a.regions.map((r) => r.role).join(', ') || 'no landmarks'} within ${tolerance} and open detail as ${a.detail}`, fix });
    }
  }
  return findings;
}

async function main() {
  const { values, positionals } = parseArgs({ allowPositionals: true, options: { tolerance: { type: 'string' }, json: { type: 'boolean' }, scratch: { type: 'string' } } });
  if (positionals.length < 2) { console.error('usage: diversity.mjs URL URL... [--tolerance 0.08] [--json]'); process.exitCode = 2; return; }
  const fix = rulesFor('diversity').get(RULE)?.fix;
  const urls = positionals.map((u) => (existsSync(u) ? pathToFileURL(resolve(u)).href : u));
  const page = await openBrowser({ scratch: values.scratch });
  const prints = [];
  try { for (const url of urls) prints.push(await fingerprint(page, url)); } finally { await page.close(); }
  const findings = compareAll(prints, Number(values.tolerance ?? 0.08), fix);
  if (values.json) console.log(JSON.stringify({ prints, findings }, null, 2));
  else for (const f of findings) console.log(`${f.rule}: ${f.found}; fix: ${f.fix}`);
  process.exitCode = findings.length ? 1 : 0;
}

if (isEntry(import.meta.url)) main().catch((e) => { console.error(e.message); process.exitCode = 2; });
