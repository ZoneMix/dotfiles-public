# A design system agents can follow

Read this to start a design system in a project, to adopt one it has, or to add a component, a
pattern or a decision to it. `S` is this skill's folder and `P` the project.

## Where a rule lives

Put each rule in the first place that can hold it.

1. The design system: a token, a typed prop or a component that leaves no way to break the rule.
   `Box` takes a surface by name, so nobody can pass it a colour.
2. A lint, when the source alone shows the breach, the fix is concrete and false alarms are few.
3. A check on the rendered page, when nothing else shows the breach: a `check-ui` check here, or a
   browser test in the project.
4. Guidance, when the rule needs product knowledge or has many exceptions: a rules file for 1
   component or pattern, a decision record for the reason, or `ui-skill.md` for every screen.

When agents keep breaking a written rule, move it up 1 place and delete the text.

## What the scaffold holds

```text
src/design-system/
  ui-skill.md                         rules for every screen, and the generated index
  styles.css                          tokens named for their purpose, each colour with a light and a dark side
  components/<name>/<name>.tsx        the code, which is the source of truth for props and looks
  components/<name>/<name>.rules.md   when to use it, and when not
  patterns/<name>.rules.md            a use of several components, or of none
  decisions/<name>.decision.md        why something is the way it is
lint/ui-rules.mjs                     which outtrue rules run, and which gate owns the rest
oxlint.config.ts, eslint.config.mjs   keep the 1 the project uses
```

Copy it without overwriting anything, then bring the primitives over:

```bash
cp -Rn "$S/scaffold/." "$P/"
cp -n "$S"/primitives/*.tsx "$S"/primitives/*.ts "$S"/primitives/*.rules.md "$P/src/design-system/components/"
```

- `cp -n` keeps a file the project already has and exits 1. Merge those files by hand.
- Delete the lint config the project has no use for, and `component-name`, `pattern-name` and
  `decision-name` once you have copied what you need from each.
- A project with its own design system keeps its layout. Point `--system`, `--primitives` and
  `primitives` in `lint/ui-rules.mjs` at its folders, and take only the pieces it lacks.
- Tell the project's `AGENTS.md` when to read `ui-skill.md`: any change to what a person sees,
  reads or does. Agents often pass over a skill nobody points them to, so name the path.

## Tokens

`styles.css` starts with a neutral palette that passes the contrast and lightness gates. The owner
changes the values and keeps the names. Each colour is `light-dark(<light>, <dark>)`, so a page
says `var(--surface-card)` and never mentions a theme.

In Tailwind 4, drop the default palette and expose the tokens by name:

```css
@theme inline {
  --color-*: initial;
  --color-surface-card: var(--surface-card);
  --color-primary: var(--text-primary);
}
```

## Box

`Box` renders `div`, `section`, `ul` and the other layout elements in `BOX_ELEMENTS`. It takes
direction, alignment, spacing, surface, radius and width as token names, and refuses `className`
and `style`. Once a project has it, `layout.box` in source-lint fails a raw layout element outside
the design system. Without it, the rule stays off.

## Rules files

Each component has 1 beside its code: `component` and `summary` in the frontmatter, then the
sections ASK THIS FIRST, USE IT FOR, DON'T USE IT FOR, WRITING, BEHAVIOR and IF NOTHING HERE FITS.

- The owner writes the first draft of a rules file for their own component. Leave each
  `[YOU WRITE: ...]` as it is and ask. An agent that fills one in is inventing a rule.
- Each line under DON'T USE IT FOR names what to use in its place and why. A name in backticks
  must be a component, a pattern or a type that exists.
- Every example is real code that passes the gates. Mark a wrong one with `bad` after the language.
- The 6 shipped primitives come with theirs written by an agent and `confirmed:` empty, so the drift
  check asks the project's owner to read each one that is copied in.

## Decision records

A record holds what code cannot: the reason. It has a status, a scope, the decision, the reason,
the evidence, the exceptions, a bad and a good example, and what is still open.

- An agent may write 1 only as `status: pending`. The owner sets `accepted` or `rejected`.
- A single comment, screenshot or shipped screen is evidence for a pending record. It is not a
  rule for every screen.
- Once accepted, look at whether a token, a prop or a lint can hold it, and move it there.
- The index lists accepted records only, and the drift check asks nothing of a pending one but a status.

## Confirm the rules after a code change

`confirmed:` in the frontmatter names each file of the component with the first 12 characters of
its git blob ID. Use paths relative to the rules file. A standalone component owns files with its name, such
as `Button.module.css` beside `Button.tsx`. When the code changes, the drift check prints the new line. Reread the rules
against the change, correct them, and only then paste it. Pasting it unread is what the check exists to stop.

## The index

```bash
node "$S/scripts/rules-index.mjs" "$P"           # writes the list into ui-skill.md
node "$S/scripts/rules-index.mjs" "$P" --check   # for CI: exit 1 when the list is stale
```

It takes each file's `summary`, so an agent reads 1 list and opens only the files its task needs. A
component with no rules is listed as one to ask about.

## The drift check

```bash
node "$S/scripts/rules-drift.mjs" "$P" [--system src/design-system] [--src src]... [--repeat 3] [--baseline FILE]
```

It flags and never edits. Run it on a schedule or in CI. It reports:

- `system.rules-file`: a component with no rules file, rules with no code, or a blank left in
- `system.rules-confirmed`: code that changed after its rules were confirmed
- `system.alternative-exists`: an alternative that names something that does not exist
- `system.one-owner`: a use that 2 components claim
- `system.example-passes`: an example that breaks a gate
- `system.pattern-written`: the same markup, look or formatter in 3 files with no rule for it
- `system.decision-record`: an accepted decision with a part missing

A folder of several components, such as `forms/` with `Input.tsx` and `Select.tsx`, counts each of
them. Give a component made of several files a file or a rules file named after its folder, and it
counts as 1.

Exit 1 means findings and 2 means it could not check, which includes a design system with 0
components and a `--src` folder that is missing or empty. It compares words and names, so whether 2
rules disagree in meaning is for a reader to judge.
