// colour.pair-contrast: each text colour a DOM element shows on the surface beneath it, in every state its classes and its
// ancestors' name and in every theme the token files define, measured against WCAG AA.
import { contrast, over, parseColour } from './colour.mjs';
import { substitute } from './tokens.mjs';
import { fileLooks, slotAt, statesOf, surfacesAt } from './ui-lint-looks.mjs';
import { literalColours, readLength } from './ui-lint-value.mjs';

const NORMAL = 4.5;
const LARGE = 3;
const INACTIVE = /disabled/;

// The colour 1 class paints in a theme, as { rgb, alpha }, or null when its value is not 1 colour this reads.
function colourIn(entry, theme) {
  const value = substitute(entry.decl.value, (n) => theme.values.get(n) ?? entry.decl.env.get(n));
  if (value === null) return null;
  const text = value.trim().toLowerCase();
  if (text === 'transparent') return { rgb: [0, 0, 0], alpha: 0 };
  const found = literalColours(text);
  const rgb = found.length === 1 && found[0].text.toLowerCase() === text && parseColour(text);
  return rgb ? { rgb, alpha: found[0].alpha } : null;
}

// The surfaces composited down to the first opaque one, with the entries used; null when one is unknown or none is opaque.
function surfaceIn(chain, theme) {
  const layers = [];
  for (const entry of chain) {
    const c = !entry.unknown && colourIn(entry, theme);
    if (!c) return null;
    layers.push(c);
    if (c.alpha >= 1) break;
  }
  if (!layers.length || layers.at(-1).alpha < 1) return null;
  return { rgb: layers.reduceRight((below, c) => (below ? over(c.rgb, c.alpha, below) : c.rgb), null), used: chain.slice(0, layers.length) };
}

const lengthOf = (entry) => (entry && !entry.unknown ? readLength(entry.decl.value, entry.decl.env) : null);

// 3 to 1 for text at 24 px or larger, or 18.66 px and bold; 4.5 to 1 otherwise, including text whose size no class sets.
function needIn(look, active) {
  const px = lengthOf(slotAt(look, 'size', active));
  const weight = lengthOf(slotAt(look, 'weight', active))?.v ?? 400;
  return px?.u === 'px' && (px.v >= 24 || (px.v >= 18.66 && weight >= 700)) ? LARGE : NORMAL;
}

function measure(look, active, theme) {
  const text = slotAt(look, 'text', active);
  const bg = text && !text.unknown && surfaceIn(surfacesAt(look, active), theme);
  const ink = bg && colourIn(text, theme);
  if (!ink) return null;
  const ratio = contrast(ink.alpha < 1 ? over(ink.rgb, ink.alpha, bg.rgb) : ink.rgb, bg.rgb);
  const need = needIn(look, active);
  return ratio < need ? { text, surfaces: bg.used, ratio, need } : null;
}

// The finding for a failing pair, at the line of whichever class sits on the element nearer the text.
function describe({ text, surfaces }) {
  const [surface, ...below] = surfaces;
  const mine = text.depth >= surface.depth ? text : surface;
  const other = mine === text ? surface : text;
  const from = other.line === mine.line ? '' : ` from line ${other.line}`;
  const under = below.map((e) => ` over ${e.cls} from line ${e.line}`).join('');
  const pair = `${mine === text ? `${text.cls} on ${surface.cls}` : `${surface.cls} behind ${text.cls}`}${from}${under}`;
  return { line: mine.line, key: `${mine.line} ${text.cls} ${surface.cls}`, pair };
}

// 1 hit per line and pair of classes, naming the layers of its lowest ratio and the lowest ratio in each theme.
function record(hits, fail, theme) {
  const { line, key, pair } = describe(fail);
  const hit = hits.get(key) ?? { line, pair, low: Infinity, need: fail.need, themes: new Map() };
  if (fail.ratio < hit.low) Object.assign(hit, { pair, low: fail.ratio });
  hit.themes.set(theme.label, Math.min(hit.themes.get(theme.label) ?? Infinity, fail.ratio));
  hits.set(key, hit);
}

export function pairHits(sites, ctx, themes) {
  const looks = fileLooks(sites, ctx);
  const names = new Set(themes.map((t) => t.name).filter(Boolean));
  const hits = new Map();
  for (const [i, site] of sites.entries()) {
    if (!site.tree?.text) continue;
    for (const look of looks.get(i)) {
      for (const state of statesOf(look, names)) {
        if (INACTIVE.test(state)) continue;
        for (const theme of themes) {
          const fail = measure(look, new Set([...state.split(':').filter(Boolean), ...(theme.name ? [theme.name] : [])]), theme);
          if (fail) record(hits, fail, theme);
        }
      }
    }
  }
  return [...hits.values()].map((h) => ({
    line: h.line,
    rule: 'colour.pair-contrast',
    found: `${h.pair} is ${[...h.themes].map(([label, r]) => `${r.toFixed(2)} to 1 in ${label}`).join(' and ')}, under ${h.need} for ${h.need === LARGE ? 'large' : 'normal'} text`,
  }));
}
