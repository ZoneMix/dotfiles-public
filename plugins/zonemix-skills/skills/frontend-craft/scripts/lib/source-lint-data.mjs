// The source-lint checks that read values: loading flags, status colours and uPlot series.
import { calleeName, enclosingFunction, hit, propertiesOf, walk } from './source-lint-ast.mjs';
import { inButton } from './source-lint-labels.mjs';

const LOADING_FLAGS = new Set(['isLoading', 'isPending', 'isFetching']);

function unwrap(ts, node) {
  let n = node;
  while (ts.isNonNullExpression(n) || ts.isParenthesizedExpression(n)) n = n.expression;
  return n;
}

function isQueryData(ts, node) {
  const n = unwrap(ts, node);
  return (ts.isIdentifier(n) && n.text === 'data') || (ts.isPropertyAccessExpression(n) && n.name.text === 'data');
}

function checkOperators(ts) {
  const k = ts.SyntaxKind;
  return new Set([k.EqualsEqualsEqualsToken, k.ExclamationEqualsEqualsToken, k.EqualsEqualsToken, k.ExclamationEqualsToken,
    k.LessThanToken, k.LessThanEqualsToken, k.GreaterThanToken, k.GreaterThanEqualsToken,
    k.AmpersandAmpersandToken, k.BarBarToken, k.QuestionQuestionToken]);
}

// Whether a value is tested rather than shown: compared, negated, joined with && or ||, or used as a condition.
function isChecked(ts, node) {
  let n = node;
  while (ts.isNonNullExpression(n.parent) || ts.isParenthesizedExpression(n.parent)) n = n.parent;
  const p = n.parent;
  if (ts.isBinaryExpression(p)) return checkOperators(ts).has(p.operatorToken.kind);
  if (ts.isPrefixUnaryExpression(p)) return p.operator === ts.SyntaxKind.ExclamationToken;
  return (ts.isConditionalExpression(p) || ts.isIfStatement(p)) && (p.condition ?? p.expression) === n;
}

// The variable a flag is kept in: the name it is destructured to, or the constant its value alone decides.
function keptIn(ts, node) {
  if (ts.isBindingElement(node)) return ts.isIdentifier(node.name) ? node.name : null;
  let n = node;
  while (ts.isParenthesizedExpression(n.parent) || ts.isPrefixUnaryExpression(n.parent) || ts.isBinaryExpression(n.parent)) n = n.parent;
  return ts.isVariableDeclaration(n.parent) && ts.isIdentifier(n.parent.name) ? n.parent.name : null;
}

const namesAProperty = (ts, id) => id.parent.name === id && (ts.isPropertyAccessExpression(id.parent) || ts.isPropertyAssignment(id.parent) || ts.isJsxAttribute(id.parent));

// Whether a loading flag drives buttons alone, which set aria-busy and disabled for themselves while they save.
function onlyOnButtons(ts, sf, node) {
  if (inButton(ts, sf, node)) return true;
  const kept = keptIn(ts, node);
  if (!kept) return false;
  const uses = [];
  walk(ts, enclosingFunction(ts, kept) ?? sf, (n) => {
    if (ts.isIdentifier(n) && n !== kept && n.text === kept.text && !namesAProperty(ts, n) && n.parent.propertyName !== n) uses.push(n);
  });
  return uses.length > 0 && uses.every((use) => inButton(ts, sf, use));
}

function oneSkeleton(ts, sf) {
  const hits = [];
  walk(ts, sf, (node) => {
    if (ts.isPropertyAccessExpression(node) && LOADING_FLAGS.has(node.name.text)) {
      if (!onlyOnButtons(ts, sf, node)) hits.push(hit(sf, node, `reads ${node.name.text}, a loading flag outside AsyncView`));
    } else if (ts.isBindingElement(node) && ts.isObjectBindingPattern(node.parent)) {
      const name = (node.propertyName ?? node.name).getText(sf);
      if (LOADING_FLAGS.has(name) && !onlyOnButtons(ts, sf, node)) hits.push(hit(sf, node, `reads ${name}, a loading flag outside AsyncView`));
    } else if (ts.isPropertyAccessExpression(node) && node.name.text === 'length' && isQueryData(ts, node.expression) && isChecked(ts, node)) {
      hits.push(hit(sf, node, 'checks the length of query data outside AsyncView'));
    }
  });
  return hits;
}

const UTILITY = '(?:text|bg|border(?:-[trblxyse])?|fill|stroke|ring|outline|decoration|accent|caret|shadow|divide|from|via|to|placeholder)';
const STATUS_COLOUR = new RegExp(`(?:\\b${UTILITY}-|--)(?:severity|status)-(?:[a-z0-9-]+|\\$\\{)`, 'g');

function statusWord(ts, sf) {
  const hits = [];
  walk(ts, sf, (node) => {
    if (!ts.isStringLiteralLike(node) && !ts.isTemplateHead(node) && !ts.isTemplateMiddle(node) && !ts.isTemplateTail(node)) return;
    const start = node.getStart(sf);
    for (const m of node.getText(sf).matchAll(STATUS_COLOUR)) {
      hits.push({ pos: start + m.index, found: `\`${m[0]}\` is a status colour outside the Severity primitive` });
    }
  });
  return hits;
}

function importsUplot(ts, sf) {
  let found = false;
  walk(ts, sf, (node) => {
    const spec = ts.isImportDeclaration(node) ? node.moduleSpecifier
      : ts.isCallExpression(node) && calleeName(ts, node) === 'require' ? node.arguments[0] : null;
    if (spec && ts.isStringLiteralLike(spec) && /^uplot(\/|$)/.test(spec.text)) found = true;
  });
  return found;
}

const SERIES_TYPE = /\bSeries\b/;

function seriesObjects(ts, sf) {
  const out = new Set();
  const addAll = (array) => { for (const el of array.elements) if (ts.isObjectLiteralExpression(el)) out.add(el); };
  walk(ts, sf, (node) => {
    const init = ts.isPropertyAssignment(node) || ts.isVariableDeclaration(node) ? node.initializer : null;
    const named = node.name && ts.isIdentifier(node.name) && node.name.text === 'series';
    const typed = ts.isVariableDeclaration(node) && node.type && SERIES_TYPE.test(node.type.getText(sf));
    if (init && ts.isArrayLiteralExpression(init) && (named || typed)) addAll(init);
    else if (init && ts.isObjectLiteralExpression(init) && typed) out.add(init);
    else if (ts.isCallExpression(node) && calleeName(ts, node) === 'addSeries' && node.arguments[0] && ts.isObjectLiteralExpression(node.arguments[0])) out.add(node.arguments[0]);
  });
  return [...out];
}

const CURVE = /spline|stepped|curve|monotone|catmull|bezier/i;
const DRAWN = ['stroke', 'paths', 'points', 'fill', 'width'];
const valueText = (sf, prop) => (prop.initializer ?? prop.name).getText(sf);

function seriesHits(ts, sf, series) {
  const props = propertiesOf(ts, series);
  const paths = props.get('paths');
  if (paths && /bars/i.test(valueText(sf, paths))) return [];
  const hits = [];
  if (paths && CURVE.test(valueText(sf, paths))) hits.push(hit(sf, paths, 'names a curve; draw the line straight with linear paths'));
  if (!DRAWN.some((key) => props.has(key))) return hits;
  const points = props.get('points');
  if (!points) return [...hits, hit(sf, series, 'is a line series with no points drawer, so uPlot draws round marks')];
  if (!points.initializer || !ts.isObjectLiteralExpression(points.initializer)) return hits;
  const own = propertiesOf(ts, points.initializer);
  if (own.get('show')?.initializer?.kind === ts.SyntaxKind.FalseKeyword) hits.push(hit(sf, own.get('show'), 'hides the points, so an isolated value draws nothing'));
  if (!own.has('paths')) hits.push(hit(sf, points, 'has no paths drawer, so uPlot draws round marks'));
  return hits;
}

function straightSquare(ts, sf) {
  return importsUplot(ts, sf) ? seriesObjects(ts, sf).flatMap((s) => seriesHits(ts, sf, s)) : [];
}

export const DATA_CHECKS = [
  { id: 'behavior.one-skeleton', boundary: true, run: oneSkeleton },
  { id: 'colour.status-word', boundary: true, run: statusWord },
  { id: 'chart.straight-square', boundary: false, run: straightSquare },
];
