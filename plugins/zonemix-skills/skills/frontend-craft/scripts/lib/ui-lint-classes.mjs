// The class lists a condition switches, as a small tree the Svelte and TypeScript readers both build.
// A node is tokens (classes written out), a list, a switch (a condition picking `on` or `off`) or opaque (a value no read can follow).

export const CLASS_FNS = new Set(['clsx', 'cn', 'cx', 'classnames', 'classNames', 'twMerge', 'twJoin']);
export const EMPTY = Object.freeze({ t: 'list', items: [] });
export const OPAQUE = Object.freeze({ t: 'opaque' });

export const tokens = (text) => ({ t: 'tokens', list: text.split(/\s+/).filter(Boolean) });
export const list = (items) => ({ t: 'list', items });
export const choice = (cond, on, off) => ({ t: 'switch', cond, on, off });
export const squash = (text) => text.replace(/\s+/g, '');
export const firstLine = (text) => text.split('\n')[0].trim().slice(0, 60);

// A template's static words and its expressions. An expression glued to a word, as in `p-${n}`, builds a class no read can follow.
export function template(quasis, exprs) {
  const items = [];
  const last = quasis.length - 1;
  quasis.forEach((q, i) => {
    const words = q.split(/\s+/);
    const from = i > 0 && !/^\s/.test(q) ? 1 : 0;
    const to = i < last && !/\s$/.test(q) ? words.length - 1 : words.length;
    items.push(tokens(words.slice(from, to).join(' ')));
    if (i === last) return;
    const next = quasis[i + 1];
    const glued = ((q !== '' || i > 0) && !/\s$/.test(q)) || ((next !== '' || i + 1 < last) && !/^\s/.test(next));
    items.push(glued ? OPAQUE : exprs[i]);
  });
  return list(items);
}

export const FORM_FIELDS = new Set(['input', 'textarea', 'select']);

// The line of a class token's first whole-word appearance in the [start, end) spans of a file's text, or of `fallback`.
export function tokenLines(text, spans, fallback, lineAt) {
  const edge = (ch) => ch === undefined || /[\s'"`{}]/.test(ch);
  return (tok) => {
    for (const [s, e] of spans) {
      const slice = text.slice(s, e);
      for (let i = slice.indexOf(tok); i >= 0; i = slice.indexOf(tok, i + 1)) if (edge(slice[i - 1]) && edge(slice[i + tok.length])) return lineAt(s + i);
    }
    return lineAt(fallback);
  };
}

export function reach(node, acc = { set: new Set(), opaque: false }) {
  if (node.t === 'opaque') acc.opaque = true;
  else if (node.t === 'tokens') node.list.forEach((x) => acc.set.add(x));
  else if (node.t === 'list') node.items.forEach((x) => reach(x, acc));
  else { reach(node.on, acc); reach(node.off, acc); }
  return acc;
}

export function switchesIn(node, out = []) {
  if (node.t === 'list') node.items.forEach((x) => switchesIn(x, out));
  if (node.t === 'switch') { out.push(node); switchesIn(node.on, out); switchesIn(node.off, out); }
  return out;
}

// Whether an expression's text names the condition as a whole operand, not as part of a longer name or a member of another object.
function mentions(text, key) {
  for (let i = text.indexOf(key); i >= 0; i = text.indexOf(key, i + 1)) {
    if (!/[\w$.]/.test(text[i - 1] ?? '') && !/[\w$]/.test(text[i + key.length] ?? '')) return true;
  }
  return false;
}

// A condition the element also reads in an aria state or its children, or whose tested value its children show,
// as {status} beside status === 'ok', changes more than classes.
const cued = (site, cond) => site.cues.some((c) => mentions(c, cond.key) || (cond.subject && mentions(c, cond.subject)));

// Each condition on a site that changes only classes, with the classes only its true side and only its false side add.
export function switchedGroups(site) {
  const groups = new Map();
  for (const s of switchesIn(site.ir)) {
    const [on, off] = s.cond.neg ? [reach(s.off), reach(s.on)] : [reach(s.on), reach(s.off)];
    const g = groups.get(s.cond.key) ?? { cond: s.cond, on: new Set(), off: new Set(), opaque: false };
    on.set.forEach((x) => g.on.add(x));
    off.set.forEach((x) => g.off.add(x));
    g.opaque ||= on.opaque || off.opaque;
    groups.set(s.cond.key, g);
  }
  return [...groups.values()]
    .filter((g) => !g.opaque && !cued(site, g.cond))
    .map((g) => ({ cond: g.cond, on: [...g.on].filter((x) => !g.off.has(x)), off: [...g.off].filter((x) => !g.on.has(x)) }))
    .filter((g) => g.on.length || g.off.length);
}

export const siteTokens = (site) => reach(site.ir).set;
