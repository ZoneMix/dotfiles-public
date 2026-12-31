---
skill: collect-prompts
kinds: trigger
subject_model: opus
judge_model: sonnet
replicates: 3
max_cost_usd: 8
min_load_rate: 0.9
max_false_load_rate: 0.1
min_delta: 0.10
---

# Eval plan: collect-prompts

## What is under test

The description in `SKILL.md`, by the trigger eval. It should load when the user asks to mine,
collect, harvest or export the prompts they typed in a session into their prompts note, or
to refresh a section of it. It should stay quiet for recalling what a session did (`eng-mode`), journaling and todos, saving or handing off a session, improving a
prompt, chat exports and replies, and adopting another agent's project. The script's own rules
need no eval: its tests hold them.

## Trigger eval

`trigger.jsonl` holds 12 should-load prompts and 12 near misses. Each case runs 3 times on the
subject model with only the Skill and Read tools and 2 turns.

## Prune rule, fixed before the first run

- Pass when the load rate is at least 0.9 and the false-load rate is at most 0.1.
- Below the load bar, add the missed phrasings to the description and rerun once.
- Above the false-load bar, narrow the description and rerun once.
- A second failure goes to the owner with both batches, rather than a third rewrite.
