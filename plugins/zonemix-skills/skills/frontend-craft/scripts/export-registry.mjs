#!/usr/bin/env node
// Writes the vendored form of rules.jsonl, the form another repo copies: no sources, reasons, statuses or notes.
// Usage: node export-registry.mjs [--out FILE]   (stdout without --out)
import { writeFileSync } from 'node:fs';
import { parseArgs } from 'node:util';
import { loadRules, vendoredForm } from './lib/registry.mjs';

try {
  const { values } = parseArgs({ options: { out: { type: 'string' } } });
  const text = vendoredForm(loadRules());
  if (values.out) writeFileSync(values.out, text);
  else process.stdout.write(text);
} catch (e) {
  console.error(`export-registry: ${e.message}`);
  process.exitCode = 2;
}
