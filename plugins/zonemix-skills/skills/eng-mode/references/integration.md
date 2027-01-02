# Integration

How parallel work lands: small changes, the gate each role runs, interfaces that hold still, a
merge that refuses, a review loop that stops, and hermetic test runs. Enrolment and the ledger
are in [ledger.md](ledger.md), and launches, reports and heavy work in [launches.md](launches.md).
The scripts named here live in this skill's [scripts/](../scripts/) folder.

## Size and gates

- **PR size.** At most 400 added lines of production code per PR, in every clone. Deleted lines,
  tests, generated files, lockfiles and codemod output don't count, but the codemod script does.
  Split anything larger before review. Count it with this command, adding the repo's own test and
  generated paths to the excludes:

  ```
  git -C <repo> diff --numstat -M <base>...HEAD -- . ':!*.lock' ':!**/generated/**' |
    awk '$1 ~ /^[0-9]+$/ { n += $1 } END { print n + 0 }'
  ```

  In an enrolled clone the merge counts the same way from the merge base with the target, and
  refuses a branch over `size_cap`. A change over the limit stops and reports what is over, and
  never joins or folds lines to fit.
- **Builders** run the fast tier on their worktree, plus the tests that own the code they changed.
- **Reviewers** run what they need in a writable scratch copy, never in the builder's worktree.
- **The coordinator** runs the full gate after every merge, since a clean merge skips the hooks,
  and the nightly heavy suites.
- Heavy suites run on remote Linux hosts, sharded, when the project has them. A sharded suite on
  four hosts once took 13.5 minutes against 2 hours on a loaded laptop, and found Linux-only
  regressions.

## Evidence per build

- Run separate suites with `work-guard.sh --each -- CMD1 ::: CMD2`. Check each final exit,
  required step and skip against a trusted plan for the requested tier. A passing summary is
  not a substitute for a process exit.
- Save private JSONL for setup, call and teardown on every build. Feed comparable runs on
  stdin to [slow-tests.py](../scripts/slow-tests.py). For comparisons use `--expect PLAN`
  with the attempts and case IDs fixed from the intended collection before timing. Without
  a plan the output ranks phases, including passes from runs that later failed.
- For parallel comparisons also pin the workers per attempt. Supply `--worker-results FILE`
  with calls executed, runner status and final exit per worker. The script header gives the
  format. Retain idle workers in the record. Even with exit 0 they invalidate the comparison.
  Verify the source, freshness and parent exit separately.
- Investigate the slowest recurring phases with [speed](../playbooks/speed.md). Compare shard
  counts on matched inputs before buying capacity. Add checks for recurring causes. Use the
  [retirement rules](../playbooks/tests.md) before removing cases.
- Replay selection alongside full checks on the same trees. Before replacing a selector with
  discovery, exclude a required test but leave a passing sibling. Require rejection for the
  missing test, then a pass on the valid build with identical flags. Keep that validation even
  if shared tests now run once. Use [planted-bugs.sh](../scripts/planted-bugs.sh) for patches.
- Before deferring a check, witness a scheduled pass. After waiting and again at landing,
  verify the head, base and ordered predecessors. A changed or failing prefix invalidates
  the results that depend on it.

## Frozen interfaces

Before fan-out, list every module two or more tickets touch. Freeze each one's signature: one
owner, a contract test that pins it, and a line in each brief that names it. A change to a frozen
interface goes through the coordinator, lands first, and is announced with its commit ID before
other branches rebase on it. Gate every commit on the type checker and the contract tests.

Merge each branch the day it passes, and rebase the rest onto it. Branches held for
one late integration pile up hand-resolved conflicts, and tests that call a function without its new
argument.

When several branches must take the same moving base, land first the one that touches the most
shared code. Before merging a branch that removes or renames an API, search the other unmerged
branches for callers. When a teammate's uncommitted files block merges, stack the blocked
branches on one integration branch while you wait.

## The merge refuses

Every branch lands through `merge-reviewed.sh`. What it refuses, the owner's rulings, branches in
flight at enrolment, landing without a merge, and land branches for a branch that conflicts are
in [merging.md](merging.md).

## Review rounds stop

Record each ticket's boundary, then open every review round and record its result, with
[review-round.sh](../scripts/review-round.sh), so a review loop stops at the clone's `max_rounds`,
1 fixed fix list and 1 verification pass. A new enrolment gets 2 rounds, and a clone enrolled before
that setting keeps 3. Without a cap a loop runs on, because each fix adds
mechanism the next round fails. The script's header lists each subcommand with its options,
`land` included, and is the full contract.

Every subcommand also takes `--agent NAME` (`coordinator` by default) and appends one line to
the ledger. `open` prints `round=N mode=review`, or `mode=verification` for the round after a fix
list. Copy the ticket and round into the review file's `Ticket:` and `Round:` lines. A round
reviewed by 2 reviewers gets 2 `record` calls, each under its own `--reviewer`, on the newest
round. The round's highs are the largest among its lines.

Where the config sets `require_repro`, as a new enrolment does, `record` and `land` refuse a review
with highs until `--repro FILE` names a file with a separate `$ <command>` line and its output or
exit status for each high. Keep sensitive data out of the record.

A finding's class names the premise that failed. It is an ID from the `- <id>: <text>` lines
under `## Checklist` in the ticket's newest boundary file, or `other:<text>`. The boundary file
holds the change's coverage boundary and the fixed threat checklist reviewers check each round.
Write it from [templates/boundary.md](../templates/boundary.md). `boundary` also refuses a file
unless it has both a `Callers that keep the answer:` line and a `Choices made after the
critique:` line, each with a value, where `none` counts and a blank or the template's
`<...>` placeholder does not.

`open` refuses:

- while the previous round has no recorded result
- from round 1, while the ticket's newest recorded boundary file does not exist
- after `max_rounds` rounds, until `fix-list` records the fixed fix list, whose verification pass is
  the next round
- once that verification round has opened. New findings become follow-ups, and landing needs
  that round's PASS or a `rounds` ruling.
- while a checklist class found in 2 rounds has no `check`, `redesign` or `fix-list` line after
  its latest round. Move the class to a check, or write a smaller redesign brief. A fix list
  answers every class recorded for the rounds opened before it, whichever reviewer's line names
  the class and whenever that line is recorded, so its verification round opens with no other
  line.
- when the last 2 rounds' highs did not shrink and there is no fix list. Highs that stay at 0
  don't stop a round, but growth from 0 does.

A repeated `other:` class only warns, so give a premise that recurs a checklist ID. `fix-list` is
refused unless the `max_rounds` stop or the highs stop applies. An extra round needs the owner's
approved decision. Pass its ID as `--ruling <decision-id>` to open one round past the last four
stops, and each decision opens one round only. Nothing passes the first two.
[test-review-round.sh](../scripts/test-review-round.sh) proves each stop, and
[test-review-round-legacy.sh](../scripts/test-review-round-legacy.sh) proves that a ticket whose
round 1 opened with no boundary, before `open` needed one, still records, lands and merges.
[test-review-round-boundary.sh](../scripts/test-review-round-boundary.sh) proves that `boundary`
refuses a path that holds a newline, and that `open` refuses round 1 once its recorded file is
removed or replaced by a folder.

In a clone that is not enrolled `review-round.sh` refuses, so apply the same stops by hand. Run
2 rounds, then 1 fixed fix list and 1 verification pass. Stop at a fix list when two
rounds' highs don't shrink, and take a class found in 2 rounds out of review, into a check, a
redesign or the fix list. Give every build brief a fixed threat checklist, so reviewers check the same things
each round, and name each finding's class from it.

In every clone, when each round's highs come from a wider threat model, write the change's
coverage boundary into its ticket, and ask the owner to approve landing once a round finds no
high inside it. In an enrolled clone, the approved decision goes in the review file as a
`Ruling: rounds <decision-id>` line.

If the project tracks review density, record it on the triage commit as `Review-of: <ticket>`,
`Review-confirmed: <n>` and `Review-severe: <n>` trailers.

## Hermetic test runs

- **No network.** Run tests where the network is off: `docker run --network none`, or the
  sandbox's network deny. Stubbing `ssh`, `curl`, `gh` and similar on `PATH` and clearing
  credentials from the environment is a tripwire on top, not the boundary.
- **No probes out.** No test or agent sends any packet to a non-loopback address to prove a
  block, a guard or a sandbox, ever. The host's own LAN address and a container's address are not
  loopback. Proof comes only from a UDP `connect()` with no send, or from reading the rule.
  Nothing goes to a loopback port the agent does not hold, and there are no name lookups.
- **Deadlines.** Set per-test timeouts and bound the whole local process group. For remote
  work, bound admission separately. Let the driver enforce its deadline and finish cleanup.
  If the caller stops, confirm the remote job ended before retrying.
- **Tests own their daemons.** A test that starts a server stops it, including on failure, and
  the runner fails a test that leaves a child behind.
- **No live state.** Clear environment variables that point at a live checkout, deployment or
  account before the run.
- **Shard** by file across hosts or processes, with a fixed seed per shard, so a failure replays.

## The corpus of known real findings

Any pipeline that judges (a scanner, classifier, rater, filter or dedup step) keeps a corpus of
known real positives, each with its input and the judgment it must get. Every change runs the
pipeline over the corpus, and any dropped case fails the gate. Add each newly confirmed real
finding to the corpus. An integration that drops known findings is caught this way
and held from deploying. Before pinning a new model in a judging step, replay its past refusals.

## Prove that scheduled jobs ran

Record the latest scheduled attempt separately from manual runs. Check its trigger, scheduled
window, pinned revision, required steps, final exit and cleanup against retained logs. A fresh
success timestamp can hide a later failure. A manual probe does not prove the schedule ran.

Fail the caller if recording fails. When a required run fails, skips required work, is missing
or expires, restore the deferred checks or block the change. Use the project freshness limit,
otherwise twice the interval.
