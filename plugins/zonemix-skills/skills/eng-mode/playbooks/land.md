# Land

For commits, PRs, merging, releases and watching a PR to the end. How far you may go is the user's
current grant ([worker.md](../worker.md)).

## Before it leaves

1. Rebase unpushed work into small commits that each pass, in an order that proves the change.
   Never rewrite pushed history.
2. Read the whole diff once as a stranger. Cut debug lines, dead code, comments that say what a
   name could, and anything the task didn't ask for.
3. Run the gate on a clean copy. Check that it did work: a suite that ran 0 tests has not
   passed, and [scripts/work-guard.sh](../scripts/work-guard.sh) fails one.
4. Search the diff for secrets, personal paths and private names.

## The PR

- Title in the repo's commit convention, 1 line, saying what changes.
- Body in the user's own shape. With none: **Why**, **What changed**, **Notes for review** (omit if
  none) and **Tested**, readable in 1 minute.
- Show the change in the smallest form that makes it clear: a before and after, a short diff, a
  call tree, a screenshot. Evidence is output, not a claim.
- Say how to undo it, and whether that is easy. A migration or a deletion is a one-way door.
- Long logs go in a file or a comment, linked from the body.

## Watching a PR

Fix failing checks and conflicts, and answer each comment on its merits. Diagnose before a rerun.
Stop at ready to merge, unless the user's grant covers merging.

## Merging

- 1 writer lands to the target branch. Review and report must name the exact commit being landed,
  so a new commit needs a new pass ([references/merging.md](../references/merging.md)).
- For 1 branch use [scripts/merge-reviewed.sh](../scripts/merge-reviewed.sh). For several in an
  enrolled clone, use [scripts/land-queue.sh](../scripts/land-queue.sh), which tests batches of up to 3 as the exact
  tree that will land, and on a red run finds the branch at fault, bounces it and lands the rest.
  In any other clone, land them 1 at a time.
- A change to a core path lands alone.
- Never land on a target whose own check is red. Fix that first.
- After it lands, read the result back from the target, then clean up the branch and worktree.

**Reply:** what landed, where, at which commit, how it was checked, and how to undo it.
