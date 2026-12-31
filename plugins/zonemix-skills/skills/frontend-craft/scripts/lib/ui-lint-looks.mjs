// What each DOM element's classes paint, for the pair check: per state, such as hover or aria-pressed, its text colour,
// surface, font size and weight, under each way its conditions can go, with its nearest DOM ancestor's look beneath.
import { reach, switchesIn } from './ui-lint-classes.mjs';
import { variantsOf } from './ui-lint-sources.mjs';

export const UNKNOWN = Object.freeze({ unknown: true, cls: '?' });
const SLOTS = { color: 'text', 'background-color': 'surface', background: 'surface', 'font-size': 'size', 'font-weight': 'weight' };
const NO_OP_CLASS = /^(group|peer)(\/[\w-]+)?$/;
const STYLES_OTHERS = /^(\[|\*)/;
const PSEUDO_ELEMENTS = new Set(['before', 'after', 'selection', 'marker', 'file', 'first-letter', 'first-line', 'backdrop']);
const MAX_CONDITIONS = 6;
const MAX_LOOKS = 64;
const OPAQUE_LOOK = Object.freeze({ unknown: true });

// The slots 1 class sets, keyed by its variants. A class with no Tailwind CSS that the project's own CSS colours is unknown.
function slotsOf(cls, ctx) {
  const decls = ctx.decls.get(cls);
  if (!decls) return NO_OP_CLASS.test(cls) || !ctx.paints.has(cls) ? [] : [{ slot: 'text', key: '', unknown: true }, { slot: 'surface', key: '', unknown: true }];
  const { variants } = variantsOf(cls);
  if (variants.some((v) => STYLES_OTHERS.test(v) || PSEUDO_ELEMENTS.has(v))) return [];
  const key = [...variants].sort().join(':');
  return decls.filter((d) => SLOTS[d.prop]).map((d) => ({ slot: SLOTS[d.prop], key, decl: d }));
}

function expand(node, assign, acc = { tokens: new Set(), opaque: false }) {
  if (node.t === 'opaque') acc.opaque = true;
  else if (node.t === 'tokens') node.list.forEach((x) => acc.tokens.add(x));
  else if (node.t === 'list') node.items.forEach((x) => expand(x, assign, acc));
  else {
    const value = assign.get(node.cond.key);
    if (value === undefined) { expand(node.on, assign, acc); expand(node.off, assign, acc); } else expand(value !== node.cond.neg ? node.on : node.off, assign, acc);
  }
  return acc;
}

// Each way the element's conditions that switch a painting class can go, with the classes it then has; null past MAX_CONDITIONS.
function alternatives(ir, ctx) {
  const paints = (s) => { const r = reach(s); return r.opaque || [...r.set].some((c) => slotsOf(c, ctx).length); };
  const keys = [...new Set(switchesIn(ir).filter(paints).map((s) => s.cond.key))];
  if (keys.length > MAX_CONDITIONS) return null;
  return Array.from({ length: 2 ** keys.length }, (_, bits) => {
    const assign = new Map(keys.map((k, i) => [k, Boolean(bits & (1 << i))]));
    return { assign, ...expand(ir, assign) };
  });
}

function ownLook(alt, site, ctx) {
  if (alt.opaque || site.tree.styled) return OPAQUE_LOOK;
  const slots = { text: new Map(), surface: new Map(), size: new Map(), weight: new Map() };
  for (const cls of alt.tokens) {
    for (const s of slotsOf(cls, ctx)) {
      const entry = s.unknown ? UNKNOWN : { cls, decl: s.decl, line: site.tree.lineOf(cls), depth: site.tree.depth };
      const prev = slots[s.slot].get(s.key);
      slots[s.slot].set(s.key, prev && prev.cls !== entry.cls ? UNKNOWN : entry);
    }
  }
  return { slots };
}

function joined(a, b) {
  const out = new Map(a);
  for (const [k, v] of b) { if (out.has(k) && out.get(k) !== v) return null; out.set(k, v); }
  return out;
}

// The looks of every DOM element in a file, by site index: 1 per consistent way its own and its ancestors' conditions go.
export function fileLooks(sites, ctx) {
  const looks = new Map();
  for (const [i, site] of sites.entries()) {
    if (!site.tree) continue;
    const parents = site.tree.parent === null ? [null] : looks.get(site.tree.parent);
    const alts = alternatives(site.ir, ctx) ?? [{ assign: new Map(), opaque: true }];
    const out = [];
    for (const parent of parents) {
      for (const alt of alts) {
        const assign = joined(parent?.assign ?? [], alt.assign);
        if (assign) out.push({ own: ownLook(alt, site, ctx), parent, assign });
      }
    }
    looks.set(i, out.length > MAX_LOOKS ? [{ own: OPAQUE_LOOK, parent: null, assign: new Map() }] : out);
  }
  return looks;
}

// The entry whose variants are the largest subset of the active ones; UNKNOWN when 2 different classes tie.
function pick(map, active) {
  let best = null;
  let size = -1;
  let tie = false;
  for (const [key, entry] of map) {
    const segs = key ? key.split(':') : [];
    if (!segs.every((s) => active.has(s))) continue;
    if (segs.length > size) { best = entry; size = segs.length; tie = false; } else if (segs.length === size && entry.cls !== best.cls) tie = true;
  }
  return tie ? UNKNOWN : best;
}

// An inherited slot (text, size or weight) in the active variants: the element's own, else its nearest ancestor's.
export function slotAt(look, slot, active) {
  for (let l = look; l; l = l.parent) {
    if (l.own.unknown) return UNKNOWN;
    const e = pick(l.own.slots[slot], active);
    if (e) return e;
  }
  return null;
}

// The surfaces painted under the element's text in the active variants, nearest first.
export function surfacesAt(look, active) {
  const chain = [];
  for (let l = look; l; l = l.parent) {
    if (l.own.unknown) return [...chain, UNKNOWN];
    const e = pick(l.own.slots.surface, active);
    if (e) chain.push(e);
  }
  return chain;
}

// Every variant set the look or its ancestors name, with theme variants such as dark taken out, since each theme adds its own.
export function statesOf(look, themeNames) {
  const keys = new Set(['']);
  for (let l = look; l; l = l.parent) {
    if (l.own.unknown) break;
    for (const map of Object.values(l.own.slots)) for (const k of map.keys()) keys.add(k.split(':').filter((s) => s && !themeNames.has(s)).join(':'));
  }
  return keys;
}
