#!/usr/bin/env bash
# test-survey.sh: contract test for survey.sh, run against scratch projects in the states eng-mode
# may be called into: fresh, mid-change, mid-rebase, handed off, enrolled, and without git.
# shellcheck disable=SC2016 # single-quoted strings are sh -c programs
# Usage: test-survey.sh. Exits 1 unless every case passes.
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
SURVEY="$SCRIPTS/survey.sh"

R="$T/clean"
new_repo "$R"
expect ok "a repo with nothing in flight sends work off the target branch" "start: this is the target branch" "$SURVEY" "$R"
has "a bare repo's missing checks are named" "none found: CI, git hooks, agent rules, tests, a lint or check command"
has "a clone that is not enrolled is left to the owner" "enrolled: no"

mkdir -p "$R/.github/workflows" "$R/.githooks" "$R/tests" "$R/docs/adr"
printf '{"scripts":{"lint":"touch RAN","test":"touch RAN","start":"x"}}\n' > "$R/package.json"
printf 'check: lint\n\ttouch RAN\nVERSION := 1\n' > "$R/Makefile"
touch "$R/pnpm-lock.yaml" "$R/AGENTS.md" "$R/tests/a.py" "$R/.github/workflows/ci.yml" "$R/.githooks/pre-push" "$R/docs/adr/1.md"
commit_all "$R" harness > /dev/null
expect ok "a repo's own check commands are listed with its package manager" "checks: pnpm run: lint test" "$SURVEY" "$R/tests"
has "make targets are listed without variables" "checks: Makefile: check"
has "a repo's rules are listed" "rules: AGENTS.md, docs/adr"
lacks "a repo with every check has no gap" "none found"
has "a branch on no remote says so" "pushed: no copy of this branch on a remote"

git -C "$R" checkout -q -b feat/x
printf 'x\n' > "$R/x.txt"
commit_all "$R" x > /dev/null
printf 'more\n' >> "$R/x.txt"
touch "$R/new.txt"
git -C "$R" worktree add -q -b feat/other "$T/other" main
touch "$T/other/theirs.txt"
INDEX="$(shasum "$R/.git/index")"
expect ok "a half-done branch says how far it is and what is uncommitted" "changes: 2 uncommitted, 0 staged, 1 untracked" "$SURVEY" "$R"
has "its committed work counts as part of the task" "start: feat/x is 1 ahead of main"
has "a fresh change warns that another session may be here" "another session may be working here"
has "another worktree and its uncommitted work are shown" "worktree: $T/other on feat/other, 1 uncommitted"
same "each other worktree is listed once" 1 sh -c '"$1" "$2" | grep -c "^worktree:"' sh "$SURVEY" "$R"
same "the survey leaves the index as it found it" "$INDEX" shasum "$R/.git/index"
truth "the survey runs nothing the repo defines" test ! -e "$R/RAN"

touch -t 2001010000 "$R/x.txt" "$R/new.txt"
expect ok "old uncommitted work is still kept" "Read them first and keep them" "$SURVEY" "$R"
lacks "old uncommitted work raises no live-session warning" "another session may be working here"

mkdir -p "$R/.agents"
printf 'next\n' > "$R/.agents/SESSION.md"
expect ok "a handoff says to resume at its next step" "Resume at its next exact step" "$SURVEY" "$R"
touch -t 2001010000 "$R/.agents/SESSION.md"
expect ok "an old handoff is checked before it is followed" "over 7 days old" "$SURVEY" "$R"

C="$T/conflict"
new_repo "$C"
git -C "$C" checkout -q -b side
printf 'side\n' > "$C/base.txt"
commit_all "$C" side > /dev/null
git -C "$C" checkout -q main
printf 'main\n' > "$C/base.txt"
commit_all "$C" main > /dev/null
git -C "$C" checkout -q side
gitc -C "$C" rebase main > /dev/null 2>&1 || true
expect ok "a half-done rebase is reported with its conflicts" "1 in conflict" "$SURVEY" "$C"
same "a half-done rebase comes first" "start: a rebase is half done. Find out whose it is, then finish it or back it out before anything else" \
  sh -c '"$1" "$2" | grep "^start:" | head -1' sh "$SURVEY" "$C"

E="$T/enrolled"
new_repo "$E"
git -C "$E" branch -m trunk-line
"$ENROLL" "$E" --ledger "$T/records/ledger.jsonl" > /dev/null
expect ok "an enrolled clone is sent through the gates" "enrolled: yes" "$SURVEY" "$E"
has "an enrolled clone's own target is used" "target: trunk-line"
printf "{broken\n" > "$E/.git/eng-mode.json"
expect refused "a broken config never looks unenrolled" "invalid enrollment" "$SURVEY" "$E"
lacks "a broken enrollment cannot disable the gates" "enrolled: no"

N="$T/empty"
mkdir -p "$N"
git -C "$N" init -q -b main
expect ok "a repo with no commits still reports" "with no commits yet" "$SURVEY" "$N"
mkdir -p "$T/plain"
printf 'notes\n' > "$T/plain/CLAUDE.md"
expect ok "a folder without git is told nothing can be undone" "no git here" "$SURVEY" "$T/plain"
has "a folder without git still shows its rules" "rules: CLAUDE.md"
expect ok "a folder of projects names each one" "project inside: $T/clean" "$SURVEY" "$T"
has "a folder of projects says to survey the one the task names" "Survey the one the task or the chat names"
B="$T/bare.git"
git clone -q --bare "$C" "$B"
expect ok "a bare repo is named as one" "a bare repo" "$SURVEY" "$B"
git -C "$B" worktree add -q "$T/of-bare" -b feat/b main
expect ok "a worktree of a bare repo is surveyed to the end" "enrolled: no" "$SURVEY" "$T/of-bare"
L="$T/clone"
git clone -q "$C" "$L"
git -C "$L" checkout -q -b feat/pushed
git -C "$L" push -q origin feat/pushed
expect ok "a branch pushed without tracking counts as pushed" "pushed: origin/feat/pushed, 0 commits not pushed" "$SURVEY" "$L"
git clone -q --depth 1 --no-single-branch "file://$C" "$T/shallow"
expect ok "a shallow clone gives no false counts" "The clone is shallow" "$SURVEY" "$T/shallow"
same "a shallow clone claims no number ahead" 0 sh -c '"$1" "$2" | grep -cE "[0-9] ahead" || true' sh "$SURVEY" "$T/shallow"
git -C "$C" worktree add -q "$T/orphan" -b feat/orphan main
mv "$C" "$T/moved"
expect ok "a worktree whose repo moved is not called a folder without git" "git won't open this repo" "$SURVEY" "$T/orphan"
M="$T/many"
new_repo "$M"
printf 'x\n' > "$M/x.txt"
git -C "$M" checkout -q -b tip
X="$(commit_all "$M" x)"
git -C "$M" checkout -q main
for i in $(seq 1 5000); do printf 'create refs/heads/n/%s %s\n' "$i" "$X"; done | git -C "$M" update-ref --stdin
expect ok "a repo with 5,000 open branches is surveyed to the end" "start: this is the target branch" "$SURVEY" "$M"
expect refused "a folder that does not exist is refused" "usage: survey.sh" "$SURVEY" "$T/missing"

finish 38
