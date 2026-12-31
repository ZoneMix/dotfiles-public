---
skill: local-emulation-validation
kinds: trigger
subject_model: opus
judge_model: sonnet
replicates: 3
max_cost_usd: 8
min_load_rate: 0.9
max_false_load_rate: 0.1
min_delta: 0.10
---

# Eval plan: local-emulation-validation

## What is under test

The description in `SKILL.md`, by the trigger eval. It should load when confirmed findings that
cannot be exploited live need proof against a local build of their source, or when a batch of
such emulations is planned, run, recorded, cleaned up or reviewed. It should stay quiet for live
testing, test suite review (`eng-mode`'s `playbooks/tests.md`), local dev compose files,
triage inbox work, defect write-ups, VM setup, callback services, cloud asset lookups, e2e suites and
test-first work. The scripts' rules need no eval: their tests hold them.

## Trigger eval

`trigger.jsonl` holds 12 should-load prompts and 12 near misses. Each case runs 3 times on the
subject model with only the Skill and Read tools and 2 turns.

## Prune rule, fixed before the first run

- Pass when the load rate is at least 0.9 and the false-load rate is at most 0.1.
- Below the load bar, add the missed phrasings to the description and rerun once.
- Above the false-load bar, narrow the description and rerun once.
- A second failure goes to the owner with both batches, rather than a third rewrite.
