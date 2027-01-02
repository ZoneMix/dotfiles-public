#!/usr/bin/env node
// Flags where a project's design system and its written rules have come apart, and never fixes either: which one is right
// is a design decision. Exits 0 when they agree, 1 on findings, and 2 when it could not check, 0 components included.
import { existsSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { reportFindings } from './lib/baseline.mjs';
import { isEntry } from './lib/entry.mjs';
import { rulesFor } from './lib/registry.mjs';
import { alternatives, claimedUses, confirmedRules, decisionRecords, rulesFiles } from './lib/rules-drift-checks.mjs';
import { brokenExamples, unwrittenPatterns } from './lib/rules-drift-source.mjs';
import { loadSystem } from './lib/rules-files.mjs';
import { LoadError } from './lib/tailwind.mjs';
import { sourceFiles } from './lib/ui-lint-sources.mjs';

const USAGE = 'usage: rules-drift.mjs <project-dir> [--system <dir>] [--src <dir>]... [--repeat <files>] [--baseline <file>] [--write-baseline] [--json]';
const RULE_IDS = ['system.rules-file', 'system.rules-confirmed', 'system.alternative-exists', 'system.one-owner', 'system.example-passes', 'system.pattern-written', 'system.decision-record'];

class UsageError extends Error {}

function cli(argv) {
  let parsed;
  try {
    parsed = parseArgs({ args: argv, allowPositionals: true, options: {
      system: { type: 'string' }, src: { type: 'string', multiple: true }, repeat: { type: 'string' },
      baseline: { type: 'string' }, 'write-baseline': { type: 'boolean' }, json: { type: 'boolean' },
    } });
  } catch (e) { throw new UsageError(`${e.message}\n${USAGE}`); }
  const { positionals, values } = parsed;
  if (positionals.length !== 1) throw new UsageError(USAGE);
  if (values['write-baseline'] && !values.baseline) throw new UsageError(`--write-baseline needs --baseline <file>\n${USAGE}`);
  const repeat = Number(values.repeat ?? 3);
  if (!Number.isInteger(repeat) || repeat < 2) throw new UsageError(`--repeat takes a whole number of files, 2 or more\n${USAGE}`);
  return {
    project: resolve(positionals[0]), system: (values.system ?? 'src/design-system').replace(/\/+$/, ''), src: values.src ?? ['src'], repeat,
    baseline: values.baseline && resolve(values.baseline), write: values['write-baseline'], json: values.json,
  };
}

function registryFixes() {
  const rows = rulesFor('rules-drift');
  const missing = RULE_IDS.filter((id) => !rows.has(id));
  const unknown = [...rows.keys()].filter((id) => !RULE_IDS.includes(id));
  if (missing.length || unknown.length) throw new LoadError(`rules-drift and rules.jsonl disagree: rows missing for ${missing.join(', ') || 'none'}, checks missing for ${unknown.join(', ') || 'none'}`);
  return new Map([...rows].map(([id, row]) => [id, row.fix]));
}

export function drift({ project, system, src, repeat }) {
  const fixes = registryFixes();
  const design = loadSystem(project, system);
  if (!design.components.some((c) => c.code.length)) throw new LoadError(`${join(project, design.dir)} holds 0 components, so nothing was checked; point --system at the folder that holds them`);
  const missing = src.filter((dir) => !existsSync(join(project, dir)));
  if (missing.length) throw new LoadError(`${project} has no ${missing.join(' or ')}; name its source folder with --src`);
  for (const dir of src) {
    if (!sourceFiles(project, [dir]).length) throw new LoadError(`${dir} in ${project} holds 0 files to read, so no page was checked; name its source folder with --src`);
  }
  const findings = [
    ...rulesFiles(design), ...decisionRecords(design), ...confirmedRules(project, design), ...alternatives(design), ...claimedUses(design),
    ...brokenExamples(project, src, design.dir, design), ...unwrittenPatterns(project, src, design.dir, design, repeat),
  ];
  return findings.map((f) => ({ ...f, fix: fixes.get(f.rule) })).sort((a, b) => a.file.localeCompare(b.file) || a.line - b.line || a.rule.localeCompare(b.rule));
}

function main() {
  try {
    const opts = cli(process.argv.slice(2));
    process.exitCode = reportFindings(drift(opts), opts, 'rules-drift', RULE_IDS);
  } catch (e) {
    const known = e instanceof UsageError || e instanceof LoadError || e.code === 'ENOENT';
    console.error(e.message.startsWith('usage: ') ? e.message : `rules-drift: ${known ? e.message : e.stack}`);
    process.exitCode = 2;
  }
}

if (isEntry(import.meta.url)) main();
