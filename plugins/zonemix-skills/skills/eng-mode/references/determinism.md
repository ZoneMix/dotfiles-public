# Determinism

Push agent judgment into determinism. A rule a tool decides gives the same answer every run, costs
no context, holds for every harness and person, and keeps the codebase governing itself. Only the
sliver no tool can decide stays as text, and that text has to prove with an eval that it helps.

Source: Lauren Tan's (@poteto) list of techniques that push judgment into determinism. Rungs 1 to
7 are her seven layers. Rung 8 and the tools and lessons are from the projects that applied them.

## The ladder

Rung 1 is the strongest. When a rule needs enforcing or a change needs verifying, pick the first
rung that can carry it, and say why nothing stronger fits. A lower rung may add a second owner
when two layers can fail independently, never replace one higher up.

| Rung | What it holds | Where to start |
|---|---|---|
| 1. Codebase shape | Illegal states unrepresentable, typed primitives, deep modules, one way to do each thing, codemods | [design](../playbooks/design.md), [clean-up](../playbooks/clean-up.md) |
| 2. Static analysis | Types, custom lints, formatters, import boundaries, dead code, suppression counts | [toolchains.md](toolchains.md), [agent-text](../playbooks/agent-text.md) |
| 3. Testing | Integration and e2e first, golden, property, fuzz, model-based, differential, contract, mutation | [tests](../playbooks/tests.md) |
| 4. Formal methods | Interleavings and protocols (TLA+, P), relations (Alloy), finite policy (SMT), bounded proofs (Kani) | the formal-methods rule in [technique-selection.md](technique-selection.md) |
| 5. Runtime | Production assertions, invariant monitors, deterministic simulation, record and replay, tracing, flags | the runtime section of [technique-selection.md](technique-selection.md) |
| 6. Feedback loop | CI gates, hermetic builds, sandboxes, fast tiers, path maps | [new-repo](../playbooks/new-repo.md) |
| 7. Agent judgment | Rules, skills and prompts, only for what no rung above decides, each with an eval | [skills](../playbooks/skills.md) |
| 8. Review | A person or a reviewer agent reading the diff, for what no rung above can see | [review](../playbooks/review.md) |

Which technique fits which failure is in [technique-selection.md](technique-selection.md). The
default tool per rung and language is in [toolchains.md](toolchains.md). A repo with none of this
starts with [bootstrap.md](bootstrap.md). Rung 7's evals are in [evals.md](evals.md). Use the
repo's own tools where it has them.

Review is the weakest rung because it reads each change once and forgets. When a review round
finds an instance of a class an earlier round already found, that class leaves review: it goes to
a check or a structural fix before the next round starts. In an enrolled clone
`review-round.sh open` refuses the next round until it does ([integration.md](integration.md)).
Across tickets, `review-tally.sh --repo R` lists each class found in 2 or more tickets as
`held`, `redesigned`, `unchecked`, or `recurs:<n>` when other tickets found it after its first
check line, or after its first redesign line when it has no check line, which means that check or
redesign does not guard the repo. Run it before writing a boundary, reuse its names on the
checklist, and take each `unchecked` or `recurs` class that names a premise, not a bucket such as
`lows`, to the trigger below.

## The trigger: when a mistake becomes a check

A mistake is recurring the second time the same correction is made, counted across sessions,
reviews, agents and repos, or the first time it causes harm. Harm means lost or exposed data, a
broken shared machine or branch, a wrong message sent outward, or an hour of someone's time. A
lesson entry, a review finding or a slips line counts as the first correction.

At the trigger, in the same change:

1. **Find what was copied.** Trace the corrected change to the example it came from, as below,
   and fix that example first.
2. **Walk the ladder from the top.** Try rung 1, then 2, and so on. Take the first rung that can
   carry the rule, and write one line per stronger rung on why it can't, in the commit body.
3. **Write the check** with a message that names the cause and the alternative.
4. **Fix every existing violation**, or add a ratchet when there are too many for one change.
5. **Prove it twice:** it fails on a planted violation and passes on the clean tree. For a whole
   gate, run [planted-bugs.sh](../scripts/planted-bugs.sh). Beside each `bug.patch` put 1 literal
   diagnostic in `bug.patch.expect`. A timeout or unrelated failure does not prove detection.
6. **Delete the prose** the check replaces, down to `Enforced by <check>` where an agent needs to
   know it exists, and add a row to the rule-to-enforcer table.

Writing the correction into a skill or an instruction file instead is rung 7. It is allowed only
when steps 2's lines show no rung above can carry it, and it starts on probation (see
[evals.md](evals.md)).

## Tracing a mistake to the example it copied

The codebase is the agent's memory. A wrong pattern an agent produced is usually copied from one
that already exists, so fixing only the new copy leaves the source to be copied again.

1. Name the pattern in a form a search can find, such as a call, an import or a comment.
2. Find every copy: `git -C <repo> grep -n '<pattern>'`, or `ast-grep run --pattern '<pattern>'`
   for code shape.
3. Find the oldest: `git -C <repo> log -S'<pattern>' --reverse --format='%h %ad %s' --date=short`,
   and take the first line.
4. Search agent-facing text too: instruction files, skills, briefs, templates and test fixtures.
   An example in a skill is copied as readily as one in code.
5. Fix the oldest copy and the text examples first, then the rest, then add the check.

## Carrying a rule

- Write the check's message to name the cause and the right alternative, since it shows up
  exactly when the rule is broken. Fix the existing violations in the same change, because each
  one left behind is an example the next agent copies.
- Prove each new check twice and record both runs, with the check's run time, in the commit.
- When the tree already breaks a rule in many places, add a ratchet that fails only on new
  violations: strict checking on the modules a diff touches, or a committed baseline that may
  shrink and never grow. Each cleanup lowers the baseline.
- Delete the prose a check replaces, leaving at most `Enforced by <check>`.

## Suppression comments are banned

Agents copy suppressions as readily as code, so one `eslint-disable` around an `any` becomes ten.
No change adds a suppression comment (the list per language is in [toolchains.md](toolchains.md)).

- A false positive is a bug in the rule. Narrow the rule's pattern, or exclude generated and
  vendored paths in the tool's config, never inline.
- The lint entry point counts suppressions per language against a committed baseline that may
  only shrink. A higher count fails with a message that says to fix the code or the rule.
- An exception the owner approves carries a reason, a ticket ID and an end condition in the same
  comment, and the count's baseline names it.

## The rule-to-enforcer table

The repo's instruction file, or a rules file it points to, keeps one row per rule that matters:
the rule, the ruling it comes from (who decided it, and where that is recorded), its enforcer, the
command that runs it, and what the enforcer cannot see.

- A row with no ruling is an agent's invention until the owner confirms it. Flag it for
  the owner before building on it.
- Each row's text says what the check does today, and no more.
- Tie each row to the files it covers by their git blob IDs, and fail the gate when a covered
  file changes until someone rereads the change against the rule and confirms the tie again.
  Blob IDs survive the re-signing that rewrites commit IDs.
- A registry that lists owners doesn't prove they own. Sample mutants of each safety invariant's
  code through the gate's checks, and treat a survivor as an owner that doesn't.

This skill's own rows follow. They come from rules that failed as text in practice, so
scripts force them now. The scripts and the tests that prove each refusal are in
[scripts/](../scripts/). Run tests from the skill folder with `bash`, `node` or `python3 -IB`.

| Rule | Enforcer | Proved by | What it can't see |
|---|---|---|---|
| A clone's config stays untracked, and its ledger outside every worktree | `enroll.sh` | `test-eng-mode-lib.sh` | a clone no one enrolled |
| A ledger and a launch's brief resolve outside `/tmp`, `/private/tmp` and `TMPDIR`, which a reboot empties | `enroll.sh`, `wip-gate.sh launch` | `test-eng-mode-lib.sh`, `test-wip-gate.sh` | other folders a reboot empties, and a file moved there after the check |
| Ledger lines are appended under a lock and stamped | `lib/eng-mode-lib.sh` | `test-eng-mode-lib.sh` | lines written by hand |
| A ruling holds only when approved | `lib/decisions.sh` | `test-decisions.sh` | who answered the decision |
| No more builders building than `max_builders`, and no more open builder launches than `max_open` | `wip-gate.sh launch` | `test-wip-gate.sh` | agents started without it |
| Two open launches never claim the same paths | `wip-gate.sh launch` | `test-wip-gate.sh` | edits outside the claimed paths |
| A failed or signalled launch undoes its folder, branch and worktree, records no line, and names what it could not remove with the command that removes it | `wip-gate.sh launch` | `test-wip-gate-faults.sh` | |
| A report counts only when the tool reran the done-check on a clean copy, and a commit already in the target with no passing report is refused | `wip-gate.sh report` | `test-wip-gate.sh`, `test-wip-gate-faults.sh` | environment that points at another tree, such as `VIRTUAL_ENV` or `PYTHONPATH`, a check runner that marks the check started without running it, and a process of the same user that rewrites `check-runners.json` or the ledger |
| A builder hears its branch is red before it stops, and the merge gate still decides | `on-stop.sh` | `test-on-stop.sh` | subagent builders, a clone with no `check`, a hook nobody registered |
| Open branches are listed for triage, not left to pile up | `branch-triage.sh` | `test-branch-triage.sh` | remote branches |
| Review stops at the clone's `max_rounds`, 2 for a new enrolment, then 1 fix list and 1 verification pass, and goes further only on an approved ruling | `review-round.sh open` | `test-review-round.sh`, `test-review-round-cap.sh` | rounds opened without it, and who approved the ruling's decision, since it reads only that the decision is approved |
| A high comes with the command that showed it and what it printed, where the config sets `require_repro` | `review-round.sh record` and `land` | `test-review-round-cap.sh` | whether the command was really run |
| A boundary file names the callers that keep a changed answer and the choices made after the critique, or says none | `review-round.sh boundary` | `test-review-round.sh` | whether the lines are true, so a `none` that hides a caller passes |
| A class found in 2 rounds leaves review for a check, a redesign or a fix list | `review-round.sh open` | `test-review-round.sh` | classes a reviewer names differently |
| A class found in 2 tickets is named, with whether a check or redesign line held it | `review-tally.sh` | `test-review-tally.sh` | classes named differently, and whether the check line's commit guards the whole repo |
| A merge needs a PASS of the exact tip, a clean tree, an allowed identity, and a green check when one follows `--` | `merge-reviewed.sh` | `test-merge-reviewed.sh` | a raw `git merge`, and the config's `check`, which it never runs |
| An enrolled merge needs the round's PASS, a passing report at the tip and a size under the cap, unless a ruling waives one | `merge-reviewed.sh` | `test-merge-reviewed-enrolled.sh` | a raw `git merge`, deletions, since it counts added lines only, and the config's `grandfathered` list, which a builder can rewrite, since the config sits in the git folder it commits through, and who approved a waiving decision, since it reads only that the decision is approved |
| Several branches land as the exact tree that was tested, a core path alone, and a red batch bounces the branch at fault | `land-queue.sh` | `test-land-queue.sh`, `test-land-queue-landing.sh` | a raw `git merge` |
| A gate never rests on a remembered pass | `cached-check.sh` | `test-cached-check.sh` | inputs nobody declared |
| A check catches the bugs you plant in it | `planted-bugs.sh` | `test-planted-bugs.sh` | why the check failed |
| Each command ran enough tests | `work-guard.sh --each` | `test-work-guard.sh` | Empty suites inside 1 command |
| Planned attempts ran the expected cases and phases | `slow-tests.py --expect PLAN` | `test_slow_tests.py` | Incorrect plans, overlapping waits and test semantics |
| Workers covered the calls once with both exits 0 | Add `--worker-results FILE` | `test_slow_tests.py` | Report origin, worker identity, parent exit and cost |
| Removed cases have reviewed evidence | `test-retirement.py` | `test_retirement_guard.py` | Reviewer identity, collection completeness and contract equivalence |
| A speed claim exceeds the noise | `abba-bench.mjs` | `test-abba-bench.mjs` | Work done, queue time and child instructions on macOS |
| Each invocation matched expected test IDs and outcomes | `abba-bench.mjs --cases FILE` | `test-abba-cases.mjs` | Stale or untrusted reports, changed test bodies and worker cost |
| Only 1 agent can reserve a given area | `board.sh` | `test-board.sh` | edits outside the board |
| Heavy commands queue first come, first served for machine-wide slots instead of stacking | `heavy-slot.sh run` | `test-heavy-slot.sh` | heavy commands run without it, a descendant that leaves the command's process group, which stops counting once the command exits, and, after the wrapper is killed, one that also closes its inherited files |
| An agent's Bash call never runs a raw `git merge` onto an enrolled clone's target branch | `eng-mode-guard`, warning only until its mode file says `mode enforce` | `system/tests/eng-mode-guard/run.sh` | `git pull`, `cherry-pick` and `rebase`, other harnesses, a merge aimed by `--git-dir` or `GIT_DIR`, and one built at run time or run by a script |
| A worktree in an enrolled clone comes from `wip-gate.sh launch`, never a raw `git worktree add` | `eng-mode-guard`, warning only until its mode file says `mode enforce` | `system/tests/eng-mode-guard/run.sh` | other harnesses, and a worktree a script adds |
| A heavy command on the owner's heavy list runs through `heavy-slot.sh` in an enrolled clone | `eng-mode-guard`, warning only until its mode file says `mode enforce` | `system/tests/eng-mode-guard/run.sh` | commands missing from the list, unenrolled clones, and other harnesses |

## Budgets

| What | Budget | When it is over |
|---|---|---|
| Static tier (format, types, lints) | 60 s | split by path map, or move the slow step to the fast tier |
| One test file | about 5 s | find the sleep, the real network call or the oversized fixture |
| Fast gate | 15 min | move the slowest suite to nightly behind its path map entry |
| Fuzz target | 60 s in the gate, 30 min nightly | shrink the target, keep the corpus |
| Model check | 30 min nightly with small constants | lower the constants, or split the model |
| Mutation | diff lines only, nightly, memory and time capped | lower the cap, never move it into the fast gate |
| Flakes | a test that fails then passes on the same tree twice in 30 days | quarantine it with a ticket and an owner, fix or delete it within 14 days |

## The fast tiered loop comes before more checks

Each check added to a slow, flaky gate makes every change slower and teaches agents to rerun
failures instead of reading them. Build the loop first:

1. Check old and new paths against both maps. Include runtime readers of generated files,
   fixtures and docs on the actual platforms and flags. Stop for a missing required reader.
   Unknown paths or unreadable maps require full checks with all validations or a stop.
2. A fast gate under 15 minutes for every change, and the full gate for safety paths.
3. Reuse only permitted results with matching inputs, base, tools, settings, platform and
   freshness. Recheck history and required status separately. Always rerun the landing gate.
4. Heavy suites (mutation, long model checks, full e2e) run nightly, or when a diff touches
   their paths.
5. A narrower replay helps diagnosis. Keep the failure until the required check passes under
   its acceptance rules. Changing both concurrency and load isolates neither.

Test at the highest seam that runs inside the fast gate's budget, and push slower seams to the
nightly tier through the path map. Hermetic runs, sharding and the corpus gate are in
[integration.md](integration.md).

## Habits that keep the ladder honest

- Every fixed bug becomes a property or fuzz case where an invariant exists, with its shrunk
  failing input committed. A plain regression test covers a bug with no invariant.
- Before adding tests to a large suite, run a [test campaign](tests/campaign.md) to delete duplicate owners.
- Pair each formal model with a Broken variant that the checker must reject, and tie the model to
  its code with the blob-ID check above.
- Prefer closed vocabularies, golden fixtures and an invariant registry early. Status words come
  from a closed set with a reason, such as `ready` apart from `admitting`.
- A command-text hook is a tripwire, not a boundary. The OS sandbox or firewall is the boundary
  (a crafted call gets past most command-text hooks).
