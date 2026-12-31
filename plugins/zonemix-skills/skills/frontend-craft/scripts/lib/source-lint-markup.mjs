// The source-lint checks that read JSX and component structure: tabs, rows, modals, raw controls, raw layout and painted colours.
import { attr, attributesOf, calleeName, eachOpening, enclosingFunction, functionName, hit, propertiesOf, tagName, walk } from './source-lint-ast.mjs';
import { CONTROL_CHECKS } from './source-lint-controls.mjs';
import { LABEL_CHECKS } from './source-lint-labels.mjs';
import { literalColours } from './ui-lint-value.mjs';

const TAB_ROLES = new Set(['tab', 'tablist']);
const STATE_HOOKS = new Set(['useState', 'useReducer']);
const namedForTabs = (name) => name.split(/(?=[A-Z])|_/).some((word) => /^(tabs?|filters?)$/i.test(word));

function rendersTabs(ts, sf, fn) {
  let found = false;
  eachOpening(ts, fn, (_, opening) => { if (TAB_ROLES.has(attr(ts, sf, opening, 'role'))) found = true; });
  return found;
}

function urlState(ts, sf) {
  const hits = [];
  walk(ts, sf, (node) => {
    if (!ts.isCallExpression(node) || !STATE_HOOKS.has(calleeName(ts, node))) return;
    const fn = enclosingFunction(ts, node);
    const name = fn && functionName(ts, fn);
    if (!name || !/^[A-Z]/.test(name)) return;
    if (namedForTabs(name)) hits.push(hit(sf, node, `in ${name}, a component named for tabs or filters`));
    else if (rendersTabs(ts, sf, fn)) hits.push(hit(sf, node, `in ${name}, a component that renders role=tab or tablist`));
  });
  return hits;
}

const ROW_TAGS = new Set(['tr', 'li']);
const ROW_ROLES = new Set(['row', 'listitem']);
const LINK_TAGS = new Set(['a', 'Link']);

function rowAround(ts, sf, node) {
  for (let p = node.parent; p; p = p.parent) {
    if (!ts.isJsxElement(p)) continue;
    const tag = tagName(sf, p.openingElement);
    if (ROW_TAGS.has(tag)) return tag;
    const role = attr(ts, sf, p.openingElement, 'role');
    if (ROW_ROLES.has(role)) return `role=${role}`;
  }
  return null;
}

function rowClick(ts, sf) {
  const hits = [];
  eachOpening(ts, sf, (node, opening) => {
    const tag = tagName(sf, opening);
    const row = LINK_TAGS.has(tag) && rowAround(ts, sf, node);
    if (row) hits.push(hit(sf, opening, `is a link inside a row (${row}) drawn by hand`));
  });
  return hits;
}

function nestedModals(ts, sf) {
  const hits = [];
  eachOpening(ts, sf, (_, opening) => {
    const what = [
      tagName(sf, opening) === 'dialog' && 'a raw dialog element',
      attr(ts, sf, opening, 'role') === 'dialog' && 'role=dialog',
      attr(ts, sf, opening, 'aria-modal') !== undefined && 'aria-modal',
    ].filter(Boolean);
    if (what.length) hits.push(hit(sf, opening, `is ${what.join(' with ')}, a modal outside the Dialog primitive`));
  });
  return hits;
}

const RAW_CONTROLS = new Set(['input', 'select', 'textarea', 'button']);

function reuse(ts, sf) {
  const hits = [];
  eachOpening(ts, sf, (_, opening) => {
    const tag = tagName(sf, opening);
    if (RAW_CONTROLS.has(tag)) hits.push(hit(sf, opening, `is a raw ${tag} outside the shared primitives`));
  });
  return hits;
}

// Runs only when the project has adopted Box, and bans exactly the elements that Box renders.
function rawLayout(ts, sf, { boxElements }) {
  const hits = [];
  if (!boxElements) return hits;
  eachOpening(ts, sf, (_, opening) => {
    const tag = tagName(sf, opening);
    if (boxElements.has(tag)) hits.push(hit(sf, opening, `is a raw ${tag} in a project that has Box`));
  });
  return hits;
}

const PAINT_ATTRIBUTES = new Set(['fill', 'stroke', 'color', 'stopColor', 'floodColor', 'lightingColor']);

function paintedValues(ts, sf, attribute) {
  const expr = attribute.initializer && ts.isJsxExpression(attribute.initializer) ? attribute.initializer.expression : attribute.initializer;
  if (!expr) return [];
  const name = attribute.name.getText(sf);
  if (PAINT_ATTRIBUTES.has(name)) return [expr];
  if (name !== 'style' || !ts.isObjectLiteralExpression(expr)) return [];
  return [...propertiesOf(ts, expr)].filter(([key]) => !key.startsWith('--')).map(([, property]) => property);
}

function paintedLiterals(ts, sf) {
  const hits = [];
  eachOpening(ts, sf, (_, opening) => {
    for (const attribute of attributesOf(ts, opening)) {
      for (const value of paintedValues(ts, sf, attribute)) {
        walk(ts, value, (node) => {
          if (ts.isStringLiteralLike(node) && literalColours(node.text).length) hits.push(hit(sf, node, `is a raw colour in ${attribute.name.getText(sf)}`));
        });
      }
    }
  });
  return hits;
}

export const MARKUP_CHECKS = [
  { id: 'behavior.url-state', boundary: true, run: urlState },
  { id: 'behavior.row-click', boundary: true, run: rowClick },
  { id: 'behavior.no-nested-modals', boundary: true, run: nestedModals },
  { id: 'consistency.reuse', boundary: true, run: reuse },
  { id: 'layout.box', boundary: true, run: rawLayout },
  { id: 'colour.literal', boundary: false, run: paintedLiterals },
  ...CONTROL_CHECKS,
  ...LABEL_CHECKS,
];
