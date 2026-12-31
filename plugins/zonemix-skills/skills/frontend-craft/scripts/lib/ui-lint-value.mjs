// Reads CSS values: function calls, lengths in px, and literal colours.

const ROOT_PX = 16;

// Every function call in a value, nested ones included, as { name, args } with args the raw inner text.
export function functionCalls(value) {
  const calls = [];
  const open = [];
  const re = /([a-zA-Z-][\w-]*)?\(|\)|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/g;
  for (const m of value.matchAll(re)) {
    if (m[0].startsWith('"') || m[0].startsWith("'")) continue;
    if (m[0] === ')') {
      const top = open.pop();
      if (top?.name) calls.push({ name: top.name.toLowerCase(), args: value.slice(top.start, m.index) });
    } else {
      open.push({ name: m[1], start: m.index + m[0].length });
    }
  }
  return calls;
}

function splitTopLevel(text, sep) {
  const parts = [];
  let depth = 0;
  let cur = '';
  for (const ch of text) {
    if (ch === '(') depth++;
    if (ch === ')') depth--;
    if (depth === 0 && sep.test(ch)) { if (cur.trim()) parts.push(cur.trim()); cur = ''; } else cur += ch;
  }
  if (cur.trim()) parts.push(cur.trim());
  return parts;
}

export const spaceParts = (value) => splitTopLevel(value, /\s/);

function tokens(text) {
  const re = /\s+|(\d*\.?\d+(?:e[+-]?\d+)?)([a-z%]*)|(--?[a-zA-Z_][\w-]*)\(|(--[\w-]+)|([a-zA-Z_][\w-]*)\(|[()*/+,-]|[a-zA-Z_][\w-]*|./gi;
  const out = [];
  for (const m of text.matchAll(re)) {
    if (/^\s+$/.test(m[0])) continue;
    if (m[1] !== undefined) out.push({ t: 'num', v: Number(m[1]), u: m[2].toLowerCase() });
    else if (m[3] || m[5]) out.push({ t: 'fn', v: (m[3] || m[5]).toLowerCase() });
    else if (m[4]) out.push({ t: 'ident', v: m[4] });
    else out.push({ t: m[0] });
  }
  return out;
}

const UNITS = { '': (v) => ({ v, u: '' }), px: (v) => ({ v, u: 'px' }), rem: (v) => ({ v: v * ROOT_PX, u: 'px' }), em: (v) => ({ v, u: 'em' }), ch: (v) => ({ v, u: 'ch' }), '%': (v) => ({ v, u: '%' }) };

function combine(op, a, b) {
  if (!a || !b) return null;
  if (op === '*') return a.u && b.u ? null : { v: a.v * b.v, u: a.u || b.u };
  if (op === '/') return b.u || b.v === 0 ? null : { v: a.v / b.v, u: a.u };
  if (a.u !== b.u && a.v !== 0 && b.v !== 0) return null;
  return { v: op === '+' ? a.v + b.v : a.v - b.v, u: a.u || b.u };
}

// A recursive-descent reader over calc() expressions. `env` maps custom property names to values.
function parser(toks, env, depth) {
  let i = 0;
  const peek = () => toks[i]?.t;
  const next = () => toks[i++];
  const args = () => {
    const start = i;
    let d = 0;
    while (i < toks.length && !(d === 0 && peek() === ')')) { if (peek() === '(' || peek() === 'fn') d++; if (peek() === ')') d--; i++; }
    const inner = toks.slice(start, i);
    next();
    return inner;
  };
  const call = (name) => {
    const inner = args();
    if (name === 'calc') return evaluate(inner, env, depth);
    if (name === 'var') {
      const comma = inner.findIndex((t) => t.t === ',');
      const ref = inner[0]?.t === 'ident' && env.get(inner[0].v);
      if (ref !== undefined && ref !== false) return readLength(ref, env, depth + 1);
      return comma >= 0 ? evaluate(inner.slice(comma + 1), env, depth) : null;
    }
    if (name === '--spacing') return combine('*', evaluate(inner, env, depth), readLength(env.get('--spacing') ?? '', env, depth + 1));
    return null;
  };
  const factor = () => {
    const tok = next();
    if (!tok) return null;
    if (tok.t === '-') { const f = factor(); return f && { v: -f.v, u: f.u }; }
    if (tok.t === 'num') return UNITS[tok.u]?.(tok.v) ?? null;
    if (tok.t === '(') { const e = expr(); next(); return e; }
    if (tok.t === 'fn') return call(tok.v);
    return null;
  };
  const term = () => {
    let a = factor();
    while (peek() === '*' || peek() === '/') a = combine(next().t, a, factor());
    return a;
  };
  const expr = () => {
    let a = term();
    while (peek() === '+' || peek() === '-') a = combine(next().t, a, term());
    return a;
  };
  return { expr, done: () => i >= toks.length };
}

function evaluate(toks, env, depth) {
  if (depth > 8) return null;
  const p = parser(toks, env, depth);
  const out = p.expr();
  return p.done() ? out : null;
}

// One CSS length as { v, u } with u one of px, em, ch, % or '' for a bare number; null when unknown (auto, an unset var).
export function readLength(text, env = new Map(), depth = 0) {
  return evaluate(tokens(String(text).trim()), env, depth);
}

const COLOUR_FNS = new Set(['rgb', 'rgba', 'hsl', 'hsla', 'oklch', 'oklab', 'lab', 'lch', 'hwb', 'color']);
const NUMERIC = /^[+-]?(\d|\.\d)/;

function alphaOf(channels, alpha) {
  const a = alpha ?? (channels.length === 4 ? channels[3] : undefined);
  return a === undefined ? 1 : parseFloat(a) / (a.endsWith('%') ? 100 : 1);
}

function parseFunction({ name, args }) {
  const [body, alpha] = splitTopLevel(args, /\//);
  let channels = splitTopLevel(body ?? '', /[\s,]/);
  if (name === 'color') channels = channels.slice(1);
  if (!channels.some((c) => NUMERIC.test(c))) return null;
  const rgb = name.startsWith('rgb') && channels.length >= 3 && channels.slice(0, 3).every((c) => /^\d+(\.\d+)?$/.test(c))
    ? channels.slice(0, 3).map(Number) : null;
  return { text: `${name}(${args})`, rgb, alpha: alphaOf(channels, alpha) };
}

function parseHex(hex) {
  const h = hex.slice(1);
  const full = h.length <= 4 ? [...h].map((c) => c + c).join('') : h;
  const n = (i) => parseInt(full.slice(i, i + 2), 16);
  return { text: hex, rgb: [n(0), n(2), n(4)], alpha: full.length === 8 ? n(6) / 255 : 1 };
}

const stripOpaque = (value) => value.replace(/url\((?:[^)"']|"[^"]*"|'[^']*')*\)|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/gi, ' ');

// The literal colours a value paints with, as { text, rgb, alpha }. A colour with alpha 0 paints nothing and is left out.
export function literalColours(value) {
  const clean = stripOpaque(value);
  const hexes = [...clean.matchAll(/(?<![\w-])#([0-9a-f]{3,8})(?![\w-])/gi)]
    .filter((m) => [3, 4, 6, 8].includes(m[1].length)).map((m) => parseHex(m[0]));
  const fns = functionCalls(clean).filter((c) => COLOUR_FNS.has(c.name)).map(parseFunction).filter(Boolean);
  return [...hexes, ...fns].filter((c) => !(c.alpha === 0));
}

export const varNames = (value) => functionCalls(value).filter((c) => c.name === 'var').map((c) => c.args.split(',')[0].trim());

export const hasGradient = (value) => functionCalls(stripOpaque(value)).some((c) => c.name.endsWith('-gradient'));
