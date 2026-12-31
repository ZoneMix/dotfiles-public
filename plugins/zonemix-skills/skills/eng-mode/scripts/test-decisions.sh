#!/usr/bin/env bash
# test-decisions.sh: contract test for lib/decisions.sh, the readers of the owner's decisions,
# sourced through lib/eng-mode-lib.sh as every script sources them, with ENG_MODE_DECISIONS_CMD
# naming lib/fake-decisions, which serves a scratch decisions log. HOME is a scratch folder, so no
# case reads the real home's decisions-command file.
# Usage: test-decisions.sh. Exits 1 unless every case passes.
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
LIB="$SCRIPTS/lib/eng-mode-lib.sh"
FAKE="$SCRIPTS/lib/fake-decisions"

# lib FUNCTION ARGS...: one library call in a fresh subshell, the way a sourcing script makes it.
lib() {
  # shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
  (. "$LIB" && "$@")
}

# unset_in <home> FUNCTION ARGS...: one library call with ENG_MODE_DECISIONS_CMD unset and HOME at <home>.
unset_in() {
  # shellcheck disable=SC2016 # the program is for bash -c
  env -u ENG_MODE_DECISIONS_CMD HOME="$1" bash -c '. "$1" && shift && "$@"' _ "$LIB" "${@:2}"
}

argv_of() { jq -cn '$ARGS.positional' --args "$@"; }

# home_with <name> <content>: prints a scratch home whose decisions-command file holds the content.
home_with() {
  mkdir -p "$T/$1/.config/eng-mode"
  printf '%s' "$2" > "$T/$1/.config/eng-mode/decisions-command"
  printf '%s\n' "$T/$1"
}

CMD="$(argv_of "$FAKE")"
mkdir "$T/home" "$T/empty-home"
export HOME="$T/home" ENG_MODE_DECISIONS_CMD="$CMD" FAKE_DECISIONS_LOG="$T/decisions-log.json"
printf '%s\n' '[{"id":"dec-old","outcome":"approved","resolved":"2026-11-02T09:00:00Z"},
  {"id":"dec-yes","outcome":"approved"}, {"id":"dec-no","outcome":"declined"},
  {"id":"dec-no-2","outcome":"approved"}, {"id":"dec-void","outcome":"approved"},
  {"id":"dec-void","outcome":"void"}, {"id":"dec-late","outcome":"approved","resolved":"2026-12-22T12:29:25Z"},
  {"id":"dec-steer","outcome":"steered"}, {"id":"dec-steer","outcome":"approved"},
  {"id":"dec-unsteer","outcome":"approved"}, {"id":"dec-unsteer","outcome":"steered"}]' > "$FAKE_DECISIONS_LOG"
STEER='{"id":"dec-steer","outcome":"approved"}'

REV="$T/review.md"
printf '%s\n' 'VERDICT: PASS' 'Ticket: T-1' 'Round: 2' 'Ruling: size dec-yes' 'Ruling: rounds dec-no' \
  'Ruling: report dec-missing' 'Ruling: other dec-yes' > "$REV"
expect ok "a ruling that is approved holds" "" lib em_ruling_ok size "$REV"
expect refused "a ruling that is declined does not hold" "" lib em_ruling_ok rounds "$REV"
expect refused "a ruling whose ID is not in the log does not hold" "" lib em_ruling_ok report "$REV"
printf '%s\n' 'VERDICT: PASS' 'Ruling: rounds dec-yes' 'Ruling: report dec-void' 'Ruling: size dec-old' > "$T/r2.md"
printf '%s\n' 'VERDICT: PASS' 'Ruling: rounds dec-yes' > "$T/r3.md"
expect refused "a ruling for one rule waives no other" "" lib em_ruling_ok size "$T/r3.md"
expect ok "a ruling answered weeks before the others holds" "" lib em_ruling_ok size "$T/r2.md"
expect refused "a ruling voided later does not hold" "" lib em_ruling_ok report "$T/r2.md"
expect refused "an unknown rule is refused by name" "size, rounds or report" lib em_ruling_ok other "$REV"
same "em_ruling_id prints the approved decision for the rule" "dec-yes" lib em_ruling_id size "$REV"
printf '%s\n' 'VERDICT: PASS' 'Ruling: report dec-no' 'Ruling: report dec-late' > "$T/r4.md"
same "em_ruling_id skips a declined ruling and prints the approved one after it" "dec-late" \
  lib em_ruling_id report "$T/r4.md"
expect ok "em_decision_ok holds an approved decision" "" lib em_decision_ok dec-yes
expect refused "em_decision_ok refuses a declined decision, though an approved ID contains its ID" "" \
  lib em_decision_ok dec-no
expect ok "a decision approved after the log's last hour holds" "" lib em_decision_ok dec-late
expect refused "a decision voided after its approval does not hold" "" lib em_decision_ok dec-void
expect ok "a decision steered and then approved holds, since its newest entry wins" "" lib em_decision_ok dec-steer
expect refused "a decision approved and then steered does not hold" "" lib em_decision_ok dec-unsteer
same "em_decision_record prints the decision's newest entry" "$STEER" lib em_decision_record dec-steer
same "em_decision_record prints nothing for a decision the log does not hold" "" lib em_decision_record dec-none
expect_code 2 "with the command unset no decision holds, and the refusal names both ways to set it" \
  "set ENG_MODE_DECISIONS_CMD, or write $T/empty-home/.config/eng-mode/decisions-command" \
  unset_in "$T/empty-home" em_decision_ok dec-yes
FAKE_DECISIONS_EXIT=3 expect_code 2 "with the decision channel failing no decision holds, and the refusal names its status" \
  "the owner's decision channel exited 3" lib em_decision_ok dec-yes
FAKE_DECISIONS_EXIT=3 expect_code 2 "with the decision channel failing no ruling holds, and the refusal names its status" \
  "exited 3" lib em_ruling_ok size "$REV"

LINE="$(home_with h-line "$CMD"$'\n')"
same "with the variable unset the file's line is read" "$STEER" unset_in "$LINE" em_decision_record dec-steer
HOME="$LINE" ENG_MODE_DECISIONS_CMD='' same "an empty variable falls through to the file's line" "$STEER" \
  lib em_decision_record dec-steer
OTHER="$(home_with h-other "$(argv_of "$T/no-such-command")"$'\n')"
HOME="$OTHER" same "the variable wins over the file" "$STEER" lib em_decision_record dec-steer
HOME="$LINE" ENG_MODE_DECISIONS_CMD='[]' expect refused "an empty array in the variable is refused, naming the variable" \
  "ENG_MODE_DECISIONS_CMD must hold" lib em_decision_record dec-yes
HOME="$LINE" ENG_MODE_DECISIONS_CMD="$(argv_of "$FAKE" | jq -c '. + [1]')" expect refused \
  "a member that is no string is refused, naming the variable" "ENG_MODE_DECISIONS_CMD must hold" \
  lib em_decision_record dec-yes
REL="$(home_with h-rel '["fake-decisions"]'$'\n')"
expect refused "a relative first word in the file is refused, naming the file" \
  "$REL/.config/eng-mode/decisions-command must hold" unset_in "$REL" em_decision_record dec-yes
TWO="$(home_with h-two "$CMD"$'\n'"$CMD"$'\n')"
expect refused "a file of 2 lines is refused, naming the file" \
  "$TWO/.config/eng-mode/decisions-command must hold 1 line" unset_in "$TWO" em_decision_record dec-yes
NONE="$(home_with h-none '')"
expect refused "an empty file is refused, naming the file" \
  "$NONE/.config/eng-mode/decisions-command is empty" unset_in "$NONE" em_decision_record dec-yes
SHUT="$(home_with h-shut "$CMD"$'\n')"
chmod 000 "$SHUT/.config/eng-mode/decisions-command"
expect refused "a file that cannot be read is refused, naming the file" \
  "$SHUT/.config/eng-mode/decisions-command can't be read" unset_in "$SHUT" em_decision_record dec-yes
mkdir "$T/elsewhere"
ln -s "$LIB" "$T/elsewhere/eng-mode-lib.sh"
# shellcheck disable=SC2016 # the program is for bash -c
same "the lib sourced through a link in another folder finds its decision readers" "$STEER" \
  bash -c '. "$1" && em_decision_record dec-steer' _ "$T/elsewhere/eng-mode-lib.sh"

for h in h-dir h-dangle h-link; do mkdir -p "$T/$h/.config/eng-mode"; done
mkdir "$T/h-dir/.config/eng-mode/decisions-command"
ln -s "$T/no-such-file" "$T/h-dangle/.config/eng-mode/decisions-command"
ln -s "$LINE/.config/eng-mode/decisions-command" "$T/h-link/.config/eng-mode/decisions-command"
expect refused "a folder at the file's path is refused as no regular file" \
  "$T/h-dir/.config/eng-mode/decisions-command is not a regular file" unset_in "$T/h-dir" em_decision_record dec-yes
expect refused "a dangling link at the file's path is refused as no regular file" \
  "$T/h-dangle/.config/eng-mode/decisions-command is not a regular file" \
  unset_in "$T/h-dangle" em_decision_record dec-yes
same "a link to a regular file at the file's path is read" "$STEER" unset_in "$T/h-link" em_decision_record dec-steer
HOME="$LINE" ENG_MODE_DECISIONS_CMD="${CMD%]},\"a\\u0085b\"]" expect refused \
  "a C1 control character inside a member is refused, naming the variable" "ENG_MODE_DECISIONS_CMD must hold" \
  lib em_decision_record dec-yes

# recorder <path>: a decision command that writes each argument it got, 1 per line, to the file
# REC_OUT names, and prints an empty log.
recorder() {
  mkdir -p "$(dirname "$1")"
  # shellcheck disable=SC2016 # the lines are the recorder's own program
  printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$@" > "$REC_OUT"' 'printf "[]\n"' > "$1"
  chmod +x "$1"
}

recorder "$T/rec/record"
WORDS="$(argv_of "$T/rec/record" work 'two words' decisions)"
# recorded_words <id>: reads decision <id> through a 4-word command and prints what its recorder got.
recorded_words() {
  REC_OUT="$T/rec/words" ENG_MODE_DECISIONS_CMD="$WORDS" lib em_decision_record "$1" > /dev/null &&
    cat "$T/rec/words"
}
same "every word of the command reaches it in order, then log and --grep=<id>" \
  $'work\ntwo words\ndecisions\nlog\n--grep=dec-yes' recorded_words dec-yes

SPLIT="$T/split-bin"
recorder "$SPLIT/log"
# shellcheck disable=SC2016 # the lines are the jq stand-in's own program
printf '%s\n' '#!/bin/sh' 'for a; do [ "$a" != -j ] || exit 5; done' "exec '$(command -v jq)' \"\$@\"" > "$SPLIT/jq"
chmod +x "$SPLIT/jq"
# split_fails <id>: reads decision <id> with a jq that fails only to split the command and a
# recorder named log first on PATH, and returns 9 when that recorder ran.
split_fails() {
  local rc=0
  REC_OUT="$SPLIT/logged" PATH="$SPLIT:$PATH" lib em_decision_record "$1" || rc=$?
  [[ ! -e "$SPLIT/logged" ]] || { printf 'the recorder named log ran\n'; return 9; }
  return "$rc"
}
expect refused "a command jq can't split is refused and nothing runs" \
  "the decision command could not be split" split_fails dec-yes

finish 36
