// Cases for the outtrue template. OWNED_BY_OUTTRUE are pages only outtrue may fail. OWNED_BY_GATES are the rules the template
// turns off, each with a case the gate that owns it reports, or with no gate when a rendered page or prose-lint decides it.
export const PAGE_CSS = `@import "tailwindcss";
@import "./design-system/styles.css";

@theme inline {
  --color-card: var(--surface-card);
  --color-primary: var(--text-primary);
  --color-secondary: var(--text-secondary);
}
`;

const page = (body, imports = '') => `${imports}export const Page = () => <main>${body}</main>;\n`;
const onPage = (body, imports) => ({ 'src/pages/page.tsx': page(body, imports) });

export const OWNED_BY_OUTTRUE = {
  'no-important': { text: page('<p className="mt-4!">Paid</p>') },
  'no-inline-style': { text: page('<p style={{ marginTop: 8 }}>Paid</p>') },
  'no-rebuilt-primitives': { text: page('<div className="fixed inset-0">Paid</div>') },
  'disable-needs-reason': { text: `// oxlint-disable-next-line outtrue/no-important\n${page('<p className="mt-4!">Paid</p>')}`, only: 'oxlint' },
};

export const OWNED_BY_GATES = {
  'no-raw-values': { files: onPage('<p className="p-[13px]">Paid</p>'), gate: 'ui-lint', id: 'spacing.arbitrary' },
  'semantic-tokens-only': { files: onPage('<p className="text-red-500">Paid</p>'), gate: 'ui-lint', id: 'colour.default-palette' },
  'text-contrast': { files: onPage('<p className="bg-card text-card">Paid</p>'), gate: 'ui-lint', id: 'colour.pair-contrast' },
  'smart-punctuation': { files: onPage('<p>It\'s "paid"...</p>'), id: 'text.prose' },
  'index-in-sync': { files: { 'src/pages/page.tsx': page('Paid') }, gate: 'rules-index', id: 'system.index-current' },
  'layout-only-classname': {
    files: onPage('<LinkRow as="li" href="/bill" label="Bill" className="bg-card" />', 'import { LinkRow } from "../design-system/components/LinkRow";\n\n'),
    gate: 'source-lint', id: 'system.no-restyle',
  },
};
