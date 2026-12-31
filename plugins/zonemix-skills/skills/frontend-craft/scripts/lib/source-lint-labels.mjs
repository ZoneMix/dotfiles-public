// The source-lint checks on what a button says: a destructive action that does not name its object, and words that swap on a wait.
import { attr, eachOpening, hit, isFunctionLike, tagName } from './source-lint-ast.mjs';

const isButton = (tag) => tag === 'button' || (/(?:Button|AlertDialog\.?Action)$/.test(tag) && !/(?:Radio|Toggle)\.?Button$/.test(tag));
const isMenuItem = (tag, role) => role === 'menuitem' || (/Menu\.?Item$/.test(tag) && !tag.startsWith('Nav'));

// Whether a node sits in a button or a menu item, on its tag or among its children.
export function inButton(ts, sf, node) {
  for (let p = node.parent; p; p = p.parent) {
    const opening = ts.isJsxElement(p) ? p.openingElement : ts.isJsxSelfClosingElement(p) ? p : null;
    if (opening && (isButton(tagName(sf, opening)) || isMenuItem(tagName(sf, opening), attr(ts, sf, opening, 'role')))) return true;
  }
  return false;
}

const DESTROYS = new Set(['delete', 'remove', 'destroy', 'erase', 'purge', 'revoke', 'terminate', 'uninstall', 'wipe']);
const VAGUE = new Set(['confirm', 'ok', 'okay', 'yes', 'continue', 'proceed', 'submit']);
const DANGER = /^(?:destructive|danger|critical)$/;

// The label a button writes out, or null when part of it is worked out while the page runs.
function fixedLabel(ts, node) {
  if (!ts.isJsxElement(node)) return null;
  const parts = node.children.map((c) => {
    if (ts.isJsxText(c)) return c.text;
    if (!ts.isJsxExpression(c)) return ts.isJsxSelfClosingElement(c) ? '' : fixedLabel(ts, c);
    return !c.expression ? '' : ts.isStringLiteralLike(c.expression) ? c.expression.text : null;
  });
  return parts.includes(null) ? null : parts.join(' ').replace(/\s+/g, ' ').trim();
}

function destructiveLabel(ts, sf) {
  const hits = [];
  eachOpening(ts, sf, (node, opening) => {
    if (!isButton(tagName(sf, opening)) && !isMenuItem(tagName(sf, opening), attr(ts, sf, opening, 'role'))) return;
    const label = attr(ts, sf, opening, 'aria-label') ?? attr(ts, sf, opening, 'label') ?? fixedLabel(ts, node);
    if (!label || label.includes(' ')) return;
    const word = label.toLowerCase().replace(/[^a-z]/g, '');
    const marked = ['variant', 'color', 'tone', 'intent'].some((p) => DANGER.test(attr(ts, sf, opening, p) ?? ''));
    if (DESTROYS.has(word) || (marked && VAGUE.has(word))) hits.push(hit(sf, opening, `is a destructive action labelled only "${label}"`));
  });
  return hits;
}

const WAIT = '(?:loading|pending|submitting|saving|creating|updating|deleting|removing|sending|fetching|mutating|busy)';
const WAIT_FLAG = new RegExp(`${WAIT}$`, 'i');
const WAIT_STATE = new RegExp(`^${WAIT}$`, 'i');

// Whether a condition holds while the page waits, fails while it waits, or, as null, says nothing of a wait.
function waitsWhen(ts, sf, n) {
  const k = ts.SyntaxKind;
  if (ts.isParenthesizedExpression(n)) return waitsWhen(ts, sf, n.expression);
  if (ts.isPrefixUnaryExpression(n) && n.operator === k.ExclamationToken) { const w = waitsWhen(ts, sf, n.operand); return w === null ? null : !w; }
  if (ts.isIdentifier(n) || ts.isPropertyAccessExpression(n)) return WAIT_FLAG.test(n.getText(sf)) ? true : null;
  if (!ts.isBinaryExpression(n)) return null;
  const op = n.operatorToken.kind;
  if (op === k.AmpersandAmpersandToken || op === k.BarBarToken) return waitsWhen(ts, sf, n.left) ?? waitsWhen(ts, sf, n.right);
  if (![n.left, n.right].some((side) => ts.isStringLiteralLike(side) && WAIT_STATE.test(side.text))) return null;
  if (op === k.EqualsEqualsEqualsToken || op === k.EqualsEqualsToken) return true;
  return op === k.ExclamationEqualsEqualsToken || op === k.ExclamationEqualsToken ? false : null;
}

const words = (text) => (/[\p{L}\p{N}]/u.test(text) ? text.replace(/\s+/g, ' ').trim() : '');
const hidden = (ts, sf, opening) => /\bsr-only\b/.test(attr(ts, sf, opening, 'className') ?? '') || tagName(sf, opening) === 'VisuallyHidden';

// The words a branch shows, '' when it shows none, such as a spinner, or null when only the running page knows.
function wordsOf(ts, sf, node) {
  const k = ts.SyntaxKind;
  if (ts.isParenthesizedExpression(node) || ts.isJsxExpression(node)) return node.expression ? wordsOf(ts, sf, node.expression) : '';
  if (ts.isStringLiteralLike(node) || ts.isJsxText(node)) return words(node.text);
  if (ts.isTemplateExpression(node)) return words([node.head.text, ...node.templateSpans.map((s) => s.literal.text)].join(' ')) || null;
  if (ts.isJsxSelfClosingElement(node) || node.kind === k.NullKeyword || node.kind === k.FalseKeyword || (ts.isIdentifier(node) && node.text === 'undefined')) return '';
  if (ts.isJsxElement(node) && hidden(ts, sf, node.openingElement)) return '';
  if (!ts.isJsxElement(node) && !ts.isJsxFragment(node)) return null;
  const parts = node.children.map((c) => wordsOf(ts, sf, c));
  return parts.filter(Boolean).join(' ') || (parts.includes(null) ? null : '');
}

function conditionsInLabel(ts, node) {
  const out = [];
  const read = (n) => {
    if (ts.isJsxAttributes(n) || isFunctionLike(ts, n)) return;
    if (ts.isConditionalExpression(n)) out.push(n);
    ts.forEachChild(n, read);
  };
  node.children.forEach(read);
  return out;
}

const READS_AS_WAIT = /^\p{L}+ing\b|(?:…|\.\.\.)$|\bwait\b/iu;

// A swap counts when the waiting side reads as a wait, or drops words the other side shows. A mode such as create or save does neither.
function changingLabel(ts, sf) {
  const hits = [];
  eachOpening(ts, sf, (node, opening) => {
    if (!isButton(tagName(sf, opening)) || !ts.isJsxElement(node)) return;
    for (const e of conditionsInLabel(ts, node)) {
      const waits = waitsWhen(ts, sf, e.condition);
      if (waits === null) continue;
      const [during, after] = (waits ? [e.whenTrue, e.whenFalse] : [e.whenFalse, e.whenTrue]).map((side) => wordsOf(ts, sf, side));
      if (during === null || during === after) continue;
      if (during ? READS_AS_WAIT.test(during) : after) hits.push(hit(sf, e, 'swaps the words on a button while it waits'));
    }
  });
  return hits;
}

export const LABEL_CHECKS = [
  { id: 'text.destructive-label', boundary: false, shippedOnly: true, run: destructiveLabel },
  { id: 'behavior.stable-label', boundary: false, run: changingLabel },
];
