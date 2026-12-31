// Reads a token file's custom properties with the selector and at-rule context each is set in,
// resolves var() references through them, and groups them into the themes the file defines.

// Tokenizing follows CSS Syntax Level 3 (https://www.w3.org/TR/css-syntax-3/#tokenization) only as far as it decides
// where a comment, string, escape, url or name ends. Every other character is a token of its own.
const NAME = /[\w\u0080-\uffff-]/;
const HEX = /[0-9a-f]/i;
const SPACE = /[ \t\n\f]/;
const is = (re, c) => c !== undefined && re.test(c);
const newline = (c) => c === '\n' || c === '\f';
const validEscape = (css, i) => css[i] === '\\' && i + 1 < css.length && !newline(css[i + 1]);

// The escape that starts at i: the index past it and the character it stands for.
function escape(css, i) {
  let j = i + 1;
  if (!is(HEX, css[j])) {
    const char = String.fromCodePoint(css.codePointAt(j));
    return { end: j + char.length, char };
  }
  while (j < i + 7 && is(HEX, css[j])) j++;
  const cp = parseInt(css.slice(i + 1, j), 16);
  const char = cp === 0 || (cp >= 0xd800 && cp <= 0xdfff) || cp > 0x10ffff ? '\ufffd' : String.fromCodePoint(cp);
  return { end: is(SPACE, css[j]) ? j + 1 : j, char };
}

// The index past the string that opens at i. A backslash before a newline continues it, and a bare newline ends it.
function string(css, i) {
  for (let j = i + 1; j < css.length; j++) {
    if (css[j] === css[i]) return j + 1;
    if (newline(css[j])) return j;
    if (css[j] === '\\') j = validEscape(css, j) ? escape(css, j).end - 1 : j + 1;
  }
  return css.length;
}

// The run of name characters and escapes at i. Its value replaces each escape that stands for a name character with
// that character and keeps any other escape as written, so it can never read as structure.
function word(css, i) {
  let j = i;
  let value = '';
  for (;;) {
    if (is(NAME, css[j])) value += css[j++];
    else if (!validEscape(css, j)) return { end: j, value };
    else {
      const e = escape(css, j);
      value += NAME.test(e.char) ? e.char : css.slice(j, e.end);
      j = e.end;
    }
  }
}

// The index past an unquoted url token whose "url(" ends at i, or -1 when a quote follows and it is a function.
function url(css, i) {
  let j = i;
  while (is(SPACE, css[j])) j++;
  if (css[j] === '"' || css[j] === "'") return -1;
  while (j < css.length && css[j] !== ')') j = validEscape(css, j) ? escape(css, j).end : j + 1;
  return Math.min(j + 1, css.length);
}

function token(css, i) {
  if (css.startsWith('/*', i)) {
    const end = css.indexOf('*/', i + 2);
    return { type: 'comment', end: end < 0 ? css.length : end + 2 };
  }
  if (css[i] === '"' || css[i] === "'") return { type: 'string', end: string(css, i) };
  if (!is(NAME, css[i]) && !validEscape(css, i)) return { type: 'char', end: i + 1 };
  const w = word(css, i);
  const named = css[i - 1] === '#' || css[i - 1] === '@';
  const end = !named && w.value.toLowerCase() === 'url' && css[w.end] === '(' ? url(css, w.end + 1) : -1;
  return end < 0 ? { type: 'word', ...w } : { type: 'url', end };
}

// The file's tokens, as { type, text, value, line }: type is comment, string, url, word or char, and value is text
// except for a word.
function tokenize(css) {
  const out = [];
  let line = 1;
  for (let i = 0; i < css.length;) {
    const t = token(css, i);
    const text = css.slice(i, t.end);
    out.push({ type: t.type, text, value: t.value ?? text, line });
    line += text.split('\n').length - 1;
    i = t.end;
  }
  return out;
}

const blank = (t) => t.type === 'comment' || (t.type === 'char' && /\s/.test(t.text));
const render = (tokens) => tokens.map((t) => (t.type === 'comment' ? ' ' : t.value)).join('').trim();

// The custom property a declaration's tokens set, as { name, value, line }, or null when they set none.
function declaration(tokens) {
  const start = tokens.findIndex((t) => !blank(t));
  const name = tokens[start];
  if (name?.type !== 'word' || !name.value.startsWith('--')) return null;
  const colon = tokens.findIndex((t, k) => k > start && !blank(t));
  if (tokens[colon]?.text !== ':') return null;
  return { name: name.value, value: render(tokens.slice(colon + 1)), line: name.line };
}

const CLOSE = { '(': ')', '[': ']', '{': '}' };

// Every custom property in the file, in order, with the selector and at-rule stack it is set in and the line it starts on.
// As in CSS, a {, } or ; inside parentheses or brackets is part of the value, not structure.
export function declarations(css) {
  const out = [];
  const stack = [];
  const open = [];
  let buf = [];
  const flush = () => {
    const d = declaration(buf);
    if (d) out.push({ ...d, context: stack.join(' ') || ':root', stack: [...stack] });
    buf = [];
  };
  for (const t of tokenize(css.replace(/\r\n?/g, '\n'))) {
    const c = t.type === 'char' ? t.text : '';
    if (open.length || c === '(' || c === '[') {
      if (c === open.at(-1)) open.pop();
      else if (CLOSE[c]) open.push(CLOSE[c]);
      buf.push(t);
    } else if (c === '{') { stack.push(render(buf).replace(/\s+/g, ' ')); buf = []; } else if (c === '}') { flush(); stack.pop(); } else if (c === ';') flush();
    else buf.push(t);
  }
  return out;
}

function closing(text, open) {
  let depth = 0;
  for (let i = open; i < text.length; i++) {
    if (text[i] === '(') depth++;
    else if (text[i] === ')' && --depth === 0) return i;
  }
  return -1;
}

// The value with every var() replaced through `lookup(name)`, or its fallback; null when a name has neither.
export function substitute(value, lookup, depth = 0) {
  if (depth > 10) return null;
  const at = value.indexOf('var(');
  if (at < 0) return value;
  const end = closing(value, at + 3);
  if (end < 0) return null;
  const inner = value.slice(at + 4, end);
  const comma = inner.indexOf(',');
  const name = (comma < 0 ? inner : inner.slice(0, comma)).trim();
  const found = lookup(name);
  const raw = found ?? (comma < 0 ? null : inner.slice(comma + 1).trim());
  const swapped = raw === null ? null : substitute(raw, lookup, depth + 1);
  if (swapped === null) return null;
  return substitute(value.slice(0, at) + swapped + value.slice(end + 1), lookup, depth + 1);
}

// The value with each light-dark(a, b) replaced by its light or its dark side, as the browser picks 1 by color-scheme.
export function inScheme(value, scheme) {
  const at = value.indexOf('light-dark(');
  if (at < 0) return value;
  const end = closing(value, at + 10);
  if (end < 0) return value;
  const inner = value.slice(at + 11, end);
  let depth = 0;
  const comma = [...inner].findIndex((c) => { if (c === '(') depth++; else if (c === ')') depth--; return c === ',' && depth === 0; });
  if (comma < 0) return value;
  const side = scheme === 'dark' ? inner.slice(comma + 1) : inner.slice(0, comma);
  return inScheme(value.slice(0, at) + side.trim() + value.slice(end + 1), scheme);
}

const splitsByScheme = (values) => [...values.values()].some((v) => v.includes('light-dark('));

const ROOT = /^(?::root|html)(?:\s*,\s*(?::root|html))*$/;
const QUALIFIED = /^(?::root|html)?(?:\.([\w-]+)|\[[\w-]+(?:=["']?([\w-]+)["']?)?\])$/;
const SCHEME = /^@media\s*\(\s*prefers-color-scheme\s*:\s*(\w+)\s*\)$/;
const transparentLayer = (part) => part.startsWith('@layer') || part.startsWith('@theme');

// What a context stack is: the base theme, a named theme such as .dark, or neither (a component's own scope).
function contextKind(stack) {
  const parts = stack.filter((p) => !transparentLayer(p));
  if (!parts.length) return { base: true };
  const scheme = parts.length === 2 && SCHEME.exec(parts[0]);
  if (scheme && ROOT.test(parts[1])) return { name: scheme[1] };
  if (parts.length !== 1) return {};
  if (ROOT.test(parts[0])) return { base: true };
  const names = parts[0].split(',').map((s) => QUALIFIED.exec(s.trim())).map((m) => m && (m[1] ?? m[2]));
  return names.every((n) => n && n === names[0]) ? { name: names[0] } : {};
}

// The themes token files define, as [{ name, label, values }]: the base theme, named null, and each root-level
// context, such as .dark or a prefers-color-scheme block, that redefines a base token, with the base values it keeps.
// A base with light-dark() values is 2 themes: its light sides, and its dark sides under whatever a dark context sets.
export function themes(cssTexts) {
  const base = new Map();
  const named = new Map();
  for (const d of cssTexts.flatMap(declarations)) {
    const kind = contextKind(d.stack);
    if (kind.base) base.set(d.name, d.value);
    else if (kind.name) {
      if (!named.has(kind.name)) named.set(kind.name, { label: d.context, values: new Map() });
      named.get(kind.name).values.set(d.name, d.value);
    }
  }
  if (splitsByScheme(base) && !named.has('dark')) named.set('dark', { label: ':root in dark', values: new Map(base) });
  const sided = (values, scheme) => new Map([...values].map(([k, v]) => [k, inScheme(v, scheme)]));
  const out = [{ name: null, label: ':root', values: sided(base, 'light') }];
  for (const [name, t] of named) {
    if ([...t.values.keys()].some((k) => base.has(k))) out.push({ name, label: t.label, values: sided(new Map([...base, ...t.values]), name === 'dark' ? 'dark' : 'light') });
  }
  return out;
}
