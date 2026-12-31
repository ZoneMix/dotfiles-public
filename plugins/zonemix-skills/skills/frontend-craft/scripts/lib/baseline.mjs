// A baseline of finding counts, { key: { rule: count } }, that may only shrink, with "$counted" listing the rules it has counted.
// A rule the list does not hold, such as a check new since the last write, may get its first counts; every counted rule only shrinks.
// A file written before the list existed counts the rules its entries name.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';

const COUNTED = '$counted';

export function countBy(findings, keyOf) {
  const counts = {};
  for (const f of findings) {
    const key = keyOf(f);
    counts[key] ??= {};
    counts[key][f.rule] = (counts[key][f.rule] ?? 0) + 1;
  }
  return counts;
}

export const readBaseline = (path) => (existsSync(path) ? JSON.parse(readFileSync(path, 'utf8')) : null);

const entries = (baseline) => Object.fromEntries(Object.entries(baseline ?? {}).filter(([key]) => key !== COUNTED));

function pairs(counts) {
  return Object.entries(entries(counts)).flatMap(([key, rules]) => Object.entries(rules).map(([rule, count]) => ({ key, rule, count })));
}

const countedRules = (baseline) => new Set(baseline?.[COUNTED] ?? pairs(baseline).map((p) => p.rule));

// Each key and rule whose count rose above its baseline (`over`) or fell below it (`under`).
export function compare(current, baseline) {
  const allowed = (key, rule) => baseline?.[key]?.[rule] ?? 0;
  const over = pairs(current).filter((p) => p.count > allowed(p.key, p.rule)).map((p) => ({ ...p, allowed: allowed(p.key, p.rule) }));
  const under = pairs(baseline).map((p) => ({ key: p.key, rule: p.rule, allowed: p.count, count: current[p.key]?.[p.rule] ?? 0 }))
    .filter((p) => p.count < p.allowed);
  return { over, under };
}

export function underMessage({ key, rule, count, allowed }, path) {
  return count === 0
    ? `${key}: ${rule} has no findings now; delete it from ${path} so it cannot come back`
    : `${key}: ${rule} fell to ${count} from ${allowed}; lower it in ${path} to ${count} so it cannot grow back`;
}

function sorted(counts, counted) {
  const body = Object.fromEntries(Object.keys(counts).sort().map((k) => [k, Object.fromEntries(Object.entries(counts[k]).sort())]));
  return { [COUNTED]: [...counted].sort(), ...body };
}

// The first counts a write starts, 1 line per rule, as "rule: first count N in M files".
function firstCounts(current, counted) {
  const fresh = new Map();
  for (const p of pairs(current)) {
    if (counted.has(p.rule)) continue;
    const f = fresh.get(p.rule) ?? { count: 0, keys: 0 };
    fresh.set(p.rule, { count: f.count + p.count, keys: f.keys + 1 });
  }
  return [...fresh].sort().map(([rule, f]) => `${rule}: first count ${f.count} in ${f.keys} ${f.keys === 1 ? 'file' : 'files'}`);
}

// Writes the current counts, recording `rules` (every rule the gate checks) as counted.
// Refuses, writing nothing, when a counted rule rises. Returns the refused rises and the first counts it started.
export function writeBaseline(path, current, rules = []) {
  const saved = readBaseline(path);
  const counted = saved ? countedRules(saved) : new Set(pairs(current).map((p) => p.rule));
  const over = compare(current, saved ?? current).over.filter((p) => counted.has(p.rule));
  if (over.length) return { over, first: [] };
  const first = firstCounts(current, counted);
  const next = new Set([...counted, ...rules, ...pairs(current).map((p) => p.rule)]);
  writeFileSync(path, `${JSON.stringify(sorted(entries(current), next), null, 2)}\n`);
  return { over: [], first };
}

function print(findings, json) {
  if (json) console.log(JSON.stringify(findings, null, 2));
  else for (const f of findings) console.log(`${f.file}:${f.line}: ${f.rule}: ${f.found}; fix: ${f.fix}`);
}

const inPairs = (pairs) => (f) => pairs.some((p) => p.key === f.file && p.rule === f.rule);

// Prints a gate's findings against its baseline, keyed by file, and returns the exit code. `rules` are the rules the gate checks.
export function reportFindings(findings, { baseline, write, json }, gate, rules = []) {
  const current = countBy(findings, (f) => f.file);
  if (write) {
    const { over, first } = writeBaseline(baseline, current, rules);
    for (const p of over) console.error(`${p.key}: ${p.rule} has ${p.count}, over the ${p.allowed} in ${baseline}; ${gate} does not raise a baseline, fix these instead`);
    print(findings.filter(inPairs(over)), json);
    for (const line of first) console.error(line);
    if (!over.length) console.error(`wrote ${baseline}`);
    return over.length ? 1 : 0;
  }
  if (!baseline) { print(findings, json); return findings.length ? 1 : 0; }
  const allowed = readBaseline(baseline);
  if (!allowed) { console.error(`${gate}: no baseline at ${baseline}; create it with --write-baseline`); return 2; }
  const { over, under } = compare(current, allowed);
  for (const p of over) console.error(`${p.key}: ${p.rule} has ${p.count}, over the ${p.allowed} its baseline in ${baseline} allows`);
  for (const p of under) console.error(underMessage(p, baseline));
  print(findings.filter(inPairs(over)), json);
  return over.length || under.length ? 1 : 0;
}
