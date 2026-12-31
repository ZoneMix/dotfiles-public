# Lessons

Rules that sharpen eng mode's defaults in any project. Lessons from your own work go in your lessons
store instead, which [the learn playbook](../playbooks/learn.md) fills.

## Evidence and claims

- Memory notes, old run labels and filenames are point-in-time hints. Know which source is
  authoritative for each fact, and re-read it before relying on it. Check facts from
  AI-generated or summarized sources against primary data.
- Claim only what you observed. Don't say "all" without proof the set was exhaustive, and don't
  take a success code or exit 0 as proof the effect happened. Say "complete" only when the whole
  pipeline is through, and otherwise name the state: running, partial, ready for the next phase.
- An empty or zero result is unverified until coverage is shown. A refused, blocked or defaulted
  step must fail loudly, never read as "nothing found", and carry its raw results forward.
- Compute every count, total and score with a tool, check that items parsed equal items
  expected, and label each number the user will act on as measured or inferred, with its run
  count and range.
- Before calling behavior a bug, check whether the spec requires it and compare a known-good
  instance. When one question decides it, run that test instead of hedging.
- Confirm which account, cloud profile, network or vantage a command runs in, record it with the
  result, and test from the place the claim is about.
- After a bulk mechanical change or a batch of agent-written files, check that the content
  survived and still parses: sizes, structured headers read with a real parser, links. Before
  calling a file lost, check its size across the history.
- Decide on purpose which way each check fails: safety gates fail closed with a named error, and
  optional enrichment fails open with an explicit "unavailable" flag. Trust a scorer or gate only
  after it caught defects you planted, then rely on it rather than re-checking per item.

## Git and outward text

- Commit messages and PR and issue text are public and permanent, even where file content is
  encrypted. Refer to sensitive items by ID, and keep the detail in the protected record.
- After staging, list the staged set and look for untracked leftovers. A new folder shows as a
  single status line, and an extension filter misses its files.
- Change the docs, prompts and catalog entries that describe a behavior in the same commit as the
  behavior. A reorg updates every script that reads the old paths. Generate indexes from the
  records they list.
- Resolve merge conflicts hunk by hunk, never by taking one side's whole file, and diff the result
  against each parent.
- Commit each unit as it lands. A failing test on main is an open defect with an owner,
  never background noise.
- Draft issues, comments and status posts in a local file and post them on the user's go-ahead,
  after searching existing issues and PRs in every state. "Look at" or "check" never authorizes
  filing or publishing.

## Jobs and agents

- Before launching a job, look for an existing run or unharvested output to resume, and spend one
  cheap probe on an expensive run's inputs. Measure the first item for real before projecting a
  batch's cost or time. Finish work in flight before starting new items.
- Keep each result scoped to its own claim. A side issue becomes its own tracked item. Record
  dead ends in a ledger the next run reads.
- When the same multi-step sequence repeats across many items, build small idempotent tools for
  it, and make any script that chains mutating steps dry-run by default.
- Judge a job dead from several signals at once (output that stopped growing across two checks,
  no live process, no lock holder), and poll at intervals that match its expected duration.
- Run disruptive maintenance on a shared pool at its next idle moment, with a hard deadline,
  rather than pausing the pool while others wait. Pause it only when the change can't wait.
- Rerun a known flaky step once. After a second identical failure, read it and fix the cause or the
  input before any third run, or change the approach.
- Unattended automation fails rather than prompts: non-interactive modes, one reused session,
  and a closed failure when that session dies.
- Exclusive use of a shared resource goes through a lease with a hard expiry. Timed subprocesses
  run in their own process group. Never weaken a readiness check to pass a flaky test
 .
- Tests and agents never write to the user's real home folder or app state. Redirect state paths
  and credentials to temporary locations.
- A daemon can run `~/.local/bin` tools with `PATH=/usr/bin:/bin`, so `env python3` is
  the system Python 3.9 and 3.10-only syntax crashes. Start every Python tool installed there with
  `from __future__ import annotations`, avoid other 3.10-only syntax, guard `main()` with
  `if __name__ == "__main__"`, and test it under `env -i PATH=/usr/bin:/bin`.
- On a live system you don't own, change only objects you created, fill them with neutral
  placeholder data, and clean them up.
- Before changing who can reach a live system (a password, auth mode, firewall or listener),
  confirm every client the user relies on can still get in afterwards, and know the way back.

## Working with the user

- A ruling that covers a class of decisions covers the whole class. Stop asking about it.
- Before handing the user a step only they can do, do every part of it you can: drafts,
  prefilled values, the right page open, or a guided
  script that walks them through each step and checks it.
- Propose a change to an always-loaded instruction file, and ask before making it.
- Write durable facts and corrections to the user's cross-harness memory if they keep one, dated
  and tagged with the harness.
