// Finds the class sites of a TS, TSX, JS or JSX file, parsed by the project's own typescript.
import { extname } from 'node:path';
import { CLASS_FNS, EMPTY, FORM_FIELDS, OPAQUE, choice, firstLine, list, squash, template, tokenLines, tokens } from './ui-lint-classes.mjs';

const CLASS_ATTRS = new Set(['class', 'className']);
const STYLING = new Set(['class', 'className', 'style']);

function tsLiteral(ts, n) {
  const k = ts.SyntaxKind;
  return ts.isStringLiteral(n) || ts.isNumericLiteral(n) || ts.isNoSubstitutionTemplateLiteral(n) || [k.NullKeyword, k.TrueKeyword, k.FalseKeyword].includes(n.kind)
    || (ts.isIdentifier(n) && n.text === 'undefined') || (ts.isPrefixUnaryExpression(n) && n.operator === k.MinusToken && ts.isNumericLiteral(n.operand));
}

const tsNot = (ts, n) => (ts.isPrefixUnaryExpression(n) && n.operator === ts.SyntaxKind.ExclamationToken ? tsNot(ts, n.operand) : n);

// The text of the value a condition tests against literals, as `x` in x === 'ok', x.startsWith('+') or both joined by &&, or null.
function tsSubject(ts, sf, n) {
  const k = ts.SyntaxKind;
  const compare = [k.EqualsEqualsEqualsToken, k.ExclamationEqualsEqualsToken, k.EqualsEqualsToken, k.ExclamationEqualsToken,
    k.LessThanToken, k.LessThanEqualsToken, k.GreaterThanToken, k.GreaterThanEqualsToken];
  if (ts.isBinaryExpression(n) && compare.includes(n.operatorToken.kind)) {
    const side = tsLiteral(ts, n.right) ? n.left : tsLiteral(ts, n.left) ? n.right : null;
    return side && squash(side.getText(sf));
  }
  if (ts.isBinaryExpression(n) && [k.AmpersandAmpersandToken, k.BarBarToken].includes(n.operatorToken.kind)) {
    const left = tsSubject(ts, sf, tsNot(ts, n.left));
    return left && left === tsSubject(ts, sf, tsNot(ts, n.right)) ? left : null;
  }
  if (ts.isCallExpression(n) && ts.isPropertyAccessExpression(n.expression) && n.arguments.every((a) => tsLiteral(ts, a))) return squash(n.expression.expression.getText(sf));
  return null;
}

function tsReader(ts, sf) {
  const text = (n) => n.getText(sf);
  const line = (n) => sf.getLineAndCharacterOfPosition(n.getStart(sf)).line + 1;
  const inner = (n) => (ts.isParenthesizedExpression(n) || ts.isAsExpression(n) || ts.isNonNullExpression(n) || ts.isSatisfiesExpression(n) ? n.expression : null);
  const callee = (c) => (ts.isIdentifier(c.expression) ? c.expression.text : ts.isPropertyAccessExpression(c.expression) ? c.expression.name.text : null);
  const cond = (node) => {
    let n = node;
    let neg = false;
    for (let next; ;) {
      if (ts.isPrefixUnaryExpression(n) && n.operator === ts.SyntaxKind.ExclamationToken) { neg = !neg; n = n.operand; } else if ((next = inner(n))) n = next; else break;
    }
    return { key: squash(text(n)), subject: tsSubject(ts, sf, n), neg, raw: firstLine(text(node)), line: line(node) };
  };
  const prop = (p) => {
    if (ts.isShorthandPropertyAssignment(p)) return choice(cond(p.name), tokens(p.name.text), EMPTY);
    if (ts.isPropertyAssignment(p) && (ts.isIdentifier(p.name) || ts.isStringLiteral(p.name))) return choice(cond(p.initializer), tokens(p.name.text), EMPTY);
    return OPAQUE;
  };
  const ir = (n) => {
    if (!n) return EMPTY;
    if (ts.isStringLiteral(n) || ts.isNoSubstitutionTemplateLiteral(n)) return tokens(n.text);
    if (ts.isTemplateExpression(n)) return template([n.head.text, ...n.templateSpans.map((s) => s.literal.text)], n.templateSpans.map((s) => ir(s.expression)));
    if (ts.isConditionalExpression(n)) return choice(cond(n.condition), ir(n.whenTrue), ir(n.whenFalse));
    if (ts.isBinaryExpression(n)) return n.operatorToken.kind === ts.SyntaxKind.AmpersandAmpersandToken ? choice(cond(n.left), ir(n.right), EMPTY) : OPAQUE;
    if (ts.isArrayLiteralExpression(n)) return list(n.elements.map(ir));
    if (ts.isObjectLiteralExpression(n)) return list(n.properties.map(prop));
    if (ts.isCallExpression(n)) return CLASS_FNS.has(callee(n)) ? list(n.arguments.map(ir)) : OPAQUE;
    return inner(n) ? ir(inner(n)) : OPAQUE;
  };
  return { text, ir, callee };
}

const attrName = (ts, sf, p) => (ts.isJsxAttribute(p) ? p.name.getText(sf) : null);
const showsNothing = (name) => name !== null && (STYLING.has(name) || /^on[A-Z]/.test(name));

// Cues are what the element's aria state, its children and its siblings read, so a word or icon beside the colour counts.
function jsxCues(ts, sf, opening, r) {
  const out = [];
  for (const p of opening.attributes.properties) {
    if (attrName(ts, sf, p)?.startsWith('aria-') && p.initializer) out.push(squash(r.text(p.initializer)));
  }
  const collect = (node) => {
    if (showsNothing(attrName(ts, sf, node))) return;
    if (ts.isJsxExpression(node) && node.expression) out.push(squash(r.text(node.expression)));
    ts.forEachChild(node, collect);
  };
  const el = ts.isJsxElement(opening.parent) ? opening.parent : opening;
  if (el !== opening) el.children.forEach(collect);
  if (ts.isJsxElement(el.parent)) el.parent.children.filter((s) => s !== el).forEach(collect);
  return out;
}

function jsxSite(ts, sf, opening, r) {
  const parts = opening.attributes.properties.filter((p) => CLASS_ATTRS.has(attrName(ts, sf, p))).map((p) => {
    const init = p.initializer;
    if (!init) return EMPTY;
    return ts.isStringLiteral(init) ? tokens(init.text) : r.ir(init.expression);
  });
  return parts.length ? { ir: list(parts), cues: jsxCues(ts, sf, opening, r) } : { ir: EMPTY, cues: [] };
}

const isDom = (ts, opening) => ts.isIdentifier(opening.tagName) && /^[a-z]/.test(opening.tagName.text) && opening.tagName.text !== 'svg';

// Where a DOM element sits for the pair check: its parent site, whether it paints text, an inline colour style, and its class tokens' lines.
function jsxTree(ts, sf, node, parent, sites) {
  const opening = ts.isJsxElement(node) ? node.openingElement : node;
  const hasJsx = (n) => ts.isJsxElement(n) || ts.isJsxSelfClosingElement(n) || ts.isJsxFragment(n) || Boolean(ts.forEachChild(n, hasJsx));
  const textIn = (children) => children.some((c) => (ts.isJsxText(c) && c.text.trim()) || (ts.isJsxExpression(c) && c.expression && !hasJsx(c.expression))
    || (ts.isJsxFragment(c) && textIn(c.children)));
  const styleProps = (p) => p.initializer && ts.isJsxExpression(p.initializer) && p.initializer.expression && ts.isObjectLiteralExpression(p.initializer.expression)
    && p.initializer.expression.properties;
  const styled = opening.attributes.properties.some((p) => attrName(ts, sf, p) === 'style'
    && !(styleProps(p) && styleProps(p).every((q) => q.name && !/color|background/i.test(q.name.getText(sf)))));
  const spans = opening.attributes.properties.filter((p) => CLASS_ATTRS.has(attrName(ts, sf, p))).map((p) => [p.getStart(sf), p.end]);
  const lineAt = (pos) => sf.getLineAndCharacterOfPosition(pos).line + 1;
  return {
    parent, depth: parent === null ? 0 : sites[parent].tree.depth + 1, styled,
    text: FORM_FIELDS.has(opening.tagName.getText(sf)) || (ts.isJsxElement(node) && textIn(node.children)),
    lineOf: tokenLines(sf.text, spans, opening.getStart(sf), lineAt),
  };
}

export function tsSites(ts, file, text) {
  const kind = { '.ts': ts.ScriptKind.TS, '.tsx': ts.ScriptKind.TSX }[extname(file)] ?? ts.ScriptKind.JSX;
  const sf = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true, kind);
  const r = tsReader(ts, sf);
  const sites = [];
  const element = (node, parent) => {
    const opening = ts.isJsxElement(node) ? node.openingElement : node;
    const site = jsxSite(ts, sf, opening, r);
    const dom = isDom(ts, opening);
    if (dom) site.tree = jsxTree(ts, sf, node, parent, sites);
    if (dom || site.ir !== EMPTY) sites.push(site);
    return dom ? sites.length - 1 : null;
  };
  const visit = (node, inClass, parent) => {
    if (ts.isJsxElement(node) || ts.isJsxSelfClosingElement(node)) {
      const index = element(node, parent);
      const opening = ts.isJsxElement(node) ? node.openingElement : node;
      ts.forEachChild(opening, (child) => visit(child, inClass, null));
      if (ts.isJsxElement(node)) node.children.forEach((child) => visit(child, inClass, index));
      return;
    }
    if (!inClass && ts.isCallExpression(node) && CLASS_FNS.has(r.callee(node))) {
      sites.push({ ir: r.ir(node), cues: [] });
      return;
    }
    ts.forEachChild(node, (child) => visit(child, inClass || CLASS_ATTRS.has(attrName(ts, sf, node)), parent));
  };
  visit(sf, false, null);
  return sites;
}
