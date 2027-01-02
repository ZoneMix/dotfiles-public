# Evals for rung 7

Rung 7 text (skills, rules, prompts) stays only if an eval shows it helps. A lint of a skill's
frontmatter or size checks its shape, which is no evidence that it helps. Text with no eval yet is
on probation, and its frontmatter says so.

## Which text needs which eval

- **Every skill description** needs a trigger eval: does it load when it should, and stay quiet
  when it shouldn't. It is cheap, so run it first.
- **Every prose rule kept at rung 7** needs a behavior eval: does an agent with the rule do the
  task better than one without it. This is the ablation in [agent-text](../playbooks/agent-text.md) step 5, run
  through the harness below.

## Probation in frontmatter

Each house skill's frontmatter carries one `eval:` line under `metadata:`, where the Agent Skills
spec keeps custom data, and `scripts/lint.sh` reads it there:

| Value | Means | The lint requires |
|---|---|---|
| `eval: none` | no eval designed yet | nothing, and it counts the skill as on probation |
| `eval: planned` | an eval is designed and pre-registered | `evals/plan.md` in the skill folder |
| `eval: kept YYYY-MM-DD` | the eval ran and the text earned its place | `evals/verdict.md` |
| `eval: pruned YYYY-MM-DD` | the eval ran and the text was cut down or removed | `evals/verdict.md` |

The lint fails on a missing or malformed value, and prints one warning that lists every skill
still on probation.

## Where results live

Everything for one skill sits under its own `evals/` folder:

- `plan.md`, committed before the first run. The harness refuses to run while it is missing or
  has uncommitted changes, so the prune rule can't move after the results are in.
- `trigger.jsonl`, the trigger prompts, one JSON object per line.
- `behavior/<case>/prompt.md` and `behavior/<case>/graders/*.md`, the behavior tasks.
- `ablation.patch`, the diff that removes the rule under test.
- `runs.jsonl`, one line per replicate, appended by the harness and committed.
- `verdict.md`, written by a person from `scripts/eval/verdict.sh` output.
- `results/`, the runner's raw output, which is gitignored since it holds full transcripts.

`plan.md` starts with frontmatter the harness reads, so the run can't drift from what was
registered: `subject_model`, `judge_model` (another model than the subject), `replicates`
(at least 3), `max_cost_usd`, and the bars `min_load_rate`, `max_false_load_rate` and `min_delta`.
Its body states the rule under test, the failure it should prevent, and the prune rule in words.

## The trigger eval

Write at least 10 prompts that should load the skill and 10 near misses that shouldn't. A near
miss shares words with the description but needs another skill, such as "review this PR" for a
skill about writing PR bodies. Each line of `trigger.jsonl` looks like
`{"id": "add-property-tests", "prompt": "Add property tests to the parser", "load": true}`.

`scripts/eval/trigger-eval.sh <skill>` checks the file, writes one case per line into a temp copy
of the committed plugin, and prints the run command. The CLI refuses an eval dir inside a plugin's
`skills/`, so both scripts run their cases from `evals/<skill>/<kind>` in such a copy. Each case gives the agent only the Skill and Read
tools and two turns, so it decides whether to load and does no work. A positive case passes when
the Skill tool is called with the skill's name. A negative passes when it isn't. Add `--run` to
spend.

## The behavior eval

Write at least 5 real tasks the rule should change, each with graders that score the outcome:
deterministic graders first (`regex` for the violation the rule targets, `tool_used`,
`file_exists`), then one `llm` rubric. Write `ablation.patch` to delete the rule and nothing else.

`scripts/eval/ablate.sh <skill>` exports the committed plugin twice, applies the patch to one copy,
and runs every behavior case against both, with the plan's replicates and models. Add `--run` to
spend. The CLI's own with-without mode removes the whole plugin, which tests the plugin rather
than the rule, so the harness runs each copy with ablation off instead.

To judge an edit rather than 1 rule, pass `--against <commit>`. The second copy then holds the skill
as it stood at that commit. Both versions use the current cases, without a patch or labels
identifying the versions. Omit `--run` to prepare both copies without spending.

## Fixed metrics

`scripts/eval/score.sh` writes one `runs.jsonl` line per case and replicate, with the same fields
every time, so runs compare across skills and dates:

- `date`, `kind`, `condition`, `commit`, `model`, `case`, `run` and `source` (the raw result file)
- `graders`, each grader's name and its score from 0 to 1, deterministic graders and the judge
  alike, so name the grader that counts the rule's target violation `violation`
- `score`, the mean of the graders
- `cost_usd`, or null when the runner's result has no cost under the keys it reads

Tokens and wall time stay in the raw result file and are not recorded. `verdict.sh` derives the
trigger load rate and false-load rate from the scores and `trigger.jsonl`.

`scripts/eval/verdict.sh <skill> <trigger|behavior>` prints the mean, the lowest and the highest
per condition, and checks them against the plan's bars. Reliability is a rate across replicates,
never one run. A delta smaller than the spread between replicates is no result.

For a rule with its own decision bar, use `scripts/eval/verdict.sh <skill> behavior --case NAME`.
The latest comparison must have each planned replicate exactly once per condition. The batch
verdict still averages cases. Neither command verifies the source of the scores.

## Running it

- `--run` passes `--no-publish`, since the CLI publishes reports to claude.ai by default and skill
  text holds internal detail. It also passes the plan's `max_cost_usd` as a hard ceiling.
- `--run` passes `--trust-plugin`, since a `--json` run cannot stop at the CLI's trust prompt
  and `ablate.sh` runs a fresh export no prompt could have trusted. The harness only runs this
  repo's committed plugin, with scaffold scripts off.
- Run it on a harness approved for the data the skill holds. Each child run reads the provider
  from `~/.claude/settings.json`, which outranks the env it inherits, so the scripts pass the
  caller's provider variables to the children with `--settings`.
- The same `--settings` turns off the installed copy of the plugin, which would otherwise load
  beside the copy under test.
- Set `max_cost_usd` from the run count. On 2026-12-21Z a trigger run on Opus 5.5 cost 0.074 to
  0.110 dollars, so 24 cases at 3 replicates need about 6 dollars.
- The harness reads the runner's JSON by key names it was written against. When the CLI changes
  them, `scripts/eval/score.sh` stops with a message naming the file to read, and records nothing.
