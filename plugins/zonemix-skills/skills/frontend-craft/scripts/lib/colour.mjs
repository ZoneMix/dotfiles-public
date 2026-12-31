// CSS colour parsing, colour-vision simulation and OKLab lightness, with no browser.
const clamp = (v) => Math.min(1, Math.max(0, v));
const toLinear = (v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
const num = (s, scale = 1) => (s.endsWith('%') ? (parseFloat(s) / 100) * scale : parseFloat(s));

// Machado, Oliveira and Fernandes (2009), applied to linear sRGB.
export const SIMULATIONS = {
  deuteranomaly: [[0.498864, 0.674741, -0.173604], [0.205199, 0.754872, 0.039929], [-0.011131, 0.030969, 0.980162]],
  deuteranopia: [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.01182, 0.04294, 0.968881]],
  protanopia: [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]],
};

function oklabToLinear(L, a, b) {
  const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3;
  const m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3;
  const s = (L - 0.0894841775 * a - 1.291485548 * b) ** 3;
  return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s].map(clamp);
}

function hslToLinear(h, s, l) {
  const k = (n) => (n + h / 30) % 12;
  const a = s * Math.min(l, 1 - l);
  return [0, 8, 4].map((n) => toLinear(l - a * Math.max(-1, Math.min(k(n) - 3, 9 - k(n), 1))));
}

// Linear sRGB [r, g, b] in 0 to 1 for a CSS colour, or null when the value is not a colour this file reads.
export function parseColour(value) {
  const rgb = channelsOf(value);
  return rgb?.every(Number.isFinite) ? rgb : null;
}

function channelsOf(value) {
  const v = value.trim().toLowerCase();
  const hex = /^#([0-9a-f]{3,8})$/.exec(v)?.[1];
  if (hex) {
    const full = hex.length <= 4 ? [...hex].map((c) => c + c).join('') : hex;
    return [0, 2, 4].map((i) => toLinear(parseInt(full.slice(i, i + 2), 16) / 255));
  }
  const fn = /^(rgba?|hsla?|oklch|oklab)\(([^)]*)\)$/.exec(v);
  if (!fn) return null;
  const parts = fn[2].split(/[\s,/]+/).filter(Boolean);
  const [x, y, z] = parts;
  if (fn[1].startsWith('rgb')) return [x, y, z].map((p) => toLinear(clamp(num(p, 255) / 255)));
  if (fn[1].startsWith('hsl')) return hslToLinear(parseFloat(x), num(y, 1), num(z, 1));
  const L = num(x, 1);
  if (fn[1] === 'oklab') return oklabToLinear(L, num(y, 0.4), num(z, 0.4));
  const C = num(y, 0.4);
  const H = (parseFloat(z) * Math.PI) / 180;
  return oklabToLinear(L, C * Math.cos(H), C * Math.sin(H));
}

const toGamma = (v) => (v <= 0.0031308 ? 12.92 * v : 1.055 * v ** (1 / 2.4) - 0.055);
const luminance = ([r, g, b]) => 0.2126 * r + 0.7152 * g + 0.0722 * b;

// The WCAG contrast ratio of 2 linear sRGB colours.
export function contrast(a, b) {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

// A colour at `alpha` painted over an opaque one, blended in gamma-encoded sRGB as browsers do.
export const over = (top, alpha, bottom) => top.map((c, i) => toLinear(alpha * toGamma(c) + (1 - alpha) * toGamma(bottom[i])));

export const simulate =(rgb, matrix) => matrix.map((row) => clamp(row[0] * rgb[0] + row[1] * rgb[1] + row[2] * rgb[2]));

// OKLab lightness of a linear sRGB colour.
export function lightness([r, g, b]) {
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s;
}
