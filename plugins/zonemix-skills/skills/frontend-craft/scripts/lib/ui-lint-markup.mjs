// Finds the class sites of a file, parsed by the project's own svelte and typescript: each element's class attribute and
// class directives with the expressions its aria state, children and siblings read, and each class-joining call outside one.
import { readFileSync } from 'node:fs';
import { extname, join } from 'node:path';
import { CLASS_FNS, EMPTY, FORM_FIELDS, OPAQUE, choice, firstLine, list, squash, template, tokenLines, tokens } from './ui-lint-classes.mjs';
import { tsSites } from './ui-lint-jsx.mjs';
import { LoadError } from './tailwind.mjs';

const ES_WRAPPERS = new Set(['TSAsExpression', 'TSNonNullExpression', 'TSSatisfiesExpression', 'ParenthesizedExpression']);
const SVELTE_SKIP = new Set(['metadata', 'loc', 'attributes', 'expression', 'test', 'context', 'key', 'index']);
const TS_EXTENSIONS = new Set(['.ts', '.tsx', '.js', '.jsx']);
const STYLING = new Set(['class', 'style']);
const DOM_NODES = new Set(['RegularElement', 'SvelteElement']);

function lineFinder(text) {
  const starts = [0];
  for (let i = 0; i < text.length; i++) if (text[i] === '\n') starts.push(i + 1);
  return (pos) => {
    let lo = 0;
    let hi = starts.length - 1;
    while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (starts[mid] <= pos) lo = mid; else hi = mid - 1; }
    return lo + 1;
  };
}

const COMPARE = new Set(['===', '!==', '==', '!=', '<', '<=', '>', '>=']);
const esLiteral = (n) => n.type === 'Literal' || (n.type === 'TemplateLiteral' && !n.expressions.length)
  || (n.type === 'Identifier' && n.name === 'undefined') || (n.type === 'UnaryExpression' && n.operator === '-' && n.argument.type === 'Literal');

const esNot = (n) => (n.type === 'UnaryExpression' && n.operator === '!' ? esNot(n.argument) : n);

// The text of the value a condition tests against literals, as `x` in x === 'ok', x.startsWith('+') or both joined by &&, or null.
function esSubject(n, src) {
  if (n.type === 'BinaryExpression' && COMPARE.has(n.operator)) {
    const side = esLiteral(n.right) ? n.left : esLiteral(n.left) ? n.right : null;
    return side && squash(src(side));
  }
  if (n.type === 'LogicalExpression') {
    const left = esSubject(esNot(n.left), src);
    return left && left === esSubject(esNot(n.right), src) ? left : null;
  }
  const call = n.type === 'ChainExpression' ? n.expression : n;
  if (call.type === 'CallExpression' && call.callee.type === 'MemberExpression' && call.arguments.every(esLiteral)) return squash(src(call.callee.object));
  return null;
}

function esReader(text) {
  const src = (n) => text.slice(n.start, n.end);
  const lineAt = lineFinder(text);
  const callee = (n) => n.callee.type === 'Identifier' ? n.callee.name : n.callee.property?.name;
  const cond = (node) => {
    let n = node;
    let neg = false;
    for (;;) {
      if (n.type === 'UnaryExpression' && n.operator === '!') { neg = !neg; n = n.argument; } else if (ES_WRAPPERS.has(n.type)) n = n.expression; else break;
    }
    return { key: squash(src(n)), subject: esSubject(n, src), neg, raw: firstLine(src(node)), line: lineAt(node.start) };
  };
  const prop = (p) => {
    const name = p.type === 'Property' && !p.computed && (p.key.type === 'Identifier' ? p.key.name : p.key.value);
    return typeof name === 'string' ? choice(cond(p.value), tokens(name), EMPTY) : OPAQUE;
  };
  const ir = (n) => {
    switch (n?.type) {
      case 'Literal': return typeof n.value === 'string' ? tokens(n.value) : OPAQUE;
      case 'TemplateLiteral': return template(n.quasis.map((q) => q.value.cooked ?? q.value.raw), n.expressions.map(ir));
      case 'ConditionalExpression': return choice(cond(n.test), ir(n.consequent), ir(n.alternate));
      case 'LogicalExpression': return n.operator === '&&' ? choice(cond(n.left), ir(n.right), EMPTY) : OPAQUE;
      case 'ArrayExpression': return list(n.elements.map((e) => (e ? ir(e) : EMPTY)));
      case 'ObjectExpression': return list(n.properties.map(prop));
      case 'CallExpression': return CLASS_FNS.has(callee(n)) ? list(n.arguments.map(ir)) : OPAQUE;
      default: return ES_WRAPPERS.has(n?.type) ? ir(n.expression) : OPAQUE;
    }
  };
  return { src, ir, cond, callee, lineAt };
}

// Attributes that paint nothing a reader sees, or run only on an event, so reading a condition there is no cue.
const showsNothing = (a) => ['ClassDirective', 'StyleDirective', 'OnDirective'].includes(a.type)
  || (a.type === 'Attribute' && (STYLING.has(a.name) || /^on/.test(a.name)));

function svelteExprs(node, r, out = []) {
  if (Array.isArray(node)) node.forEach((n) => svelteExprs(n, r, out));
  else if (node && typeof node === 'object' && !showsNothing(node)) {
    for (const [k, v] of Object.entries(node)) {
      if (k === 'metadata' || k === 'loc' || !v || typeof v !== 'object') continue;
      if ((k === 'expression' || k === 'test') && typeof v.start === 'number') out.push(squash(r.src(v)));
      else svelteExprs(v, r, out);
    }
  }
  return out;
}

function svelteValue(value, r) {
  if (value === true) return EMPTY;
  const quasis = [''];
  const exprs = [];
  for (const part of Array.isArray(value) ? value : [value]) {
    if (part.type === 'Text') quasis[quasis.length - 1] += part.data;
    else { exprs.push(r.ir(part.expression)); quasis.push(''); }
  }
  return template(quasis, exprs);
}

const isElement = (n) => Array.isArray(n?.attributes);

// Whether an element paints text of its own: a word or expression in its markup outside any child element, or a form field.
function svelteText(node) {
  if (Array.isArray(node)) return node.some(svelteText);
  if (!node || typeof node !== 'object') return false;
  if (node.type === 'Text') return Boolean(node.data.trim());
  if (node.type === 'ExpressionTag' || node.type === 'HtmlTag') return true;
  if (isElement(node)) return false;
  return Object.entries(node).some(([k, v]) => !SVELTE_SKIP.has(k) && v && typeof v === 'object' && svelteText(v));
}

const COLOUR_STYLE = /^(color|background(-color)?)$/;
const svelteStyled = (el) => el.attributes.some((a) => (a.type === 'StyleDirective' && COLOUR_STYLE.test(a.name))
  || (a.type === 'Attribute' && a.name === 'style' && (a.value === true || [a.value].flat().some((p) => p.type !== 'Text' || /color|background/.test(p.data)))));

// Where a DOM element sits for the pair check: its parent site, whether it paints text, an inline colour style, and its class tokens' lines.
function svelteTree(el, parent, sites, r, text) {
  const spans = el.attributes.flatMap((a) => (a.type === 'ClassDirective' ? [[a.start + 'class:'.length, a.end]] : a.type === 'Attribute' && a.name === 'class' ? [[a.start, a.end]] : []));
  const depth = parent === null ? 0 : sites[parent].tree.depth + 1;
  const textual = FORM_FIELDS.has(el.name) || svelteText(el.fragment);
  return { parent, depth, text: textual, styled: svelteStyled(el), lineOf: tokenLines(text, spans, el.start, r.lineAt) };
}

// Cues are what the element's aria state, its children and its siblings read, so a word or icon beside the colour counts.
function svelteSite(el, siblings, r) {
  const parts = el.attributes.flatMap((a) => {
    if (a.type === 'ClassDirective') return [choice(r.cond(a.expression), tokens(a.name), EMPTY)];
    return a.type === 'Attribute' && a.name === 'class' ? [svelteValue(a.value, r)] : [];
  });
  if (!parts.length) return { ir: EMPTY, cues: [] };
  const aria = el.attributes.filter((a) => a.type === 'Attribute' && a.name.startsWith('aria-'));
  return { ir: list(parts), cues: svelteExprs([aria, el.fragment, siblings.filter((s) => s !== el)], r) };
}

// Visits each element with its siblings and its nearest DOM ancestor's site. A component, svg or snippet paints what this file cannot see,
// so what it holds starts with no ancestor.
function eachSvelteElement(node, visit, parent = null, siblings = []) {
  if (Array.isArray(node)) return node.forEach((n) => eachSvelteElement(n, visit, parent, node));
  if (!node || typeof node !== 'object') return;
  const inner = node.type === 'SnippetBlock' ? null : isElement(node) ? visit(node, siblings, parent) : parent;
  for (const [k, v] of Object.entries(node)) if (!SVELTE_SKIP.has(k) && v && typeof v === 'object') eachSvelteElement(v, visit, inner);
}

function eachClassCall(node, r, visit) {
  if (Array.isArray(node)) return node.forEach((n) => eachClassCall(n, r, visit));
  if (!node || typeof node !== 'object' || typeof node.type !== 'string') return;
  if (node.type === 'CallExpression' && CLASS_FNS.has(r.callee(node))) return visit(node);
  for (const [k, v] of Object.entries(node)) if (k !== 'loc' && k !== 'metadata' && v && typeof v === 'object') eachClassCall(v, r, visit);
}

function svelteSites(svelte, file, text) {
  let ast;
  try { ast = svelte.parse(text, { modern: true }); } catch (e) {
    throw new LoadError(`${file}:${e.start?.line ?? 1}: cannot parse Svelte: ${e.message.split('\n')[0]}`);
  }
  const r = esReader(text);
  const sites = [];
  eachSvelteElement(ast.fragment, (el, siblings, parent) => {
    const site = svelteSite(el, siblings, r);
    const dom = DOM_NODES.has(el.type) && el.name !== 'svg';
    if (dom) site.tree = svelteTree(el, parent, sites, r, text);
    if (dom || site.ir !== EMPTY) sites.push(site);
    return dom ? sites.length - 1 : null;
  });
  eachClassCall([ast.instance?.content, ast.module?.content], r, (call) => sites.push({ ir: r.ir(call), cues: [] }));
  return sites;
}

export function svelteCompiler(resolver) {
  const { dir, req } = resolver.find('svelte');
  const { version } = JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8'));
  if (Number(version.split('.')[0]) < 5) throw new LoadError(`svelte ${version} in the project is not supported; ui-lint reads Svelte 5 markup`);
  return req('svelte/compiler');
}

// The class sites of 1 source file. `parsers` loads svelte and typescript only when a file needs them.
export function classSites(file, text, parsers) {
  const ext = extname(file);
  if (ext === '.svelte') return svelteSites(parsers.svelte(), file, text);
  if (TS_EXTENSIONS.has(ext)) return tsSites(parsers.ts(), file, text);
  return [];
}
