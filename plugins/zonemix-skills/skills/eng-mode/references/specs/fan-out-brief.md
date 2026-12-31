# The fan-out brief and the parent's scans

## Ownership first

Before spawning anyone, write an ownership table in the parent's plan. Every file a drafter will write appears under exactly one agent. ADR bodies can be split among agents by number range, since the index already fixed the numbers and titles. The parent keeps everything shared: the glossary, the ADR index, AGENTS.md, the rules, the tracker docs, and any file 2 specs both need.

| Agent | Owns | Reads | Reports |
| --- | --- | --- | --- |
| drafter-1 | `.scratch/m1-<name>/` | the plan, the glossary, the ADR index | files written, counts, open questions |
| drafter-2 | `.scratch/m2-<name>/`, `.scratch/t-<name>/` | the same | the same |
| adr-writer | the bodies of ADRs 0001 to 0009 | the same | the same |

## The brief

Give every drafter the same brief plus its own assignment, so all of them work the same way. The brief covers 6 things.

1. The context: what the project is, where the plan lives, and that the glossary and the ADR index are fixed. Drafters use the terms exactly and cite decisions by their numbers.
2. The assignment: which milestones or tracks, at which depth, and the exact paths the agent owns.
3. The shapes: the path of `spec-and-ticket-shapes.md`, the tracker layout in it, `Status: needs-triage` on every file, and seams under the pending-approval heading. Drafters publish nothing and ask the user nothing, since the grilling does that.
4. The rules, stated plainly:
   - Write only inside your owned paths, and propose changes to anything else in your report.
   - Run no git command that writes: no add, commit, stash, checkout, switch, branch, merge, rebase, reset or worktree.
   - Use your own words for anything drawn from outside sources, and invent no facts. Mark an assumption as an assumption.
   - Keep secrets, hostnames, IP addresses, people's names and sensitive data out of every file.
   - Use no here-documents in shell commands, and write files with your file tools.
   - Don't spawn subagents.
5. Open decisions: don't stall on them. Pick the recommended answer, write it into the draft as pending, and list it in your report.
6. The report, in this shape:

```
Files written: <paths>
Counts: <stories>, <seams>, <invariants>, <tickets>
Proposed changes to shared files: <the file, the change, and why>
Slips: <steps skipped, guesses made, departures from this brief, mistakes caught and fixed, or "none">
Open questions:
1. **<Question>?** <1 or 2 sentences of context.> Recommend <answer>.
```

## Checking ownership after the fan-out

Before any scan, confirm that each agent stayed inside its paths. List every changed and untracked file, and compare the list with the ownership table:

```sh
git status --porcelain --untracked-files=all | cut -c4- | sort > /tmp/changed.txt
grep -vE '^(\.scratch/m1-<name>/|\.scratch/m2-<name>/|\.scratch/t-<name>/|docs/adr/)' /tmp/changed.txt
```

The second command prints the files nobody owned. Turn each one into a proposal in the inputs file, or set it aside, and ask the owner before discarding anything an agent wrote.

## The leak scan

Run it over every drafted path before committing. Each command prints the lines that need a look, and a clean scan prints nothing.

```sh
grep -rnE '(gh[pousr]_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY)' .scratch docs
grep -rnE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' .scratch docs
grep -rnE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' .scratch docs
grep -rnE '(/Users/|/home/)[A-Za-z0-9._-]+' .scratch docs
grep -rnF -f <local deny list> .scratch docs
```

The deny list is a local file outside the repo, one term per line, holding the names, codenames, internal hostnames and customer names that must never appear. Version numbers can trip the address pattern, so read each hit rather than counting them. Run the repo's own secret scanner over the same paths too, when it has one.

## The provenance scan

Provenance means every line traces to the plan, to a cited source or to a marked assumption, and that the drafts agree with the fixed vocabulary. Check each of these:

- Every ADR number cited exists in the index. List the cited numbers with `grep -rhoE 'ADR[- ]?[0-9]{4}' .scratch | sort -u` and compare them with the index.
- No word from the glossary's avoid lists appears where the glossary's term was meant.
- Nothing is copied whole from a source document. Compare long lines with `grep -rhE '.{120,}' .scratch | sort -u > /tmp/drafts.txt`, do the same over the sources into `/tmp/sources.txt`, and run `comm -12 /tmp/drafts.txt /tmp/sources.txt`.
- Every spec and ticket still says `Status: needs-triage`, and `grep -rL '^Status: needs-triage' .scratch` prints the ones that don't.
- Every number on a `Blocked by:` line names a ticket file that exists.
- Banned glyphs are absent where the repo's style bans them, for example with `grep -rn "$(printf '\342\200\224')" .scratch` for em dashes.

## Reconciling the reports

Read every report before committing anything. Apply the proposed changes to shared files yourself, 1 decision at a time, and when 2 agents proposed conflicting changes, keep both proposals in the inputs file as a question for the grilling. Check each report's counts against the files on disk, since a report can claim more than an agent wrote.

## Committing

The parent commits each spec directory on its own, with a path-limited commit in the repo's convention, so each lands as one reviewable unit and an agent's stray file can't ride along:

```sh
git add -- .scratch/<slug>
git commit -m "<message in the repo's convention>" -- .scratch/<slug>
```

Commit the shared-file changes separately, after the reconciliation above.
