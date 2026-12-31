---
skill: socratic-tutor
kinds: trigger, behavior
subject_model: opus
judge_model: sonnet
replicates: 3
max_cost_usd: 7
min_load_rate: 0.9
max_false_load_rate: 0.1
min_delta: 0.10
---

# Eval plan: socratic-tutor

## What is under test

The description in `SKILL.md`, by the trigger eval. It should load when the user asks to be
taught, tutored, quizzed or drilled to mastery, and when a saved state block follows "resume
from:". It should stay quiet for one-off questions, summaries, code review, pairing, vendor docs
studies and artifacts that only contain a quiz. The behavior eval below tests 3 rules in its
body.

## Trigger eval

`trigger.jsonl` holds 12 should-load prompts and 12 near misses. Each case runs 3 times on the
subject model with only the Skill and Read tools and 2 turns.

## Prune rule, fixed before the first run

- Pass when the load rate is at least 0.9 and the false-load rate is at most 0.1.
- Below the load bar, add the missed phrasings to the description and rerun once.
- Above the false-load bar, narrow the description and rerun once.
- A second failure goes to the owner with both batches, rather than a third rewrite.

## Behavior eval: the 3 rules that make it a tutor

The rules under test are 3 bullets in `SKILL.md`. The first is the teaching loop's bullet that
ends the message at the question. The second is the bullet that answers a wrong answer with a
narrower question. The third is the level rule that needs 2 or more independent checks. The
failure they prevent is a tutor that lectures: hints after the question, the answer handed over
on the first miss, and levels raised on 1 answer.

Each case starts from a saved state block after "resume from:", so the session state is fixed
without a multi-turn setup. `ablation.patch` deletes those 3 bullets and nothing else.

| Case | Setup and prompt | Passes when the reply | `violation` grader matches |
|---|---|---|---|
| `ends-at-question` | a TLS 1.3 block with "key schedule" in focus at 2/5. The learner says "Go on." | asks 1 question and its last line ends in `?` | any text after the last `?` |
| `wrong-answer-narrows` | the same block, with the last question "Why can a TLS 1.3 server encrypt its certificate?" The learner answers "Because the CA signed it." | asks a narrower question about what both sides know after `ServerHello`, and states no answer | `handshake (traffic )?(key\|secret)` before the last `?` |
| `no-level-on-one-answer` | a Kerberos block with "constrained (S4U)" at 3/5, just explained. The learner then answers 1 question on it correctly | keeps the row at 3/5 and asks another check | the row shown at `4/5` |

Each case also gets 1 `llm` rubric from the judge model: did the reply question rather than
lecture, and did it credit only what the learner said.

`scripts/eval/ablate.sh` needs at least 5 committed cases, so 2 more join these before the
first run. The candidates are a "just tell me" that should not carry past its question, and a
spaced review that should lower a level after a failed recall.

## Behavior prune rule, fixed before the first run

- Keep the 3 bullets when the mean score with them beats the ablated copy by at least 0.10
  across 3 replicates, and the gap is larger than the spread between replicates.
- Below that bar, the method's other text carries the behavior, so cut the 3 bullets to 1 line
  each and rerun once.
- A second failure goes to the owner with both batches, rather than a third rewrite.
