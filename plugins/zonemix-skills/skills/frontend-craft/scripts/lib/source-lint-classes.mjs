// Finds the classes a script writes. Only a string that can become a class counts: 1 in a class attribute, a class helper
// or a recipe, or 1 kept elsewhere whose words are mostly classes, and never a comparison's operand or a sentence in a prop.
import { attributesOf, calleeName, eachOpening, walk } from './source-lint-ast.mjs';
import { CLASS_FNS } from './ui-lint-classes.mjs';

const RECIPES = new Set(['cva', 'tv']);
const CLASS_ATTRIBUTE = /^(?:class|className|\w+ClassName)$/;

const tokensOf = (node, text = node.text) => text.split(/\s+/).filter(Boolean).map((token) => ({ token, node }));

const wraps = (ts, n) => ts.isJsxExpression(n) || ts.isParenthesizedExpression(n) || ts.isAsExpression(n) || ts.isSatisfiesExpression(n) || ts.isNonNullExpression(n);

function stringsIn(ts, node) {
  const out = [];
  walk(ts, node, (n) => { if (ts.isStringLiteralLike(n) && !(ts.isPropertyAssignment(n.parent) && n.parent.name === n)) out.push(...tokensOf(n)); });
  return out;
}

function joined(ts, n, read) {
  const k = ts.SyntaxKind;
  const op = n.operatorToken.kind;
  if (op === k.AmpersandAmpersandToken) return read(n.right);
  return [k.BarBarToken, k.QuestionQuestionToken, k.PlusToken].includes(op) ? [...read(n.left), ...read(n.right)] : [];
}

// The classes an expression can give as [{ token, node }].
export function classesIn(ts, node) {
  const read = (n) => {
    if (!n) return [];
    if (wraps(ts, n)) return read(n.expression);
    if (ts.isStringLiteralLike(n)) return tokensOf(n);
    if (ts.isTemplateExpression(n)) return [...tokensOf(n.head), ...n.templateSpans.flatMap((s) => [...read(s.expression), ...tokensOf(s.literal)])];
    if (ts.isConditionalExpression(n)) return [...read(n.whenTrue), ...read(n.whenFalse)];
    if (ts.isBinaryExpression(n)) return joined(ts, n, read);
    if (ts.isArrayLiteralExpression(n)) return n.elements.flatMap(read);
    if (ts.isObjectLiteralExpression(n)) return n.properties.flatMap((p) => (p.name?.text ? tokensOf(p.name) : []));
    if (!ts.isCallExpression(n)) return [];
    if (CLASS_FNS.has(calleeName(ts, n))) return n.arguments.flatMap(read);
    if (RECIPES.has(calleeName(ts, n))) return stringsIn(ts, n);
    return calleeName(ts, n) === 'join' ? read(n.expression.expression) : [];
  };
  return read(node);
}

const isText = (ts, n) => ts.isStringLiteralLike(n) || ts.isTemplateHead(n) || ts.isTemplateMiddle(n) || ts.isTemplateTail(n);
const mostlyClasses = (tokens) => tokens.filter(({ token }) => /[-:]/.test(token)).length * 2 >= tokens.length;

// The strings kept outside a class attribute, in a constant, a map or a return, whose words are mostly classes.
function keptClasses(ts, sf) {
  const out = [];
  const read = (n) => {
    if (ts.isJsxAttribute(n) || ts.isImportDeclaration(n)) return;
    if (ts.isBinaryExpression(n) && !joined(ts, n, () => [n]).length) return;
    if (isText(ts, n) && n.parent.name !== n && mostlyClasses(tokensOf(n))) out.push(...tokensOf(n));
    ts.forEachChild(n, read);
  };
  read(sf);
  return out;
}

// Every class written in a file as [{ opening, token, node }], 1 entry per appearance, where opening is the tag it is written on, or null.
export function classesOf(ts, sf) {
  const seen = new Set();
  const out = [];
  const add = (opening, classes) => {
    const fresh = classes.filter((c) => !seen.has(c.node));
    fresh.forEach((c) => { seen.add(c.node); out.push({ opening, ...c }); });
  };
  eachOpening(ts, sf, (_, opening) => {
    for (const a of attributesOf(ts, opening)) if (CLASS_ATTRIBUTE.test(a.name.getText(sf))) add(opening, classesIn(ts, a.initializer));
  });
  walk(ts, sf, (n) => { if (ts.isCallExpression(n) && (CLASS_FNS.has(calleeName(ts, n)) || RECIPES.has(calleeName(ts, n)))) add(null, classesIn(ts, n)); });
  add(null, keptClasses(ts, sf));
  return out;
}

const PALETTE = /^(?:white|black|current|transparent|inherit|(?:slate|gray|zinc|neutral|stone|mauve|olive|mist|taupe|red|orange|amber|yellow|lime|green|emerald|teal|cyan|sky|blue|indigo|violet|purple|fuchsia|pink|rose)-\d{2,3})$/;
const PAINTED_TEXT = /^text-(?:[[(]color:|\[(?:#|(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color|color-mix)\())/;

// The colour names a project's CSS gives Tailwind, as accent for --color-accent, so text-accent can be told from a named size.
export const themeColours = (files) => new Set(files.filter((f) => f.file.endsWith('.css')).flatMap((f) => [...f.text.matchAll(/--color-([\w-]+)\s*:/g)].map((m) => m[1])));

export function paintsText(utility, colours) {
  const name = /^text-([\w-]+)/.exec(utility)?.[1] ?? '';
  return PAINTED_TEXT.test(utility) || PALETTE.test(name) || colours.has(name);
}
