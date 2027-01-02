// Each red plants 1 violation in a copy of fixtures/system/green: `edits` change files as [file, from, to], `add` writes
// files and `remove` deletes them. `at` is where the finding must point, and `found` what it must say.
const DS = 'src/design-system';
const TOOLTIP = `${DS}/components/tooltip/tooltip.rules.md`;
const POPOVER = `${DS}/components/popover/popover.rules.md`;
const HINTS = `${DS}/decisions/hints-over-labels.decision.md`;
const DATES = `${DS}/patterns/dates.rules.md`;
const FILTER = `${DS}/components/useFilter.rules.md`;

const page = (name, body) => `export const ${name} = ({ at }: { at: Date }) => <main>${body}</main>;\n`;
const three = (body) => Object.fromEntries(['One', 'Two', 'Three'].map((name) => [`src/pages/${name.toLowerCase()}.tsx`, page(name, body)]));

export const driftReds = [
  { rule: 'system.rules-file', name: 'a component implemented in an index', add: { [`${DS}/components/banner/index.tsx`]: 'export const Banner = () => <b />;\n' },
    at: `${DS}/components/banner/index.tsx:1`, found: /banner has no rules file/ },
  { rule: 'system.rules-confirmed', name: '2 nested files sharing a name', add: { [`${DS}/components/popover/a/leaf.tsx`]: 'export const A = () => <i />;\n', [`${DS}/components/popover/b/leaf.tsx`]: 'export const B = () => <i />;\n' },
    at: `${POPOVER}:4`, found: /a\/leaf\.tsx is new, b\/leaf\.tsx is new/ },
  { rule: 'system.rules-file', name: 'a component with no rules file', add: { [`${DS}/components/badge/badge.tsx`]: 'export const Badge = () => <b />;\n' },
    at: `${DS}/components/badge/badge.tsx:1`, found: /badge has no rules file/ },
  { rule: 'system.rules-file', name: 'a hook with no rules file', add: { [`${DS}/components/useSort.ts`]: 'export const useSort = () => 1;\n' },
    at: `${DS}/components/useSort.ts:1`, found: /useSort has no rules file/ },
  { rule: 'system.rules-file', name: 'a rules file whose component is gone', remove: [`${DS}/components/useFilter.ts`],
    at: `${DS}/components/useFilter.rules.md:1`, found: /no code for useFilter/ },
  { rule: 'system.rules-file', name: 'a section left empty', edits: [[TOOLTIP, '- Under 10 words.', ''], [TOOLTIP, '```tsx\n<Tooltip text="Download invoice" />\n```', ''], [TOOLTIP, '```tsx bad\n<button className="p-[13px]">Submit</button>\n```', '']],
    at: `${TOOLTIP}:1`, found: /nothing under WRITING/ },
  { rule: 'system.rules-file', name: 'a blank from the scaffold', edits: [[TOOLTIP, '- Under 10 words.', '- [YOU WRITE: how its words read]']],
    at: `${TOOLTIP}:24`, found: /still holds the blank \[YOU WRITE: how its words read\]/ },
  { rule: 'system.rules-file', name: 'no summary', edits: [[POPOVER, 'summary: Extra detail or a few controls beside the thing they belong to.', 'summary:']], at: `${POPOVER}:1`, found: /no summary/ },
  { rule: 'system.rules-file', name: "another component's name", edits: [[POPOVER, 'component: popover', 'component: Menu']], at: `${POPOVER}:2`, found: /says component: Menu/ },
  { rule: 'system.rules-file', name: 'a pattern that covers nothing', edits: [[DATES, '- `toLocaleDateString`\n- `text-ink p-4 flex gap-2 bg-card` until the card is a component', '']],
    also: ['system.pattern-written'], at: `${DATES}:1`, found: /nothing under COVERS/ },
  { rule: 'system.rules-file', name: 'a blank in the general rules', add: { [`${DS}/ui-skill.md`]: '# UI\n\n[YOU WRITE: how this product talks]\n' }, at: `${DS}/ui-skill.md:3`, found: /still holds the blank/ },
  { rule: 'system.rules-confirmed', name: 'code changed after its rules', edits: [[`${DS}/components/tooltip/tooltip.tsx`, 'role="tooltip"', 'role="tooltip" hidden']], at: `${TOOLTIP}:5`, found: /tooltip\.tsx changed; .*confirmed: tooltip\.tsx@[0-9a-f]{12}/ },
  { rule: 'system.rules-confirmed', name: 'a second file of a component changed', edits: [[`${DS}/components/popover/popover.css`, '1rem', '2rem']], at: `${POPOVER}:4`, found: /popover\.css changed/ },
  { rule: 'system.rules-confirmed', name: 'a file added to a component', add: { [`${DS}/components/popover/popover-arrow.tsx`]: 'export const Arrow = () => <i />;\n' }, at: `${POPOVER}:4`, found: /popover-arrow\.tsx is new/ },
  { rule: 'system.rules-confirmed', name: 'rules never confirmed', edits: [[TOOLTIP, /confirmed: .*/, 'confirmed:']], at: `${TOOLTIP}:5`, found: /never confirmed/ },
  { rule: 'system.rules-confirmed', name: 'a stylesheet beside a component of its own name', add: { [`${DS}/components/useFilter.module.css`]: '.on { margin: 1rem }\n' }, at: `${FILTER}:4`, found: /useFilter\.module\.css is new/ },
  { rule: 'system.rules-file', name: '2 components in 1 group folder', add: { [`${DS}/components/forms/Area.tsx`]: 'export const Area = () => <b />;\n', [`${DS}/components/forms/Input.tsx`]: 'export const Input = () => <b />;\n' },
    at: [`${DS}/components/forms/Area.tsx:1`, `${DS}/components/forms/Input.tsx:1`], found: /(?:Area|Input) has no rules file/ },
  { rule: 'system.rules-file', name: 'the parts of 1 component in its folder', add: { [`${DS}/components/menu/menu.tsx`]: 'export const Menu = () => <b />;\n', [`${DS}/components/menu/menu-item.tsx`]: 'export const Item = () => <b />;\n' },
    at: `${DS}/components/menu/menu-item.tsx:1`, found: /^menu has no rules file/ },
  { rule: 'system.example-passes', name: 'a broken example in a typescript fence', edits: [[TOOLTIP, '```tsx\n<Tooltip text="Download invoice" />\n```', '```typescript\n<button>Download invoice</button>\n```']], at: `${TOOLTIP}:27`, found: /breaks consistency\.reuse/ },
  { rule: 'system.alternative-exists', name: 'an alternative that does not exist', edits: [[TOOLTIP, 'Use `Popover`.', 'Use `HoverCard`.']], at: `${TOOLTIP}:19`, found: /sends the reader to HoverCard/ },
  { rule: 'system.one-owner', name: 'the same use in another word order', edits: [[POPOVER, '- Naming a view before saving it.', '- A few words, explaining the terms']], at: `${TOOLTIP}:15`, found: /tooltip claims "Explaining a term in a few words\.", which popover claims at/ },
  { rule: 'system.one-owner', name: 'the same use word for word', edits: [[POPOVER, '- Naming a view before saving it.', '- Naming a button that shows only an icon.']], at: `${TOOLTIP}:14`, found: /which popover claims/ },
  { rule: 'system.example-passes', name: 'an example that draws a raw button', edits: [[TOOLTIP, '<Tooltip text="Download invoice" />', '<button>Download invoice</button>']], at: `${TOOLTIP}:27`, found: /breaks consistency\.reuse/ },
  { rule: 'system.example-passes', name: 'an example with a class off the scale', edits: [[POPOVER, 'bg-card p-4 text-ink', 'bg-card p-[13px] text-ink']], at: `${POPOVER}:26`, found: /breaks spacing\.arbitrary/ },
  { rule: 'system.decision-record', name: 'a decision accepted with no evidence', edits: [[HINTS, '- The toolbar review of 2026-11-03.', '']], at: `${HINTS}:4`, found: /accepted with nothing under EVIDENCE/ },
  { rule: 'system.decision-record', name: 'a draft accepted with a blank in it', edits: [[HINTS, '- None.', '- [YOU WRITE: when it does not apply, or None]']], at: `${HINTS}:25`, found: /accepted and still holds the blank/ },
  { rule: 'system.decision-record', name: 'a status that is no status', edits: [[HINTS, 'status: accepted', 'status: done']], at: `${HINTS}:4`, found: /has status done/ },
  { rule: 'system.pattern-written', name: 'a class list in 3 files', add: three('<p className="grid gap-2 p-4 text-ink">Paid</p>'), at: 'src/pages/one.tsx:1', found: /`gap-2 grid p-4 text-ink` repeats in 3 files, also src\/pages\/three\.tsx:1 and src\/pages\/two\.tsx:1/ },
  { rule: 'system.pattern-written', name: 'a Box look in 3 files', add: three('<Box direction="row" gap="8" padding="16" surface="card">Paid</Box>'), at: 'src/pages/one.tsx:1', found: /`Box direction=row gap=8 padding=16 surface=card` repeats/ },
  { rule: 'system.pattern-written', name: 'a formatter in 3 files', add: three('{new Intl.DateTimeFormat().format(at)}'), at: 'src/pages/one.tsx:1', found: /`Intl\.DateTimeFormat` repeats/ },
];

// What rules-drift must refuse to call clean, as [what, change, the message].
export const driftRefusals = [
  { name: 'an empty folder beside a populated folder', add: { 'pages/.keep': '' }, args: ['--src', 'src', '--src', 'pages'], says: /pages in .* holds 0 files to read/ },
  { name: '0 components', remove: [`${DS}/components/tooltip`, `${DS}/components/popover`, `${DS}/components/useFilter.ts`, `${DS}/components/useFilter.rules.md`], says: /holds 0 components, so nothing was checked/ },
  { name: 'no design system folder', args: ['--system', 'src/nowhere'], says: /src\/nowhere does not exist/ },
  { name: 'no source folder', args: ['--src', 'app'], says: /has no app/ },
  { name: '1 source folder misspelt beside a real 1', args: ['--src', 'src', '--src', 'pags'], says: /has no pags/ },
  { name: 'an empty source folder', add: { 'pages/.keep': '' }, args: ['--src', 'pages'], says: /pages in .* holds 0 files to read, so no page was checked/ },
  { name: 'examples no gate could read', edits: [['src/app.css', '@import "tailwindcss";', '']], says: /examples in the rules files went unchecked/ },
];
