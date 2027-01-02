# Launches, reports and the stop check

In a clone the owner enrolled with `enroll.sh` ([ledger.md](ledger.md)), the coordinator
launches agents and takes their reports through `wip-gate.sh`, and `on-stop.sh` can check a
builder's worktree as it stops. On the shared machine, every heavy command in any clone goes
through `heavy-slot.sh` ([heavy-slot.md](heavy-slot.md)). The scripts live in this skill's
[scripts/](../scripts/) folder. Briefs, reviewers and taking work back are in
[coordinating.md](coordinating.md).

## Launches and reports go through wip-gate.sh

Launch every builder and reviewer with [wip-gate.sh](../scripts/wip-gate.sh), and take every
report from it. Its header lists each subcommand with its options and is the full contract.

Every launch refuses without the first and last of these, and a builder launch also without the
second:

- `--brief`, the saved launch prompt, a file that exists and is not empty, and that, links
  resolved, lies outside `/tmp`, `/private/tmp` and `TMPDIR`
- `--claims`, the repo-relative paths a builder owns, such as `'src/auth,tests/auth'`. A claim
  that overlaps one an open launch holds is refused. Paths compare case-insensitively, one
  overlaps another when its parts begin the other's, and `.` is the whole repo.
- `--done-check`, the command that proves the work, as a JSON array whose first word is a
  command, such as `'["scripts/check.sh"]'`

The role is `builder` or `reviewer`, and only builders need claims or count toward the caps. The
launch makes the branch from `--base` or the target, and a worktree beside the main one named
`<repo folder>-wt-<branch with / as ->`, and prints its path. Brief the agent to work only
there. It also refuses an agent that already has an open launch, and a branch or worktree path
that already exists. For an existing branch it says whether an open launch owns it. When none
does, the branch is left over or made by hand, so pick another name, or delete it with
`git -C <repo> branch -D <branch>` after checking it holds no work. Only launches from the
clone's main worktree count.

A launch is all or nothing. When a step fails or a signal stops it, it undoes the folder, branch
and worktree it made and records nothing. Anything the undo could not remove is named in its
message, with the command that removes it.

2 caps limit builders, and a launch past either is refused. Raising a cap is a re-enrolment,
so it is the owner's to do, even though the refusal names `enroll.sh --force`:

1. `max_builders` (3 by default) counts the builders still building, meaning each open builder
   launch whose newest report did not pass at its branch's current tip. A place frees when one
   passes `wip-gate.sh report`, or is merged or abandoned.
2. `max_open` (10 by default) counts open builder launches. A place frees when one is merged by
   `merge-reviewed.sh` or `wip-gate.sh landed`, or abandoned with `wip-gate.sh status`.

A launch given `--pid` turns stale once that process is gone and its worktree is clean or gone.
The cap refusal names it, with the `wip-gate.sh status ... --status abandoned` command that frees
its place. Run that only when its work is over.

`wip-gate.sh report` is the only report that counts, and a builder's own claim of green is never
recorded. The commit must be the tip of the launch's branch and past its base. A commit already
in the target with no passing report is refused, since the branch holds no work of its own. It
reruns the launch's done-check on a clean private copy of the commit, through `heavy-slot.sh`,
or through the check runner its launch fixed, on another machine ([ledger.md](ledger.md)). It keeps the
log in `logs/` beside the ledger, and appends a `report` line. It exits 0 on a pass, and 1 on a
fail with the log's last lines. When the check never ran it exits with heavy-slot's or the
runner's code, such as 75 when no slot or host came free, or 1 when a runner exits 0 without
marking the check started, and keeps no log or line. It warns when the branch adds
more than `size_cap` lines.

The report fetches the branch and remote-tracking refs into `gate/` beside the ledger and checks
each object. The scratch repository borrows those objects, not the clone's hooks, settings,
filters, remotes or identity. It starts detached. Only the Make checks below add local branches.
A failed fetch, replaced object or branch that moved off the commit stops the report.

The gate checks the original launch before dispatch and under the ledger lock before recording.
Closing or replacing the launch invalidates the result even if the name and timestamp match.
If the write is uncertain, inspect the ledger before retrying. Never insert a report by hand.

The gate runs no filter, such as Git LFS or git-crypt, so a path whose attributes in the commit name
a filter is refused, by path and filter, unless the clone's owner lists it. The list is
`eng-mode-filters.json` in the clone's common git folder, never a worktree or a commit, an object
from a filter's name to path prefixes, such as `{"git-crypt": ["protected/"]}`. A prefix ends in
`/`, is not absolute, holds no `..` part and compares as bytes. No filter runs on a listed file, so
it stays as its filter left it in the repository, encrypted for git-crypt, while line-ending, `ident`
and encoding attributes apply to it as to every other path. The report prints 1 line counting those
files by filter. A list of any other shape refuses every report. `merge-reviewed.sh` merges the same way ([merging.md](merging.md)).

`wip-gate.sh status` records `launched`, `running`, `reported`, `stopped`, `abandoned` or
`taken-over`, with a reason. Only `merge-reviewed.sh` and `wip-gate.sh landed` record `merged`.
[test-wip-gate.sh](../scripts/test-wip-gate.sh) and
[test-wip-gate-faults.sh](../scripts/test-wip-gate-faults.sh) prove the refusals.

## Release baselines for reports

Reports have no tags by default. When a check needs published releases, the owner can opt in
1 clone. Use this only with checks that verify the release signatures themselves.

1. Find the clone's bare store under `gate/` beside the ledger. Append `.release-tags.json` to
   its full name including `.git`. In this owner-only regular file outside every checkout, set
   `repo` to the absolute physical main checkout, `source` to the trusted HTTPS repository URL
   ending in `.git` and `modules` to the nonempty list of released modules. An independent local
   origin works too. Never use a builder worktree or untrusted mirror.
2. Run `scripts/report-tags.sh --repo ABSOLUTE_MAIN_WORKTREE --commit FULL_SHA` immediately
   before each report. Only preparation contacts the source. Each module needs an annotated
   `module/v1.2.3` tag targeting a commit. Moved or deleted releases, changes during fetch,
   unsupported versions and snapshots over 512 tags or 8 MiB stop preparation.
3. Run the normal report. It consumes that commit's snapshot once, within 15 minutes. Prepare
   again after an interruption or slot refusal. For missing tag targets, have the coordinator
   update branch history first.

The report verifies the checkout and tag objects before and after a successful check. This
does not detect a process changing and restoring its private copy between those observations.

`make-v1` is an optional mode for a Go project whose own Makefile and scripts print the log format
`scripts/lib/report_gate.py` expects. This skill does not ship those scripts. For such a project, add
`"report_gate":"make-v1"` to the policy before preparation. This requires exactly `make gate` or `make fast` and supplies a private
local target. The target, its `origin` tracking ref and the published revision must agree.
On drift, integrate the current target, prepare a fresh snapshot and report again.

The step list and history counts are fixed before execution. A changed list requires review.
When the steps include `lint-branch`, the copy runs on a private branch matching the launch
name and tip. A renamed or detached branch or skipped branch lint fails the check. The gate
rechecks the source and target refs under the ledger lock before recording a pass.

Both tiers require native logs and matching summaries. With `cover-changed`, fast reports
run `scripts/go.sh test --touched` in the same worker for added or modified non-test Go files.
Missing tools or skipped profiles fail. Only `make fast` accepts the exact no-module reason
for `staticcheck` and `gosec`, after checking both module trees. A full report also requires
`scripts/gate-passed.sh` on the tip. Remote runners must execute the supplied command and
return its log in the scratch copy.

Only adding `make-v1` during fresh preparation with no pending snapshot preserves the release
history. Other policy changes invalidate it. Stop reports and reconcile the release lists with
the owner. Archive the matching policy, state and snapshot together. Removing only the policy
leaves reports blocked. Never restore a spent snapshot.

## A backlog of branches

Run `wip-gate.sh triage --repo R`, which runs [branch-triage.sh](../scripts/branch-triage.sh)
and only reads. It prints one tab-separated line per local branch not merged into the target,
with no header: the branch, commits ahead of the target, the last commit time in UTC, the author
email, and `applied` (git cherry finds every commit in the target) or `unmerged`. Decide from it
which to land, rebase or delete. [test-branch-triage.sh](../scripts/test-branch-triage.sh) covers
it.

## The stop check

[on-stop.sh](../scripts/on-stop.sh) is a Claude Code Stop hook that tells a builder its branch
is red before it reports done. When a session stops in a linked worktree, on a branch, of an
enrolled clone whose config has a `check`, it runs that check in the worktree root through
`heavy-slot.sh`, and blocks the stop while the check fails, with the end of its output and the
log's path. It is early feedback only, and the merge gate still decides.

- It caches each result by the worktree's tree as it stands (tracked changes and untracked files,
  not ignored ones) and the check's argv, so an unchanged tree reuses its last pass or block.
  While a submodule is dirty it runs the check and neither reads nor writes the cache.
- After 3 blocks in a row in one session it lets the stop through, with a note that the check
  still fails and the merge gate will refuse the branch. A pass resets the count.
- NOT RUN is allowed and never cached. That covers no slot in time, a check past its time limit,
  and another stop check in the same worktree holding the lock too long.
- `EM_STOP_SLOT_WAIT` (20 s by default) bounds the wait for a slot, `EM_STOP_TIME_LIMIT` (300 s)
  the check, and `EM_STOP_LOCK_WAIT` (60 s) the wait for another stop check in the worktree.
- An error inside the script allows the stop, so a broken hook never traps an agent.

It has 2 limits. It handles the Stop event only, so a builder run as a subagent of a session in
another folder is not checked by it, since its folder is its parent's. `wip-gate.sh report` is
that builder's check. And it does nothing until Claude Code settings register it. Registering it
is the owner's decision. In this repo `system/claude-hooks.json`
lists it and `scripts/configure-claude-hooks.sh` merges it into the settings. On a machine set up
another way, the owner adds a fragment like this one, whose command is the script's path under
`~/.agents/skills/`, where this repo installs its skills:

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "$HOME/.agents/skills/eng-mode/scripts/on-stop.sh",
            "timeout": 420
          }
        ]
      }
    ]
  }
}
```

The timeout covers the lock wait plus the time limit, so raise it with either.
[test-on-stop.sh](../scripts/test-on-stop.sh) proves the block, the cache, the block limit and
each NOT RUN.
