// Shared reads over a TypeScript syntax tree for the source-lint checks.

export function walk(ts, node, visit) {
  visit(node);
  ts.forEachChild(node, (child) => walk(ts, child, visit));
}

// The first line of a node's source, which every finding quotes so it can be found on its line.
export const snippet = (sf, node) => node.getText(sf).split('\n')[0].trim().slice(0, 60);

export const hit = (sf, node, why) => ({ pos: node.getStart(sf), found: `\`${snippet(sf, node)}\` ${why}` });

// The opening tag of a JSX element, or null for any other node.
export function openingOf(ts, node) {
  if (ts.isJsxElement(node)) return node.openingElement;
  if (ts.isJsxSelfClosingElement(node)) return node;
  return null;
}

export const tagName = (sf, opening) => opening.tagName.getText(sf);

export function eachOpening(ts, node, visit) {
  walk(ts, node, (n) => { const opening = openingOf(ts, n); if (opening) visit(n, opening); });
}

export const attributesOf = (ts, opening) => opening.attributes.properties.filter((p) => ts.isJsxAttribute(p));

// An attribute's string value, '' when it is set to an expression, or undefined when it is absent.
export function attr(ts, sf, opening, name) {
  const found = opening.attributes.properties.find((p) => ts.isJsxAttribute(p) && p.name.getText(sf) === name);
  if (!found) return undefined;
  const init = found.initializer;
  if (!init) return '';
  if (ts.isStringLiteral(init)) return init.text;
  const expr = ts.isJsxExpression(init) ? init.expression : null;
  return expr && ts.isStringLiteralLike(expr) ? expr.text : '';
}

export const isFunctionLike = (ts, node) =>
  ts.isFunctionDeclaration(node) || ts.isFunctionExpression(node) || ts.isArrowFunction(node) || ts.isMethodDeclaration(node);

// The name a function is declared under, looking through wrappers such as memo(...) or forwardRef(...).
export function functionName(ts, fn) {
  if (fn.name && ts.isIdentifier(fn.name)) return fn.name.text;
  let node = fn.parent;
  while (node && ts.isCallExpression(node)) node = node.parent;
  if (node && ts.isVariableDeclaration(node) && ts.isIdentifier(node.name)) return node.name.text;
  return null;
}

export function enclosingFunction(ts, node) {
  for (let p = node.parent; p; p = p.parent) if (isFunctionLike(ts, p)) return p;
  return null;
}

// The name a call is made through: `useState` for both useState(...) and React.useState(...).
export function calleeName(ts, call) {
  const callee = call.expression;
  if (ts.isIdentifier(callee)) return callee.text;
  if (ts.isPropertyAccessExpression(callee)) return callee.name.text;
  return null;
}

export const propertyName = (ts, prop) =>
  prop.name && (ts.isIdentifier(prop.name) || ts.isStringLiteral(prop.name)) ? prop.name.text : null;

// An object literal's properties by name, assignments and shorthands only.
export function propertiesOf(ts, object) {
  const out = new Map();
  for (const p of object.properties) {
    if ((ts.isPropertyAssignment(p) || ts.isShorthandPropertyAssignment(p)) && propertyName(ts, p)) out.set(propertyName(ts, p), p);
  }
  return out;
}
