// Reads a design system folder: its components, the <name>.rules.md beside each, its pattern rules and its decision records.
// A component is a folder under components/ that holds code, or a code file there with the files that share its name. A folder
// of 2 or more code files is a group of components, unless a file in it, or its rules file, takes the folder's name. With no
// components/ folder, the design system folder itself holds the components, as this skill's primitives/ does.
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { basename, join, relative } from 'node:path';
import { LoadError } from './tailwind.mjs';

export const COMPONENT_SECTIONS = ['ASK THIS FIRST', 'USE IT FOR', "DON'T USE IT FOR", 'WRITING', 'BEHAVIOR', 'IF NOTHING HERE FITS'];
export const PATTERN_SECTIONS = ['USE IT FOR', 'HOW IT GOES', 'COVERS', 'IF NOTHING HERE FITS'];
export const DECISION_SECTIONS = ['SCOPE', 'DECISION', 'REASON', 'EVIDENCE', 'EXCEPTIONS', 'EXAMPLES', 'OPEN QUESTIONS'];
const HEADINGS = new Set([...COMPONENT_SECTIONS, ...PATTERN_SECTIONS, ...DECISION_SECTIONS]);
const RULES = '.rules.md';
const DECISION = '.decision.md';
const CODE = /\.(tsx|jsx|ts|js|svelte|vue|css)$/;
const NOT_CODE = /\.(test|spec|stories|d)\.[a-z]+$|^index\.(ts|js)$/;
const LONE_COMPONENT = /\.(tsx|jsx|svelte|vue)$|^use[A-Z]\w*\.(ts|js)$/;
export const BLANK = /\[YOU WRITE\b[^\]]*\]?/;

// The form 2 spellings of a name share: ButtonGroup, button-group and button_group are 1 component.
export const nameKey = (name) => name.toLowerCase().replace(/[-_.\s]/g, '');

const stem = (file) => basename(file).replace(/\.[a-z]+$/i, '');

function frontMatter(lines, file) {
  const end = lines[0] === '---' ? lines.indexOf('---', 1) : -1;
  if (end < 0) return { front: new Map(), body: 0 };
  const front = new Map();
  let last = null;
  lines.slice(1, end).forEach((line, i) => {
    const pair = /^(\w+):\s*(.*)$/.exec(line);
    if (pair) { last = { value: pair[2].trim(), line: i + 2 }; front.set(pair[1], last); } else if (last && /^\s+\S/.test(line)) last.value = `${last.value} ${line.trim()}`.trim();
    else if (line.trim()) throw new LoadError(`${file}:${i + 2}: cannot read frontmatter line '${line.trim()}'; write it as key: value`);
  });
  return { front, body: end + 1 };
}

const blanksIn = (lines) => lines.flatMap((line, i) => { const m = BLANK.exec(line); return m ? [{ line: i + 1, text: m[0] }] : []; });

const headingOf = (line) => { const text = line.replace(/^#+\s+/, '').replace(/[\u2018\u2019]/g, "'").trim(); return HEADINGS.has(text) ? text : null; };

// 1 rules file as { front, sections, fences, blanks }, each with the lines it was read from. A section holds its bullets,
// a bullet running on over the indented lines beneath it.
export function parseRules(text, file) {
  const lines = text.replace(/\r\n?/g, '\n').split('\n');
  const { front, body } = frontMatter(lines, file);
  const sections = new Map();
  const fences = [];
  let section = null;
  let fence = null;
  lines.slice(body).forEach((line, i) => {
    const n = body + i + 1;
    const mark = /^\s*(```+|~~~+)\s*(\S*)\s*(.*)$/.exec(line);
    if (fence) {
      if (mark && mark[1][0] === fence.mark[0] && mark[1].length >= fence.mark.length && !mark[2]) fence = null;
      else fence.code.push(line);
      return;
    }
    if (mark) { if (section) section.text += `${line}\n`; fence = { mark: mark[1], lang: mark[2].toLowerCase(), info: mark[3].trim(), line: n, code: [] }; fences.push(fence); return; }
    const heading = headingOf(line);
    if (heading) { section = { line: n, bullets: [], text: '' }; sections.set(heading, section); return; }
    if (!section || !line.trim()) return;
    section.text += `${line}\n`;
    const bullet = /^[-*]\s+(.*)$/.exec(line);
    if (bullet) section.bullets.push({ text: bullet[1], line: n });
    else if (/^\s+\S/.test(line) && section.bullets.length) section.bullets.at(-1).text += ` ${line.trim()}`;
  });
  return { front, sections, fences, blanks: blanksIn(lines) };
}

const listing = (dir) => readdirSync(dir, { withFileTypes: true }).filter((e) => !e.name.startsWith('.') && e.name !== 'node_modules').sort((a, b) => a.name.localeCompare(b.name));
const isCode = (name) => CODE.test(name) && !NOT_CODE.test(name);
const isLone = (name) => LONE_COMPONENT.test(name) && !NOT_CODE.test(name);
const INDEX = /^index\.(tsx|jsx|svelte|vue)$/;

function isGroup(dir, files) {
  const own = nameKey(basename(dir));
  const lone = files.filter(isLone);
  return lone.length > 1 && !files.some((n) => INDEX.test(n)) && ![...lone, ...files.filter((n) => n.endsWith(RULES))].some((n) => nameKey(n.split('.')[0]).startsWith(own));
}

function codeUnder(dir) {
  return listing(dir).flatMap((e) => (e.isDirectory() ? codeUnder(join(dir, e.name)) : isCode(e.name) ? [join(dir, e.name)] : []));
}

function folderComponent(dir) {
  const entries = listing(dir).filter((e) => !e.isDirectory()).map((e) => e.name);
  const rules = entries.filter((n) => n.endsWith(RULES));
  if ((!rules.length && !entries.some(isCode)) || isGroup(dir, entries)) return componentsUnder(dir);
  if (rules.length > 1) throw new LoadError(`${dir} holds ${rules.length} rules files, ${rules.join(' and ')}; give each component its own folder`);
  return [{ name: basename(dir), code: codeUnder(dir), rules: rules.length ? join(dir, rules[0]) : null }];
}

function componentsUnder(dir, skip = []) {
  const entries = listing(dir).filter((e) => !skip.includes(join(dir, e.name)));
  const files = entries.filter((e) => !e.isDirectory()).map((e) => e.name);
  const lone = files.filter(isLone).map((n) => {
    const rules = files.find((r) => r === `${stem(n)}${RULES}`);
    const beside = files.filter((f) => isCode(f) && !isLone(f) && f.split('.')[0] === stem(n));
    return { name: stem(n), code: [n, ...beside].map((f) => join(dir, f)), rules: rules ? join(dir, rules) : null };
  });
  const owned = new Set(lone.map((c) => c.rules));
  const orphans = files.filter((n) => n.endsWith(RULES) && !owned.has(join(dir, n))).map((n) => ({ name: n.slice(0, -RULES.length), code: [], rules: join(dir, n) }));
  return [...lone, ...orphans, ...entries.filter((e) => e.isDirectory()).flatMap((e) => folderComponent(join(dir, e.name)))];
}

// The design system at `system` in `project`, with every path relative to the project.
export function loadSystem(project, system) {
  const root = join(project, system);
  if (!existsSync(root)) throw new LoadError(`${root} does not exist; name the design system folder with --system, or copy one in from the skill's scaffold/`);
  const components = existsSync(join(root, 'components')) ? join(root, 'components') : root;
  const [patterns, decisions] = [join(root, 'patterns'), join(root, 'decisions')];
  const general = join(root, 'ui-skill.md');
  const rel = (path) => relative(project, path);
  const read = (path) => ({ file: rel(path), ...parseRules(readFileSync(path, 'utf8'), rel(path)) });
  const written = (dir, ending) => (existsSync(dir) ? listing(dir).filter((e) => e.name.endsWith(ending)).map((e) => ({ name: e.name.slice(0, -ending.length), rules: read(join(dir, e.name)) })) : []);
  return {
    components: componentsUnder(components, [patterns, decisions])
      .map((c) => ({ name: c.name, code: c.code.map(rel), rules: c.rules && read(c.rules) })),
    patterns: written(patterns, RULES),
    decisions: written(decisions, DECISION),
    general: existsSync(general) ? { file: rel(general), blanks: blanksIn(readFileSync(general, 'utf8').split('\n')) } : null,
    dir: rel(components),
  };
}

export const summaryOf = (rules) => { const s = rules?.front.get('summary')?.value ?? ''; return BLANK.test(s) ? '' : s; };
