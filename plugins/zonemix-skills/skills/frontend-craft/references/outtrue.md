# The outtrue lint pack

outtrue is a lint plugin by Jakub Krehel, under the MIT licence, for a project that has Oxlint or
ESLint. It reads React, and through ESLint also Svelte, Vue and Astro markup. Read this to add it, to
adopt it on existing code, or to settle which tool owns a rule. The template was compared with
version 1.1.1, which has 81 rules.

## Add it

1. Take `lint/`, and either `oxlint.config.ts` or `eslint.config.mjs`, from this skill's
   `scaffold/`. A project that already lints merges the template's parts into its own config.
2. Install the packages in the project:
   - Oxlint: `oxlint` 1.92 or later and `outtrue`. A baseline in a TypeScript config needs Node 22.18 or later.
   - ESLint: `eslint` 9.30 or later, `@typescript-eslint/parser` and `outtrue`.
3. Set `primitives` in `lint/ui-rules.mjs` to the folder that holds the components.
4. Run `npx oxlint src` or `npx eslint src`, and add it to the project's lint script and CI.

Pin the version. A config that names a rule the installed version lacks makes Oxlint load nothing,
so on an upgrade run `test-outtrue.mjs` first.

## Adopt it on existing code

Oxlint can hold today's findings in a baseline, by file and rule. Start from the `{}` the template
ships, then record:

```bash
OUTTRUE_BASELINE=off npx oxlint -f json src | npx outtrue-baseline lint/outtrue-baseline.json
```

A file over or under its count fails, so the baseline only shrinks. Never redirect output into the
file, since the command reads it first. ESLint has no baseline here, so turn on 1 rule at a time.

## Who owns a rule both could check

1 tool reports each problem. `ownedElsewhere` in `lint/ui-rules.mjs` holds this table as data, and
the test proves that outtrue stays silent on each case and that our gate reports it.

| outtrue rule | Owner | Why ours |
| --- | --- | --- |
| `no-raw-values` | `spacing.scale`, `spacing.arbitrary`, `colour.literal` | its spacing suggestions leave the owner's scale |
| `semantic-tokens-only` | `colour.default-palette` | ours reads what the class compiles to |
| `text-contrast` | `colour.pair-contrast`, `a11y.contrast` | ours covers every theme, and the painted page |
| `smart-punctuation` | `text.prose` | its curly quotes go against prose-lint |
| `index-in-sync` | `system.index-current` | our index is written from the summaries |
| `layout-only-classname` | `system.no-restyle` | ours runs in a project with no linter |

What that costs: ours passes an off-scale width such as `w-[13px]`, and passes padding and text size
set on a component from outside, which outtrue would fail.

Some subjects are split, so each tool has a part:

- Raw controls: `consistency.reuse` owns `button`, `input`, `select` and `textarea`. outtrue's
  `no-rebuilt-primitives` keeps the hand-built overlay, with its element list emptied.
- Reduced motion: outtrue owns the call in the source, and `motion.reduced` owns what still moves on
  the page.
- Focus: `system.focus-ring` owns a second ring outside the design system. outtrue's `visible-focus`
  owns a ring removed with nothing in its place.

## Added and left out

- On beyond the recommended set: `no-inline-style`, `no-theme-overrides`, `disable-needs-reason`,
  `reduced-motion-guard` and `reduced-motion-scroll`. The first 2 are off inside the design system,
  since that is where the look is made.
- Off until the product decides: `no-comments`, which is stricter than the owner's comment rule, and
  `no-disabled-submit`, on which there is no ruling.
- Every other recommended rule runs as it ships, and no gate here overlaps it.

## When outtrue releases a new version

Its main branch already holds rules the release lacks. `stable-button-width` is 1, and
`behavior.stable-label` owns that subject here, so it goes into `ownedElsewhere` once released.
Never name it sooner.

1. Install the new version in the scratch project that `UI_GATES_OUTTRUE` names, and run
   `test-outtrue.mjs`. It fails when the rule count moved.
2. Compare each new rule with [rules.md](rules.md) and give it 1 owner: on in `added`, off in
   `ownedElsewhere` with a case in `fixtures/outtrue-cases.mjs`, or left as it ships.
3. Change `COMPARED` in the test, and the version and the count at the top of this file.
