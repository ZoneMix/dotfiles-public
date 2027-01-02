# Merging

How a reviewed branch lands, and what the merge refuses. PR size, gates and review rounds are in
[integration.md](integration.md), and enrolment and the ledger in [ledger.md](ledger.md).

## The merge refuses

Land 1 branch with [merge-reviewed.sh](../scripts/merge-reviewed.sh). It merges in a
repository of its own, runs a check given after `--` on copies of the target and of the merge,
then fast-forwards the checked-out branch. It never reads the config's `check`.

```
merge-reviewed.sh [--check-only] [--expect-target <commit>] <repo> <branch> <review-file> [-- <check command...>]
```

`--expect-target` refuses before anything moves unless the target is at that commit.

In every clone it refuses when:

- the review file's first `VERDICT:` line isn't `VERDICT: PASS`
- its `Reviewed-tip:` line doesn't name the branch's current tip
- HEAD is detached, the branch is the one checked out, or the tree has uncommitted changes
- the branch is already merged
- the deny file `git-identity-guard` reads lists the merge commit's author or committer, or is
  missing or empty
- the check given fails on the target before the merge, since a broken base proves nothing
- the merge conflicts, or needs a merge driver git lacks (a committed `merge=union` lands)
- the check fails on the merge, or the target does not fast-forward to exactly the merge commit

The copies hold no untracked files, branch names or reflogs, so the check reads `EM_GATE_TIP`, the
reviewed tip or a queue's combined commit, and `EM_GATE_BASE`, the target before the merge, which the gate sets itself. The gate
runs no filter, so a path whose attributes name one is refused unless the clone's owner lists its
filter and prefix in `eng-mode-filters.json` in the clone's common git folder, as
[launches.md](launches.md) says. No filter runs on a listed file, so it stays as its filter left it
in the repository, while line-ending, `ident` and encoding attributes apply to it as to every other
path. Each copy prints 1 line counting the listed files it holds.

Each merge logs a dated line, with its undo command, to `merge-reviewed.log` in the git folder.
[test-merge-reviewed.sh](../scripts/test-merge-reviewed.sh) proves these refusals.

## Several branches at once

In an enrolled clone, [land-queue.sh](../scripts/land-queue.sh) lands several reviewed branches, and
its header is the full contract. It holds a lock, so only 1 run writes to the target at a time.

```
land-queue.sh <repo> [--wait SECONDS] <branch> <review-file> [<branch> <review-file>...] -- <check command...>
```

- It tests up to 3 branches together and checks every intermediate tree before moving the target.
  A failing intermediate tree stops the batch. Each branch lands through `merge-reviewed.sh`, so every
  refusal on this page still holds. A branch whose merge would change a `core_paths` path
  goes alone, and branches that cite the same ruling go in separate batches.
- A branch that another one in the batch already contains counts as landed with it.
- When a batch fails, it finds the first branch whose addition fails, lands the ones before it,
  bounces that one with its log and queues the rest again.
- It stops without landing the batch in hand when the target's own check is red, the target or a
  branch moved, or a check gave no answer. When someone commits to the target between 2 landings, the
  earlier ones stay landed and the rest are left.
- Exit 0 means all landed, 2 that at least 1 was bounced, 1 that the run was refused or stopped.

## What an enrolled clone adds

In an enrolled clone `merge-reviewed.sh` also refuses when:

- the config's target is not the checked-out branch
- the review file has no one-word `Ticket: <id>` and `Round: <n>` lines naming the ticket's
  newest opened round
- the ledger has no review of that round at the branch tip, or any review line of it is not `PASS`
- the newest report at the tip did not pass
- the branch adds more than `size_cap` lines

Each merge there appends a `merged` status line for the agent that launched the branch.
[test-merge-reviewed-enrolled.sh](../scripts/test-merge-reviewed-enrolled.sh) proves these.

**Rulings.** Only the owner waives the last 3. Ask through their decision channel, and once
they approve, add `Ruling: <size|rounds|report> <decision-id>` to the review file. It holds only
when the owner's decision channel shows that decision's newest entry approved, and it waives that one
rule for one branch, so a decision already spent on another branch is refused. The check reads
only that the decision is approved, not who answered it, so before you add a `Ruling:` line, read
the decision's events and confirm the owner answered. The merge records it as a `ruling`
line. Nothing waives the verdict, the tip or the tree. In a clone that is not enrolled, a
recorded ruling from the owner can stand in for a passing review. Keep the first `VERDICT:` line
as `VERDICT: PASS`, and quote the owner's ruling, with its UTC time, on the next line, rather than
bypassing the script.

**Branches in flight at enrolment.** A branch that `enroll.sh --grandfather-open` listed skips
the ticket, size, round and report checks while it still contains its tip from enrolment and that
tip has not landed on the target. A rebase, or the tip landing, ends the exemption, and the
script says so.

**Landing without a merge.** A project that lands by fast-forward, or with its own landing
script, runs `merge-reviewed.sh --check-only <repo> <branch> <review-file>` first. It runs every
refusal that needs no merge, exits 0 or 1, and changes nothing. In an enrolled clone it checks
the records against the config's target, which need not be checked out, skips the tree and
identity checks, and takes no check command, which belongs in the landing script. After the
landing, `wip-gate.sh landed --repo R --agent A` records the launch as `merged`. It refuses
unless the branch tip is past the launch's base and in the target, and the newest report at that
tip passed.

## Landing a branch that conflicts

The merge refuses a reviewed branch that conflicts with the target. Cut a land branch from its
reviewed tip T, merge the target into it, resolve by hand, and review the result at the land
branch's tip L. Record that review in the ledger, then land:

```
review-round.sh land --repo <repo> --ticket <ticket> --tip <L> --reviewer <name> --high <n> --medium <n> --low <n> --verdict PASS|FAIL
merge-reviewed.sh <repo> <land branch> <land record> -- <check command...>
```

The ticket is the reviewed branch's launch ticket, and `land` refuses unless that ticket's newest
round passed at a tip L holds. It opens no round and counts toward no stop. The land record is a
review file whose first verdict line is `VERDICT: PASS`, whose `Reviewed-tip:` is L, and which
holds exactly 1 `Lands:` line, `Lands: <reviewed branch> <T>`. The newest `land-review` line for
L, under any ticket, decides: it must be a PASS under the ticket with 0 high and 0 medium, so a
failed land review blocks the land until a later one passes.

The round and report checks run for the reviewed branch at T, with its launch's ticket, so the
land record's `Ticket:` and `Round:` lines are not looked up. T's lines are checked against the
size cap as a plain branch's are, and the land branch's own, the lines of L in neither T nor the
target, must fit in what T leaves of the cap. `Ruling: size <decision-id>`, T's own approved
ruling carried to the land record, waives only T's lines, and `Ruling: land-size <decision-id>`
waives only the land's own. Each is tried only when its part is over, and 1 decision can't be on
both.

The reviewed branch must still be at T, T must not be in the target yet, and its launch must have
no `merged` line, so a reviewed tip lands once. The target must have moved since T, and the land
branch must hold at least 1 merge of it, every other commit only it holds being ordinary. A land
of an unmoved target needs an ordinary round and report instead. To land the reviewed branch
itself, drop the `Lands:` line. A grandfathered T skips its own checks and its lines count 0, but
its land's own lines count against the cap, and its land review is the one recorded under the
land record's `Ticket:` line. When the target holds a commit L lacks, merge the target in again
and review the new tip. The check runs on L, the target fast-forwards to L with no merge commit, and
the reviewed branch's launch is recorded as `merged`. This needs an enrolled clone.
