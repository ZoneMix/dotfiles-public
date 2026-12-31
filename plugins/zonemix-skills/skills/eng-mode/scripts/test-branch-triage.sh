#!/usr/bin/env bash
# test-branch-triage.sh: contract test for branch-triage.sh and wip-gate.sh triage, run against a
# scratch repo that lib/test-cases.sh makes and removes.
# Usage: test-branch-triage.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # single-quoted strings are awk programs
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"

REPO="$T/t/repo"
new_repo "$REPO"
expect refused "branch-triage refuses a repo that is not enrolled" "enroll.sh" "$TRIAGE" --repo "$REPO"
"$ENROLL" "$REPO" --ledger "$T/records/ledger.jsonl" > /dev/null
expect refused "branch-triage refuses other arguments with its usage" "usage" "$TRIAGE" "$REPO"

git -C "$REPO" checkout -q -b feat/x
printf 'x\n' > "$REPO/x.txt"
commit_all "$REPO" x > /dev/null
git -C "$REPO" checkout -q main
git -C "$REPO" branch old main
git -C "$REPO" checkout -q -b picked
printf 'picked\n' > "$REPO/picked.txt"
commit_all "$REPO" picked > /dev/null
git -C "$REPO" checkout -q main
gitc -C "$REPO" cherry-pick -x picked > /dev/null

expect ok "branch-triage runs" "" "$TRIAGE" --repo "$REPO"
cp "$T/out" "$T/triage"
same "triage shows an unmerged branch's commits ahead, author and state" "1 t@example.invalid unmerged" \
  awk -F'\t' '$1 == "feat/x" { print $2, $4, $5 }' "$T/triage"
matches "triage prints the last commit time in UTC" '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' \
  "$(awk -F'\t' '$1 == "feat/x" { print $3 }' "$T/triage")"
same "triage calls a branch whose commits are all in the target applied" "applied" \
  awk -F'\t' '$1 == "picked" { print $5 }' "$T/triage"
same "triage leaves out the target and merged branches" "" awk -F'\t' '$1 == "main" || $1 == "old"' "$T/triage"
expect ok "wip-gate.sh triage runs branch-triage.sh" "feat/x" "$GATE" triage --repo "$REPO"

git -C "$REPO" checkout -q -b other
git -C "$REPO" branch -q -D main
expect refused "triage refuses a target branch that is missing" "does not exist" "$TRIAGE" --repo "$REPO"

finish 9
