// The drift checks that read only the design system folder: rules files, confirmed blob IDs, alternatives and claimed uses.
import { spawnSync } from 'node:child_process';
import { dirname, relative } from 'node:path';
import { BLANK, COMPONENT_SECTIONS, DECISION_SECTIONS, PATTERN_SECTIONS, nameKey, summaryOf } from './rules-files.mjs';
import { LoadError } from './tailwind.mjs';

const hit = (rule, file, line, found) => ({ rule, file, line, found });

const blankHits = ({ file, blanks }) => blanks.map((b) => hit('system.rules-file', file, b.line, `still holds the blank ${b.text}`));

function fileProblems(rules, name, kind, sections) {
  const at = (line, found) => hit('system.rules-file', rules.file, line, found);
  const named = rules.front.get(kind);
  const missing = sections.filter((s) => !rules.sections.get(s)?.text.trim());
  return [
    ...(named && nameKey(named.value) === nameKey(name) ? [] : [at(named?.line ?? 1, `frontmatter says ${kind}: ${named?.value || 'nothing'}, and the file sits beside ${name}`)]),
    ...(rules.front.get('summary')?.value ? [] : [at(1, 'has no summary, the line the index shows')]),
    ...(missing.length ? [at(1, `has nothing under ${missing.join(', ')}`)] : []),
    ...blankHits(rules),
  ];
}

export function rulesFiles({ components, patterns, general }) {
  return [
    ...(general ? blankHits(general) : []),
    ...components.flatMap((c) => {
      if (!c.rules) return [hit('system.rules-file', c.code[0], 1, `${c.name} has no rules file beside it`)];
      if (!c.code.length) return [hit('system.rules-file', c.rules.file, 1, `sits beside no code for ${c.name}`)];
      return fileProblems(c.rules, c.name, 'component', COMPONENT_SECTIONS);
    }),
    ...patterns.flatMap((p) => fileProblems(p.rules, p.name, 'pattern', PATTERN_SECTIONS)),
  ];
}

const STATUSES = ['pending', 'accepted', 'rejected'];

// Only an accepted record is a rule, so a pending draft may be as bare as its author left it.
export function decisionRecords({ decisions }) {
  return decisions.flatMap(({ rules }) => {
    const status = rules.front.get('status');
    const at = (line, found) => hit('system.decision-record', rules.file, line, found);
    if (!STATUSES.includes(status?.value)) return [at(status?.line ?? 1, `has status ${status?.value || 'nothing'}, which is none of ${STATUSES.join(', ')}`)];
    if (status.value !== 'accepted') return [];
    const missing = DECISION_SECTIONS.filter((s) => !rules.sections.get(s)?.text.trim());
    return [
      ...(rules.front.get('summary')?.value ? [] : [at(1, 'is accepted with no summary')]),
      ...(missing.length ? [at(status.line, `is accepted with nothing under ${missing.join(', ')}`)] : []),
      ...rules.blanks.map((b) => at(b.line, `is accepted and still holds the blank ${b.text}`)),
    ];
  });
}

const SHORT = 12;

// The git blob ID of each file, as git itself would store it, by path.
export function blobIds(project, files) {
  if (!files.length) return new Map();
  const r = spawnSync('git', ['hash-object', '--', ...files], { cwd: project, encoding: 'utf8' });
  if (r.status !== 0) throw new LoadError(`git hash-object failed in ${project}, so no component can be tied to its rules: ${r.error?.message ?? r.stderr.trim()}`);
  const ids = r.stdout.trim().split('\n');
  return new Map(files.map((f, i) => [f, ids[i].slice(0, SHORT)]));
}

function changesSince(stamp, now) {
  const then = new Map(stamp.split(',').map((s) => s.trim().split('@')).filter(([file, id]) => file && id));
  return [
    ...[...now].filter(([f, id]) => then.has(f) && then.get(f).slice(0, SHORT) !== id).map(([f]) => `${f} changed`),
    ...[...now.keys()].filter((f) => !then.has(f)).map((f) => `${f} is new`),
    ...[...then.keys()].filter((f) => !now.has(f)).map((f) => `${f} is gone`),
  ];
}

// A rules file with a blank left in it is still a draft, so it has nothing to confirm.
export function confirmedRules(project, { components }) {
  const judged = components.filter((c) => c.rules && c.code.length && !c.rules.blanks.length);
  const ids = blobIds(project, judged.flatMap((c) => c.code));
  return judged.flatMap((c) => {
    const now = new Map(c.code.map((f) => [relative(dirname(c.rules.file), f), ids.get(f)]));
    const stamp = c.rules.front.get('confirmed');
    const changes = stamp?.value ? changesSince(stamp.value, now) : ['its rules were never confirmed'];
    const want = [...now].map(([f, id]) => `${f}@${id}`).join(', ');
    return changes.length ? [hit('system.rules-confirmed', c.rules.file, stamp?.line ?? 1, `${c.name}: ${changes.join(', ')}; the code as it is now reads confirmed: ${want}`)] : [];
  });
}

const COMPONENT_NAME = /^(?:use[A-Z]\w*|[A-Z][A-Za-z0-9]*)$/;
const bulletsOf = (rules, section) => rules?.sections.get(section)?.bullets.filter((b) => !BLANK.test(b.text)) ?? [];

export function alternatives({ components, patterns, dir }) {
  const known = new Set([...components.filter((c) => c.code.length), ...patterns].map((c) => nameKey(c.name)));
  return [...components, ...patterns].flatMap((c) => bulletsOf(c.rules, "DON'T USE IT FOR").flatMap((b) => [...b.text.matchAll(/`([^`]+)`/g)].map((m) => m[1])
    .filter((name) => COMPONENT_NAME.test(name) && !known.has(nameKey(name)))
    .map((name) => hit('system.alternative-exists', c.rules.file, b.line, `sends the reader to ${name}, which ${dir} does not hold`))));
}

const FILLER = new Set(['a', 'an', 'the', 'of', 'for', 'to', 'in', 'on', 'at', 'with', 'that', 'which', 'and', 'or', 'is', 'are', 'its', 'it', 'some', 'any', '1']);

// A use as the set of its content words, so word order, filler and a plural s do not hide that 2 lines say the same thing.
const useKey = (text) => [...new Set(text.toLowerCase().replace(/[^a-z0-9\s]/g, ' ').split(/\s+/).filter((w) => w && !FILLER.has(w)).map((w) => w.replace(/s$/, '')))].sort().join(' ');

export function claimedUses({ components }) {
  const first = new Map();
  const out = [];
  for (const c of components.filter((x) => x.rules)) {
    for (const b of bulletsOf(c.rules, 'USE IT FOR')) {
      const key = useKey(b.text);
      const owner = first.get(key);
      if (key && owner && owner.name !== c.name) out.push(hit('system.one-owner', c.rules.file, b.line, `${c.name} claims "${b.text}", which ${owner.name} claims at ${owner.at}`));
      else if (key && !owner) first.set(key, { name: c.name, at: `${c.rules.file}:${b.line}` });
    }
  }
  return out;
}

export const undescribed = (components) => components.filter((c) => !summaryOf(c.rules)).map((c) => c.name);
