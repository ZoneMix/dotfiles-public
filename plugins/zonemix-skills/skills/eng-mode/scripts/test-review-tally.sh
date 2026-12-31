#!/usr/bin/env bash
# test-review-tally.sh: contract test for review-tally.sh, run against a scratch clone and ledger
# that lib/test-cases.sh makes and removes.
# Usage: test-review-tally.sh. Exits 1 unless every case passes.
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
TALLY="$SCRIPTS/review-tally.sh"
REPO="$T/t/repo"
LEDGER="$T/records/ledger.jsonl"
new_repo "$REPO"

# review <ticket> <round> <classes as a JSON array> [findings]: appends a review line to the scratch
# ledger, with 1 medium unless findings is 0.
review() {
  jq -nc --arg t "$1" --argjson n "$2" --argjson c "$3" --argjson m "${4:-1}" \
    '{v: 1, time: "2026-12-23T00:00:00Z", event: "review", agent: "coordinator", ticket: $t, round: $n,
      reviewer: "cold", classes: $c, counts: {high: 0, medium: $m, low: 0}, verdict: "FAIL", tip: "0"}' >> "$LEDGER"
}

check() {
  jq -nc --arg t "$1" --arg c "$2" \
    '{v: 1, time: "2026-12-23T00:00:00Z", event: "check", agent: "coordinator", ticket: $t, class: $c, commit: "0"}' >> "$LEDGER"
}

redesign() {
  jq -nc --arg t "$1" --arg c "$2" \
    '{v: 1, time: "2026-12-23T00:00:00Z", event: "redesign", agent: "coordinator", ticket: $t, class: $c, file: "/b.md"}' >> "$LEDGER"
}

row() { awk -F'\t' -v c="$1" '$1 == c { print $2, $3, $4 }' "$T/out"; }
top() { cut -f1 "$T/out" | head -n "$1"; }

expect refused "tally refuses a clone that is not enrolled" "enroll.sh" "$TALLY" --repo "$REPO"
"$ENROLL" "$REPO" --ledger "$LEDGER" > /dev/null
expect refused "tally refuses an option it does not know, with its usage" "usage" "$TALLY" --repo "$REPO" --ticket A
expect refused "tally refuses a minimum that is not a whole number" "whole number" "$TALLY" --repo "$REPO" --min-tickets 0
expect refused "tally refuses a ledger file that does not exist, naming the next step" "record a review" "$TALLY" --repo "$REPO"
: > "$LEDGER"
expect ok "tally of an empty ledger prints nothing" "" "$TALLY" --repo "$REPO"
same "the empty tally has no lines" "" cat "$T/out"

review A 1 '["race", "docs"]'
review A 2 '["race"]'
review B 1 '["other:race", "lonely"]'
check B docs
review C 1 '["docs", "held-class"]'
check C held-class
review D 1 '["race"]'
review E 1 '["first-check"]'
check E first-check
review F 1 '["first-check"]'
check F first-check
review G 1 '["after-tickets"]'
check G after-tickets
review H 1 '["after-tickets"]'
review H 2 '["after-tickets"]'
review I 1 '["other:spelled"]'
check I other:spelled
review J 1 '["spelled"]'
review K 1 '["own-ticket"]'
review L 1 '["own-ticket"]'
check K own-ticket
review K 2 '["own-ticket"]'
review M 1 '["rebuilt"]'
review N 1 '["rebuilt"]'
redesign M rebuilt
review S 1 '["rebuilt-again"]'
redesign S rebuilt-again
review S 2 '["rebuilt-again"]'
review U 1 '["rebuilt-again"]'
review O 1 '["both"]'
redesign O both
check O both
review P 1 '["both"]'
review Q 1 '["quiet"]' 0
review R 1 '["quiet"]' 0

expect ok "tally runs" "" "$TALLY" --repo "$REPO"
same "a class in 3 tickets with no check is unchecked, with its tickets and rounds" "3 4 unchecked" row race
same "a class found after its first check recurs, naming how many tickets" "2 2 recurs:1" row docs
same "a class in 1 ticket is left out by default" "" row lonely
same "classes are sorted by tickets, most first, then by name" "$(printf 'race\nafter-tickets')" top 2
same "recurrence counts from the first check line, not the last" "2 2 recurs:1" row first-check
same "recurrence counts tickets, not review lines" "2 3 recurs:1" row after-tickets
same "a check line spelled other:x holds class x" "2 2 recurs:1" row spelled
same "a recurrence in the ticket that wrote the check is not counted" "2 3 held" row own-ticket
same "a class with a redesign line, no check line and no other ticket after it is redesigned" "2 2 redesigned" row rebuilt
same "a class another ticket finds after its redesign line recurs, so it goes to the trigger" "2 3 recurs:1" row rebuilt-again
same "a check line rules over a redesign line" "2 2 recurs:1" row both
same "a review line with 0 findings names no class" "" row quiet
expect ok "tally takes a lower minimum" "" "$TALLY" --repo "$REPO" --min-tickets 1
same "a class with no review line after its check is held" "1 1 held" row held-class
same "the lower minimum lists the 1-ticket class" "1 1 unchecked" row lonely
same "the lower minimum still leaves out a class found by no review" "" row quiet

BAD="$T/t/bad"
new_repo "$BAD"
"$ENROLL" "$BAD" --ledger "$T/records/bad.jsonl" > /dev/null
printf '{"v": 1, "event": "review", "classes": [\n' > "$T/records/bad.jsonl"
expect refused "tally refuses a ledger line jq cannot read, saying what to do" "remove that line" "$TALLY" --repo "$BAD"

finish 24
