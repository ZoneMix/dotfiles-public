# Gates and Contract rows in an audit

Read this at step 3 of [audit.md](audit.md). The gates print candidates. A candidate becomes a finding only
through the 3 proofs there, and the row a gate names is a Contract only when the rules below say so.

## Which gates an audit runs

| Script | Writes | In an audit |
| --- | --- | --- |
| `scripts/ui-lint.mjs`, `scripts/source-lint.mjs`, `scripts/rules-drift.mjs` | the baseline file, only with `--write-baseline` | yes, never with `--write-baseline` |
| `scripts/check-tokens.mjs` | nothing | yes |
| `scripts/rules-index.mjs` | the index | only with `--check`, where the project has one |
| `scripts/audit.mjs` | the baseline only with `--write-baseline`, and a throwaway Chrome profile deleted on close | only when rendered evidence is allowed, always with `--no-drive` |
| `scripts/check-ui.js` and its siblings | nothing, they read the DOM | through `--expression`, when rendered evidence is allowed |
| `scripts/diversity.mjs` | a throwaway profile | no: it compares design options, and clicks a link or button in the first row |
| `scripts/gen-tables.mjs`, `scripts/export-registry.mjs`, the `test-*` scripts | this skill's own files | no |

`ui-lint` runs the project's own Tailwind config or v4 plugins and loads its installed
`tailwindcss`, `postcss`, `svelte` and `typescript`. `source-lint` and `rules-drift` load its
`typescript`. `audit.mjs` needs a running URL, Chrome for Testing and `prose-lint` on PATH. Without
`--no-drive` its driver clicks tabs and options and changes a filter, which can change app or server
state, so an audit never drives.

## The commands

Set `S` to this skill's real folder as below, because a gate run through a linked folder can do
nothing and exit 0. Set `P` to the project and `OUT` to `"$P/design-plans/gates"`. `--src` takes a
folder relative to the project, and narrows the gate to what the trace reached. On Tailwind 4 add the
folder that holds the CSS entry, the file that imports `tailwindcss`, or `ui-lint` exits 2. Pass
both folders to `source-lint` too, which reads the colour names there.

```bash
git -C "$P" rev-parse --show-toplevel > /dev/null || echo "not a git checkout: the write check cannot run"
S="$(cd -P "<this skill's folder>" && pwd -P)" || { echo "the frontend-craft folder is missing, so no gate can run"; exit 2; }
mkdir -p "$OUT"
git --no-optional-locks -C "$P" status --porcelain -- . ':(exclude)design-plans' > "$OUT/status-before"
node "$S/scripts/ui-lint.mjs" "$P" --src <traced folder> [--src <css entry folder>] --json > "$OUT/ui-lint.json"
node "$S/scripts/source-lint.mjs" "$P" --src <traced folder> [--src <css entry folder>] [--primitives <primitives folder>] --json > "$OUT/source-lint.json"
node "$S/scripts/check-tokens.mjs" <token css file>... [--match REGEX] --json > "$OUT/check-tokens.json"
node "$S/scripts/rules-drift.mjs" "$P" --system <design system folder> --json > "$OUT/rules-drift.json"
```

Run the last line only where the project keeps rules files, and pass `--primitives` only where the
folder exists, since a missing one exits 2. When the project commits a gate
baseline, run the gate a second time with `--baseline "$P/<file>"`. Without it a gate lists every
finding. With it a gate lists only the counts over the baseline and those that fell below it.

Exit 1 means findings, or a count below its baseline. Exit 2 means the gate could not run, and
its message says why. A gate that prints nothing where output is expected is reported as not
run, never as clean. Drop every finding in a file the trace did not reach. A gate's printed
`fix:` text and its hints, the `--write-baseline` hint included, go into the plan, and the audit
never runs them.

## Rendered evidence

Only when the user gives it or asks for a visual look, and the surface runs on a local server.
`E` is the sibling skill `eng-mode`, resolved the same way as `S`:

```bash
bash "$E/scripts/heavy-slot.sh" run --single browser -- \
  node "$S/scripts/audit.mjs" <url>... --profile app --no-drive [--viewports 1512x860,390x844] [--rules id,id] --json
```

Run it only when `memory_pressure` reports normal. Without `eng-mode` beside this skill, run the
`node` line alone. The lighter path is the project's Ardia tab, through the `ardia` skill: evaluate
the expression that `node "$S/scripts/audit.mjs" --expression '{"profile":"app"}'` prints. It skips
prose-lint, the reduced-motion pass, baselines and the driver, so say which path ran.

## The write check

After the last step that runs anything, rendered evidence included:

```bash
git --no-optional-locks -C "$P" status --porcelain -- . ':(exclude)design-plans' | diff "$OUT/status-before" -
```

It must print nothing. A line means a step wrote to the project: stop, report what changed, and
write no finding from that run. When the first command printed `not a git checkout`, report the
check as not run. It misses a write to a file that had already changed, to an ignored path, and
inside a folder that was already untracked.

## Contract rows

Read every row from `$S/rules.jsonl`, since a vendored copy drops the `status` field. A project's own
accepted decision, rules file or token is a Contract too, and outranks a registry row it
contradicts, except the rows that hold on any surface.

A drift finding counts when code breaks what the project wrote. Its Contract is the line of the
project's own rules file or accepted decision that the code breaks, quoted from that file, never our
row that found it. A rules file that is missing, blank or unconfirmed breaks nothing, so note it
under "Design sources".

- **On any surface, with no adoption needed:** `a11y.contrast`, `colour.pair-contrast`,
  `colour.not-alone`, `colour.status-word` and `colour.status-lightness`. Their sources cite the
  owner's accessibility rules. Pass `--match` to check-tokens when the
  status tokens are not named `--status-*` or `--severity-*`. List the project's own
  `--lightness-exempt-*` pairs under "Explicit exceptions".
- **Only where the project adopts the gates:** every other row whose `status` is `owner`, whose
  layer is `static`, `shape`, `test` or `runtime`, and whose profile matches the surface. A
  project adopts them through a committed gate baseline, a vendored registry whose first line is
  `{"form":"vendored","from":"frontend-craft"}`, or repo guidance that names frontend-craft. A
  baselined count is still a breach, so burning it down is plan work.
- **Only with a primitives folder:** source-lint's form of `colour.status-word`, and
  `consistency.reuse`. Without one, source-lint flags every raw control, so drop those findings.
- **Never a Contract:** a row whose `status` is `agent-proposed`, every `rules-drift` row among
  them, a row whose layer is `judgment`, and `design.diversity`. `behavior.row-click`, `behavior.one-skeleton`,
  `behavior.no-nested-modals`, `behavior.url-state` and `speed.budgets` are gated, but their fixes
  change behaviour or speed. `text.no-person` and `deck.terms` count only when the caller passed
  their lists.

An agent wrote each row's `proposed` field and the owner ruled on `rule`, so quote `rule`. A finding
that rests only on `proposed`, such as the 32 and 48 px steps passing only on the block axis, gets
lower confidence. A Contract line reads:

> `a11y.contrast`: "Every shown text meets 4.5 to 1 against what is painted behind it, or 3 to 1
> for large text."

## Contrast and colour

`colour.pair-contrast` and `colour.not-alone` come from ui-lint, `colour.status-word` from
source-lint and `colour.status-lightness` from check-tokens. All 4 read source and need no rendered
evidence. `a11y.contrast` reads the rendered page, so it follows the rendered-evidence rule. The fix
names each existing token in the same role that meets the ratio in every theme the gate reports.

## Recording the run

Under "Design sources", record this skill's commit from `git -C "$S" log -1 --format=%h`, and each
gate command as run, with every folder written out. A plan copies both into its Gate proof block,
since its executor has none of the variables.

## Names in the audit files

The dotfiles lint reads a code span that starts with a rule family and a dot as a rule id, and a
`scripts/` path as a script of this skill, and fails a name that no longer exists. Put any other
dotted name in a fenced block, or write it another way.
