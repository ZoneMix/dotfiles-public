#!/usr/bin/env node
// A unit test on a token file: every pair of status colours in a family must stay apart in lightness under colour-vision simulation.
// Usage: node check-tokens.mjs FILE.css... [--match REGEX] [--json]
// REGEX names status tokens, with its first group as the family; by default --status-* and --severity-*, with an optional --color- prefix.
// A pair named in a --lightness-exempt-* property is skipped and printed to stderr on every run, only when its 2 roles,
// such as status-info for --color-status-info, are a pair the registry row's exemptions allow. Any other exemption fails,
// and so does one for a pair no family holds. Exits 2 when it could not judge the file: a status colour it cannot read, or no 2 to compare.
import { readFileSync } from 'node:fs';
import { parseArgs } from 'node:util';
import { SIMULATIONS, lightness, parseColour, simulate } from './lib/colour.mjs';
import { isEntry } from './lib/entry.mjs';
import { rulesFor } from './lib/registry.mjs';
import { declarations, inScheme, substitute } from './lib/tokens.mjs';

const RULE = 'colour.status-lightness';
const MIN_GAP = 0.1;
const DEFAULT_MATCH = '^--(?:color-)?(status|severity)-([a-z0-9-]+)$';

// A token's role, its family and level such as status-info, whatever prefix the design gives the name.
// The level is the match's second group, or else what follows the family in the name.
function roleOf(name, pattern) {
  const m = pattern.exec(name);
  if (!m?.[1]) return null;
  const at = name.lastIndexOf(`${m[1]}-`);
  const level = m[2] ?? (at < 0 ? '' : name.slice(at + m[1].length + 1));
  return level ? `${m[1]}-${level}` : null;
}

// A value that is plainly no colour, such as a label, a length or a duration, which a status token may also hold.
const NOT_COLOUR = /^(?:$|["'\d.+-]|(?:calc|min|max|clamp|url|steps|cubic-bezier)\()/i;
const READS = 'hex, rgb(), hsl(), oklch() or oklab()';

// A declaration's value with its var() references read from its own context first, then from any context.
const resolver = (decls) => (d) => substitute(d.value, (name) => (decls.find((x) => x.name === name && x.context === d.context) ?? decls.find((x) => x.name === name))?.value);

export function checkFile(file, match = DEFAULT_MATCH, ruled = { decision: '', pairs: [] }) {
  const decls = declarations(readFileSync(file, 'utf8'));
  const pattern = new RegExp(match);
  const resolve = resolver(decls);
  const groups = new Map();
  const unread = [];
  const roles = decls.map((d) => ({ d, family: pattern.exec(d.name)?.[1], value: resolve(d) })).filter((r) => {
    if (r.family && r.value === null) unread.push(r.d);
    return r.family && r.value !== null && !NOT_COLOUR.test(r.value);
  });
  const split = new Set(roles.filter((r) => r.value.includes('light-dark(')).map((r) => `${r.d.context}\u0000${r.family}`));
  for (const { d, family, value } of roles) {
    const base = `${d.context}\u0000${family}`;
    for (const scheme of split.has(base) ? ['light', 'dark'] : [null]) {
      const rgb = parseColour(inScheme(value, scheme));
      if (!rgb) { unread.push(d); continue; }
      const key = `${base}\u0000${scheme}`;
      if (!groups.has(key)) groups.set(key, []);
      const list = groups.get(key);
      if (!list.some((x) => x.name === d.name)) list.push({ ...d, context: scheme ? `${d.context} in ${scheme}` : d.context, rgb });
    }
  }
  if (unread.length) return { error: `${unread.map((d) => `${file}:${d.line}: cannot read ${d.name}: ${d.value}`).join('\n')}\nwrite each as ${READS}, or as a var() this file sets, or pass a --match that leaves it out` };
  if (!groups.size) return { error: `${file}: no status colours match ${match}; name them --status-* or --severity-*, or pass --match` };
  if (![...groups.values()].some((list) => list.length > 1)) {
    const n = new Set([...groups.values()].flat().map((t) => t.name)).size;
    return { error: `${file}: holds ${n} status colour${n === 1 ? '' : 's'}, so no 2 were compared; pass the file that holds the whole family, or a --match that puts them in 1` };
  }
  const { exempt, malformed } = exemptions(decls, file, (name) => roleOf(name, pattern), ruled);
  const findings = [...malformed];
  for (const list of groups.values()) {
    for (const [i, a] of list.entries()) for (const b of list.slice(i + 1)) {
      const ex = exempt.get(pairKey(a.name, b.name));
      for (const [name, matrix] of Object.entries(SIMULATIONS)) {
        const gap = Math.abs(lightness(simulate(a.rgb, matrix)) - lightness(simulate(b.rgb, matrix)));
        if (ex) { ex.held = true; ex.gap = Math.min(ex.gap, gap); } else if (gap < MIN_GAP) findings.push({ file, line: b.line, rule: RULE, found: `${a.name} and ${b.name} in ${a.context} differ by ${gap.toFixed(3)} in lightness under ${name}, under ${MIN_GAP}` });
      }
    }
  }
  const stray = [...exempt.values()].filter((ex) => !ex.held);
  findings.push(...stray.map((ex) => ({ file, line: ex.line, rule: RULE, found: `${ex.name} exempts ${ex.pair.join(' and ')}, which no family holds together` })));
  return { findings, exempted: [...exempt.values()].filter((ex) => ex.held) };
}

// A pair the file exempts by name: --lightness-exempt-<id>: --token-a --token-b "reason";
const EXEMPT = /^--lightness-exempt-[\w-]+$/;
const pairKey = (a, b) => [a, b].sort().join(' ');

// The exemptions a file declares, keeping only those whose 2 roles are a pair the ruling allows.
function exemptions(decls, file, role, ruled) {
  const exempt = new Map();
  const malformed = [];
  const allowed = new Set(ruled.pairs.map(([a, b]) => pairKey(a, b)));
  const named = ruled.pairs.map(([a, b]) => `${a} with ${b}`).join(' and ') || 'no pair';
  for (const d of decls.filter((x) => EXEMPT.test(x.name))) {
    const m = /^(--[\w-]+)\s+(--[\w-]+)\s+"([^"]+)"$/.exec(d.value.trim());
    const roles = m && [role(m[1]), role(m[2])];
    if (!m) malformed.push({ file, line: d.line, rule: RULE, found: `${d.name} must read --token-a --token-b "reason"` });
    else if (!roles.every(Boolean) || !allowed.has(pairKey(...roles))) {
      malformed.push({ file, line: d.line, rule: RULE, found: `${d.name} exempts ${m[1]} and ${m[2]}, roles ${roles.map((r) => r ?? 'unknown').join(' and ')}, which decision ${ruled.decision || 'none'} does not allow; it allows only ${named}` });
    } else exempt.set(pairKey(m[1], m[2]), { name: d.name, line: d.line, pair: [m[1], m[2]], reason: m[3], gap: Infinity, held: false });
  }
  return { exempt, malformed };
}

function main() {
  const { values, positionals } = parseArgs({ allowPositionals: true, options: { match: { type: 'string' }, json: { type: 'boolean' } } });
  if (!positionals.length) { console.error('usage: check-tokens.mjs FILE.css... [--match REGEX] [--json]'); process.exitCode = 2; return; }
  const row = rulesFor('check-tokens').get(RULE);
  if (!row?.fix) { console.error(`rules.jsonl gives no row ${RULE} to check-tokens; add it or drop this check`); process.exitCode = 2; return; }
  const { fix } = row;
  const findings = [];
  for (const file of positionals) {
    const r = checkFile(file, values.match, row.exemptions);
    if (r.error) { console.error(r.error); process.exitCode = 2; return; }
    findings.push(...r.findings.map((f) => ({ ...f, fix })));
    for (const ex of r.exempted) console.error(`${file}:${ex.line}: ${RULE}: exempt ${ex.pair.join(' and ')}, at least ${ex.gap.toFixed(3)} apart: ${ex.reason}`);
  }
  if (values.json) console.log(JSON.stringify(findings, null, 2));
  else for (const f of findings) console.log(`${f.file}:${f.line}: ${f.rule}: ${f.found}; fix: ${f.fix}`);
  process.exitCode = findings.length ? 1 : 0;
}

if (isEntry(import.meta.url)) main();
