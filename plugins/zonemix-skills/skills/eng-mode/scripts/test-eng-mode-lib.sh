#!/usr/bin/env bash
# test-eng-mode-lib.sh: contract test for lib/eng-mode-lib.sh and enroll.sh, and for each script
# finding the library when run through a symlink, against scratch repos and ledgers under one temp
# folder that it removes on exit. test-decisions.sh tests the decision readers it sources.
# TMPDIR points at its systmp folder, so the rest of that folder is no temp folder to enroll.sh.
# Usage: test-eng-mode-lib.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # single-quoted strings are bash -c programs and jq filters
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="$HERE/lib/eng-mode-lib.sh"
ENROLL="$HERE/enroll.sh"
case "$(cd "${TMPDIR:-/tmp}" 2> /dev/null && pwd -P)/" in
  /tmp/* | /private/tmp/*) printf '%s: set TMPDIR to a folder outside /tmp, which a reboot empties and the scripts under test refuse\n' "$0" >&2 && exit 1 ;;
esac
T="$(mktemp -d "${TMPDIR:-/tmp}/eng-mode-lib-test.XXXXXX")"
T="$(cd "$T" && pwd -P)"
mkdir "$T/systmp" && export TMPDIR="$T/systmp"
HOLDER=""
cleanup() {
  if [[ -n "$HOLDER" ]]; then kill "$HOLDER" 2> /dev/null || true; fi
  wait 2> /dev/null || true
  rm -rf "$T"
}
trap cleanup EXIT
EXPECTED=136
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

# lib FUNCTION ARGS...: one library call in a fresh subshell, the way a sourcing script makes it.
lib() {
  # shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
  (. "$LIB" && "$@")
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

# truth <name> <test command...>: a plain condition about the scratch state.
truth() {
  local name="$1"
  shift
  if "$@"; then ok_case "$name"; else bad_case "$name" "condition failed: $*"; fi
}

matches() {
  if [[ "$3" =~ $2 ]]; then ok_case "$1"; else bad_case "$1" "'$3' does not match $2"; fi
}

lines_of() { local n; n="$(wc -l < "$1")"; printf '%s\n' "$((n))"; }

git_repo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" -c user.email=t@example.invalid -c user.name=t -c commit.gpgsign=false \
    commit -q --allow-empty -m base
}

REPO="$T/repo"
git_repo "$REPO"
mkdir "$REPO/sub"
git -C "$REPO" worktree add -q -b side "$T/wt"
REPO2="$T/repo2"
git_repo "$REPO2"
PLAIN="$T/plain"
mkdir "$PLAIN"
CFG="$(cd "$REPO/.git" && pwd -P)/eng-mode.json"
CFG2="$(cd "$REPO2/.git" && pwd -P)/eng-mode.json"
LEDGER="$T/records/coord/ledger.jsonl"
(exit 0) &
gone=$!
wait "$gone" || true
(exit 0) &
gone2=$!
wait "$gone2" || true
mkdir "$T/shim"
printf '%s\n' '#!/bin/sh' \
  'if [ -n "${EM_TEST_FAIL_PID:-}" ]; then case " $* " in *" $EM_TEST_FAIL_PID "*) exit 1 ;; esac; fi' \
  "exec $(command -v ps) \"\$@\"" > "$T/shim/ps"
chmod +x "$T/shim/ps"

# wait_for FILE: until a background holder has written FILE, for at most five seconds.
wait_for() {
  local _
  for _ in $(seq 1 100); do if [[ -e "$1" ]]; then return 0; fi; sleep 0.05; done
}

code=0
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
out="$( (. "$LIB" && em_die my-script 'it broke' && printf 'after\n') 2> "$T/err")" || code=$?
if [[ "$code" -eq 1 && -z "$out" && "$(cat "$T/err")" == 'my-script: it broke' ]]; then
  ok_case "em_die prints name and message to stderr only, and exits 1"
else
  bad_case "em_die" "exit $code, stdout '$out', stderr '$(cat "$T/err")'"
fi
now="$(lib em_now 2> /dev/null || true)"
matches "em_now prints UTC seconds with a Z" '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' "$now"
same "em_config_path for the main checkout" "$CFG" lib em_config_path "$REPO"
same "em_config_path is shared by a linked worktree" "$CFG" lib em_config_path "$T/wt"
same "em_config_path from a subfolder" "$CFG" lib em_config_path "$REPO/sub"
GIT_DIR="$REPO2/.git" same "em_config_path ignores an inherited GIT_DIR" "$CFG" lib em_config_path "$REPO"
expect refused "em_config_path refuses a folder outside git" "not a git repository" lib em_config_path "$PLAIN"
expect refused "em_config refuses a repo that is not enrolled" "enroll.sh" lib em_config "$REPO" .target
expect refused "em_ledger refuses a repo that is not enrolled" "enroll.sh" lib em_ledger "$REPO"

expect refused "enroll refuses without --ledger" "--ledger" "$ENROLL" "$REPO"
expect refused "enroll refuses a folder outside git" "not a git repository" "$ENROLL" "$PLAIN" --ledger "$LEDGER"
expect refused "enroll refuses a ledger inside a git worktree" "inside the git worktree" \
  "$ENROLL" "$REPO" --ledger "$T/wt/coord/ledger.jsonl"
NOTMP="/tmp/eng-mode-lib-test-$$-absent"
expect refused "enroll refuses a ledger under /tmp, naming the temp folder" "under the temp folder /tmp," \
  "$ENROLL" "$REPO" --ledger "$NOTMP/coord/ledger.jsonl"
expect refused "enroll refuses a ledger under TMPDIR, naming it" "under the temp folder $TMPDIR," \
  "$ENROLL" "$REPO" --ledger "$TMPDIR/coord/ledger.jsonl"
mkdir "$T/systmp/held" "$T/durable"
ln -s "$T/systmp/held" "$T/to-temp"
ln -s "$T/durable" "$T/systmp/to-durable"
expect refused "enroll refuses a ledger whose link resolves under the temp folder" "resolves to $T/systmp/held/ledger.jsonl" \
  "$ENROLL" "$REPO" --ledger "$T/to-temp/ledger.jsonl"
expect refused "enroll refuses a ledger whose missing tail climbs into the temp folder" "resolves to $T/systmp/held/ledger.jsonl" \
  "$ENROLL" "$REPO" --ledger "$T/missing/../systmp/held/ledger.jsonl"
truth "the refused temp ledgers made no folder" [ ! -e "$NOTMP" -a ! -e "$TMPDIR/coord" -a ! -e "$T/missing" -a -z "$(ls -A "$T/systmp/held")" ]
expect refused "enroll refuses a check that is not an argv array" "--check" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --check 'scripts/check.sh'
expect refused "enroll refuses a size cap that is not a number" "--size-cap" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --size-cap many
expect refused "enroll refuses a missing target branch" "nope" "$ENROLL" "$REPO" --ledger "$LEDGER" --target nope
expect refused "enroll refuses --decisions-log, naming where rulings are read now" "the owner's decision channel" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --decisions-log "$T"
expect refused "enroll refuses an unknown option" "--colour" "$ENROLL" "$REPO" --ledger "$LEDGER" --colour red
expect refused "enroll refuses an option where a value goes" "needs a value" "$ENROLL" "$REPO" --ledger --force
for bad in '"/x/run"' '[]' '["/x/run", ""]' '["/x/run", 1]' '["x/run"]' '["/x/r\u0000un"]' '["/x/run", "a\nb"]' ''; do
  expect refused "enroll refuses the check runner '$bad'" "--check-runner must be" \
    "$ENROLL" "$REPO" --ledger "$LEDGER" --check-runner "$bad"
done
expect refused "enroll refuses a huge check runner" "--check-runner must be" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --check-runner "[\"/x/$(printf '%0400d' 0)END"
truth "the refusal does not echo a huge value back in full" bash -c '! grep -qF END "$1"' _ "$T/out"
: > "$T/wt/run-target"
ln -s "$T/wt/run-target" "$T/link-run"
expect refused "enroll refuses a check runner inside a worktree, naming its path" \
  "the check runner's word $T/wt/run lies in the worktree" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --check-runner "[\"$T/wt/run\"]"
expect refused "enroll refuses a check runner that links into a worktree" \
  "the check runner's word $T/link-run lies in the worktree" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --check-runner "[\"$T/link-run\"]"
expect refused "enroll refuses a check runner whose later word lies in a worktree" \
  "the check runner's word $T/link-run lies in the worktree" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --check-runner "[\"/bin/sh\", \"$T/link-run\"]"
expect refused "enroll refuses a check runner whose relative word names a file in a worktree" \
  "the check runner's word run-target names $T/wt/run-target" \
  "$ENROLL" "$REPO" --ledger "$LEDGER" --check-runner '["/bin/sh", "run-target"]'
truth "the refused enrolments wrote no config" [ ! -e "$CFG" ]
expect ok "enroll writes the config" "$CFG" "$ENROLL" "$REPO" --ledger "$LEDGER"
truth "enroll creates the ledger's folder" [ -d "$T/records/coord" ]
git_repo "$T/repo-durable"
expect ok "enroll takes a ledger through a link under the temp folder to a durable folder" "" \
  "$ENROLL" "$T/repo-durable" --ledger "$T/systmp/to-durable/coord/ledger.jsonl"
same "its config names the durable path the link resolves to" "$T/durable/coord/ledger.jsonl" \
  lib em_config "$T/repo-durable" .ledger
git_repo "$T/repo-wide"
mkdir "$T/home"
TMPDIR=/ expect ok "enroll skips a TMPDIR of /, which would hold every ledger" "" \
  "$ENROLL" "$T/repo-wide" --ledger "$T/records-wide/ledger.jsonl"
HOME="$T/home" TMPDIR="$T" expect ok "enroll skips a TMPDIR that holds the home folder" "" \
  "$ENROLL" "$T/repo-wide" --ledger "$T/records-wide/ledger.jsonl" --force
sum="$(cksum < "$CFG" 2> /dev/null || true)"
expect refused "enroll refuses to overwrite without --force" "--force" "$ENROLL" "$REPO" --ledger "$LEDGER" --target side
truth "the refused overwrite left the config alone" [ "$(cksum < "$CFG" 2> /dev/null)" = "$sum" ]
same "the config has version, ledger and the checked-out target" "1 $LEDGER main" \
  lib em_config "$REPO" '"\(.v) \(.ledger) \(.target)"'
same "defaults fill the absent keys" "400 **/*.lock 3 10" \
  lib em_config "$REPO" '"\(.size_cap) \(.size_exclude | join(",")) \(.max_builders) \(.max_open)"'
same "em_ledger prints the ledger path" "$LEDGER" lib em_ledger "$REPO"
same "a linked worktree reads the same config" "main" lib em_config "$T/wt" .target
expect ok "enroll from a linked worktree names the target it chose" "target main" \
  "$ENROLL" "$T/wt" --ledger "$LEDGER" --force
same "the default target is the main worktree's branch, not the linked one's" "main" lib em_config "$REPO" .target
git -C "$REPO" checkout -q --detach
expect refused "enroll refuses a detached main worktree without --target" "--target" \
  "$ENROLL" "$T/wt" --ledger "$LEDGER" --force
git -C "$REPO" checkout -q main
expect ok "enroll --force overwrites with every key" "$CFG" "$ENROLL" "$T/wt" --ledger "$LEDGER" --force \
  --target side --check '["scripts/check.sh","-q"]' --size-cap 200 --size-exclude '["tests/**"]' \
  --max-builders 2 --max-open 5 --check-runner '["/x/run", "--host", "gate 1"]'
same "given keys replace the defaults" "side scripts/check.sh -q 200 tests/** 2 5" lib em_config "$REPO" \
  '"\(.target) \(.check | join(" ")) \(.size_cap) \(.size_exclude | join(",")) \(.max_builders) \(.max_open)"'
RFILE="$T/records/coord/check-runners.json"
truth "enrolment prints the check runner and the file beside the ledger that holds it" grep -qF -- \
  "The check runner of this clone is [\"/x/run\",\"--host\",\"gate 1\"], in $RFILE" "$T/out"
same "the check runner is filed beside the ledger as given, by main worktree" '["/x/run","--host","gate 1"]' \
  jq -c --arg k "$REPO" '.[$k]' "$RFILE"
same "the clone's config never holds the check runner" "false" lib em_config "$REPO" 'has("check_runner")'
EVERY=(--ledger "$LEDGER" --force --target side --check '["scripts/check.sh","-q"]' --size-cap 200
  --size-exclude '["tests/**"]' --max-builders 2 --max-open 5)
expect ok "enroll --force without --check-runner keeps the check runner and prints it" \
  'The check runner of this clone is ["/x/run","--host","gate 1"]' "$ENROLL" "$T/wt" "${EVERY[@]}"
same "the kept check runner is still filed" '["/x/run","--host","gate 1"]' jq -c --arg k "$REPO" '.[$k]' "$RFILE"
expect refused "enroll refuses --check-runner with --no-check-runner" "not both" \
  "$ENROLL" "$T/wt" "${EVERY[@]}" --check-runner '["/x/run"]' --no-check-runner
expect ok "enroll --no-check-runner removes the check runner and prints that" "$RFILE names no check runner for this clone" \
  "$ENROLL" "$T/wt" "${EVERY[@]}" --no-check-runner
same "the removed check runner is gone from the file" "false" jq --arg k "$REPO" 'has($k)' "$RFILE"
jq '.check_runner = ["/x/run"]' "$CFG" > "$T/cfg" && cp "$T/cfg" "$CFG"
expect refused "enroll refuses a config that still holds check_runner, saying it moved" \
  "still holds check_runner, which moved to check-runners.json" "$ENROLL" "$T/wt" "${EVERY[@]}"
expect ok "enroll --no-check-runner moves past a config that still holds check_runner" "" \
  "$ENROLL" "$T/wt" "${EVERY[@]}" --no-check-runner
same "the rewritten config drops check_runner" "false" lib em_config "$REPO" 'has("check_runner")'
printf '{"v": 1, "ledger": \n' > "$CFG2"
expect refused "em_config refuses a config that is not JSON" "$CFG2" lib em_config "$REPO2" .target
printf '{"v": 2, "ledger": "/x"}\n' > "$CFG2"
expect refused "em_config refuses another config version" "version" lib em_config "$REPO2" .target

L="$T/ledger.jsonl"
expect ok "em_ledger_append adds v and time" "" lib em_ledger_append "$L" '{"event":"status","agent":"b1","status":"running"}'
truth "the appended line carries v 1 and a UTC time" jq -e \
  '.v == 1 and (.time | test("^[0-9-]{10}T[0-9:]{8}Z$")) and .event == "status" and .status == "running"' "$L"
expect ok "em_ledger_append keeps a given time" "" lib em_ledger_append "$L" \
  '{"time":"2026-01-01T00:00:00Z","event":"kept","agent":"b2"}'
same "the given time survives" "2026-01-01T00:00:00Z" jq -r 'select(.event == "kept") | .time' "$L"
expect ok "em_ledger_append takes a line that names its own v" "" lib em_ledger_append "$L" '{"v":7,"event":"forced","agent":"b3"}'
same "a caller's v is replaced by 1" "1" jq -r 'select(.event == "forced") | .v' "$L"
expect refused "em_ledger_append refuses an array" "one JSON object" lib em_ledger_append "$L" '[{"event":"x","agent":"a"}]'
expect refused "em_ledger_append refuses two objects" "one JSON object" lib em_ledger_append "$L" \
  '{"event":"x","agent":"a"} {"event":"y","agent":"a"}'
expect refused "em_ledger_append refuses a line with no agent" "agent" lib em_ledger_append "$L" '{"event":"x"}'
expect refused "em_ledger_append refuses a line with no event" "event" lib em_ledger_append "$L" '{"agent":"a"}'
expect refused "em_ledger_append refuses text that is not JSON" "one JSON object" lib em_ledger_append "$L" '{nope'
truth "the refused lines left the ledger at three lines" [ "$(lines_of "$L")" -eq 3 ]
expect refused "em_ledger_append refuses a ledger whose folder is missing" "does not exist" \
  lib em_ledger_append "$T/gone/ledger.jsonl" '{"event":"x","agent":"a"}'

pids=()
for i in $(seq 1 20); do
  lib em_ledger_append "$L" "{\"event\":\"race\",\"agent\":\"racer-$i\"}" > "$T/race-$i.out" 2>&1 &
  pids+=("$!")
done
raced=0
for p in "${pids[@]}"; do if wait "$p"; then raced=$((raced + 1)); fi; done
truth "twenty racing appends all succeed" [ "$raced" -eq 20 ]
truth "the racing appends wrote twenty-three lines" [ "$(lines_of "$L")" -eq 23 ]
valid=0
while IFS= read -r line; do
  if printf '%s' "$line" | jq -e 'type == "object"' > /dev/null 2>&1; then valid=$((valid + 1)); fi
done < "$L"
truth "every ledger line is one JSON object" [ "$valid" -eq 23 ]
same "each racer's line is there once" "20" jq -s '[.[] | select(.event == "race") | .agent] | unique | length' "$L"
truth "the racers left no lock behind" [ ! -e "$L.lock" ]

bash -c '. "$1" && em_ledger_lock "$2"' _ "$LIB" "$L" > /dev/null 2>&1 || true
truth "a process that exits holding the lock leaves it behind" [ -d "$L.lock" ]
EM_LOCK_WAIT=5 expect ok "an append takes over a lock whose holder died" "" lib em_ledger_append "$L" '{"event":"after-dead","agent":"a"}'
truth "the takeover append landed" [ "$(lines_of "$L")" -eq 24 ]
truth "the takeover append freed the lock" [ ! -e "$L.lock" ]
bash -c '. "$1" && em_ledger_lock "$2" && : > "$3" && exec sleep 30' _ "$LIB" "$L" "$T/ready" &
HOLDER=$!
wait_for "$T/ready"
EM_LOCK_WAIT=1 expect refused "an append waits on a live holder, then names it" "$HOLDER" \
  lib em_ledger_append "$L" '{"event":"blocked","agent":"a"}'
kill "$HOLDER" 2> /dev/null || true
wait "$HOLDER" 2> /dev/null || true
HOLDER=""
expect ok "the append goes through once the holder is killed" "" lib em_ledger_append "$L" '{"event":"after-kill","agent":"a"}'
expect ok "em_ledger_lock then em_ledger_unlock" "" bash -c '. "$1" && em_ledger_lock "$2" && em_ledger_unlock "$2"' _ "$LIB" "$L"
truth "unlock removes the lock" [ ! -e "$L.lock" ]
EM_LOCK_WAIT=1 expect ok "an append while holding the lock writes without waiting" "" bash -c \
  '. "$1" && em_ledger_lock "$2" && em_ledger_append "$2" "{\"event\":\"inside\",\"agent\":\"a\"}" && em_ledger_unlock "$2"' \
  _ "$LIB" "$L"
truth "the held-lock append landed" [ "$(lines_of "$L")" -eq 26 ]
truth "the held-lock append left the lock free" [ ! -e "$L.lock" ]
expect refused "em_ledger_unlock refuses a lock this process does not hold" "does not hold" lib em_ledger_unlock "$L"
expect refused "taking the lock twice is refused, not waited on" "already holds" bash -c \
  '. "$1" && em_ledger_lock "$2" && EM_LOCK_WAIT=3 em_ledger_lock "$2"' _ "$LIB" "$L"
LS="$T/spell.jsonl"
mkdir -p "$T/sub"
expect refused "taking the lock again under another spelling of its path is refused, not waited on" "already holds" \
  bash -c '. "$1" && em_ledger_lock "$2" && EM_LOCK_WAIT=3 em_ledger_lock "$3"' _ "$LIB" "$LS" "$T/sub/../spell.jsonl"
rm -rf "$LS.lock"
EM_LOCK_WAIT=1 expect ok "an append and unlock under another spelling of a held lock's path work without waiting" "" \
  bash -c '. "$1" && em_ledger_lock "$2" && em_ledger_append "$3" "{\"event\":\"spelled\",\"agent\":\"a\"}" &&
    em_ledger_unlock "$3" && [ ! -e "$2.lock" ]' _ "$LIB" "$LS" "$T/sub/../spell.jsonl"
rm -rf "$LS.lock"

L2="$T/l2.jsonl"
EM_LOCK_WAIT=1 expect ok "an append in a pipeline under a held lock writes without waiting" "" bash -c \
  '. "$1" && em_ledger_lock "$2" && printf x | em_ledger_append "$2" "{\"event\":\"piped\",\"agent\":\"a\"}" && em_ledger_unlock "$2"' \
  _ "$LIB" "$L2"
truth "the piped append landed" [ "$(lines_of "$L2")" -eq 1 ]
truth "the piped append left the lock free" [ ! -e "$L2.lock" ]
printf '%s' '{"v":1,"time":"2026-01-01T00:00:00Z","event":"cut","agent":"a"}' > "$T/cut.jsonl"
expect ok "an append after a cut-off last line" "" lib em_ledger_append "$T/cut.jsonl" '{"event":"next","agent":"a"}'
truth "the cut-off line and the new one stay two lines" [ "$(lines_of "$T/cut.jsonl")" -eq 2 ]
rm -rf "$L2.lock"
mkdir "$L2.lock"
: > "$L2.lock/$gone@Thu_Jan_1_00:00:00_2026"
: > "$L2.lock/$gone2@Thu_Jan_1_00:00:00_2026"
EM_LOCK_WAIT=3 expect ok "an append clears two markers of dead processes" "" \
  lib em_ledger_append "$L2" '{"event":"after-two","agent":"a"}'
truth "the cleared lock is free" [ ! -e "$L2.lock" ]
rm -rf "$L2.lock"
mkdir "$L2.lock"
EM_LOCK_WAIT=1 expect refused "a timeout on a lock with no marker says so" "no marker" \
  lib em_ledger_append "$L2" '{"event":"empty","agent":"a"}'
rm -rf "$L2.lock"
bash -c '. "$1" && em_ledger_lock "$2" && : > "$3" && exec sleep 30' _ "$LIB" "$L2" "$T/ready2" &
HOLDER=$!
wait_for "$T/ready2"
EM_TEST_FAIL_PID="$HOLDER" PATH="$T/shim:$PATH" EM_LOCK_WAIT=1 expect refused \
  "a holder whose start time ps can't read is busy, not dead" "$HOLDER" \
  lib em_ledger_append "$L2" '{"event":"stolen","agent":"a"}'
EM_TEST_FAIL_PID="$HOLDER" PATH="$T/shim:$PATH" expect refused \
  "em_pid_started fails for a live process ps can't read" "" lib em_pid_started "$HOLDER"
kill "$HOLDER" 2> /dev/null || true
wait "$HOLDER" 2> /dev/null || true
HOLDER=""
truth "the busy holder's lock was not stolen" [ "$(lines_of "$L2")" -eq 2 ]
TWO='. "$1" && em_lock "$2" && em_ledger_lock "$3" && printf x | em_ledger_append "$3" "{\"event\":\"two\",\"agent\":\"a\"}" &&
em_unlock "$2" && [ ! -e "$2.lock" ] && [ -d "$3.lock" ] && em_ledger_unlock "$3" && [ ! -e "$3.lock" ] && printf "both\n"'
EM_LOCK_WAIT=1 same "one shell holds two locks at once and frees each on its own" "both" \
  bash -c "$TWO" _ "$LIB" "$T/slots" "$T/two.jsonl"
expect refused "em_lock refuses a path whose folder is missing, naming it" "$T/nowhere" lib em_lock "$T/nowhere/slot"
L3="$T/l3.jsonl"
bash -c '. "$1" && em_ledger_lock "$2" && : > "$3" && sleep 3 && em_ledger_unlock "$2"' _ "$LIB" "$L3" "$T/ready3" &
HOLDER=$!
wait_for "$T/ready3"
t0="$(date -u +%s)"
lib em_ledger_append "$L3" '{"event":"late","agent":"a"}' > /dev/null 2>&1 || true
wait "$HOLDER" 2> /dev/null || true
HOLDER=""
stamped="$(jq -r '.time | fromdate' "$L3" 2> /dev/null || printf '0')"
truth "the time is taken once the lock is held, not before the wait" [ "$((stamped - t0))" -ge 2 ]

same "em_ledger_query reads a missing ledger as an empty array" "0" lib em_ledger_query "$T/none.jsonl" length
: > "$T/empty.jsonl"
same "em_ledger_query reads an empty ledger as an empty array" "0" lib em_ledger_query "$T/empty.jsonl" length
same "em_ledger_query passes jq arguments" "b1" lib em_ledger_query "$L" \
  'map(select(.agent == $a and .event == "status")) | first | .agent' -r --arg a b1

printf '%s\n' 'VERDICT: PASS' 'Ruling: rounds dec-yes' > "$T/r3.md"

commit_all() {
  git -C "$1" add -A
  git -C "$1" -c user.email=t@example.invalid -c user.name=t -c commit.gpgsign=false commit -q -m "$2"
  git -C "$1" rev-parse HEAD
}
REPO3="$T/repo3"
git_repo "$REPO3"
printf '%s\n' k1 k2 > "$REPO3/keep.txt"
printf '%s\n' g1 g2 > "$REPO3/gone.txt"
commit_all "$REPO3" files > /dev/null
"$ENROLL" "$REPO3" --ledger "$LEDGER" --size-exclude '["tests/**"]' > /dev/null 2>&1 || true
git -C "$REPO3" switch -q -c feat
printf '%s\n' a1 a2 a3 > "$REPO3/a.txt"
C="$(commit_all "$REPO3" plain)"
same "em_added_lines counts a plain added file" "3" lib em_added_lines "$REPO3" "$C"
GIT_DIR="$REPO2/.git" same "em_added_lines ignores an inherited GIT_DIR" "3" lib em_added_lines "$REPO3" "$C"
mkdir "$REPO3/tests"
printf '%s\n' t1 t2 t3 t4 t5 > "$REPO3/tests/t.txt"
C="$(commit_all "$REPO3" excluded)"
same "em_added_lines leaves out a size_exclude path" "3" lib em_added_lines "$REPO3" "$C"
printf 'a\000b\000c\n' > "$REPO3/b.bin"
C="$(commit_all "$REPO3" binary)"
same "em_added_lines counts a binary file as zero" "3" lib em_added_lines "$REPO3" "$C"
git -C "$REPO3" mv keep.txt moved.txt
C="$(commit_all "$REPO3" rename)"
same "em_added_lines counts a rename with no change as zero" "3" lib em_added_lines "$REPO3" "$C"
git -C "$REPO3" rm -q gone.txt
C="$(commit_all "$REPO3" delete)"
same "em_added_lines counts a deleted file as zero" "3" lib em_added_lines "$REPO3" "$C"
git -C "$REPO3" switch -q --orphan lone
printf '%s\n' l1 > "$REPO3/lone.txt"
C="$(commit_all "$REPO3" lone)"
expect refused "em_added_lines refuses a commit with no shared history" "shares no history" \
  lib em_added_lines "$REPO3" "$C"
git_repo "$T/repo4"
expect refused "em_added_lines refuses a repo that is not enrolled" "enroll.sh" \
  lib em_added_lines "$T/repo4" "$(git -C "$T/repo4" rev-parse HEAD)"

started="$(lib em_pid_started "$$" 2> /dev/null || true)"
matches "em_pid_started prints a live process's start time" '[0-9]{2}:[0-9]{2}:[0-9]{2}' "$started"
same "em_pid_started prints nothing for a process that is gone" "" lib em_pid_started "$gone"
same "em_pid_started prints nothing for a value that is not a PID" "" lib em_pid_started 'x;y'

STRICT='set -euo pipefail; . "$1"; em_pid_started "$4" > /dev/null; em_ledger_query "$3" length > /dev/null
mkdir "$2.lock"; em_ledger_append "$2" "{\"event\":\"strict\",\"agent\":\"a\"}"
em_ledger_lock "$2"; em_ledger_unlock "$2"; em_ruling_ok size "$6" || true; printf "survived\n"'
EM_LOCK_WAIT=5 same "the library runs under a caller's set -euo pipefail" "survived" \
  bash -c "$STRICT" _ "$LIB" "$T/strict.jsonl" "$T/none.jsonl" "$gone" "$REPO" "$T/r3.md"

mkdir -p "$T/linked"
for s in enroll branch-triage wip-gate review-round merge-reviewed heavy-slot; do
  ln -s "$HERE/$s.sh" "$T/linked/$s-target"
  ln -s "$s-target" "$T/linked/$s.sh"
  expect refused "$s.sh run through a chain of symlinks finds its library and refuses with its own usage" "$s: " \
    "$T/linked/$s.sh"
done

printf '%s of %s passed, %s failed\n' "$pass" "$EXPECTED" "$failed"
[[ "$failed" -eq 0 && "$pass" -eq "$EXPECTED" ]]
