# Agent text

Unstructured text in a repo is a liability. Agents read it every session, it rots, and it can
make them worse. Move every rule a machine can check into code, types, lints or tests, delete
the prose it replaces, then run an eval to keep only the text that measurably helps.

Source: @poteto's post "here's a prompt you can try" (x.com/poteto/status/2128595523787431957),
which argues that text in a codebase is a liability when code could make the same point. The
prompt below is our own wording of the idea. The carrier ladder lives in
[determinism](../references/determinism.md), from the same author's list of determinism techniques. The cleanup
rule in step 3 is from the same author's talk "All Code Is Slop (Except Mine)" (AI Engineer, 2026).

Use it when a repo's `AGENTS.md`, rules or skills have grown long, or agents keep breaking a rule
anyway. A repo of prose only, with no code or tests, has little to encode. Cleaning up the code
itself is [clean-up.md](clean-up.md).

## The prompt

> Find every file in this repo that is written for agents: root instructions, skills, editor rules and design docs. Turn what you can into code, types, lints and tests, then measure whether the text that is left helps.
>
> 1. List each file with its size, and sort every claim in it: it repeats the code, a tool could enforce it, or it needs judgment.
> 2. Build the checks first, then delete the text they replace. The root file keeps only what no check can catch.
> 3. Test the remaining text before keeping it:
>    - Choose 1 or 2 real tasks from this repo, each with a scoring rubric.
>    - Write down the rule for dropping text before the first run, such as "the longer set goes unless its median score is 2 points higher".
>    - Run 3 fresh agents for each of 3 conditions: all the text, only the domain text, and only the root file. Nothing else differs between them.
>    - Read the transcripts to see which files were opened.
>    - Have a different model score the diffs and results without knowing the condition, beside automated probes.
> 4. Report the scores, the files nobody opened, and where text helped or hurt. Delete what the rule says to delete, and turn a repeated failure into a test or lint.

## Procedure

Work on a branch (`agent-text/<date>`) in a worktree. One repo per run.

1. **Inventory.** Run [scripts/inventory.sh](../scripts/inventory.sh) `<repo>` (add `--summary` for one line). It lists
   tracked agent-facing files by kind, lines and bytes, largest first, plus code and test
   file counts. Add anything it misses (nested docs, user-level files the repo depends on).
2. **Classify every claim.** One row per rule or statement, with `file:line`:

   | Class | Action |
   |---|---|
   | RESTATES | Restates code, types, config or a command's `--help`. Delete. |
   | ENFORCEABLE | A linter, compiler or type check, typed API, test, hook or script can catch it. Encode, then delete the prose. |
   | JUDGMENT | Irreducible judgment a check cannot catch. Keep only if short, with one example of the failure it prevents. |
   | STALE | Wrong today. Fix the code or delete the line, and say which. |

   Spell the class out in every row, and never rely on color or icons.
3. **Encode first, then delete.** For each ENFORCEABLE row, pick the strongest rung of the
   ladder that removes the mistake, and carry it as the ladder's "Carrying a rule" section says:
   a message naming the cause, existing violations fixed in the same change, a failing and a
   passing run, a ratchet where old violations must stay for now. Wire the check into the
   existing test or CI entry point, then delete the prose. One commit per rule or small group,
   each green.
4. **Shrink the root file.** `AGENTS.md` keeps only setup commands, the verify command, the
   JUDGMENT rows and the rule-to-enforcer table, with the columns that the ladder's section "The
   rule-to-enforcer table" lists. Everything else goes or moves behind a pointer.
5. **Prove the rest earns its place.** Run the step 3 ablation from the prompt. Write the task,
   rubric and prune rule to a plan and commit it before the first run. For this plugin's own
   skills the plan is `evals/plan.md`, run by `scripts/eval/ablate.sh` as
   [evals](../references/evals.md) says. Elsewhere it is `.scratch/agent-text-eval/plan.md`, with the
   frontmatter fields `evals.md` names: subject and judge models, replicates, a cost cap and the
   bars. A run needs fresh agents, 3 per condition, and a judge on a different model from the
   runners. Delete what fails the rule. If you cannot meet those conditions, stop after step 4
   and report the eval as not run. Don't substitute a smaller eval and call it proof.
6. **Feed failures back as checks.** A failure mode seen in 2 or more replicates becomes a
   test or lint, not a sentence.

## Guardrails

- Never run this on employer or client code without that owner's OK.
- Branch per repo, never on `main`. The repo's own tests, lints and hooks pass on every commit,
  and no hook is skipped.
- Deleting prose is the goal, but never delete a rule the owner wrote unless a check now
  enforces it or the eval says it doesn't help. List every deleted rule in the report.
- Keep secrets, hosts and personal data out of new tests and fixtures.

## Gotchas

- Encode a rule only if it traces to an owner ruling, a ticket or a real domain requirement. A
  check makes an agent-invented restriction harder to remove than prose, so leave an unruled
  "never" as text and flag it for the owner. Where the `agent-fidelity-audit` skill is installed
  and has run or is running on the repo, skip the lines it flags. Where it is not installed, this
  step has nothing to skip.
- A rule-to-enforcer row drifts when the code it covers changes and nobody rereads it. Tie each
  row to its covered files by git blob ID, so a change fails the gate until someone confirms the
  tie again.
- Write each row and pointer to say what its check does today, and no more. One project's invariant
  rule claimed the gate caught changed covered code, while its checker only validated the
  registry's schema.
- A lint of skill structure (frontmatter, sizes, links) is no eval. Text with no ablation run
  stays on probation, and the report says so.
- A child CLI reads its provider from the settings file over the env it inherits, so it can carry
  the repo's text off the provider you chose. Run replicates through
  `scripts/eval/ablate.sh` for this plugin's skills, or as subagents elsewhere, never as a bare
  child CLI.

## Report

- Inventory before and after: files, lines, bytes.
- The claim table with class and action per row.
- Checks added: name, what it enforces, the command that runs it, and proof it fails on a violation.
- Eval scorecard per condition (median and spread), the prune rule, files never opened, and
  where text helped or hurt. Or "eval not run" and why.
- Branch, commits, and anything left for the owner to decide.
