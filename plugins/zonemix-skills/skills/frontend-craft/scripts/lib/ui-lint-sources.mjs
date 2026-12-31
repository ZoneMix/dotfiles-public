// Reads the project's source files: class candidates with where they appear, and the project's own CSS.
import { readdirSync, readFileSync } from 'node:fs';
import { extname, join, relative } from 'node:path';

const EXTENSIONS = new Set(['.svelte', '.tsx', '.jsx', '.ts', '.js', '.html', '.css']);
const SPLIT = /[\s'"`{};<=]+/;

// Every file under the folders that a gate can read, once each, though 2 of the folders may hold it.
export function sourceFiles(projectDir, srcDirs) {
  const out = [];
  const walk = (dir) => {
    for (const entry of readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
      if (entry.name === 'node_modules' || entry.name.startsWith('.')) continue;
      const path = join(dir, entry.name);
      if (entry.isDirectory()) walk(path);
      else if (EXTENSIONS.has(extname(entry.name))) out.push(path);
    }
  };
  for (const src of srcDirs) walk(join(projectDir, src));
  return [...new Set(out)].map((abs) => ({ abs, file: relative(projectDir, abs), text: readFileSync(abs, 'utf8') }));
}

// Map of candidate -> [{ file, line }], 1 entry per appearance.
export function candidates(files) {
  const map = new Map();
  for (const { file, text } of files) {
    text.split('\n').forEach((lineText, i) => {
      for (const tok of lineText.split(SPLIT)) {
        if (!tok) continue;
        if (!map.has(tok)) map.set(tok, []);
        map.get(tok).push({ file, line: i + 1 });
      }
    });
  }
  return map;
}

const lineOf = (text, index) => text.slice(0, index).split('\n').length;

function svelteStyles(text) {
  const blocks = [];
  for (const m of text.matchAll(/<style(\s[^>]*)?>([\s\S]*?)<\/style>/g)) {
    const lang = /\blang\s*=\s*["']?([\w-]+)/.exec(m[1] ?? '')?.[1];
    if (lang && !['css', 'postcss'].includes(lang)) continue;
    const start = m.index + m[0].indexOf('>') + 1;
    blocks.push({ css: m[2], lineOffset: lineOf(text, start) - 1 });
  }
  return blocks;
}

// The project's own CSS as [{ file, css, lineOffset }]: whole .css files and Svelte <style> blocks.
export function projectCss(files) {
  return files.flatMap(({ file, text }) => {
    if (file.endsWith('.css')) return [{ file, css: text, lineOffset: 0 }];
    if (file.endsWith('.svelte')) return svelteStyles(text).map((b) => ({ file, ...b }));
    return [];
  });
}

const CLASS = /\.((?:\\[0-9a-fA-F]{1,6}\s?|\\[^\n0-9a-fA-F]|[\w-]|[^\x00-\x7f])+)/g;

const unescapeIdent = (raw) => raw.replace(/\\([0-9a-fA-F]{1,6})\s?|\\(.)/g, (_, hex, ch) => (hex ? String.fromCodePoint(parseInt(hex, 16)) : ch));

export const selectorClasses = (selector) => [...selector.matchAll(CLASS)].map((m) => unescapeIdent(m[1]));

// A candidate's variants and its utility, split at the colons outside brackets: hover:bg-x is { variants: ['hover'], utility: 'bg-x' }.
export function variantsOf(candidate) {
  const parts = [];
  let depth = 0;
  let start = 0;
  for (let i = 0; i < candidate.length; i++) {
    const ch = candidate[i];
    if (ch === '[' || ch === '(') depth++;
    else if (ch === ']' || ch === ')') depth--;
    else if (ch === ':' && depth === 0) { parts.push(candidate.slice(start, i)); start = i + 1; }
  }
  return { variants: parts, utility: candidate.slice(start) };
}

const utilityPart = (candidate) => variantsOf(candidate).utility;

// Whether a candidate's utility, past its variants, carries a bracketed or (--var) arbitrary value.
export const isArbitrary = (candidate) => /\[|\(--/.test(utilityPart(candidate));
