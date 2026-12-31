#!/usr/bin/env bash
# test-land-queue-landing.sh: planted-failure proof for land-queue.sh's landings, in scratch clones: land
# branches, check runners, and a merge-reviewed.sh or another writer that leaves the target other than
# the queue tested it. test-land-queue.sh covers the batches.
# Usage: test-land-queue-landing.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # sh and jq expand their own words
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
# shellcheck source=SCRIPTDIR/lib/test-land-queue-kit.sh
. "$SCRIPTS/lib/test-land-queue-kit.sh"

clone land
branch cf cf.txt one
LAND_FROM="$(git -C "$REPO" rev-parse cf)"
printf 'other\n' > "$REPO/cf.txt"
commit_all "$REPO" "main takes cf.txt" > /dev/null
git -C "$REPO" switch -q -c land/cf cf
gitc -C "$REPO" merge -q main > /dev/null 2>&1 || true
printf 'both\n' > "$REPO/cf.txt"
L="$(commit_all "$REPO" "land cf")"
git -C "$REPO" switch -q main
branch a a.txt
ledger "$(jq -nc --arg tip "$L" '{event: "land-review", agent: "coordinator", ticket: "cf", reviewer: "cold",
  counts: {high: 0, medium: 0, low: 0}, verdict: "PASS", tip: $tip}')"
mkdir -p "$T/rev-land"
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $L" 'Ticket: cf' "Lands: cf $LAND_FROM" > "$T/rev-land/cf"
expect_code 0 "a land branch goes first and the next batch lands on it" "a: landed" queue a land/cf
truth "main holds the land branch's tip" holds "$L"
truth "and the other branch" holds a

# land_branch <name>: a land branch land/<name> that merges a side branch with main, and its records.
land_branch() {
  local tip
  git -C "$REPO" switch -q -c "land/$1" "$1"
  gitc -C "$REPO" merge -q --no-edit main > /dev/null
  tip="$(git -C "$REPO" rev-parse HEAD)"
  git -C "$REPO" switch -q main
  ledger "$(jq -nc --arg t "$1" --arg tip "$tip" '{event: "land-review", agent: "coordinator", ticket: $t, reviewer: "cold",
    counts: {high: 0, medium: 0, low: 0}, verdict: "PASS", tip: $tip}')"
  printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $tip" "Ticket: $1" "Lands: $1 $(git -C "$REPO" rev-parse "$1")" > "$T/rev-land/$1"
}
states() { jq -sc '[.[] | select(.event == "queue-check") | [.branches[0], .gate]]' "$LEDGER"; }
for kind in ok die bad; do
  clone "land-$kind"
  branch side "$kind.txt"
  printf 'm\n' > "$REPO/m.txt"
  commit_all "$REPO" "main moves" > /dev/null
  land_branch side
  B0="$(main_at)"
  case "$kind" in
    ok)
      expect_code 1 "a land branch whose check got no heavy slot stops the run" "never ran" \
        env EM_SLOTS=0 "$Q" "$REPO" land/side "$T/rev-land/side" -- "$CHECK"
      same "and blames nobody" "0" count_lines "$LEDGER" bounce
      expect_code 0 "it lands once its check can run" "land/side: landed" queue land/side
      same "each of its checks is recorded" '[["main alone","unrun"],["main alone","pass"],["land/side","pass"]]' states
      ;;
    die)
      expect_code 1 "a land branch whose check was killed stops the run" "killed by signal 9" queue land/side
      same "and blames nobody" "0" count_lines "$LEDGER" bounce
      same "main is where it was" "$B0" main_at
      ;;
    bad)
      expect_code 2 "a land branch whose check fails is bounced" "land/side: bounced" queue land/side
      same "with the failure in the ledger" '[["main alone","pass"],["land/side","fail"]]' states
      ;;
  esac
done

# A clone that checks through its own runner, a stand-in that notes the commit it was given and exits
# with the status a case sets, marking the start as heavy-slot.sh would.
printf '%s\n' '#!/bin/sh' "echo \"\$2\" >> '$T/runner-saw'" "code=\$(cat '$T/runner-code')" \
  '[ "$code" = 75 ] || : > "$EM_CHECK_STARTED"' '[ "$code" = 0 ] || exit "$code"' 'cd "$1" && shift 3 && exec "$@"' > "$T/runner"
chmod +x "$T/runner"
clone remote --check-runner "[\"$T/runner\"]"
branch a a.txt
B0="$(main_at)"
printf '75\n' > "$T/runner-code"
expect_code 1 "a runner that could not run the check lands nothing" "never ran" queue a
same "main is where it was after the runner refused" "$B0" main_at
printf '0\n' > "$T/runner-code"
expect_code 0 "a clone's own runner checks the batch" "a: landed" queue a
same "the runner was given the combined commit the ledger names" "$(tail -1 "$T/runner-saw")" \
  jq -rs '[.[] | select(.event == "queue-check")] | last | .commit' "$LEDGER"

# A runner whose far side always works in 1 folder and starts with an empty environment, and a check
# that remembers its passes there.
FAR="$T/far"
printf '%s\n' '#!/bin/sh' ': > "$EM_CHECK_STARTED"' "rm -rf '$FAR'; cp -R \"\$1\" '$FAR' && rm -f '$FAR/.git' && cd '$FAR' && shift 3" \
  'exec env -i HOME="$HOME" PATH="$PATH" "$@"' > "$T/bare-runner"
chmod +x "$T/bare-runner"
clone remembers --check-runner "[\"$T/bare-runner\"]"
branch bad bad.txt
CACHED=("$SCRIPTS/cached-check.sh" --input base.txt --cache "$T/ccache" -- "$CHECK")
mkdir "$FAR"
cp "$REPO/base.txt" "$FAR"
(cd "$FAR" && "${CACHED[@]}" > /dev/null 2>&1)
expect_code 2 "a remembered pass does not land a branch through a runner that drops the environment" "bad: bounced" \
  "$Q" "$REPO" bad "$T/rev-bad" -- "${CACHED[@]}"
truth "main does not hold it" lacks_branch bad

# A copy of the scripts whose merge-reviewed.sh misbehaves after its own checks, as a fault or an
# outside writer would make it. The first line of each wrapper sets landing to the branch it lands, and
# commits puts a commit on the target, as another writer would.
TAMPERED="$T/scripts"
cp -R "$SCRIPTS" "$TAMPERED"
mv "$TAMPERED/merge-reviewed.sh" "$TAMPERED/real-merge.sh"
tampered() {
  local b args=()
  for b in "$@"; do args+=("$b" "$T/rev-$b"); done
  "$TAMPERED/land-queue.sh" "$REPO" "${args[@]}" -- "$CHECK"
}

# wrap <line>...: makes the wrapper of those lines, where "real" runs the true script.
wrap() {
  printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' "REPO='$REPO' LEDGER='$LEDGER'" \
    'landing=""; [[ "$1" == --check-only ]] || for w; do case "$w" in a | b | c) landing="$w" ;; esac; done' \
    'real() { "$(dirname "$0")/real-merge.sh" "$@"; }' \
    'commits() { printf "x\n" > "$REPO/$1"; git -C "$REPO" add "$1"; git -C "$REPO" commit -q -m "user work $1"; }' \
    'forgets() { [[ "$1" != --expect-target ]] || shift 2; real "$@"; }' "$@" > "$TAMPERED/merge-reviewed.sh"
  chmod +x "$TAMPERED/merge-reviewed.sh"
}
undo_of() { sed -n 's/.*undo it with \(git -C .*\), and find what else.*/\1/p' "$T/out"; }

clone between
branch a a.txt
branch b b.txt
wrap '[[ "$landing" != b ]] || commits user.txt' 'real "$@"'
expect_code 1 "a commit made between 2 landings stops the second" "as expected, so nothing was merged" tampered a b
truth "the second branch did not land on the untested tree" lacks_branch b
truth "the other writer's commit stays" git -C "$REPO" cat-file -e main:user.txt
has "and the run says main holds part of the batch" "main now holds a without the rest of the batch"

clone tree
branch a a.txt
branch b b.txt
wrap '[[ -z "$landing" ]] || commits under.txt' 'forgets "$@"'
expect_code 1 "a landed tree that differs from the tested one stops the run" "is not the tree the gate tested; undo it with git -C $REPO reset --keep" tampered a b
truth "and the next branch does not land" lacks_branch b
truth "the undo it prints runs" bash -c "$(undo_of)"
truth "and takes the landing out" lacks_branch a
truth "but not the commit under it" git -C "$REPO" cat-file -e main:under.txt

clone tree-top
branch a a.txt
wrap '[[ -z "$landing" ]] || commits under.txt' 'forgets "$@"' '[[ -z "$landing" ]] || commits over.txt'
expect_code 1 "with a commit on top of the landing the undo is a revert" "undo it with git -C $REPO revert -m 1" tampered a
truth "which runs" bash -c "GIT_EDITOR=true $(undo_of)"
truth "and takes the branch's file out" bash -c '! git -C "$1" cat-file -e main:a.txt 2> /dev/null' _ "$REPO"
truth "but not the commit above it" git -C "$REPO" cat-file -e main:over.txt

clone rewritten
branch a a.txt
wrap 'real "$@"' '[[ -z "$landing" ]] || git -C "$REPO" commit -q --amend -m rewritten'
expect_code 1 "a target that no longer holds the landing stops the run" "so something rewrote it" tampered a
lacks "and no undo is offered for it" "undo it with"

clone unwritten
branch a a.txt
branch b b.txt
wrap '[[ -z "$landing" ]] || chmod a-w "$LEDGER"' 'real "$@"'
expect_code 1 "a landing whose ledger line fails stops the run" "landed a but could not finish" tampered a b
truth "main holds the branch" holds a
has "and the summary says it landed" "a: landed"
has "and that the other did not" "b: left, not landed"
chmod u+w "$LEDGER"

clone partial
branch a a.txt
branch b b.txt
branch c c.txt
wrap 'if [[ "$landing" == b ]]; then echo "merge-reviewed: planted refusal" >&2; exit 1; fi' 'real "$@"'
expect_code 1 "a refusal inside a batch stops the run and says main holds part of it" "main now holds a without the rest of the batch" tampered a b c
truth "the branch after the refusal does not land" lacks_branch c

finish 39
