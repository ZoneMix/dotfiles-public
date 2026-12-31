// The source-lint checks on how a control is used: restyled components, focus rings and short selects.
import { dirname, join } from 'node:path';
import { attr, attributesOf, eachOpening, hit, openingOf, propertyName, tagName } from './source-lint-ast.mjs';
import { classesIn, classesOf, paintsText } from './source-lint-classes.mjs';
import { variantsOf } from './ui-lint-sources.mjs';

// Whether an import path, relative or behind an alias such as @/, leads into 1 of the primitives folders.
function fromPrimitives(file, specifier, dirs) {
  if (specifier.startsWith('.')) return dirs.some((dir) => `${join(dirname(file), specifier)}/`.startsWith(`${dir}/`));
  const aliased = /^[@~$#][\w-]*\/(.+)$/.exec(specifier)?.[1];
  return Boolean(aliased) && dirs.some((dir) => `${aliased}/`.startsWith(`${dir.replace(/^(src|app|lib)\//, '')}/`));
}

function systemComponents(ts, sf, dirs) {
  const names = new Set();
  for (const s of sf.statements.filter((n) => ts.isImportDeclaration(n) && n.importClause && fromPrimitives(sf.fileName, n.moduleSpecifier.text, dirs))) {
    const { name, namedBindings } = s.importClause;
    if (name) names.add(name.text);
    if (namedBindings) (ts.isNamespaceImport(namedBindings) ? [namedBindings] : namedBindings.elements).forEach((e) => names.add(e.name.text));
  }
  return names;
}

const LOOK_CLASS = /^(?:(?:border|ring|outline|shadow|rounded)(?:-|$)|(?:bg|fill|stroke|from|via|to)-)/;
const TABLE_CLASS = /^border-(?:collapse|separate|spacing)(?:-|$)/;
const LOOK_STYLE = /^(?:color|fill|stroke|background\w*|border(?!Collapse|Spacing)\w*|outline\w*|boxShadow)$/;
const camel = (property) => property.replace(/-(\w)/g, (_, c) => c.toUpperCase());

function isLook(token, colours) {
  const utility = variantsOf(token).utility.replace(/^!/, '');
  const property = /^\[([a-z-]+):/.exec(utility)?.[1];
  if (property) return LOOK_STYLE.test(camel(property));
  return (LOOK_CLASS.test(utility) && !TABLE_CLASS.test(utility)) || paintsText(utility, colours);
}

// The properties an inline style object sets, or none when the style is worked out elsewhere.
function styleOf(ts, sf, opening) {
  const value = attributesOf(ts, opening).find((a) => a.name.getText(sf) === 'style')?.initializer;
  const style = value && ts.isJsxExpression(value) ? value.expression : null;
  return style && ts.isObjectLiteralExpression(style) ? style.properties : [];
}

function restyled(ts, sf, { primitives, colours }) {
  const hits = [];
  const system = systemComponents(ts, sf, primitives);
  eachOpening(ts, sf, (_, opening) => {
    const tag = tagName(sf, opening);
    if (!system.has(tag.split('.')[0])) return;
    for (const a of attributesOf(ts, opening).filter((x) => ['class', 'className'].includes(x.name.getText(sf)))) {
      const look = classesIn(ts, a.initializer).find(({ token }) => isLook(token, colours));
      if (look) hits.push(hit(sf, look.node, `restyles ${tag} with ${look.token}`));
    }
    const key = styleOf(ts, sf, opening).find((p) => LOOK_STYLE.test(propertyName(ts, p) ?? ''));
    if (key) hits.push(hit(sf, key, `restyles ${tag} in place`));
  });
  return hits;
}

const FOCUS = 'focus(?:-visible|-within)?';
const ON_FOCUS = new RegExp(`^(?:(?:(?:group|peer)-)?(?:has-|data-)?${FOCUS}(?:/[\\w-]+)?|data-\\[${FOCUS}\\]|(?:(?:group|peer)-)?(?:has-)?\\[(?!.*:not\\().*:${FOCUS}(?![\\w-]).*\\](?:/[\\w-]+)?)$`);
const RING = /^!?(?:inset-)?(?:ring|outline)(?:-|$)/;
const NO_RING = /^!?outline-(?:none|hidden)!?$/;
const takesOff = (token) => NO_RING.test(variantsOf(token).utility);

function changesRing(token) {
  const { variants, utility } = variantsOf(token);
  return variants.length ? variants.some((v) => ON_FOCUS.test(v)) && RING.test(utility) : takesOff(token);
}

// An element only a script focuses, such as the target of a skip link, may show no ring.
const focusedByScript = (ts, sf, opening) => attributesOf(ts, opening).some((a) => /^tabindex$/i.test(a.name.getText(sf)) && /^[{"']+\s*-1\s*[}"']+$/.test(a.initializer?.getText(sf) ?? ''));

function ownFocusRing(ts, sf) {
  const rings = new Map();
  for (const { opening, token, node } of classesOf(ts, sf)) {
    if (changesRing(token) && !(opening && takesOff(token) && focusedByScript(ts, sf, opening))) rings.set(node, [...(rings.get(node) ?? []), token]);
  }
  const hits = [...rings].map(([node, tokens]) => hit(sf, node, `changes the focus ring with ${tokens.join(' ')}`));
  eachOpening(ts, sf, (_, opening) => {
    const off = styleOf(ts, sf, opening).find((p) => propertyName(ts, p) === 'outline' && /^(?:0|(["'])(?:none|0)\1)$/.test(p.initializer?.getText(sf) ?? ''));
    if (off && !focusedByScript(ts, sf, opening)) hits.push(hit(sf, off, 'takes the focus ring off in place'));
  });
  return hits;
}

const OPTION = /^(?:option|Option|Item|\w*(?:Option|Item))$/;
const TRIGGER = /Trigger$/;
const PART = /^(?:[a-z]\w*|Select\.?(?:Value|Icon|Label|Separator|Arrow|Indicator|ScrollUpButton|ScrollDownButton))$/;

// The options a Select writes out, or null when any part of it is worked out while the page runs or in another component.
function fixedOptions(ts, sf, node, opening) {
  const given = attributesOf(ts, opening).find((p) => p.name.getText(sf) === 'options');
  const list = given?.initializer && ts.isJsxExpression(given.initializer) ? given.initializer.expression : null;
  if (given) return list && ts.isArrayLiteralExpression(list) && !list.elements.some((e) => ts.isSpreadElement(e)) ? list.elements.length : null;
  if (!ts.isJsxElement(node)) return null;
  let count = 0;
  let open = false;
  const read = (child) => {
    if (ts.isJsxExpression(child)) open ||= Boolean(child.expression);
    const o = openingOf(ts, child);
    const tag = o ? tagName(sf, o) : '';
    if (TRIGGER.test(tag)) return;
    if (OPTION.test(tag.split('.').at(-1))) count += 1;
    else if (ts.isJsxElement(child) || ts.isJsxFragment(child)) child.children.forEach(read);
    else if (o && !PART.test(tag)) open = true;
  };
  node.children.forEach(read);
  return open ? null : count;
}

const MANY = /^(?:multiple|tags)$/;

function takesSeveral(ts, sf, opening) {
  const has = (name) => attr(ts, sf, opening, name) !== undefined;
  return /Multi/.test(tagName(sf, opening)) || has('multiple') || has('isMulti') || ['mode', 'selectionMode'].some((name) => MANY.test(attr(ts, sf, opening, name) ?? ''));
}

function fewOptions(ts, sf) {
  const hits = [];
  eachOpening(ts, sf, (node, opening) => {
    if (!/^(?:\w*Select|Select\.Root)$/.test(tagName(sf, opening)) || takesSeveral(ts, sf, opening)) return;
    const count = fixedOptions(ts, sf, node, opening);
    if (count === 2 || count === 3) hits.push(hit(sf, opening, `hides ${count} fixed options behind a press`));
  });
  return hits;
}

export const CONTROL_CHECKS = [
  { id: 'system.no-restyle', boundary: true, run: restyled },
  { id: 'system.focus-ring', boundary: true, run: ownFocusRing },
  { id: 'behavior.few-options', boundary: false, run: fewOptions },
];
