// Which outtrue rules run here. frontend-craft's gates own the rest, so no line of code is reported by 2 tools.

export const primitives = 'src/design-system/components';

// Off, with the rules in frontend-craft's rules.jsonl that own each one.
export const ownedElsewhere = {
  'no-raw-values': ['spacing.scale', 'spacing.arbitrary', 'colour.literal'],
  'semantic-tokens-only': ['colour.default-palette'],
  'text-contrast': ['colour.pair-contrast', 'a11y.contrast'],
  'smart-punctuation': ['text.prose'],
  'index-in-sync': ['system.index-current'],
  'layout-only-classname': ['system.no-restyle'],
};

// Off until this product decides, since each is a choice and not a defect.
export const undecided = ['no-comments', 'no-disabled-submit'];

// On, beyond the recommended set.
export const added = {
  'no-inline-style': 'error',
  'no-theme-overrides': 'error',
  'disable-needs-reason': 'error',
  'reduced-motion-guard': 'error',
  'reduced-motion-scroll': 'error',
  'no-rebuilt-primitives': ['error', { elements: {} }],
};

const off = (names) => names.map((name) => [name, 'off']);
const prefixed = (entries) => Object.fromEntries(entries.map(([name, level]) => [`outtrue/${name}`, level]));

export const uiRules = prefixed([...Object.entries(added), ...off(Object.keys(ownedElsewhere)), ...off(undecided)]);

// Inside the design system a value may be set in place, since that is where the look is made.
export const insideDesignSystem = prefixed(off(['no-inline-style', 'no-theme-overrides']));
