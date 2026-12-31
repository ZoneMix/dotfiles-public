# Enrolment, the ledger, resume and cleanup

Enrolment gives a clone its config and its ledger. The ledger is the coordinator's record of
every launch, report, review round and landing, and resume and cleanup both start from it.
Merging is in [merging.md](merging.md), review rounds in [integration.md](integration.md), and
launches and reports in [launches.md](launches.md). The scripts live in this skill's [scripts/](../scripts/) folder.

## Enrolling a clone

Enrolment, and any re-enrolment with `--force`, is the owner's decision. An agent runs
`enroll.sh` only once the owner has said to, for that clone and those options. A script's refusal
that names `enroll.sh` is not that say, so ask the owner.

[enroll.sh](../scripts/enroll.sh) writes one file, `eng-mode.json`, in the clone's git common
folder (`git -C <repo> rev-parse --git-common-dir`). Every worktree of the clone shares it, and
git never tracks it, so enrolment adds nothing tracked to the repo. A clone with no config
behaves as before. There `merge-reviewed.sh` runs only the checks every clone gets, and
`wip-gate.sh`, `review-round.sh`, `land-queue.sh` and `branch-triage.sh` refuse and name `enroll.sh`.

```
enroll.sh <repo> --ledger <file> [--target <branch>] [--check '<argv json>'] [--size-cap N]
  [--size-exclude '<pathspec json array>'] [--max-builders N] [--max-open N]
  [--max-rounds N] [--require-repro on|off] [--core-paths '<pathspec json array>']
  [--check-runner '<argv json>' | --no-check-runner] [--grandfather-open] [--force]
```

- `--ledger <file>` is required, outside every git worktree and, links resolved, outside `/tmp`,
  `/private/tmp` and `TMPDIR`, which a reboot empties. Its folder is created.
- `--target <branch>` is where work lands, by default the branch checked out in the main worktree.
- `--check '<argv json>'` is the clone's fast check, such as `'["scripts/check.sh"]'`, which the
  stop check runs ([launches.md](launches.md)). A launch's `--done-check` is separate.
- `--size-cap N` (400 by default) is the most lines a branch may add. `--size-exclude` lists the
  paths left out of that count, and a list given replaces the default `["**/*.lock"]`. The owner
  puts the repo's test and generated paths there.
- `--max-builders N` (3 by default) and `--max-open N` (10 by default) are the launch caps.
- `--max-rounds N` and `--require-repro` set the review rules in [integration.md](integration.md). A
  new or unreadable config gets 2 and `on`. An older one keeps 3 and `off` until you pass them.
- `--core-paths` lists git pathspecs, read from the repo's root, whose branches `land-queue.sh` lands
  alone. A leading `/` is refused, and a pattern no tracked file matches gets a warning.
- `--check-runner '<argv json>'` names the command that runs every `wip-gate.sh report` done-check
  on another machine, such as a free test host, instead of through `heavy-slot.sh` here. It is an
  argv whose first word is the runner's absolute path. `--no-check-runner` removes it, and with
  neither flag it stays as it is. Every run ends by printing it and the file that holds it.
- `--grandfather-open` records every local branch not yet merged into the target, with its tip,
  as grandfathered ([merging.md](merging.md) has the exemption).
- `--force` replaces an existing config. It keeps the grandfathered list unless
  `--grandfather-open` rebuilds it.

### Where the check runner lives

The check runner never sits in the clone's config, which lies in the git folder every builder
writes to as it commits. It lives in `check-runners.json` in the ledger's folder, outside every
worktree, as a JSON object from each clone's main worktree to its argv, so clones that share a
ledger keep their own. `enroll.sh` writes and removes it there. `wip-gate.sh launch` reads it,
copies it into the launch line, and prints which runner the launch's reports will run through, or
that they run through `heavy-slot.sh` on this machine. `report` takes the runner from that launch
line only. A launch made with no check runner reports through `heavy-slot.sh`, whatever is filed
later. A config that still holds `check_runner` is refused by `enroll.sh` unless `--check-runner`
or `--no-check-runner` is given, and by every launch and report, with a message that says the key
moved and how to move it.

This narrows who would touch the runner by accident. It is not a boundary: any process run by the
same user can write any file, the runner file and the ledger included.

`enroll.sh` and `launch` refuse a runner that is not a non-empty array of non-empty strings with
no control characters whose first word is an absolute path. They also refuse, and `report`
refuses again once the clean copy exists, any word that is an absolute path lying in a worktree of
the clone, as given, with its folder resolved, or with every link resolved, and any relative word
that names an existing file or folder, or a link, in a worktree of the clone, the report's clean
copy included, since the runner starts there.

With a check runner fixed, `wip-gate.sh report` runs
`<check_runner...> <scratch worktree> <commit> -- env EM_GATE_TIP=<commit> <done-check...>` from the clean scratch
worktree, with `EM_CHECK_STARTED` naming a file to create, and `EM_CHECK_WAIT_SECONDS` set when
`--wait` was given, which must then be whole seconds. The commit is the full id, and the runner
starts with SIGINT and SIGQUIT at their default, in a process group of its own. When the runner
exits, and when a signal stops the report, that whole group gets TERM, then KILL 5 s later, and a
stopped report keeps nothing. The scratch worktree is the commit, detached, in a repository whose
only references are the clone's remote-tracking branches. It has no config, remote, hook or
identity of the clone. The runner keeps this contract, and the report is still made by `wip-gate.sh`:

- It creates the `EM_CHECK_STARTED` file once the check itself has begun wherever it runs.
- Its output is the check log.
- Exit 0 after the started file appears is a pass.
- Exit 75 means it could not run the check now, such as with no host free or a lapsed sign-in.
  Nothing is kept, and the report exits 75.
- Any other exit after the started file appears is a failed check, with its log and line kept.
- Any other exit without the started file, 0 included, means the runner itself failed, since
  nothing shows the check ran. Nothing is kept, and the report exits 1 after a 0.

A runner that is missing or not executable, or a `check_runner` that is not such an argv, is
refused by name. A report never falls back to this machine while a runner is fixed, since that
would hide a broken lane.

### Where decisions are read

Rulings and grants are read through 1 command per machine, never named in code. It is the JSON
argv array in `ENG_MODE_DECISIONS_CMD` when that is set and not empty, else the 1 line of
`$HOME/.config/eng-mode/decisions-command`. In both, the first word is an absolute path, such as
`["/path/to/tool","decisions"]`. The scripts run it as `<argv...> log --grep=<id>`, read the file
at each call and never write it. Keep the file, and any link's target, outside every repo and
every folder a builder writes. A machine with neither refuses every ruling and grant.

## The ledger

Keep it outside every repo the agents write to, in the project's records folder, such as
`coord/ledger.jsonl`. In an enrolled clone the config names it, and `enroll.sh` refuses a path
inside any git worktree. Append one JSON object per line and never rewrite old lines. Every line
has `v` (1), `time` (UTC, ISO 8601 with a `Z`), `event` and `agent`. The scripts read lines in
the order they were written, never by `time`.

Beside the ledger, `gate/` holds 1 bare git store per enrolled clone, named after its folder.
`wip-gate.sh report` and `merge-reviewed.sh` fetch into it, with every object checked, and make
their copies and merges from it, so no program the clone's git config names runs before a check.
Only those scripts write it, and a store that is deleted is fetched again in full on the next run.

In an enrolled clone the scripts write these lines themselves, under a lock beside the ledger, and
stamp `v` and `time`:

| Event | Written by | Fields it adds |
|---|---|---|
| `launch` | `wip-gate.sh launch` | `role`, `ticket`, `repo` (the clone's main worktree), `branch`, `base` (the commit the branch starts from), `worktree`, `brief` (path of the saved launch prompt), `claims` (array of paths), `done_check` (argv array), then `pid` and `started` (that process's start time), `model` and `estimate_usd` when given, and `check_runner` (argv array) when `check-runners.json` names one for the clone |
| `report` | `wip-gate.sh report` | `ticket`, `branch`, `commit`, `gate` (`pass` or `fail`), `exit`, `runner` (the `check_runner`'s first word, or `heavy-slot`), `check_log`, `log_sha256`, `added_lines` |
| `status` | `wip-gate.sh status` and `landed`, `merge-reviewed.sh` | `status`, `reason` |
| `review-open` | `review-round.sh open` | `ticket`, `round`, `mode` (`review` or `verification`), `tip`, and `ruling` when a ruling opened it |
| `review` | `review-round.sh record` | `ticket`, `round`, `reviewer`, `classes` (array), `counts` (`high`, `medium` and `low`), `verdict` (`PASS` or `FAIL`), `tip`, and `repro` with `repro_sha256` when one was given |
| `land-review` | `review-round.sh land` | `ticket`, `reviewer`, `counts` (`high`, `medium` and `low`), `verdict` (`PASS` or `FAIL`), `tip` (the land branch's tip), and `repro` with `repro_sha256` when one was given |
| `queue-check` | `land-queue.sh` | `base`, `commit`, `tree`, `branches` (array), `gate`, `exit`, `check_log` |
| `bounce` | `land-queue.sh` | `branch`, `tip`, `reason`, and `check_log` when a check failed |
| `boundary` | `review-round.sh boundary` | `ticket`, `file` |
| `fix-list` | `review-round.sh fix-list` | `ticket`, `file` |
| `check` | `review-round.sh check` | `ticket`, `class`, `commit` (the check that took the class out of review) |
| `redesign` | `review-round.sh redesign` | `ticket`, `class`, `file` (the smaller redesign brief) |
| `ruling` | `merge-reviewed.sh` | `rule` (`size`, `land-size`, `rounds` or `report`), `decision`, `branch`, `tip` |

`review-round.sh` writes `agent` from its `--agent` option, `coordinator` by default, and a
`ruling` line always says `coordinator`. A `status` line's `status` is one of `launched`,
`running`, `reported`, `stopped`, `abandoned` or `taken-over`, which `wip-gate.sh status` writes,
or `merged`, which only `merge-reviewed.sh` and `wip-gate.sh landed` write. A launch stays open
until a later `merged` or `abandoned` line for its agent. Each report's log goes in `logs/` beside
the ledger.

The coordinator writes the other lines by hand, and a clone that is not enrolled keeps the whole
ledger by hand in the same shapes:

| Event | Fields it adds |
|---|---|
| `remote` | `host`, `run_id`, `cleanup` (the command that ends it) |
| `created` | `kind` (container, image, volume, builder, worktree, branch, scratch), `name`, `label` |
| `kept` | `kind`, `name`, `reason` (why cleanup left it, such as a gate pinning an image) |

Write with `jq -nc` and append, for example
`jq -nc --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{v: 1, time: $t, event: "created", agent: "coordinator", kind: "scratch", name: "<project>/coord/scratch/s1-build", label: "s1"}' >> coord/ledger.jsonl`.

Beside the ledger, keep `coord/RESUME.md`: the goal, the rulings in force, and the next exact step.
Update it at each phase change, never only at the end.

## Resume

After a crash, an out-of-memory event, a compaction or a new session:

1. Read `coord/RESUME.md`, then the ledger's last `status` line per agent.
2. For each agent not `merged`, `stopped` or `abandoned`, compare the ledger with the disk:
   `git -C <worktree> status --short`, `git -C <worktree> log -1 --format=%H`, and whether the
   launch's recorded `pid` still runs with the same `started` time.
3. For each `remote` line, check the run by its ID on its host, and end it if nothing will read it.
4. Decide per agent: still running (leave it), finished but unreported (read its worktree and
   commits as the report, and in an enrolled clone run `wip-gate.sh report` on its tip), or dead
   with work on disk (take over in the same worktree, keeping the diff). Relaunch from the saved
   brief only when the worktree holds nothing worth keeping.
5. Lower the cap that caused a crash before relaunching anything heavy.
6. Write what you found and did as `status` lines, such as
   `wip-gate.sh status --repo <repo> --agent <agent> --status taken-over --reason '<what>'`, then
   update `coord/RESUME.md`.

## Cleanup

Remove what this project created, by name or label from the ledger, and nothing else.

- **Containers, images and volumes.** Start each with `--label project=<project>` and
  `--label session=<id>`, and record it. Remove by that label only:
  `docker ps -aq --filter label=session=<id> | xargs docker rm -f`, then the same filter on
  `docker volume ls -q` and `docker image ls -q`. Never run `docker system prune`, any prune
  without your label filter, or a restart of the shared runtime.
- **Build cache.** Build with a builder of your own, `docker buildx create --name <id>`, and
  remove it with `docker buildx rm <id>` at the end. Shared builders' caches belong to everyone.
- **Keep what gates pin.** An image or cache a gate or a pinned snapshot uses stays. Write a
  `kept` line saying which gate and why.
- **Worktrees.** `git -C <repo> worktree remove <path>` for each worktree in the ledger, once its
  branch is merged or abandoned and its diff is saved, then `git -C <repo> worktree prune`.
- **Gate stores.** `rm -r <ledger folder>/gate/<clone>-<number>.git` once its clone is gone.
- **Branches.** `git -C <repo> branch -d <branch>` for each merged branch, which refuses an
  unmerged one. Delete remote branches only under a push grant.
- **Scratch folders.** Keep them in the project's records folder, never under `/tmp`, which a
  reboot empties. Name them with the session ID, such as `<project>/coord/scratch/<id>-build`, and
  remove only those.
- **Remote runs.** Run each `remote` line's `cleanup` command and confirm the run is gone.
- **Processes.** Stop what the ledger recorded by PID or process group, never by pattern.

Finish with one `status` line per agent and a count of what was removed and kept.
