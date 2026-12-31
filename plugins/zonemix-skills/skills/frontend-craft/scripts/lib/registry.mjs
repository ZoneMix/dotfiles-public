// Loads rules.jsonl, the 1 source of every UI rule, and refuses a row that breaks its shape.
// A file has 1 of 2 forms. The full form is the registry itself, and every row cites its sources. The vendored form,
// which export-registry.mjs writes for other repos, opens with the header line {"form":"vendored"} and its rows keep
// only VENDORED_KEYS, so no source, memory name or note leaves this skill. Only that header lets a row go without sources.
// No row in either form names a local path, since another copy of this skill has none of them.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export const REGISTRY = fileURLToPath(new URL('../../rules.jsonl', import.meta.url));
export const VENDORED_HEADER = { form: 'vendored', from: 'frontend-craft' };
export const VENDORED_KEYS = ['id', 'profile', 'layer', 'checker', 'primitive', 'rule', 'fix', 'second', 'exemptions'];

const LAYERS = ['shape', 'static', 'test', 'runtime', 'judgment', 'planned'];
const CHECKERS = ['ui-lint', 'source-lint', 'check-ui', 'audit', 'prose-lint', 'check-tokens', 'rules-drift', 'rules-index', 'diversity', 'planned'];
const PROFILES = ['app', 'deck', 'both'];
const STATUSES = ['owner', 'agent-proposed'];
const LOCAL_PATH = /(?:^|[\s"'(`=])(?:~\/|\/(?:Users|home|private|tmp|var|Volumes|opt|mnt)\/|[A-Za-z]:\\)/;

const stringsOf = (v) => (typeof v === 'string' ? [v] : v && typeof v === 'object' ? Object.values(v).flatMap(stringsOf) : []);

// Problems both forms share: the fields every gate reads.
function shapeProblems(row, need) {
  const out = [];
  ['id', 'rule', 'fix', 'layer', 'checker', 'profile'].forEach((k) => out.push(...need(k)));
  if (!LAYERS.includes(row.layer)) out.push(`layer '${row.layer}' is not one of ${LAYERS.join(', ')}`);
  if (!PROFILES.includes(row.profile)) out.push(`profile '${row.profile}' is not one of ${PROFILES.join(', ')}`);
  const evalCase = /^eval:[a-z0-9-]+$/.test(row.checker ?? '');
  if (!CHECKERS.includes(row.checker) && !evalCase) out.push(`checker '${row.checker}' is not one of ${CHECKERS.join(', ')} or eval:<case>`);
  if ((row.layer === 'judgment') !== evalCase) out.push('a judgment row, and only a judgment row, names an eval:<case> checker');
  if ((row.layer === 'planned') !== (row.checker === 'planned')) out.push('layer planned and checker planned go together');
  if ((row.layer === 'shape') !== Boolean(row.primitive)) out.push('a shape row, and only a shape row, names the primitive in primitives/ that owns it');
  if (row.second && !(row.second.layer && row.second.checker)) out.push('second owner needs layer and checker');
  const ex = row.exemptions;
  if (ex && !(typeof ex.decision === 'string' && Array.isArray(ex.pairs) && ex.pairs.every((p) => Array.isArray(p) && p.length === 2 && p.every((r) => /^[a-z]+-[a-z0-9-]+$/.test(r))))) {
    out.push('exemptions needs the decision id that allowed them and pairs of 2 roles each, such as ["status-info","status-ok"]');
  }
  const local = stringsOf(row).find((s) => LOCAL_PATH.test(s));
  if (local) out.push(`'${local}' names a local path, which no other copy of this skill has; name the record or credit the work without its path`);
  return out;
}

function fullProblems(row, need) {
  const out = shapeProblems(row, need);
  out.push(...need('status'));
  if (!STATUSES.includes(row.status)) out.push(`status '${row.status}' is not one of ${STATUSES.join(', ')}`);
  if (row.layer === 'planned' && !LAYERS.includes(row.target)) out.push('a planned row names its target layer');
  if (row.layer !== 'shape') out.push(...need('why_not_stronger'));
  if (!Array.isArray(row.sources) || !row.sources.length || row.sources.some((s) => !s.words || !s.from === !s.credit)) {
    out.push('sources must list at least 1 {from, words} with the words of the owner and where they are recorded, or {credit, words} naming the outside work quoted; only a file that opens with {"form":"vendored"} may leave them out');
  }
  if (row.second && !row.second.reason) out.push('second owner needs a reason');
  return out;
}

function vendoredProblems(row, need) {
  const extra = Object.keys(row).filter((k) => !VENDORED_KEYS.includes(k));
  const out = shapeProblems(row, need);
  if (extra.length) out.push(`a vendored row keeps only ${VENDORED_KEYS.join(', ')}, and this one carries ${extra.join(', ')}; write the file with scripts/export-registry.mjs`);
  return out;
}

const needer = (row) => (key) => (typeof row[key] !== 'string' || !row[key].trim() ? [`no ${key}`] : []);

// Returns the rows in file order, without the vendored header. Throws with every problem and its line number when a row is malformed.
export function loadRules(path = REGISTRY) {
  const errors = [];
  const ids = new Set();
  const lines = readFileSync(path, 'utf8').split('\n').map((line, i) => [line, i + 1]).filter(([l]) => l.trim());
  const parsed = lines.map(([line, n]) => {
    try { return [JSON.parse(line), n]; } catch (e) { errors.push(`${path}:${n}: not JSON: ${e.message}`); return [null, n]; }
  });
  const head = parsed[0]?.[0];
  const vendored = Boolean(head && 'form' in head);
  if (vendored && head.form !== VENDORED_HEADER.form) errors.push(`${path}:${parsed[0][1]}: form '${head.form}' is unknown; the only header is {"form":"vendored"}`);
  const rows = (vendored ? parsed.slice(1) : parsed).filter(([row]) => row).map(([row, n]) => {
    for (const p of (vendored ? vendoredProblems : fullProblems)(row, needer(row))) errors.push(`${path}:${n}: ${row.id ?? '?'}: ${p}`);
    if (ids.has(row.id)) errors.push(`${path}:${n}: id ${row.id} appears twice; give each rule 1 row`);
    ids.add(row.id);
    return row;
  });
  if (errors.length) throw new Error(`rules.jsonl is malformed:\n${errors.join('\n')}`);
  return rows;
}

// The vendored form of rows: the header line, then each row cut to VENDORED_KEYS, with a second owner cut to its layer and checker.
export function vendoredForm(rows) {
  const cut = (row) => Object.fromEntries(VENDORED_KEYS.filter((k) => row[k] !== undefined)
    .map((k) => [k, k === 'second' ? { layer: row.second.layer, checker: row.second.checker } : row[k]]));
  return [VENDORED_HEADER, ...rows.map(cut)].map((r) => JSON.stringify(r)).join('\n') + '\n';
}

// The rows a checker owns, as first or second owner, keyed by id.
export function rulesFor(checker, rows = loadRules()) {
  return new Map(rows.filter((r) => r.checker === checker || r.second?.checker === checker).map((r) => [r.id, r]));
}

export const inProfile = (row, profile) => row.profile === 'both' || row.profile === profile;
