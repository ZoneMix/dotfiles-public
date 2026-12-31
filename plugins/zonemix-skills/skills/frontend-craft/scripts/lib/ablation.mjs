// The ablated arm of the behavior eval: the skill without its judgment rules. It drops every judgment row from
// rules.jsonl, their table from references/rules.md and the "Judgment rules" section from SKILL.md, and deletes each
// reference that only that section links. gen-tables.mjs writes the diff to evals/ablation.patch.
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';

export const PATCH = 'evals/ablation.patch';
const SKILL_SECTION = '## Judgment rules';
const REF_SECTION = '## Judgment, each with an eval case';

// Splits text into what is kept and the section from heading `title` up to the next ## heading.
function cutSection(text, title, file) {
  const start = text.indexOf(`\n${title}\n`) + 1;
  if (!start) throw new Error(`${file} has no '${title}' heading, the section the ablation cuts; restore it or change scripts/lib/ablation.mjs`);
  const next = text.indexOf('\n## ', start);
  const end = next < 0 ? text.length : next + 1;
  return { kept: text.slice(0, start) + text.slice(end), cut: text.slice(start, end) };
}

const linksIn = (text) => [...text.matchAll(/\]\(([^)#\s]+)/g)].map((m) => m[1]);

// Maps each file the ablation changes, by path in the skill, to its new text, or to null when it is deleted.
// `read` returns the current text of a file by its path in the skill.
export function ablatedFiles(read) {
  const skill = cutSection(read('SKILL.md'), SKILL_SECTION, 'SKILL.md');
  const stillLinked = new Set(linksIn(skill.kept));
  const deleted = [...new Set(linksIn(skill.cut))].filter((p) => !stillLinked.has(p) && !p.startsWith('evals/'));
  const rows = read('rules.jsonl').split('\n').filter((line) => !line.trim() || JSON.parse(line).layer !== 'judgment');
  return new Map([
    ['SKILL.md', skill.kept],
    ['references/rules.md', cutSection(read('references/rules.md'), REF_SECTION, 'references/rules.md').kept],
    ['rules.jsonl', rows.join('\n')],
    ...deleted.map((p) => [p, null]),
  ]);
}

// The skill's path from its repo root, which the patch's file names start with.
export function repoPrefix(skillDir) {
  const r = spawnSync('git', ['rev-parse', '--show-prefix'], { cwd: skillDir, encoding: 'utf8' });
  if (r.status !== 0) throw new Error(`${skillDir} is not in a git checkout, so the patch paths are unknown: ${r.stderr.trim()}`);
  return r.stdout.trim();
}

// The unified diff from the skill to its ablated arm, made by git with no user config so every machine writes the same bytes.
export function ablationPatch(read, prefix) {
  const work = mkdtempSync(join(tmpdir(), 'frontend-craft-ablation-'));
  try {
    for (const [file, text] of ablatedFiles(read)) {
      for (const [side, body] of [['a', read(file)], ['b', text]]) {
        if (body === null) continue;
        const path = join(work, side, prefix, file);
        mkdirSync(dirname(path), { recursive: true });
        writeFileSync(path, body);
      }
    }
    const env = { ...process.env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' };
    const r = spawnSync('git', ['diff', '--no-index', '--no-prefix', '--no-color', '--no-ext-diff', '--no-renames', 'a', 'b'], { cwd: work, env, encoding: 'utf8' });
    if (r.status !== 1) throw new Error(`git diff exited ${r.status}, so the ablation changed nothing or git failed: ${r.stderr.trim()}`);
    return r.stdout;
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}
