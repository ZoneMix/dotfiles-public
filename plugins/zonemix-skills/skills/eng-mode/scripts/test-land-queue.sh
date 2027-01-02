#!/usr/bin/env bash
# test-land-queue.sh: planted-failure proof for how land-queue.sh admits, batches, checks and bounces
# branches, in scratch clones. test-land-queue-landing.sh covers the landings themselves.
# Usage: test-land-queue.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # sh and jq expand their own words
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
# shellcheck source=SCRIPTDIR/lib/test-land-queue-kit.sh
. "$SCRIPTS/lib/test-land-queue-kit.sh"

clone green
for b in a b c d; do branch "$b" "$b.txt"; done
expect_code 0 "4 clean branches land" "d: landed" queue a b c d
same "each tree that can become the target passed a check" "4" runs
same "the first check saw the exact combined tree" "a.txt b.txt base.txt c.txt " sed -n 1p "$T/runs"
for b in a b c d; do truth "main holds $b" holds "$b"; done
same "the ledger records what each check tested" '[["a","b","c"],["a"],["a","b"],["d"]]' jq -sc '[.[] | select(.event == "queue-check" and .gate == "pass") | .branches]' "$LEDGER"
same "the tree that passed is main's" "$(git -C "$REPO" rev-parse 'main^{tree}')" jq -rs '[.[] | select(.event == "queue-check")] | last | .tree' "$LEDGER"
same "each landing is recorded as merged" "4" jq -s '[.[] | select(.event == "status" and .status == "merged")] | length' "$LEDGER"
truth "the lock is gone" no_lock

clone prefix
branch a a.txt
branch b b.txt
B0="$(main_at)"
expect_code 1 "a later fix cannot hide a failing intermediate tree" "a failed as an intermediate tree" \
  "$Q" "$REPO" a "$T/rev-a" b "$T/rev-b" -- test -f b.txt
same "a failed prefix leaves the target unchanged" "$B0" main_at

clone red
for b in a c; do branch "$b" "$b.txt"; done
branch bad bad.txt
expect_code 2 "a batch with a planted fault bounces it and lands the rest" "bad: bounced" queue a bad c
truth "main holds the branch before the fault" holds a
truth "main holds the branch after the fault" holds c
truth "main does not hold the fault" lacks_branch bad
LOG="$(jq -r 'select(.event == "bounce") | .check_log' "$LEDGER")"
truth "the bounce names a kept log with the failure" grep -q planted-failure "$LOG"
truth "the bounce is recorded with the tip" [ "$(jq -r 'select(.event == "bounce") | .tip' "$LEDGER")" = "$(git -C "$REPO" rev-parse bad)" ]
# 3 together red, main green, a green, a+bad red, then c alone on the new main.
same "the search took 5 checks" "5" runs

clone pair
branch h1 half1.txt
branch h2 half2.txt
branch z z.txt
expect_code 2 "2 branches that fail only together land the first and bounce the second" "h2: bounced" queue h1 h2 z
truth "the first of the pair landed" holds h1
truth "the clean branch landed" holds z
truth "the bounce says what it was added to" grep -qF 'the check fails once it is added to h1' "$T/out"

clone base-red
printf 'x\n' > "$REPO/bad.txt"
commit_all "$REPO" "break main" > /dev/null
branch a a.txt
B0="$(main_at)"
expect_code 1 "a red target stops the run and blames no branch" "no branch is at fault" queue a
same "a red target lands nothing" "$B0" main_at
same "a red target bounces nothing" "0" count_lines "$LEDGER" bounce

clone core --core-paths '["db/**","src/auth"]'
branch a a.txt
branch schema db/schema.sql
branch c c.txt
expect_code 0 "a branch on a core path lands" "schema: landed" queue a schema c
same "a core branch is checked alone, between the others" '[["a"],["schema"],["c"]]' \
  jq -sc '[.[] | select(.event == "queue-check") | .branches]' "$LEDGER"
git -C "$REPO" switch -q -c moved main
mkdir -p "$REPO/lib"
git -C "$REPO" mv db/schema.sql lib/schema.sql
records moved "$(commit_all "$REPO" moved)"
git -C "$REPO" switch -q main
branch e e.txt
expect_code 0 "a rename out of a core path lands" "moved: landed" queue moved e
same "and counts as a change to it" '[["moved"],["e"]]' jq -sc '[.[] | select(.event == "queue-check") | .branches] | .[3:]' "$LEDGER"

# Each way to write the same path, read from the repo's root as git reads any pathspec.
for spec in '*.sql' 'db/*' './db' 'db'; do
  clone "spec-$(printf '%s' "$spec" | cksum | cut -d' ' -f1)" --core-paths "[\"$spec\"]"
  branch a a.txt
  branch schema db/schema.sql
  queue a schema > "$T/out" 2>&1 || true
  same "a core path written as $spec is matched" '[["a"],["schema"]]' \
    jq -sc '[.[] | select(.event == "queue-check") | .branches]' "$LEDGER"
done
CFG="$REPO/.git/eng-mode.json"
branch late db/late.sql
jq '.core_paths = ["/db/**"]' "$CFG" > "$T/cfg" && cp "$T/cfg" "$CFG"
B0="$(main_at)"
expect_code 1 "a core path git can't read stops the run" "whether it touches a core path is unknown" queue late
same "and lands nothing" "$B0" main_at

clone renamed --core-paths '["db/**"]'
mkdir "$REPO/lib"
printf '%s\n' 1 2 3 4 5 6 7 8 > "$REPO/lib/x.sql"
commit_all "$REPO" "add x.sql" > /dev/null
branch edit lib/x.sql "$(printf '%s\n' 1 2 3 4 5 6 7 8 9)"
mkdir "$REPO/db"
git -C "$REPO" mv lib/x.sql db/x.sql
commit_all "$REPO" "move x.sql into db" > /dev/null
branch a a.txt
expect_code 0 "an edit to a file the target has since moved into a core path lands" "edit: landed" queue edit a
same "and is checked alone" '[["edit"],["a"]]' jq -sc '[.[] | select(.event == "queue-check") | .branches]' "$LEDGER"

clone contained
branch a a.txt
git -C "$REPO" switch -q -c b a
printf 'b\n' > "$REPO/b.txt"
records b "$(commit_all "$REPO" b)"
git -C "$REPO" switch -q main
branch c c.txt
branch d d.txt
expect_code 0 "a branch another one of its batch holds counts as landed" "a: landed" queue b a c d
truth "the branches after it land" holds d
same "it is recorded as merged for the agent that built it" '["b-b","b-a","b-c","b-d"]' \
  jq -sc '[.[] | select(.event == "status" and .status == "merged") | .agent]' "$LEDGER"

clone ruling --size-cap 1
printf '%s\n' '[{"id":"d-size","outcome":"approved"}]' > "$T/decisions.json"
ENG_MODE_DECISIONS_CMD="$(jq -cn --arg f "$SCRIPTS/lib/fake-decisions" '[$f]')"
export ENG_MODE_DECISIONS_CMD FAKE_DECISIONS_LOG="$T/decisions.json"
for b in a b; do
  branch "$b" "$b.txt" "$(printf '%s\n' 1 2 3)"
  printf 'Ruling: size d-size\n' >> "$T/rev-$b"
done
branch c c.txt
expect_code 2 "1 ruling lands 1 branch, and the other that cites it is bounced" "already waived the size check for branch a" queue a b c
truth "the branch that used it landed" holds a
truth "the branch with no ruling landed" holds c
truth "the second one did not" lacks_branch b
unset ENG_MODE_DECISIONS_CMD FAKE_DECISIONS_LOG

clone conflict
branch a same.txt one
branch b same.txt two
branch c c.txt
expect_code 2 "a branch that conflicts with an earlier one is bounced once that one lands" "b: bounced" queue a b c
truth "the bounce names the conflict" grep -q '^b: bounced at .*: it conflicts with main at' "$T/out"
truth "the branches around the conflict landed" holds c

clone records
branch a a.txt
branch b b.txt
printf 'VERDICT: FAIL\n' > "$T/rev-b"
expect_code 2 "a branch with no passing review is bounced before any check" "not 'VERDICT: PASS'" queue b a
same "only the reviewed branch was checked" "1" runs
truth "the reviewed branch landed" holds a

clone unrun
branch a a.txt
B0="$(main_at)"
expect_code 1 "a check that never got a heavy slot lands nothing" "never ran" env EM_SLOTS=0 "$Q" "$REPO" a "$T/rev-a" -- "$CHECK"
same "main is where it was after the unrun check" "$B0" main_at
branch killed die.txt
expect_code 1 "a check killed by a signal lands nothing" "killed by signal 9" queue killed
same "main is where it was after the killed check" "$B0" main_at
expect_code 1 "a queue with no check command is refused" "no check command" "$Q" "$REPO" a "$T/rev-a" --
expect_code 1 "a branch with no review file is refused" "no review file" "$Q" "$REPO" a -- "$CHECK"
expect_code 1 "a branch given twice is refused" "given twice" queue a a
printf 'edit\n' >> "$REPO/base.txt"
expect_code 1 "uncommitted changes are refused before any check" "uncommitted changes" queue a
git -C "$REPO" checkout -q -- base.txt
expect_code 0 "the same branch lands once the check can run" "a: landed" queue a

clone moves
branch a a.txt
branch b b.txt
B0="$(main_at)"
printf '%s\n' '#!/bin/sh' "git -C '$REPO' branch -q -f b a" > "$T/hook"
chmod +x "$T/hook"
expect_code 1 "a branch that moves during the check lands nothing" "b moved during the check" queue a b
same "main is where it was after the branch moved" "$B0" main_at
clone moves2
branch a a.txt
printf '%s\n' '#!/bin/sh' "printf 'x\\n' > '$REPO/other.txt'" "git -C '$REPO' add other.txt" \
  "git -C '$REPO' commit -q -m other" > "$T/hook"
chmod +x "$T/hook"
expect_code 1 "a target that moves during the check lands nothing" "main moved during the check" queue a
truth "the branch did not land on the moved target" lacks_branch a

clone locked
branch a a.txt
printf '%s\n' '#!/bin/sh' ": > '$T/in-check'" "while [ ! -e '$T/go' ]; do sleep 0.1; done" > "$T/hook"
chmod +x "$T/hook"
queue a > "$T/first.out" 2>&1 &
FIRST=$!
BG="$FIRST"
wait_for "$T/in-check"
EM_LOCK_WAIT=1 expect_code 1 "a second queue on the clone is refused while the first runs" "another landing queue holds this clone" queue a
: > "$T/go"
truth "the first queue finishes" wait "$FIRST"
BG=""
truth "and lands its branch" holds a

clone signal
branch a a.txt
B0="$(main_at)"
rm -f "$T/in-check"
printf '%s\n' '#!/bin/sh' ": > '$T/in-check'" 'sleep 60' > "$T/hook"
chmod +x "$T/hook"
"$Q" "$REPO" a "$T/rev-a" -- "$CHECK" > "$T/sig.out" 2>&1 &
FIRST=$!
BG="$FIRST"
wait_for "$T/in-check"
kill -TERM "$FIRST"
expect_status 143 "a queue stopped by TERM says so in its status" "$FIRST"
BG=""
same "a stopped queue lands nothing" "$B0" main_at
truth "it leaves no lock" no_lock
same "it leaves no heavy slot held" "0" slots_held

finish 72
