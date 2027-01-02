#!/usr/bin/env bash
# test-review-round-cap.sh: contract test for the review cap and the live repro of review-round.sh,
# and for the enroll.sh options that set them, run against scratch clones. It shows that a new
# enrolment stops at 2 rounds and refuses a high with no repro, that a config with neither key keeps
# 3 rounds and needs none, and that a forced re-enrolment changes neither unasked. Scratch setup and
# case helpers come from lib/test-cases.sh, since test-review-round.sh may not grow.
# Usage: test-review-round-cap.sh. Exits 1 unless every case passes.
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
RR="$SCRIPTS/review-round.sh"
B="$T/boundary.md" FIX="$T/fix.md" REPRO="$T/repro.txt"
printf '%s\n' '# Boundary' 'Callers that keep the answer: none' 'Choices made after the critique: none' \
  '## Checklist' '- lock-early: the lock is released before the write lands' > "$B"
printf '%s\n' '# Fix list' '1. release the lock after the write' > "$FIX"
printf '%s\n' '$ make test' 'lock released before write' 'exit 1' > "$REPRO"

# clone <name>: makes and enrols a scratch clone, setting REPO, LEDGER, CFG and TIP.
clone() {
  REPO="$T/$1" LEDGER="$T/records-$1/ledger.jsonl" CFG="$T/$1/.git/eng-mode.json"
  new_repo "$REPO"
  TIP="$(git -C "$REPO" rev-parse HEAD)"
  "$ENROLL" "$REPO" --ledger "$LEDGER" "${@:2}" > "$T/enrolled"
}
opn() { "$RR" open --repo "$REPO" --ticket "$1" --tip "$TIP"; }
# rec <ticket> <round> <class> <high> [record options]
rec() {
  "$RR" record --repo "$REPO" --ticket "$1" --round "$2" --reviewer cold --classes "$3" --high "$4" \
    --medium 0 --low 0 --verdict FAIL --tip "$TIP" "${@:5}"
}
boundary() { "$RR" boundary --repo "$REPO" --ticket "$1" --file "$B"; }
keys() { jq -c '[.max_rounds, .require_repro, .core_paths]' "$CFG"; }

clone fresh
same "a new enrolment writes 2 rounds and a needed repro" '[2,true,null]' keys
truth "the enrolment says so" grep -qF "Review stops after 2 rounds, then 1 fix list and 1 verification pass, and a high needs a --repro file" "$T/enrolled"
boundary A
same "round 1 opens" "round=1 mode=review" opn A
expect refused "a high with no repro is refused, naming the option" "has no --repro" rec A 1 other:x 2
expect refused "a missing repro file is refused" "is missing or empty" rec A 1 other:x 2 --repro "$T/none.txt"
: > "$T/empty.txt"
expect refused "an empty repro file is refused" "is missing or empty" rec A 1 other:x 2 --repro "$T/empty.txt"
printf '%s\n' 'the lock looks wrong to me' > "$T/opinion.txt"
expect refused "a repro with no command line is refused" "has no '\$ <command>' line" rec A 1 other:x 2 --repro "$T/opinion.txt"
printf '%s\n' '$ make test' '' > "$T/silent.txt"
expect refused "a repro with a command and no output is refused" "at least 1 line of output" rec A 1 other:x 2 --repro "$T/silent.txt"
expect refused "multiple output lines from 1 command cannot cover 2 highs" "1 of 2" rec A 1 other:x 2 --repro "$REPRO"
printf '%s\r\n' '$ make test' '  ' '$ make check' 'exit 1' > "$T/partial.txt"
expect refused "a silent command cannot share output with the next command" "1 of 2" rec A 1 other:x 2 --repro "$T/partial.txt"
same "the refused records wrote no review line" "0" count_lines "$LEDGER" review
printf '%s\r\n' '$ make check' 'exit 1' >> "$REPRO"
expect ok "2 commands with output cover 2 highs" "recorded round 1 of A: FAIL" rec A 1 other:x 2 --repro "$REPRO"
KEPT="$(jq -r 'select(.event == "review") | .repro' "$LEDGER")"
rm "$REPRO"
truth "the repro is kept beside the ledger after its file is gone" grep -qF 'lock released before write' "$KEPT"
matches "the review line names the kept copy by its hash" "^$T/records-fresh/repros/[0-9a-f]{64}\.txt$" "$KEPT"
same "a second reviewer may name the kept copy itself" "recorded round 1 of A: FAIL" \
  "$RR" record --repo "$REPO" --ticket A --round 1 --reviewer second --classes other:x --high 1 --medium 0 --low 0 \
  --verdict FAIL --tip "$TIP" --repro "$KEPT"
truth "and the kept copy still holds the run" grep -qF 'lock released before write' "$KEPT"
printf '%s\n' '$ make test' 'exit 1' > "$REPRO"
same "round 2 opens" "round=2 mode=review" opn A
expect ok "a round with no high needs no repro" "" rec A 2 other:y 0
expect refused "a third round is refused with no fix list" "rounds 1,2 of A are recorded with no fix list after the second" opn A
expect ok "a fix list is due after 2 rounds" "" "$RR" fix-list --repo "$REPO" --ticket A --file "$FIX"
same "the round after it is the verification pass" "round=3 mode=verification" opn A
expect ok "the verification pass is recorded" "" rec A 3 other:z 0
expect refused "review is over after the verification pass" "review of A is over" opn A
boundary C
expect refused "a fix list before 2 rounds is refused, naming the cap" "a fix list comes after two rounds" \
  "$RR" fix-list --repo "$REPO" --ticket C --file "$FIX"

# A land review: ticket L's round 1 passed, and its land branch is reviewed next.
boundary L
opn L > /dev/null
"$RR" record --repo "$REPO" --ticket L --round 1 --reviewer cold --classes '' --high 0 --medium 0 --low 0 --verdict PASS --tip "$TIP" > /dev/null
land() {
  "$RR" land --repo "$REPO" --ticket L --tip "$TIP" --reviewer "$1" --high "$2" --medium 0 --low 0 --verdict "$3" "${@:4}"
}
expect refused "a land review with a high and no repro is refused too" "has no --repro" land one 1 FAIL
expect refused "a land review needs evidence for every high" "1 of 3" land one 3 FAIL --repro "$REPRO"
same "and writes no line" "0" count_lines "$LEDGER" land-review
expect ok "with a repro it is recorded" "recorded the land review" land one 1 FAIL --repro "$REPRO"
same "and its line names the kept copy" "true" jq -s '[.[] | select(.event == "land-review")] | last | .repro | test("/repros/[0-9a-f]{64}.txt$")' "$LEDGER"
expect ok "a clean land review needs none" "recorded the land review" land two 0 PASS

jq '.max_rounds = "many"' "$CFG" > "$T/cfg" && mv "$T/cfg" "$CFG"
expect refused "a max_rounds that is no number refuses the round instead of lifting the cap" "not a whole number above 0" opn C

clone old
jq 'del(.max_rounds, .require_repro)' "$CFG" > "$T/cfg" && mv "$T/cfg" "$CFG"
boundary D
for r in 1 2 3; do
  same "a config with no key opens round $r" "round=$r mode=review" opn D
  expect ok "it records a high in round $r with no repro" "" rec D "$r" "other:d$r" "$((4 - r))"
done
expect refused "it stops the fourth round" "no fix list after the third" opn D
"$ENROLL" "$REPO" --ledger "$LEDGER" --force --max-open 7 > "$T/enrolled"
same "a forced re-enrolment adds neither key" '[null,null,null]' keys
truth "and says the clone keeps 3 rounds" grep -qF "Review stops after 3 rounds, then 1 fix list and 1 verification pass, and a high needs no --repro file" "$T/enrolled"
"$ENROLL" "$REPO" --ledger "$LEDGER" --force --max-rounds 1 --require-repro on --core-paths '["db/**","src/auth"]' > /dev/null
same "the options set the 3 keys" '[1,true,["db/**","src/auth"]]' keys
"$ENROLL" "$REPO" --ledger "$LEDGER" --force > /dev/null
same "a later forced re-enrolment keeps them" '[1,true,["db/**","src/auth"]]' keys
boundary F
same "with max_rounds 1 the first round opens" "round=1 mode=review" opn F
rec F 1 other:f 1 --repro "$REPRO" > /dev/null
expect refused "and the second is refused" "no fix list after the first" opn F
expect refused "enroll refuses a core path with a leading /" "read from the repo's root, so drop its leading /" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --force --core-paths '["base.txt","/db/**"]'
expect refused "enroll refuses a core path git can't read" "git can't read the core path '../db'" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --force --core-paths '["../db"]'
expect ok "enroll warns about a core path that matches no tracked file" "the core path src/auth matches no tracked file" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --force --core-paths '["db/**","src/auth","*.txt"]'
lacks "and not about one that does" "the core path *.txt"
"$ENROLL" "$REPO" --ledger "$LEDGER" --force --core-paths '["db/**","src/auth"]' > /dev/null 2>&1
expect refused "enroll refuses a max_rounds of 0" "--max-rounds must be a whole number above 0" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --force --max-rounds 0
expect refused "enroll refuses a require-repro that is not on or off" "--require-repro is on or off" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --force --require-repro maybe
expect refused "enroll refuses core paths that are not an array of strings" "--core-paths must be a JSON array of strings" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --force --core-paths 'src/auth'
same "the refused enrolments left the config alone" '[1,true,["db/**","src/auth"]]' keys


printf '{"v": 1, "max_rounds": \n' > "$CFG"
expect ok "a forced re-enrolment over a config it can't read says what is lost" "could not be read, so its core paths" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --force
same "and takes a new enrolment's limits, not the loose old ones" '[2,true,null]' keys

finish 54
