// Decides each ui-lint rule for 1 CSS declaration, so generated utilities and project CSS share 1 definition,
// and what a declaration shows when a condition switches the class that sets it.
import { hasGradient, literalColours, readLength, spaceParts, varNames } from './ui-lint-value.mjs';

export const RULE_IDS = ['spacing.scale', 'spacing.arbitrary', 'colour.literal', 'colour.default-palette', 'type.root-size', 'less.gradient', 'colour.not-alone', 'colour.pair-contrast'];

const STEPS = [0, 4, 8, 16, 24];
const BLOCK_STEPS = [...STEPS, 32, 48];
const SPACING = /^(margin|padding)(-(top|right|bottom|left|block|inline)(-(start|end))?)?$|^(gap|row-gap|column-gap)$/;
const BLOCK_PROPS = new Set(['margin-top', 'margin-bottom', 'margin-block', 'margin-block-start', 'margin-block-end', 'row-gap']);
const GRADIENT_PROPS = new Set(['background', 'background-image', 'border-image', 'border-image-source']);
const ROOT_SIZES = new Set(['16px', '100%', '1rem', 'medium']);

export const isSpacingProp = (prop) => SPACING.test(prop);

// A screen-reader-only box clipped to nothing, whose spacing paints no gap.
export const clipsToNothing = (prop, value) => (prop === 'clip' && /^rect\(0(px)?,?\s*0(px)?,?\s*0(px)?,?\s*0(px)?\)$/.test(value.trim()))
  || (prop === 'clip-path' && value.trim() === 'inset(50%)');

// Whether each part of a spacing value sits on the block axis only, by the CSS shorthand expansion.
function blockAxis(prop, count) {
  if (BLOCK_PROPS.has(prop)) return Array(count).fill(true);
  if (prop === 'gap') return count === 1 ? [true] : [true, false];
  if (prop === 'margin') return [[false], [true, false], [true, false, true], [true, false, true, false]][count - 1] ?? Array(count).fill(false);
  return Array(count).fill(false);
}

const near = (a, b) => Math.abs(a - b) < 0.01;
const px = (n) => `${Math.round(n * 100) / 100}px`;

// What is off the scale in a spacing declaration, or null when every part is on it or cannot be read.
export function offScale(prop, value, env) {
  if (!isSpacingProp(prop)) return null;
  const parts = spaceParts(value);
  const block = blockAxis(prop, parts.length);
  for (const [i, part] of parts.entries()) {
    const len = readLength(part, env);
    if (!len || len.u === '%' || len.v === 0) continue;
    if (len.u === 'em' || len.u === 'ch') return `${prop}: ${value} (${len.v}${len.u}, and the scale is px)`;
    if (len.u !== 'px') continue;
    const steps = block[i] ? BLOCK_STEPS : STEPS;
    if (!steps.some((s) => near(Math.abs(len.v), s))) return `${prop}: ${value} (${px(len.v)})`;
  }
  return null;
}

const isCustom = (prop) => prop.startsWith('--');

// The literal colours a declaration paints with. A custom property defines a token, unless it is a utility's own --tw-* channel.
// In a utility, a literal that is a theme token's value, which Tailwind inlines, reads that token.
// A grey or black shadow lifts a layer and paints no palette colour; runtime less.glow owns coloured shadows.
const neutralShadow = (prop, c) => /shadow/.test(prop) && c.rgb && c.rgb[0] === c.rgb[1] && c.rgb[1] === c.rgb[2];

export function literalsIn(prop, value, { utility, isToken }) {
  if (isCustom(prop) && !(utility && prop.startsWith('--tw-'))) return [];
  return literalColours(value).filter((c) => !(utility && isToken(c)) && !neutralShadow(prop, c));
}

const rgbKey = (rgb) => rgb.join(',');
const rgbKeys = (values) => new Set(values.flatMap((v) => literalColours(v).filter((c) => c.rgb)).map((c) => rgbKey(c.rgb)));
const norm = (text) => text.replace(/\s+/g, ' ').trim().toLowerCase();

// Whether a literal colour in a utility is the value of a theme token: in v4 a custom property's text, in v3 a resolved theme colour.
export function tokenMatcher(palette, customValues) {
  if (palette.kind === 'theme') {
    const values = new Set([...customValues].map(norm));
    return (c) => values.has(norm(c.text));
  }
  const keys = rgbKeys(palette.theme);
  return (c) => Boolean(c.rgb) && keys.has(rgbKey(c.rgb));
}

// The default palette colour a utility declaration reads, or null.
export function paletteMatcher(palette, projectDefined) {
  if (palette.kind === 'theme') {
    return (prop, value) => varNames(value).find((n) => palette.names.has(n) && !projectDefined.has(n)) ?? null;
  }
  const keys = rgbKeys(palette.defaults);
  const anyLiteral = { utility: true, isToken: () => false };
  return (prop, value) => literalsIn(prop, value, anyLiteral).find((c) => c.rgb && keys.has(rgbKey(c.rgb)))?.text ?? null;
}

export const gradientIn = (prop, value) => GRADIENT_PROPS.has(prop) && hasGradient(value);

const ROOT_SELECTOR = /^(html|:root)([.#[:][^\s>+~]*)?$/i;

export function rootSizeIn(selectors, prop, value) {
  if (prop !== 'font-size' || ROOT_SIZES.has(value.trim().toLowerCase())) return false;
  return selectors.some((s) => ROOT_SELECTOR.test(s.trim()));
}

const COLOUR_PROP = /^(color|background-color|border(-(top|right|bottom|left|block|inline)(-(start|end))?)?-color|outline-color|text-decoration-color|column-rule-color|caret-color|accent-color|fill|stroke|stop-color|opacity|fill-opacity|stroke-opacity)$/;
const COLOUR_CHANNEL = /^--tw-[\w-]*-(color|opacity)$/;
const NEUTRAL_PROP = /^(transition(-[a-z-]+)?|cursor|pointer-events|user-select|-webkit-user-select|will-change|--.*)$/;

function animationWords(value, env, depth = 0) {
  const deeper = depth < 4 ? varNames(value).flatMap((n) => animationWords(env.get(n) ?? '', env, depth + 1)) : [];
  return [...value.split(/[\s,()]+/), ...deeper];
}

const LINE_COLOUR = /^(border(-(top|right|bottom|left|block|inline)(-(start|end))?)?-color|outline-color|text-decoration-color)$/;

// A line drawn in or out of transparent, or an element shown from opacity 0, appears or goes, which is a shape.
const appears = ({ prop, value }) => (LINE_COLOUR.test(prop) && value.trim() === 'transparent') || (prop === 'opacity' && /^0(\.0*)?%?$/.test(value.trim()));

// What 1 declaration a state switches on shows: 'colour', 'neutral' (paints nothing, as a transition or cursor) or 'shape'.
// An animation is colour when every keyframe it runs sets only colour or opacity, as a pulse does.
export function stateCue(decl, keyframes) {
  if (appears(decl)) return 'shape';
  if (COLOUR_PROP.test(decl.prop) || COLOUR_CHANNEL.test(decl.prop)) return 'colour';
  if (NEUTRAL_PROP.test(decl.prop)) return 'neutral';
  if (decl.prop !== 'animation' && decl.prop !== 'animation-name') return 'shape';
  const frames = animationWords(decl.value, decl.env).filter((w) => keyframes.has(w));
  return frames.length && frames.every((f) => [...keyframes.get(f)].every((p) => COLOUR_PROP.test(p))) ? 'colour' : 'shape';
}
