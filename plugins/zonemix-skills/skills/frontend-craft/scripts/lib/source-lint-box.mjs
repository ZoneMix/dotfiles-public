// Whether a project has adopted Box, and which elements its Box renders, read from the BOX_ELEMENTS list its own Box declares.
// So a project that lets Box render 1 more element bans that raw element in the same edit.
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { walk } from './source-lint-ast.mjs';
import { LoadError } from './tailwind.mjs';
import { sourceFiles } from './ui-lint-sources.mjs';

const LIST = 'BOX_ELEMENTS';

function plainArray(ts, node) {
  let n = node;
  while (n && (ts.isAsExpression(n) || ts.isSatisfiesExpression(n) || ts.isParenthesizedExpression(n))) n = n.expression;
  return n && ts.isArrayLiteralExpression(n) && n.elements.length && n.elements.every((e) => ts.isStringLiteralLike(e)) ? n.elements.map((e) => e.text) : null;
}

// The set of element names the project's Box renders, or null when no primitive declares the list.
export function boxElements(ts, project, primitiveDirs) {
  const dirs = primitiveDirs.filter((dir) => existsSync(join(project, dir)));
  const found = [];
  for (const { file, text } of sourceFiles(project, dirs).filter((f) => /\.[jt]sx?$/.test(f.file) && f.text.includes(LIST))) {
    const sf = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
    walk(ts, sf, (node) => {
      if (!ts.isVariableDeclaration(node) || node.name.getText(sf) !== LIST) return;
      const names = plainArray(ts, node.initializer);
      if (!names) throw new LoadError(`${file} declares ${LIST} as something other than a list of strings, so the raw elements to ban are unknown; write it as ['div', ...] as const`);
      found.push(...names);
    });
  }
  return found.length ? new Set(found) : null;
}
