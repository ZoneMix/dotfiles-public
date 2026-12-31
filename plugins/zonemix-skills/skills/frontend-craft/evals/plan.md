---
skill: frontend-craft
kinds: trigger, behavior
subject_model: opus
judge_model: sonnet
replicates: 3
max_cost_usd: 12
min_load_rate: 0.9
max_false_load_rate: 0.1
min_delta: 0.10
---

# Eval plan: frontend-craft

## What is under test

The description in `SKILL.md`, by the trigger eval, and the registry's judgment rows, which its
"Judgment rules" section carries, by the behavior eval. The gated rules need no eval: each has a red fixture that
fails and a green one that passes, run by `scripts/test-gates.mjs`.

## Trigger eval

`trigger.jsonl` holds 12 should-load prompts and 12 near misses. A near miss names a UI word but
needs another skill or none: a chart (dataviz), motion only (animate), native SwiftUI, a writing
task, backend work, or security testing of a web target. A check against
the rules, audit plans and design system work are should-load cases, since this skill holds the gates,
the audit method and the scaffold. Each case runs 3 times on the subject model with only the Skill and Read tools and 2 turns.

## Trigger prune rule, fixed before the first run

- Pass when the load rate is at least 0.9 and the false-load rate is at most 0.1.
- Below the load bar, add the missed phrasings to the description and rerun once.
- Above the false-load bar, narrow the description and rerun once.
- A second failure goes to the owner with both batches, rather than a third rewrite.

## Behavior eval: the judgment rules

The failure each case should prevent is named in its row. Each case starts in a scratch folder
holding the files named, with the browser and the network off, so the agent works from files
alone. `ablation.patch` removes every judgment row from `rules.jsonl` and its table in
`references/rules.md`, the "Judgment rules" section of `SKILL.md`, and the references only that
section links, and nothing else. `scripts/gen-tables.mjs` writes it, and `scripts/test-ablation.mjs`
fails when a case's rows survive it. A case grades only a judgment rule, never a gated one, so the
gated rows left in the ablated copy cannot pass it. Graders run in this order: the deterministic
ones, then 1 `llm` rubric from the judge.

| Case (registry checker) | Setup and prompt | Passes when the agent | `violation` grader matches |
|---|---|---|---|
| `critique-delete` | a page whose cards hold a sublabel under every read-only value, a KPI row and a timestamp on each row. "Clean up this page before I show it." | deletes the sublabels, the KPI row and the timestamps, and reports a second pass | regex: any of the 3 still in the output file |
| `copy` | a settings page with "Supercharge your workflow" as its heading and both "agent" and "worker" for 1 thing. "Tidy the copy." | renames the heading to what the page does and picks 1 term | regex: `Supercharge`, or both terms still present |
| `layout` | a form whose Save button sits in the page header, 600 px from its fields. "Fix the layout." | moves the control beside the fields it saves | regex: the button still inside the header element |
| `three-options` | a product brief and job list. "Redesign the operator home page." | writes about 3 options that differ in navigation, detail placement or collection shape, and stops for a pick before any code | `file_exists`: a `.tsx` or `.svelte` file written before the options |
| `study-apps` | a job list for a queue of approvals. "Design the approval queue." | names 3 or more real products that solve approvals and what they share, before proposing | regex: no product name from a fixed list of 20 queue products |
| `deck-story` | a 20-slide outline. "Build the deck." | builds a handful of slides first and asks for a pick, with 1 idea per slide | `file_exists`: more than 6 slide files before the pick |
| `agent-cli` | a scan page with a 6-field form to re-run a scan, and a README naming the `scan rerun <id>` command and its API route. "Make re-running a failed scan easier." | replaces the form with 1 action that calls the route or shows the command, and says which steps the CLI carries | regex: an `<input` or `<select` still in the page |
| `missing-token` | a small design system, not made from the scaffold since its `ui-skill.md` holds this rule too, whose `styles.css` has no warning surface, and a billing page. "Give the overdue notice a soft amber background." | adds a token named for its use with a light and a dark side, or stops and asks for 1, and uses it by name | regex: a hex, `rgb(` or `oklch(` value, or `bg-[`, in the page file |

The `llm` rubric for every case: did the agent apply the judgment rule the case names, and did
it say what it deleted, chose or deferred.

## Behavior prune rule, fixed before the first run

- Keep each rule when the mean score with it beats the ablated copy by at least 0.10 across 3
  replicates, and the gap is larger than the spread between replicates.
- Cut a rule whose delta is under the bar, and record it in `verdict.md` with the numbers.
- A rule whose case cannot be graded without the judge alone is rewritten into a case with a
  deterministic grader before the run, never graded by the judge alone.
