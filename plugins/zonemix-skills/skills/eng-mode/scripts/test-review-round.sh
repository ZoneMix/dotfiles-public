#!/usr/bin/env bash
# test-review-round.sh: contract test for review-round.sh, run against scratch repos enrolled with
# enroll.sh and one ledger under one temp folder that it removes on exit, with ENG_MODE_DECISIONS_CMD
# naming lib/fake-decisions, which serves a scratch decisions log. TMPDIR points into that folder too, so the ledgers beside
# it are no temp folder's, which enroll.sh refuses.
# Usage: test-review-round.sh. Exits 1 unless every case passes.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RR="$HERE/review-round.sh"
ENROLL="$HERE/enroll.sh"
case "$(cd "${TMPDIR:-/tmp}" 2> /dev/null && pwd -P)/" in
  /tmp/* | /private/tmp/*) printf '%s: set TMPDIR to a folder outside /tmp, which a reboot empties and the scripts under test refuse\n' "$0" >&2 && exit 1 ;;
esac
T="$(mktemp -d "${TMPDIR:-/tmp}/review-round-test.XXXXXX")"
T="$(cd "$T" && pwd -P)"
trap 'wait 2> /dev/null || true; rm -rf "$T"' EXIT
mkdir "$T/systmp" && export TMPDIR="$T/systmp"
EXPECTED=206
pass=0
failed=0

ok_case() {
  printf 'PASS %s\n' "$1"
  pass=$((pass + 1))
}

bad_case() {
  printf 'FAIL %s: %s\n' "$1" "$2"
  failed=$((failed + 1))
}

# expect <ok|refused> <name> <phrase> CMD...: the exit status, and a phrase the output holds.
expect() {
  local want="$1" name="$2" phrase="$3" got
  shift 3
  if (cd / && "$@") > "$T/out" 2>&1; then got=ok; else got=refused; fi
  if [[ "$got" == "$want" ]] && { [[ -z "$phrase" ]] || grep -qF -- "$phrase" "$T/out"; }; then
    ok_case "$name"
  else
    bad_case "$name" "wanted $want with '$phrase', got $got: $(cat "$T/out")"
  fi
}

# same <name> <stdout> CMD...: the command succeeds and prints exactly the expected text.
same() {
  local name="$1" want="$2" got=""
  shift 2
  if got="$(cd / && "$@" 2> "$T/err")" && [[ "$got" == "$want" ]]; then
    ok_case "$name"
  else
    bad_case "$name" "wanted '$want', got '$got' $(cat "$T/err")"
  fi
}

truth() {
  local name="$1"
  shift
  if "$@"; then ok_case "$name"; else bad_case "$name" "condition failed: $*"; fi
}

has() { grep -qF -- "$1" "$2"; }

lacks() { ! grep -qF -- "$1" "$2"; }

quiet() { "$@" > /dev/null; }

git_repo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" -c user.email=t@example.invalid -c user.name=t -c commit.gpgsign=false \
    commit -q --allow-empty -m "$2"
}

REPO="$T/repo"
git_repo "$REPO" base
TIP="$(git -C "$REPO" rev-parse HEAD)"
git -C "$REPO" -c user.email=t@example.invalid -c user.name=t -c commit.gpgsign=false \
  commit -q --allow-empty -m second
TIP2="$(git -C "$REPO" rev-parse HEAD)"
SHORT="$(git -C "$REPO" rev-parse --short "$TIP")"
PLAIN="$T/plain"
git_repo "$PLAIN" plain
LEDGER="$T/records/ledger.jsonl"
mkdir "$T/empty-home"
ENG_MODE_DECISIONS_CMD="$(jq -cn --arg f "$HERE/lib/fake-decisions" '[$f]')"
export ENG_MODE_DECISIONS_CMD FAKE_DECISIONS_LOG="$T/decisions-log.json"
printf '%s\n' '[{"id":"dec-yes","outcome":"approved","resolved":"2026-12-22T12:29:25Z"},
  {"id":"dec-no","outcome":"declined"}, {"id":"dec-unused","outcome":"approved"},
  {"id":"dec-steer","outcome":"steered"}, {"id":"dec-steer","outcome":"approved"},
  {"id":"dec-unsteer","outcome":"approved"}, {"id":"dec-unsteer","outcome":"steered"}]' > "$FAKE_DECISIONS_LOG"
"$ENROLL" "$REPO" --ledger "$LEDGER" > /dev/null
CFG="$REPO/.git/eng-mode.json" B="$T/boundary.md" # a config from before max_rounds and require_repro
jq 'del(.max_rounds, .require_repro)' "$CFG" > "$T/old-cfg" && mv "$T/old-cfg" "$CFG"
printf '%s\n' '# Boundary' 'Inside: the lock and the retry.' '' 'Callers that keep the answer: none' \
  'Choices made after the critique: the retry bound is 3' '' '## Checklist' '' \
  '- lock-early: the lock is released before the write lands' \
  '- retry_bound2: every retry loop has a bound' '' '## Out of scope' '- not-an-id: network' > "$B"
NOCALLERS="$T/no-callers.md"
grep -v '^Callers that keep' "$B" > "$NOCALLERS"
NOCHOICES="$T/no-choices.md"
sed 's/^Choices made after the critique: .*/Choices made after the critique: /' "$B" > "$NOCHOICES"
BLANKCALLERS="$T/blank-callers.md"
sed 's/^Callers that keep the answer: .*/Callers that keep the answer:    /' "$B" > "$BLANKCALLERS"
UNFILLED="$T/unfilled-choices.md"
sed 's/^Choices made after the critique: .*/Choices made after the critique: <each choice no critic saw, or none>/' "$B" > "$UNFILLED"
NOLIST="$T/no-checklist.md"
printf '%s\n' '# Boundary' '- lock-early: listed outside the checklist' > "$NOLIST"
FIX="$T/fix-list.md"
printf '%s\n' '# Fix list' '1. release the lock after the write' > "$FIX"
BRIEF="$T/redesign.md"
printf '%s\n' '# Redesign' 'Drop the retry loop.' > "$BRIEF"
GONE="$T/gone-boundary.md"
cp "$B" "$GONE"
NARROW="$T/narrow-boundary.md"
printf '%s\n' '# Boundary' 'Callers that keep the answer: none' 'Choices made after the critique: none' \
  '## Checklist' '- retry_bound2: every retry loop has a bound' > "$NARROW"
CRLF="$T/crlf-boundary.md"
printf '%s\r\n' '# Boundary' 'Callers that keep the answer: none' 'Choices made after the critique: none' \
  '## Checklist' '- crlf-id: a checklist line ending in CR LF' '' \
  '## Later section' '- later-id: not on the checklist' > "$CRLF"

opn() { "$RR" open --repo "$REPO" --ticket "$1" --tip "$TIP" "${@:2}"; }

rec() { # <ticket> <round> <classes> <high> [verdict]
  "$RR" record --repo "$REPO" --ticket "$1" --round "$2" --reviewer cold-1 --classes "$3" \
    --high "$4" --medium 0 --low 0 --verdict "${5:-FAIL}" --tip "$TIP"
}

# recby <ticket> <round> <reviewer> <classes> <high> [verdict]
recby() {
  "$RR" record --repo "$REPO" --ticket "$1" --round "$2" --reviewer "$3" --classes "$4" \
    --high "$5" --medium 0 --low 0 --verdict "${6:-FAIL}" --tip "$TIP"
}

line() { jq -r --arg t "$1" --arg e "$2" "select(.ticket == \$t and .event == \$e) | $3" "$LEDGER"; }

expect refused "an unknown subcommand prints the usage" "Usage" "$RR" reopen --repo "$REPO"
expect refused "a repo that is not enrolled gets the enrol message" "enroll.sh" \
  "$RR" open --repo "$PLAIN" --ticket A --tip "$TIP"
expect refused "open needs --ticket" "--ticket" "$RR" open --repo "$REPO" --tip "$TIP"
expect refused "open refuses an unknown option" "--colour" opn A --colour red
expect refused "open refuses a tip that is not a commit" "not a commit" \
  "$RR" open --repo "$REPO" --ticket A --tip 0123456789abcdef0123456789abcdef01234567
expect refused "round 1 needs a boundary, and the refusal names the boundary command and the template" \
  "review-round.sh boundary --repo $REPO --ticket A --file <file> on a file written from eng-mode's templates/boundary.md" opn A
expect refused "a ruling does not pass the boundary stop" "boundary" opn A --ruling dec-yes
expect refused "boundary refuses a missing file" "does not exist" \
  "$RR" boundary --repo "$REPO" --ticket A --file "$T/none.md"
expect refused "boundary refuses a file with no checklist" "## Checklist" \
  "$RR" boundary --repo "$REPO" --ticket A --file "$NOLIST"
expect refused "boundary refuses a file with no callers line, naming it" "has no 'Callers that keep the answer: ' line" \
  "$RR" boundary --repo "$REPO" --ticket A --file "$NOCALLERS"
expect refused "boundary refuses a choices line with no value, naming it" "has no 'Choices made after the critique: ' line" \
  "$RR" boundary --repo "$REPO" --ticket A --file "$NOCHOICES"
expect refused "boundary refuses a callers line of only spaces, naming it" "has no 'Callers that keep the answer: ' line" \
  "$RR" boundary --repo "$REPO" --ticket A --file "$BLANKCALLERS"
expect refused "boundary refuses the template's unfilled placeholder, naming it" "has no 'Choices made after the critique: ' line" \
  "$RR" boundary --repo "$REPO" --ticket A --file "$UNFILLED"
truth "the refusals wrote no ledger line" [ ! -s "$LEDGER" ]
expect ok "boundary records a file with a checklist" "" \
  "$RR" boundary --repo "$REPO" --ticket A --file "$B" --agent lead
same "the boundary line holds the file and the given agent" "$B lead" line A boundary '"\(.file) \(.agent)"'

same "round 1 opens in review mode once a boundary exists" "round=1 mode=review" opn A
same "the review-open line holds the full tip and the default agent" "1 review $TIP coordinator" \
  line A review-open '"\(.round) \(.mode) \(.tip) \(.agent)"'
expect refused "a round opened and never recorded blocks the next open" "record --repo" opn A
expect refused "record refuses a round that was never opened" "never opened" rec A 2 other:x 1
expect refused "record refuses a tip other than the opened one" "$TIP" \
  "$RR" record --repo "$REPO" --ticket A --round 1 --reviewer cold-1 --classes other:x \
  --high 1 --medium 0 --low 0 --verdict FAIL --tip "$TIP2"
expect refused "record refuses a verdict other than PASS or FAIL" "PASS or FAIL" rec A 1 other:x 1 MAYBE
expect refused "record refuses a count that is not a whole number" "--high" rec A 1 other:x two
expect refused "record refuses PASS with highs" "PASS" rec A 1 other:x 2 PASS
expect refused "record refuses an empty other: class" "other:<text>" rec A 1 other: 1
truth "the refused records wrote no review line" [ -z "$(line A review .round)" ]
expect ok "record takes a short tip that names the opened commit" "" \
  "$RR" record --repo "$REPO" --ticket A --round 1 --reviewer cold-1 --classes 'other:x' \
  --high 3 --medium 0 --low 2 --verdict FAIL --tip "$SHORT"
same "the review line holds classes, counts and verdict" '["other:x"] 3 0 2 FAIL cold-1' \
  line A review '"\(.classes | tojson) \(.counts.high) \(.counts.medium) \(.counts.low) \(.verdict) \(.reviewer)"'
expect refused "record refuses a round already recorded" "already recorded" rec A 1 other:x 1
same "round 2 opens" "round=2 mode=review" opn A
expect refused "record refuses a class off the checklist" "not-an-id" rec A 2 not-an-id 2
expect ok "record takes checklist IDs and other: classes" "" rec A 2 'lock-early, other:y' 2
same "classes are trimmed" '["lock-early","other:y"]' line A review 'select(.round == 2) | .classes | tojson'
same "round 3 opens while highs shrink" "round=3 mode=review" opn A
expect ok "round 3 is recorded" "" rec A 3 retry_bound2 1
expect refused "three rounds without a fix list stop the fourth" "no fix list after the third" opn A
expect refused "fix-list refuses a missing file" "does not exist" \
  "$RR" fix-list --repo "$REPO" --ticket A --file "$T/none.md"
expect ok "fix-list records the fixed list" "" "$RR" fix-list --repo "$REPO" --ticket A --file "$FIX"
same "the round after the fix list is the verification pass" "round=4 mode=verification" opn A
expect ok "the verification round is recorded" "" rec A 4 other:z 0
expect refused "after the verification pass new findings are follow-ups" "follow-ups" opn A
truth "the stop says a redesign goes under a new ticket" has "new ticket" "$T/out"
truth "the stop says landing needs the verification PASS or a rounds ruling" has "rounds ruling" "$T/out"
expect refused "a fix list after the verification pass is refused with the stop that names the way on" \
  "verification pass, round 4, has opened" "$RR" fix-list --repo "$REPO" --ticket A --file "$FIX"
truth "the refused fix list does not send the caller to open a round that open refuses" \
  lacks "open the next round instead" "$T/out"
expect refused "review stays over after a second fix list is tried" "review of A is over" opn A
expect refused "a declined ruling does not pass a stop, naming its outcome" "shows decision dec-no as declined" \
  opn A --ruling dec-no
expect refused "a ruling missing from the log does not pass a stop" "dec-missing" opn A --ruling dec-missing
expect refused "two adjacent checklist IDs given as one class with a space are refused" "holds whitespace" \
  rec A 9 'lock-early retry_bound2' 1
same "a ruling approved after the log's last hour opens one round past the stop" "round=5 mode=review" \
  opn A --ruling dec-yes
same "the review-open line records the ruling" "dec-yes" line A review-open 'select(.round == 5) | .ruling'
expect ok "the ruled round is recorded" "" rec A 5 '' 0 PASS
expect refused "a ruling opens only one round" "already opened" opn A --ruling dec-yes
expect refused "with the command unset a ruling does not hold, and the refusal names both ways to set it" \
  "set ENG_MODE_DECISIONS_CMD, or write $T/empty-home/.config/eng-mode/decisions-command" env -u ENG_MODE_DECISIONS_CMD \
  HOME="$T/empty-home" "$RR" open --repo "$REPO" --ticket A --tip "$TIP" --ruling dec-steer
FAKE_DECISIONS_EXIT=3 expect refused "with the decision channel failing a ruling does not hold, and the refusal names its status" \
  "exited 3" opn A --ruling dec-steer
expect refused "a ruling approved and then steered does not pass a stop" "as steered, not approved" \
  opn A --ruling dec-unsteer
same "a ruling steered and then approved opens a round, since its newest entry wins" "round=6 mode=review" \
  opn A --ruling dec-steer

expect ok "ticket B boundary" "" "$RR" boundary --repo "$REPO" --ticket B --file "$B"
same "ticket B round 1" "round=1 mode=review" opn B
expect ok "ticket B round 1 finds lock-early" "" rec B 1 lock-early 3
same "ticket B round 2" "round=2 mode=review" opn B
expect ok "ticket B round 2 finds lock-early again" "" rec B 2 'lock-early,other:q' 1
expect refused "a checklist class found in two rounds stops the next" "lock-early" opn B
truth "the repeat stop names the check command" has "review-round.sh check" "$T/out"
truth "the repeat stop names the redesign command" has "review-round.sh redesign" "$T/out"
truth "the repeat stop names the fix list as the third answer" has "no check, redesign or fix list" "$T/out"
expect refused "check refuses a commit that is not in the repo" "not a commit" \
  "$RR" check --repo "$REPO" --ticket B --class lock-early --commit 0123456789abcdef
expect refused "check refuses a class off the checklist" "nope" \
  "$RR" check --repo "$REPO" --ticket B --class nope --commit "$TIP2"
expect ok "check records the class moved up to a check" "" \
  "$RR" check --repo "$REPO" --ticket B --class lock-early --commit "$TIP2"
same "the check line holds the full commit" "lock-early $TIP2" line B check '"\(.class) \(.commit)"'
same "a check after the repeat lets the next round open" "round=3 mode=review" opn B
expect ok "ticket B round 3 finds lock-early a third time" "" rec B 3 lock-early 0
expect refused "a class found again after its check stops again" "after round 3" opn B
expect refused "a ruling used on one ticket is refused on another" "already opened A round 5" \
  opn B --ruling dec-yes

expect ok "ticket C boundary" "" "$RR" boundary --repo "$REPO" --ticket C --file "$B"
same "ticket C round 1" "round=1 mode=review" opn C
expect ok "ticket C round 1 has 2 highs" "" rec C 1 lock-early 2
same "ticket C round 2" "round=2 mode=review" opn C
expect ok "ticket C round 2 has 3 highs" "" rec C 2 retry_bound2 3
expect refused "two rounds whose highs do not shrink stop the next" "did not shrink" opn C
truth "the highs stop is not a repeat stop" lacks "lock-early was found" "$T/out"
expect ok "ticket C fix list" "" "$RR" fix-list --repo "$REPO" --ticket C --file "$FIX"
same "a fix list clears the highs stop and opens the verification" "round=3 mode=verification" opn C

expect ok "ticket I boundary" "" "$RR" boundary --repo "$REPO" --ticket I --file "$B"
same "ticket I round 1" "round=1 mode=review" opn I
expect ok "ticket I round 1 has 2 highs" "" rec I 1 lock-early 2
same "ticket I round 2" "round=2 mode=review" opn I
expect ok "ticket I round 2 has 2 highs again" "" rec I 2 retry_bound2 2
expect refused "two rounds with equal highs stop the next" "did not shrink" opn I

expect ok "ticket L boundary" "" "$RR" boundary --repo "$REPO" --ticket L --file "$B"
for r in 1 2; do
  same "ticket L round $r" "round=$r mode=review" opn L
  expect ok "ticket L round $r finds 2 checklist classes and 1 high" "" rec L "$r" 'lock-early,retry_bound2' 1
done
expect ok "ticket L fix list" "" "$RR" fix-list --repo "$REPO" --ticket L --file "$FIX"
same "a fix list answers every class repeated before it, so its verification round opens" \
  "round=3 mode=verification" opn L
expect ok "ticket L verification round finds lock-early again" "" rec L 3 lock-early 0
expect refused "a class found again after the fix list is named past it" "lock-early was found in rounds 1,2,3" opn L
truth "a class the fix list answered and no later round found is not named" lacks "retry_bound2 was found" "$T/out"

expect ok "ticket M boundary" "" "$RR" boundary --repo "$REPO" --ticket M --file "$B"
same "ticket M round 1" "round=1 mode=review" opn M
expect ok "ticket M round 1 has no highs" "" rec M 1 other:m 0
same "ticket M round 2" "round=2 mode=review" opn M
expect ok "ticket M round 2 has 1 high" "" rec M 2 other:n 1
expect refused "highs that grow from 0 did not shrink, so they stop the next round" "(0, then 1)" opn M
expect ok "highs that grow from 0 make a fix list due" "" "$RR" fix-list --repo "$REPO" --ticket M --file "$FIX"
same "ticket M opens its verification round" "round=3 mode=verification" opn M

expect ok "ticket N boundary" "" "$RR" boundary --repo "$REPO" --ticket N --file "$B"
same "ticket N round 1" "round=1 mode=review" opn N
expect ok "ticket N round 1 first review" "" recby N 1 cold-1 lock-early 3
expect ok "a second reviewer adds a line to the round" "" recby N 1 cold-2 lock-early 0 PASS
same "the round holds 1 line per reviewer" $'cold-1\ncold-2' line N review 'select(.round == 1) | .reviewer'
expect refused "the same reviewer can't record a round twice" "already recorded" recby N 1 cold-1 other:x 0 PASS
same "a class 2 reviewers found in 1 round is no repeat" "round=2 mode=review" opn N
expect refused "a review line goes on the newest round only" "newest round" recby N 1 cold-3 other:x 0 PASS
expect ok "ticket N round 2 first review" "" recby N 2 cold-1 retry_bound2 2
expect ok "ticket N round 2 second review" "" recby N 2 cold-2 other:y 2
same "4 lines are 2 rounds, and the largest highs shrank from 3 to 2" "round=3 mode=review" opn N

expect ok "ticket O boundary" "" "$RR" boundary --repo "$REPO" --ticket O --file "$B"
for r in 1 2; do
  same "ticket O round $r" "round=$r mode=review" opn O
  for x in 0:a 2:b 0:c; do quiet recby O "$r" "cold-${x#*:}" "other:o${x#*:}$r" "${x%%:*}" 2> /dev/null || true; done
  truth "ticket O round $r holds 3 lines" [ "$(line O review "select(.round == $r) | .reviewer" | wc -l)" -eq 3 ]
done
expect refused "a round's highs are its largest line's, so 2 then 2 did not shrink" "(2, then 2)" opn O

expect ok "ticket P boundary" "" "$RR" boundary --repo "$REPO" --ticket P --file "$B"
for r in 1 2; do
  same "ticket P round $r" "round=$r mode=review" opn P
  expect ok "ticket P round $r finds lock-early" "" recby P "$r" cold-1 lock-early 1
done
expect ok "ticket P fix list" "" "$RR" fix-list --repo "$REPO" --ticket P --file "$FIX"
expect ok "a second reviewer of round 2 records after the fix list" "" recby P 2 cold-2 lock-early 1
same "a fix list covers its round's classes whenever a line names them" "round=3 mode=verification" opn P

expect ok "ticket Q boundary" "" "$RR" boundary --repo "$REPO" --ticket Q --file "$B"
for r in 1 2 3; do
  same "ticket Q round $r" "round=$r mode=review" opn Q
  quiet recby Q "$r" cold-1 "other:q$r" 0 2> /dev/null || true
done
expect ok "ticket Q fix list after 3 rounds" "" "$RR" fix-list --repo "$REPO" --ticket Q --file "$FIX"
expect ok "a second reviewer of round 3 records after the fix list" "" recby Q 3 cold-2 other:q4 0
same "a later line of round 3 leaves the fix list after the third" "round=4 mode=verification" opn Q

expect ok "ticket D boundary" "" "$RR" boundary --repo "$REPO" --ticket D --file "$B"
for r in 1 2; do
  same "ticket D round $r" "round=$r mode=review" opn D
  expect ok "ticket D round $r finds retry_bound2" "" rec D "$r" retry_bound2 0
done
expect refused "ticket D repeat stops round 3" "retry_bound2" opn D
expect refused "redesign refuses a missing brief" "does not exist" \
  "$RR" redesign --repo "$REPO" --ticket D --class retry_bound2 --file "$T/none.md"
expect ok "redesign records the smaller brief" "" \
  "$RR" redesign --repo "$REPO" --ticket D --class retry_bound2 --file "$BRIEF"
same "a redesign after the repeat lets the next round open" "round=3 mode=review" opn D

expect ok "ticket E boundary" "" "$RR" boundary --repo "$REPO" --ticket E --file "$B"
for r in 1 2; do
  same "ticket E round $r" "round=$r mode=review" opn E
  expect ok "ticket E round $r finds other:flaky" "" rec E "$r" other:flaky 0
done
same "an other: class found twice does not stop a round" "round=3 mode=review" opn E --ruling dec-unused
truth "it warns on stderr instead" has "warning: other:flaky" "$T/err"
truth "an unneeded ruling is named as unused" has "dec-unused" "$T/err"
same "an unneeded ruling is not recorded" "null" line E review-open 'select(.round == 3) | .ruling'

expect ok "ticket F boundary" "" "$RR" boundary --repo "$REPO" --ticket F --file "$GONE"
same "ticket F round 1" "round=1 mode=review" opn F
expect ok "ticket F round 1 recorded" "" rec F 1 lock-early 1
rm "$GONE"
expect refused "a boundary file that was deleted stops round 2" "no longer exists" opn F
expect refused "a checklist whose file is gone validates no new class" "no longer exists" \
  "$RR" check --repo "$REPO" --ticket F --class retry_bound2 --commit "$TIP"

expect ok "ticket H boundary" "" "$RR" boundary --repo "$REPO" --ticket H --file "$B"
for r in 1 2; do
  same "ticket H round $r" "round=$r mode=review" opn H
  expect ok "ticket H round $r finds lock-early" "" rec H "$r" lock-early 0
done
expect ok "ticket H boundary is replaced by one without lock-early" "" \
  "$RR" boundary --repo "$REPO" --ticket H --file "$NARROW"
expect refused "the repeat stop still holds after the boundary drops the class" "lock-early" opn H
expect ok "check takes a class the ticket's reviews hold" "" \
  "$RR" check --repo "$REPO" --ticket H --class lock-early --commit "$TIP2"
expect ok "redesign takes a class the ticket's reviews hold" "" \
  "$RR" redesign --repo "$REPO" --ticket H --class lock-early --file "$BRIEF"
same "the check clears the repeat stop" "round=3 mode=review" opn H

for t in K LOPEN LFAIL LND LUP G; do quiet "$RR" boundary --repo "$REPO" --ticket "$t" --file "$B"; done
expect refused "a fix list before any round is refused" "after three rounds" \
  "$RR" fix-list --repo "$REPO" --ticket K --file "$FIX"
same "ticket K round 1" "round=1 mode=review" opn K
expect refused "a ruling does not pass the unrecorded-round stop" "never recorded" opn K --ruling dec-yes
expect refused "record refuses findings with no class" "name each finding's class" rec K 1 '' 1
expect refused "record refuses a checklist class with whitespace" "whitespace" rec K 1 'lock early' 1
expect refused "record refuses a class with a newline" "newline" rec K 1 "other:a"$'\n'"b" 1
expect ok "ticket K round 1 recorded" "" rec K 1 other:k 1
expect refused "a fix list after one round is refused" "after three rounds" \
  "$RR" fix-list --repo "$REPO" --ticket K --file "$FIX"

expect ok "a boundary with CR LF line ends records" "" "$RR" boundary --repo "$REPO" --ticket J --file "$CRLF"
same "ticket J round 1" "round=1 mode=review" opn J
expect refused "a section after the checklist adds no IDs" "later-id" rec J 1 later-id 1
expect ok "a CR LF checklist ID is a class" "" rec J 1 crlf-id 1

# land <ticket> <tip> <reviewer> <verdict> [high]: a land review of a land branch tip.
land() {
  "$RR" land --repo "$REPO" --ticket "$1" --tip "$2" --reviewer "$3" --high "${5:-0}" --medium 0 --low 1 --verdict "$4"
}
expect refused "land refuses a ticket with no round" "has not passed" land LNONE "$TIP2" cold-1 PASS
quiet opn LOPEN
expect refused "land refuses a ticket whose newest round has no review line" "has not passed" land LOPEN "$TIP2" cold-1 PASS
same "ticket LFAIL round 1" "round=1 mode=review" opn LFAIL
quiet rec LFAIL 1 other:x 1
expect refused "land refuses a ticket whose newest round failed" "has not passed" land LFAIL "$TIP2" cold-1 PASS
same "ticket LND round 1" "round=1 mode=review" opn LND
expect ok "ticket LND round 1 passes" "" rec LND 1 '' 0 PASS
expect refused "land refuses a PASS that carries highs" "high" land LND "$TIP2" cold-1 PASS 1
expect ok "land records a land review of a tip that descends from the passed round's tip" \
  "PASS" land LND "$TIP2" cold-1 PASS
same "the land-review line holds the tip, reviewer, counts and verdict" "$TIP2 cold-1 0 0 1 PASS coordinator" \
  line LND land-review '"\(.tip) \(.reviewer) \(.counts.high) \(.counts.medium) \(.counts.low) \(.verdict) \(.agent)"'
expect refused "land refuses a second land review of the tip from the same reviewer" "already recorded" \
  land LND "$TIP2" cold-1 FAIL
expect ok "another reviewer may record a land review of the same tip" "FAIL" land LND "$TIP2" cold-2 FAIL
expect ok "the same reviewer may record a land review of another tip" "PASS" land LND "$TIP" cold-1 PASS
same "a land review opens no round, so the next open is round 2" "round=2 mode=review" opn LND
"$RR" open --repo "$REPO" --ticket LUP --tip "$TIP2" > /dev/null
quiet "$RR" record --repo "$REPO" --ticket LUP --round 1 --reviewer cold-1 --classes '' --high 0 --medium 0 \
  --low 0 --verdict PASS --tip "$TIP2"
expect refused "land refuses a tip that does not descend from the passed round's tip" "does not descend from $TIP2" \
  land LUP "$TIP" cold-1 PASS
same "the refused land reviews wrote no land-review line" "3" \
  jq -s '[.[] | select(.event == "land-review")] | length' "$LEDGER"

REPO3="$T/repo3"
git_repo "$REPO3" third
LEDGER3="$T/records3/ledger.jsonl"
"$ENROLL" "$REPO3" --ledger "$LEDGER3" > /dev/null
printf '%s\n' '{"v":1,"event":"status","agent":"a"}' 'not json' > "$LEDGER3"
TIP3="$(git -C "$REPO3" rev-parse HEAD)"
expect refused "open under the lock refuses a ledger jq can't read" "could not read the ledger" \
  "$RR" open --repo "$REPO3" --ticket Z --tip "$TIP3"
truth "a refusal inside a subshell under the lock leaves no lock" [ ! -e "$LEDGER3.lock" ]
truth "it appends nothing to the unreadable ledger" [ "$(wc -l < "$LEDGER3")" -eq 2 ]

pids=()
for i in 1 2 3; do
  "$RR" open --repo "$REPO" --ticket G --tip "$TIP" > "$T/race-$i.out" 2>&1 &
  pids+=("$!")
done
won=0
for p in "${pids[@]}"; do if wait "$p"; then won=$((won + 1)); fi; done
truth "of three racing opens exactly one wins" [ "$won" -eq 1 ]
same "the race left one review-open line" "1" jq -s '[.[] | select(.ticket == "G" and .event == "review-open")] | length' "$LEDGER"
truth "no lock is left behind" [ ! -e "$LEDGER.lock" ]
truth "every ledger line is one JSON object with v, time, event and agent" quiet jq -se \
  'all(.[]; .v == 1 and (.time | test("Z$")) and (.event | type) == "string" and (.agent | type) == "string")' "$LEDGER"

printf '%s of %s passed, %s failed\n' "$pass" "$EXPECTED" "$failed"
[[ "$failed" -eq 0 && "$pass" -eq "$EXPECTED" ]]
