---
name: frontend-craft
description: Use when work changes or judges what a person sees in a web UI or an HTML slide deck, such as building, restyling, deslopping or hardening a page or component, fixing its copy, contrast or spacing, checking a screen against the owner's UI rules, auditing an interface and planning its fixes for another agent, finding drift from a design system, or starting a design system with tokens, component rules and lint. Holds the owner's rules with the gates that enforce them, React primitives, a design system scaffold and the audit method.
metadata:
  eval: planned
---

# Frontend craft

The UI rules live in 1 registry, [rules.jsonl](rules.jsonl), 1 row per rule with its source, the
layer that owns it and the fix a failure names. A row with status `owner` is the owner's ruling. An
`agent-proposed` row was drafted by an agent and has no ruling yet. All are listed by layer in
[references/rules.md](references/rules.md). A UI change is done when every gate reports 0 findings
over its baseline and the judgment rules below were applied.

## When to use

- Building or changing a web page, component, design candidate or HTML slide deck.
- Checking a screen or deck against the rules, or auditing an interface and planning its changes.
- Starting a design system, adopting one, or writing rules for its components.
- Adding a UI rule.

## When not to use

- Work nobody sees: backend, telemetry, build errors, and tests with no visible effect.
- Native apps. The gates read the DOM, Tailwind and web source, so SwiftUI gives them nothing.
- A chart or a motion study with no page around it.
- Choosing a layout for a designer. Designers receive the gates and the jobs, never layout
  patterns, earlier rounds or another design's code.

## Pick the mode first

Take the narrowest mode the request's verb supports. A link or a screenshot says where to look,
and does not ask for edits.

| Mode | Asked to | May edit | Read |
| --- | --- | --- | --- |
| Shape | design a flow, work out how it should be | nothing, unless asked | judgment rules 1 and 2 |
| Build | build, fix, restyle | what the task needs. Report other findings, never fold them in | the project's `ui-skill.md`, [design-system.md](references/design-system.md) |
| Check | check it against the rules, say what fails | nothing | "A check against the rules" in [gates.md](references/gates.md) |
| Review | review, audit, plan, look for drift | nothing. Plans go in `design-plans/` | [audit.md](references/audit.md) |
| Copy | fix the words | visible words, accessible names, and the markup they need | the `plain-writing` skill and the text rows in [rules.md](references/rules.md) |
| Harden | polish, make ready to ship | missing states, errors, long content, slow network. The design stays | [gates.md](references/gates.md) |

- Check lists everything the gates find. Review keeps at most 3 findings, each one proved.
- Copy also follows "How this product talks" in the project's `ui-skill.md`, and the WRITING section
  in the rules file of each component it touches.
- Build in a project with no `ui-skill.md` follows its repo guidance, its tokens and the components
  it shares. Say the file is missing and offer the scaffold, and add it only when asked.

## When sources disagree

The first of these that speaks to the question wins:

1. What the user asked for
2. Evidence about the product and its users that someone checked
3. The project's written guidance
4. Its accepted decisions
5. The owner's rules, the `owner` rows
6. Nearby screens that shipped
7. General taste, the `agent-proposed` rows included

A shipped screen shows what exists, not that it is right. Hold it against the 5 above it first. The
rows that hold on any surface, listed in [audit-gates.md](references/audit-gates.md), stand even
where the project says otherwise.

## Run the gates

`S` is this skill's folder. Commands, markup the gates read, baselines and limits are in
[gates.md](references/gates.md).

1. On source: `node S/scripts/ui-lint.mjs <project>` for classes and CSS, `source-lint.mjs` for
   scripts, and `check-tokens.mjs <tokens.css>` for status colours.
2. On the rendered page, 1 browser at a time: `node S/scripts/audit.mjs <url> --profile app`, or
   `<deck.html> --profile deck`. `diversity.mjs` compares designs.
3. On a design system: `rules-index.mjs <project> --check` and `rules-drift.mjs <project>`.
4. In a project with Oxlint or ESLint, the lint pack in [outtrue.md](references/outtrue.md).

## The primitives

React components an app copies in and builds on. They carry behaviour and structure, never a look, so
designs do not share a skeleton. Read the rules file before using 1.

<!-- generated from each rules file's summary by rules-index.mjs; edit the summary, not this list -->
- [AsyncView](primitives/AsyncView.rules.md): Any part of a page that waits for data. Shows 1 skeleton, then the data, the empty state or the error.
- [Box](primitives/Box.rules.md): Every container and gap on a page. Space, surface, radius and width take token names, and nothing else gets through.
- [Dialog](primitives/Dialog.rules.md): 1 short task that must be finished or dropped before anything else. Never a second dialog on top.
- [LinkRow](primitives/LinkRow.rules.md): 1 row of a list or table that opens 1 page. The whole row is the link, with a cue that shows before hover.
- [Severity](primitives/Severity.rules.md): How serious 1 finding is, as a symbol and a word. Never a count, a filter or a job status.
- [useUrlState](primitives/useUrlState.rules.md): 1 choice kept in the address, such as a tab, a filter or a sort. Survives a refresh and can be shared.
<!-- end of generated index -->

## Judgment rules

The gates cannot see meaning, so these stay with you, each with an eval case in
[evals/plan.md](evals/plan.md), and their full rows in the rules reference.

1. Start from the jobs: who visits, what they must decide, and what they need to see. Study 3
   real apps that solve the same problem first ([jobs-and-research.md](references/jobs-and-research.md)).
2. For a large redesign, draw about 3 structurally different options and wait for a pick.
3. Critique the screen, delete what the user can act without, then delete more
   ([measure-and-critique.md](references/measure-and-critique.md)).
4. When automation shares the flow, put the work behind the agent and CLI so the screen holds
   less ([agent-and-cli-mode.md](references/agent-and-cli-mode.md)).
5. For a deck, show a handful of slides before building the rest, 1 idea per slide.
6. A value with no token is a missing token: add it under a name for its use, or ask for it.

## The gates and the rules they own

<!-- generated from rules.jsonl by scripts/gen-tables.mjs; edit the registry, not this table -->
| Gate | Layer | Owns | Second owner of |
| --- | --- | --- | --- |
| `ui-lint` | static | `spacing.scale`, `spacing.arbitrary`, `colour.literal`, `colour.default-palette`, `type.root-size`, `less.gradient`, `colour.not-alone`, `colour.pair-contrast` | none |
| `source-lint` | shape, static | `colour.status-word`, `behavior.row-click`, `behavior.one-skeleton`, `behavior.no-nested-modals`, `behavior.url-state`, `consistency.reuse`, `layout.box`, `system.no-restyle`, `system.focus-ring`, `behavior.few-options`, `text.destructive-label`, `behavior.stable-label`, `chart.straight-square` | `colour.literal` |
| `check-tokens` | test | `colour.status-lightness` | none |
| `rules-drift` | static | `system.decision-record`, `system.rules-file`, `system.rules-confirmed`, `system.alternative-exists`, `system.one-owner`, `system.example-passes`, `system.pattern-written` | none |
| `rules-index` | static | `system.index-current` | none |
| `check-ui` | runtime | `less.glow`, `less.left-border`, `less.emoji`, `less.sparkle`, `text.key-hint`, `text.button-label`, `text.uppercase`, `text.separator`, `text.zero-padded`, `type.weight-on-selection`, `a11y.contrast`, `type.mono-iff-machine`, `less.nested-border`, `layout.scrollbar`, `motion.idle`, `motion.reduced`, `layout.overflow`, `text.no-person`, `text.unusual-chars`, `deck.canvas`, `deck.headline`, `deck.visual`, `deck.caption`, `deck.big-number`, `deck.title-colour`, `deck.one-accent`, `deck.shadow`, `deck.warning-icon`, `deck.edge-words`, `deck.notes`, `text.input-one-label`, `text.eyebrow`, `text.invented-metrics`, `less.badge-exception`, `colour.text-and-icons`, `layout.container-width`, `layout.sibling-size`, `layout.fold`, `behavior.show-more`, `behavior.one-primary`, `type.font-sizes` | `less.gradient`, `behavior.row-click`, `behavior.no-nested-modals` |
| `audit` | runtime | `deck.terms`, `layout.no-shift`, `speed.budgets` | `behavior.one-skeleton`, `behavior.url-state` |
| `diversity` | test | `design.diversity` | none |
| `prose-lint` | runtime | `text.prose` | none |

In a Svelte file source-lint parses only the `<script>` blocks, so it runs `behavior.one-skeleton`, `colour.status-word` and `chart.straight-square` there. Its markup rules read JSX, so in Svelte `audit` holds `behavior.url-state`, `check-ui` holds `behavior.row-click` and `behavior.no-nested-modals`, and `consistency.reuse`, `layout.box`, `system.no-restyle`, `system.focus-ring`, `behavior.few-options`, `text.destructive-label` and `behavior.stable-label` go unchecked.
<!-- end of generated table -->

## Change a rule

1. Choose its layer. The source shows it: a lint. Only the rendered page shows it: a `check-ui`
   check. It needs product knowledge or has many exceptions: guidance.
2. Edit or add its row in `rules.jsonl`. A rule with no ruling of the owner's is `agent-proposed`.
3. Write or change the check, and add a red case that trips only it and a green near miss under `fixtures/`.
4. Run `node S/scripts/gen-tables.mjs`, then `node S/scripts/test-gates.mjs --out <scratch>`, whose
   header names the scratch projects it needs.
5. A repo that vendors the gates copies `node S/scripts/export-registry.mjs --out <file>`.

## Known gaps

No rule here yet covers right-to-left and translated text, permission and offline states, long
forms and their validation, drag and drop, touch gestures, email, print, or screen reader output.
Follow the project's own guidance there, say the gap exists, and draft a pending decision record.

## Gotchas

- A clean gate run proves only what the gates read. Composition, hierarchy and meaning still
  need the judgment rules and a look in a real browser. Never report a visual check from code alone.
- A gate that checked nothing exits 2. Report it as not run, never as clean.
- An agent drafts decision records as pending and leaves blanks in rules files. The owner fills both.
