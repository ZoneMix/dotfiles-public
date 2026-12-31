# The gates

Read this to run the gates, to write markup they can read, or to hold a project's existing breaches
in a baseline. `S` is this skill's folder. Run browser steps 1 at a time, after `memory_pressure`
reports normal.

## On source

1. Classes and CSS: `node S/scripts/ui-lint.mjs <project> [--src src] [--baseline ui-lint-baseline.json]`.
   It loads Tailwind, postcss, `svelte` 5 and `typescript` from the project, lints the compiled
   classes and the project's CSS, and flags a condition whose classes switch only colour.
2. Script source: `node S/scripts/source-lint.mjs <project> [--src src] [--primitives src/primitives] [--baseline FILE]`.
   It parses TS, TSX and Svelte scripts with the project's own `typescript`. It keeps tabs, filters,
   rows, dialogs, loading states, statuses, raw controls and layout on the primitives, checks how
   buttons, selects and focus rings are used, and reads uPlot series. Without `--primitives` it takes
   `src/primitives` and `src/design-system/components` as the shared components where they exist. It
   says on stderr which rules did not run for want of a shared component.
3. Status colours: `node S/scripts/check-tokens.mjs <tokens.css>...`, run as a unit test in the
   project's own suite. `--lightness-exempt-<id>: --a --b "reason";` skips 1 pair, printed every run.
   It judges the 2 sides of `light-dark()` apart. It needs 2 colours of 1 family, each written as hex,
   `rgb()`, `hsl()`, `oklch()`, `oklab()` or a `var()` the file sets.
4. The design system: `rules-index.mjs` and `rules-drift.mjs`, in [design-system.md](design-system.md).
5. A project with Oxlint or ESLint also runs the pack in [outtrue.md](outtrue.md).

## On the rendered page

1. An app: `node S/scripts/audit.mjs <url>... --profile app [--api /api/]`. It runs at 1512 by 860
   and 390 by 844 by default (`--viewports WxH,...` for the full matrix), adds a reduced-motion
   pass, and sends the visible strings through `prose-lint --profile github`. At the first viewport
   it then drives the page: it holds every response matching `--api` until 100 ms and then 1500 ms,
   hovers and selects what is on screen, changes a tab and a filter and reloads. `--no-drive` skips that.
2. A deck: `node S/scripts/audit.mjs <deck.html> --profile deck [--terms FILE] [--people FILE]`.
   The terms file lists the real system names that must show, and the people file the names that
   must not, 1 per line.
3. Designs side by side, each URL a list page: `node S/scripts/diversity.mjs <url> <url>...` fails
   any 2 sharing 1 structure at 1440 by 900, and any whose detail placement it couldn't measure.
4. In Ardia or agent-browser, evaluate what `node S/scripts/audit.mjs --expression '{"profile":"app"}'`
   prints, or `'{"profile":"deck","slideIndex":0}'` for a deck. It returns JSON findings by rule
   id. Look up each fix in the registry.

## A check against the rules

Asked to check a screen or a deck against the rules and say what fails, edit nothing.

1. Run every gate above that fits it, on source and on the rendered page. Leave `--baseline` off, so
   nothing is held back. A deck with no project around it has only the rendered run.
2. Serve the page yourself when nothing serves it. The driver clicks tabs and changes filters, so
   pass `--no-drive` where the data is real.
3. List every finding, app or deck, grouped by rule, with where it is, what was found and the fix. Give
   the count. Don't stop at 3, and don't drop the small ones.
4. Name each gate that exited 2 and each rule a gate says it did not run, with the reason.
5. Say apart from the list what no gate reads: which judgment rules the screen breaks, in your view.

## What a run prints

Every finding prints as `<where>: <rule>: <what was found>; fix: <the fix>`, with no `<where>` from
diversity. Exit 1 means findings or a count below its baseline, 2 that the gate could not run.

A gate that checked nothing exits 2, never 0, and names what it looked for: a folder that is missing
or holds no file it reads, or a token file with a status colour it cannot read or no 2 to compare.
These cases used to exit 0. A CI script that points a gate at a folder with no UI in it yet now stops
there. Take the folder out of the script until it has some, and never swallow the 2.

## Markup the gates read

- Machine text is `code`, `samp`, `kbd` and `pre`. Monospace if and only if machine text, and
  IDs, hosts and commands are wrapped in it, in menus too.
- `data-user-content` marks text from users, agents or the backend, which the copy rules skip.
- `data-live` marks an item that is live, the only place an infinite animation may run.
- `data-key-list` marks the on-demand key list, the only place key caps may show.
- `data-row-cue` marks a row's resting cue. `aria-busy="true"`, except on a button, or
  `data-skeleton` marks a skeleton, and `data-empty` or `data-state="empty"` an empty state. Filters sit inside
  `role="search"` or `data-filter`. The primitives write all of these.
- A deck's slides are `section.slide` or `[data-slide]` on a 1920 by 1080 canvas. The URL hash `#n`
  shows slide n. A slide's note is an `aside` with class `notes` inside it, or `NOTES[n]` in a script.
  `data-kind="title"` exempts a title slide from the visual check, and `data-visual` marks an HTML
  visual. The visual check measures drawn content (text lines, images, SVG shapes), never box padding.
- A Svelte dev build names each finding's source line, and other stacks stamp
  `data-source="File.tsx:12"`. The font-size check counts sizes per stamped file.

## Baselines

A project that already breaks a rule commits a count per rule, by file for ui-lint, source-lint and
rules-drift, and by route and viewport for audit. `--write-baseline` writes it, never raising a rule
its `$counted` list holds, and prints the first counts of a rule the list lacks. A count above its
baseline fails and prints those findings, and one below fails until you lower it, so it only
shrinks. Burning it down is design work: look at each changed screen, never swap classes by codemod.

## Limits

- The runtime checks see only the states a driver reaches. The driver acts at the first viewport
  on what is on screen, up to 20 hovers and 6 selections, so states below the fold pass unseen.
- Run the speed budgets on a production build: a dev server's unbundled modules break the
  script budget on their own.
- The contrast check reads what paints under a text's centre, and the browser leaves elements
  with `pointer-events: none` out of that stack, so text over such a layer is measured against
  the layer beneath.
- `ui-lint` reads classes as written. A class built from pieces, such as `` `p-${n}` ``, or kept
  in a variable or map, such as `DOT[state]`, escapes it, and `colour.not-alone` passes it unseen.
- In Tailwind v3 a hex colour in the project's config counts as a palette token. Remove the
  default palette in v4 with `--color-*: initial`, so its classes compile to nothing.
- `source-lint` leaves out what the source cannot settle, so that a finding is worth reading. Each
  row's `proposed` field in the registry says what its check leaves out.
- `system.no-restyle` knows a component by its import from the primitives folder, relative or behind
  an alias such as `@/`. One re-exported from another folder passes unseen.
