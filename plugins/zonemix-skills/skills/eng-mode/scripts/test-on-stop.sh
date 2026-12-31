#!/usr/bin/env bash
# test-on-stop.sh: behaviour proof for on-stop.sh against scratch clones, a scratch slots folder and
# a scratch cache, all under one temp folder that it removes on exit.
# Usage: test-on-stop.sh [path to on-stop.sh]. Exits 1 unless every case passes.
# on-stop runs under the bash that runs this test, so /bin/bash test-on-stop.sh proves it on macOS
# bash 3.2. XDG_STATE_HOME points into the temp folder, so the real slots and cache are never touched.
# TMPDIR points into it too, so the ledgers beside it are no temp folder's, which enroll.sh refuses.
# shellcheck disable=SC2016 # single quotes hold sh -c scripts
set -euo pipefail
S="${1:-$(dirname "${BASH_SOURCE[0]}")/on-stop.sh}"
S="$(cd "$(dirname "$S")" && pwd)/$(basename "$S")"
HS="$(dirname "$S")/heavy-slot.sh"
ENROLL="$(dirname "$S")/enroll.sh"
unset EM_SLOTS_HELD EM_STOP_SLOT_WAIT EM_STOP_TIME_LIMIT EM_STOP_LOCK_WAIT GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR \
  GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
case "$(cd "${TMPDIR:-/tmp}" 2> /dev/null && pwd -P)/" in
  /tmp/* | /private/tmp/*) printf '%s: set TMPDIR to a folder outside /tmp, which a reboot empties and the scripts under test refuse\n' "$0" >&2 && exit 1 ;;
esac
T="$(mktemp -d "${TMPDIR:-/tmp}/on-stop-test.XXXXXX")"
T="$(cd "$T" && pwd -P)"
mkdir "$T/systmp"
export XDG_STATE_HOME="$T/state" EM_SLOTS=1 TMPDIR="$T/systmp"
CACHE="$XDG_STATE_HOME/eng-mode/on-stop"
HOLDER="" BGPID=""
cleanup() {
  local p
  for p in $HOLDER $BGPID; do
    kill -TERM "$p" 2> /dev/null || true
    wait "$p" 2> /dev/null || true
  done
  for p in "$T"/slow.pid "$T"/bg.pid; do
    [[ ! -s "$p" ]] || kill -KILL "$(cat "$p")" 2> /dev/null || true
  done
  rm -rf "$T"
}
trap cleanup EXIT
pass=0
fails=0
calls=0
changed=0

ok() {
  printf 'PASS %s\n' "$1"
  pass=$((pass + 1))
}

bad() {
  printf 'FAIL %s\n' "$1"
  sed 's/^/    out: /' "$T/out" 2> /dev/null | cut -c1-300 || true
  sed 's/^/    err: /' "$T/err" 2> /dev/null | cut -c1-300 || true
  fails=$((fails + 1))
}

truth() {
  local name="$1"
  shift
  if "$@"; then ok "$name"; else bad "$name: condition failed: $*"; fi
}

G=(-c user.email=test@example.invalid -c user.name=test -c commit.gpgsign=false)
newrepo() {
  git -C "$T" init -q -b main "$1"
  mkdir -p "$1/sub"
  printf 'a\n' > "$1/f.txt"
  printf 's\n' > "$1/sub/s.txt"
  printf 'ignored.txt\n' > "$1/.gitignore"
  git -C "$1" add f.txt sub/s.txt .gitignore
  git "${G[@]}" -C "$1" commit -qm base
}

E="$T/repo" WT="$T/wt" DET="$T/det" O="$T/other" OWT="$T/other-wt" PLAIN="$T/plain"
mkdir -p "$PLAIN" "$T/empty"
newrepo "$E"
newrepo "$O"
git -C "$E" worktree add -q -b work "$WT"
git -C "$E" worktree add -q --detach "$DET"
git -C "$O" worktree add -q -b work "$OWT"
"$BASH" "$ENROLL" "$E" --ledger "$T/coord/ledger.jsonl" > /dev/null
GITS="$(git -C "$E" rev-parse --path-format=absolute --git-common-dir)"
CFG="$GITS/eng-mode.json"
cp "$CFG" "$T/config.keep"
LAUNCH=("$BASH" "$S")

printf '%s\n' 'printf "run\n" >> "$1/count"' 'pwd -P > "$1/pwd"' 'printf "%s\n" "${EM_SLOTS_HELD:-none}" > "$1/held"' \
  '[ ! -e "$1/delay" ] || sleep "$(cat "$1/delay")"' 'i=1' 'while [ $i -le 60 ]; do echo "line-$i"; i=$((i + 1)); done' \
  '[ ! -e "$1/nsf" ] || echo "cat: missing.txt: No such file or directory"' \
  'if [ -e "$1/long" ]; then x=$(head -c 250 /dev/zero | tr "\0" x); i=0' \
  '  while [ $i -lt 60 ]; do echo "$x"; i=$((i + 1)); done; echo long-end; fi' \
  'exit "$(cat "$1/exit")"' > "$T/check.sh"
CHECK="$(jq -nc --arg t "$T" '["sh", ($t + "/check.sh"), $t]')"
SLOW="$(jq -nc --arg t "$T" '["sh", "-c", "sleep 30 & echo $! > \"$1/bg.pid\"; echo $$ > \"$1/slow.pid\"; wait", "_", $t]')"
printf '0\n' > "$T/exit"

set_check() {
  jq --argjson c "$1" '.check = $c' "$T/config.keep" > "$CFG"
}

runs() {
  if [[ -f "$T/count" ]]; then wc -l < "$T/count" | tr -d ' '; else printf '0\n'; fi
}

# snap: the status of each of the clone's worktrees, then the name of every entry under the common git
# folder, which holds each linked worktree's git folder, and the checksum of every file there.
snap() {
  local w
  git -C "$E" worktree list --porcelain | sed -n 's/^worktree //p' | while IFS= read -r w; do
    [[ ! -d "$w" ]] || git -C "$w" --no-optional-locks status --porcelain --untracked-files=all
  done
  (cd "$GITS" && find . -print | LC_ALL=C sort && find . -type f -exec cksum {} + | LC_ALL=C sort)
}

# input_for <cwd> [stop_hook_active] [session] [event]: Stop hook input JSON.
input_for() {
  jq -n --arg cwd "$1" --argjson active "${2:-false}" --arg s "${3:-s1}" --arg e "${4:-Stop}" '{session_id: $s,
    transcript_path: "/nowhere.jsonl", cwd: $cwd, permission_mode: "default", hook_event_name: $e,
    stop_hook_active: $active, last_assistant_message: "done"}'
}

# fire <from folder> <stdin file> [VAR=value...]: runs LAUNCH (on-stop) from that folder with those
# settings, into $T/out and $T/err with its exit code in RC. A call that changed a worktree's status
# or any file under the clone's git folders sets CHANGED_LAST to 1 and is counted.
fire() {
  local from="$1" in="$2" before
  shift 2
  before="$(snap)"
  R0="$(runs)"
  RC=0 CHANGED_LAST=0
  (cd "$from" && env "$@" "${LAUNCH[@]}") < "$in" > "$T/out" 2> "$T/err" || RC=$?
  calls=$((calls + 1))
  if [[ "$(snap)" != "$before" ]]; then
    CHANGED_LAST=1 changed=$((changed + 1))
    printf 'CHANGED a worktree or the git folders during call %s\n' "$calls"
  fi
}

# stop <cwd> [VAR=value...]: one Stop hook call whose input names that cwd.
stop() {
  local cwd="$1"
  shift
  input_for "$cwd" > "$T/in"
  fire "$PLAIN" "$T/in" "$@"
}

# turn <session>: one Stop hook call in $WT from that session.
turn() {
  input_for "$WT" false "$1" > "$T/in"
  fire "$PLAIN" "$T/in"
}

block_counts() {
  find "$WTC" -name 'blocks.*' | wc -l | tr -d ' '
}

# start_bg <stdin file> [VAR=value...]: runs on-stop in the background, with its PID in BGPID.
start_bg() {
  local in="$1"
  shift
  (exec env "$@" "$BASH" "$S" < "$in" > "$T/bg.out" 2>&1) &
  BGPID=$!
}

# check <name> <exit code> <silent|notice|block> <runs> [stderr phrase...]: the last call's exit code,
# its output (silent: no stdout or stderr; notice: one systemMessage on stdout that also holds each
# phrase; block: one block decision on stdout) and the check runs it made.
check() {
  local name="$1" want="$2" kind="$3" n="$4" phrase made
  shift 4
  made=$(($(runs) - R0))
  [[ "$RC" == "$want" ]] || { bad "$name: wanted exit $want, got $RC"; return 0; }
  [[ "$made" == "$n" ]] || { bad "$name: wanted $n check runs, got $made"; return 0; }
  : > "$T/msg"
  case "$kind" in
    silent) [[ ! -s "$T/out" && ! -s "$T/err" ]] || { bad "$name: printed output"; return 0; } ;;
    notice) jq -er '.systemMessage | strings' "$T/out" > "$T/msg" 2> /dev/null ||
      { bad "$name: stdout is not a systemMessage"; return 0; } ;;
    *) jq -e '.decision == "block" and (.reason | test("failed with exit"))' "$T/out" > /dev/null 2>&1 ||
      { bad "$name: stdout is not a block decision"; return 0; } ;;
  esac
  for phrase in "$@"; do
    grep -qF -- "$phrase" "$T/err" || { bad "$name: stderr lacks '$phrase'"; return 0; }
    [[ "$kind" != notice ]] || grep -qF -- "$phrase" "$T/msg" || { bad "$name: systemMessage lacks '$phrase'"; return 0; }
  done
  ok "$name"
}

one_line() {
  [[ "$(wc -l < "$T/err" | tr -d ' ')" == 1 ]]
}

not_said() {
  ! grep -qx -- "$1" "$T/err"
}

reason_has() {
  jq -e --arg p "$1" '.reason | contains($p)' "$T/out" > /dev/null
}

reason_fits() {
  jq -e '(.reason | length) <= 8000' "$T/out" > /dev/null
}

log_path() {
  sed -n 's/^on-stop: full log: //p' "$T/err"
}

await_file() {
  local i=0
  while [[ ! -s "$1" ]]; do
    [[ $i -lt 300 ]] || return 1
    sleep 0.1
    i=$((i + 1))
  done
}

await_runs() {
  local i=0
  while [[ "$(runs)" -lt "$1" ]]; do
    [[ $i -lt 300 ]] || return 1
    sleep 0.1
    i=$((i + 1))
  done
}

gone() {
  local st
  st="$(ps -o stat= -p "$1" 2> /dev/null || true)"
  [[ -z "$st" || "$st" == Z* ]]
}

await_gone() {
  local i=0
  while ! gone "$1"; do
    [[ $i -lt 100 ]] || return 1
    sleep 0.1
    i=$((i + 1))
  done
}

slot_free() {
  "$BASH" "$HS" status | grep -q '^heavy-slot: 1 of 1 free'
}

folders() {
  find "$CACHE" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' '
}

edit() {
  printf '%s\n' "$1" >> "$WT/f.txt"
}

# hold [heavy-slot run options...]: holds a slot until $T/release exists, with its PID in HOLDER.
hold() {
  rm -f "$T/release" "$T/hold.started"
  "$BASH" "$HS" run "$@" --wait 30 -- sh -c 'echo up > "$1/hold.started"; while [ ! -e "$1/release" ]; do sleep 0.1; done' \
    _ "$T" > "$T/hold.out" 2>&1 &
  HOLDER=$!
  await_file "$T/hold.started" || bad "the slot holder never started"
}

release() {
  touch "$T/release"
  wait "$HOLDER" || true
  HOLDER=""
}

stop "$PLAIN"
check "a folder outside git exits 0 at once" 0 silent 0
stop "$WT"
check "an enrolled clone with no check exits 0 at once" 0 silent 0
truth "the no-check exit makes no cache folder and takes no slot" [ ! -e "$XDG_STATE_HOME/eng-mode" ]
set_check "$CHECK"
stop "$E"
check "the main worktree of an enrolled clone exits 0 at once" 0 silent 0
stop "$OWT"
check "a linked worktree of a clone that is not enrolled exits 0 at once" 0 silent 0
stop "$DET"
check "a detached HEAD exits 0 at once" 0 silent 0
fire "$PLAIN" /dev/null
check "empty stdin outside git falls back to that folder and exits 0" 0 silent 0
truth "no early exit made a cache folder" [ ! -e "$CACHE" ]

stop "$WT"
check "a passing check exits 0 quietly" 0 silent 1
truth "the check ran holding a heavy slot" [ "$(cat "$T/held")" = 1 ]
stop "$WT"
check "a key seen passing exits 0 without rerunning" 0 silent 0
edit a
stop "$WT/sub"
check "a stop from a subfolder runs the check" 0 silent 1
truth "the check ran in the worktree root, not the subfolder" [ "$(cat "$T/pwd")" = "$WT" ]
ln -s "$WT" "$T/link"
stop "$T/link"
check "a symlinked cwd is the same worktree, so its passing key is reused" 0 silent 0
set_check "$(jq -nc --arg t "$T" '["sh", ($t + "/check.sh"), $t, "other"]')"
stop "$WT"
check "a changed check on the same tree reruns" 0 silent 1
set_check "$CHECK"
stop "$WT"
check "the first check's key is still cached" 0 silent 0

printf '1\n' > "$T/exit"
edit b
stop "$WT"
check "an edit to a tracked file reruns, and a failing check blocks" 2 block 1 "failed with exit 1" "line-60" "line-21" \
  "$CACHE/" "intended"
truth "the block shows only the last 40 lines" not_said "line-20"
LOG="$(log_path)"
WTC="$(dirname "$LOG")"
truth "the full log the block names exists and holds every line" grep -qx "line-1" "$LOG"
input_for "$WT" false s1 SubagentStop > "$T/in"
fire "$PLAIN" "$T/in"
check "a SubagentStop on a red tree exits 0 at once" 0 silent 0
input_for "$WT" true > "$T/in"
fire "$PLAIN" "$T/in"
check "a key seen failing blocks again with the saved tail, without rerunning, even while a stop hook continues" \
  2 block 0 "failed with exit 1" "line-60"
: > "$WT/new.txt"
stop "$WT"
check "a new untracked file reruns and blocks a third time" 2 block 1 "line-60"
: > "$WT/ignored.txt"
stop "$WT"
check "an ignored file does not change the key, and after 3 blocks the stop goes through" 0 notice 0 "still fails" \
  "merge gate"
input_for "$WT" false s2 > "$T/in"
fire "$PLAIN" "$T/in"
check "another session's stop starts its own count, so it blocks" 2 block 0 "failed with exit 1"
LOG="$(log_path)"
printf 'garbage\n' > "${LOG%.log}.result"
fire "$PLAIN" "$T/in"
check "a result that is neither pass nor fail <n> counts as missing, so the check reruns" 2 block 1 "failed with exit 1"

printf '0\n' > "$T/exit"
edit c
stop "$WT"
check "a pass after the blocks exits 0" 0 silent 1
printf '1\n' > "$T/exit"
edit d
stop "$WT"
check "a pass resets the count, so the next failure blocks again" 2 block 1 "failed with exit 1"
printf '75\n' > "$T/exit"
edit d2
stop "$WT"
check "a check that itself exits 75 blocks, unlike a missing slot" 2 block 1 "failed with exit 75"
printf '1\n' > "$T/exit"
touch "$T/nsf"
edit d3
stop "$WT"
check "a check whose output says No such file still blocks" 2 block 1 "No such file"
truth "the block decision on stdout carries the No such file line" reason_has "No such file"
rm -f "$T/nsf"
touch "$T/long"
edit d4
input_for "$WT" false s3 > "$T/in"
fire "$PLAIN" "$T/in"
check "a check with long output blocks" 2 block 1 "long-end"
truth "the block reason fits in 8000 characters" reason_fits
truth "the capped block keeps its first line" reason_has "failed with exit 1 in $WT"
truth "the capped block keeps the end of the output and the closing lines" reason_has "long-end"
truth "the capped block keeps the closing line" reason_has "say so in your report"
rm -f "$T/long"
set_check "$(jq -nc --arg t "$T" '["sh", ($t + "/check.sh"), $t, ("x" * 9000)]')"
turn s4
check "a check with a 9000-character argv blocks" 2 block 1 "failed with exit 1"
truth "the block reason for a very long argv fits in 8000 characters" reason_fits
truth "the block reason for a very long argv keeps the exit code and the closing line" \
  jq -e '.reason | contains("failed with exit 1 in ") and contains("say so in your report")' "$T/out"
set_check "$CHECK"

edit d5
turn sa
check "two sessions in turn: the first stop runs the failing check and blocks" 2 block 1 "failed with exit 1"
rcs=""
for s in sb sa sb sa sb; do
  turn "$s"
  rcs="$rcs$RC"
done
truth "two sessions stopping in turn each block 3 times" [ "$rcs" = 22222 ]
turn sa
check "two sessions in turn keep their own counts, so the first one's fourth stop goes through" 0 notice 0 \
  "still fails"
turn sb
check "two sessions in turn keep their own counts, so the second one's fourth stop goes through" 0 notice 0 \
  "still fails"
for s in 1 2 3 4 5 6 7 8 9 10 11 12; do turn "many-$s"; done
truth "after 12 more sessions block, the folder keeps 10 sessions' counts, not all 18" \
  [ "$(block_counts)" = 10 ]

printf '0\n' > "$T/exit"
hold
edit e
stop "$WT" EM_STOP_SLOT_WAIT=1
check "no slot in time exits 0 and says NOT RUN" 0 notice 0 "NOT RUN" "slot"
truth "no slot in time prints one line" one_line
release
stop "$WT"
check "a not-run check was not cached, so the next stop runs it" 0 silent 1
hold --slots 2
edit e2
stop "$WT"
check "a heavy-slot refusal before the check starts exits 0 and says NOT RUN with its exit code" 0 notice 0 \
  "NOT RUN" "exit 64"
release
stop "$WT"
check "the refused check was not cached, so the next stop runs it" 0 silent 1
hold --slots 2
edit e3
LAUNCH=(sh -c ': > "$1/run.$$.started" && exec "$2" "$3"' _ "$WTC" "$BASH" "$S")
stop "$WT"
LAUNCH=("$BASH" "$S")
check "a leftover started file with this hook's PID does not turn a heavy-slot refusal into a failed check" \
  0 notice 0 "NOT RUN" "exit 64"
release

set_check "$SLOW"
edit f
stop "$WT" EM_STOP_TIME_LIMIT=2
check "the time limit exits 0 and says NOT RUN" 0 notice 0 "NOT RUN" "2 s"
truth "the time limit prints one line" one_line
truth "the time limit leaves no check process" await_gone "$(cat "$T/slow.pid")"
truth "the time limit leaves no background child of the check" await_gone "$(cat "$T/bg.pid")"
truth "the time limit frees the slot" slot_free
rm -f "$T/slow.pid"
stop "$WT" EM_STOP_TIME_LIMIT=2
check "a timed-out check was not cached, so it runs again" 0 notice 0 "NOT RUN"
truth "the rerun started the check again" [ -s "$T/slow.pid" ]
truth "the rerun's time limit leaves no check process" await_gone "$(cat "$T/slow.pid")"

rm -f "$T/slow.pid" "$T/bg.pid"
edit f2
input_for "$WT" > "$T/bg.in"
start_bg "$T/bg.in"
await_file "$T/slow.pid" || bad "the check under the hook never started"
kill -TERM "$BGPID" 2> /dev/null || bad "the hook under test exited before it could be stopped"
wait "$BGPID" || true
BGPID=""
truth "TERM to the hook leaves no check process" await_gone "$(cat "$T/slow.pid")"
truth "TERM to the hook leaves no background child of the check" await_gone "$(cat "$T/bg.pid")"
truth "TERM to the hook leaves no slot held" slot_free

rm -f "$T/slow.pid" "$T/bg.pid"
edit f3
input_for "$WT" > "$T/bg.in"
start_bg "$T/bg.in" EM_STOP_TIME_LIMIT=4
await_file "$T/slow.pid" || bad "the check under the hook never started"
kill -KILL "$BGPID" 2> /dev/null || bad "the hook under test exited before it could be killed"
wait "$BGPID" 2> /dev/null || true
BGPID=""
set_check "$CHECK"
edit f4
stop "$WT" EM_STOP_SLOT_WAIT=20
check "after a KILLed hook, its orphaned timer does not mark the next run as timed out" 0 silent 1
truth "the orphaned timer stopped the KILLed hook's check" await_gone "$(cat "$T/slow.pid")"

edit g
stop "$WT" GIT_DIR="$O/.git" GIT_WORK_TREE="$O" GIT_COMMON_DIR="$O/.git" GIT_INDEX_FILE="$T/stray-index" \
  GIT_OBJECT_DIRECTORY="$T/stray-objects" GIT_PREFIX=x/
check "an inherited GIT_DIR, GIT_INDEX_FILE and GIT_OBJECT_DIRECTORY change nothing" 0 silent 1
truth "the inherited index file was never written" [ ! -e "$T/stray-index" ]
truth "the inherited object folder was never written" [ ! -e "$T/stray-objects" ]
truth "the repo GIT_DIR named is untouched" [ -z "$(git -C "$O" --no-optional-locks status --porcelain)" ]
edit h
fire "$WT" /dev/null
check "empty stdin falls back to \$PWD" 0 silent 1
edit i
printf 'not json {\n' > "$T/garbage"
fire "$WT" "$T/garbage"
check "stdin that is not JSON falls back to \$PWD" 0 silent 1

printf '1\n' > "$T/delay"
edit j
input_for "$WT" > "$T/in"
before="$(snap)"
R0="$(runs)"
for k in 1 2; do
  (
    rc=0
    "$BASH" "$S" < "$T/in" > "$T/c$k.out" 2>&1 || rc=$?
    printf '%s\n' "$rc" > "$T/c$k.rc"
  ) &
done
wait
truth "two stops at once both exit 0" [ "$(cat "$T/c1.rc")$(cat "$T/c2.rc")" = 00 ]
truth "two stops at once in one worktree run the check once" [ "$(($(runs) - R0))" = 1 ]
truth "two stops at once change no worktree, index or object store" [ "$(snap)" = "$before" ]

printf '4\n' > "$T/delay"
edit j2
input_for "$WT" > "$T/bg.in"
N0="$(runs)"
start_bg "$T/bg.in"
await_runs $((N0 + 1)) || bad "the first stop's check never started"
stop "$WT" EM_STOP_LOCK_WAIT=1
check "a stop that waits past EM_STOP_LOCK_WAIT exits 0 and says NOT RUN" 0 notice 0 "NOT RUN" \
  "another stop check is still running"
wait "$BGPID" || true
BGPID=""
rm -f "$T/delay"

git -C "$E" worktree add -q -b spaced "$T/w s"
stop "$T/w s"
check "a worktree whose path has a space runs the check" 0 silent 1
truth "the check ran in the worktree with the space" [ "$(cat "$T/pwd")" = "$T/w s" ]

git -C "$E" config extensions.worktreeConfig true
git -C "$E" worktree add -q -b split "$T/wsplit"
git -C "$T/wsplit" config --worktree core.splitIndex true
git -C "$T/wsplit" update-index --split-index
printf 'split\n' >> "$T/wsplit/f.txt"
stop "$T/wsplit"
check "a worktree with a split index runs the check" 0 silent 1
truth "a stop in a worktree with a split index leaves no new file in the git folders" [ "$CHANGED_LAST" = 0 ]
git -C "$E" worktree remove --force "$T/wsplit"

git -C "$E" worktree add -q -b sparse "$T/wsp"
mkdir -p "$T/wsp/out"
printf 'o\n' > "$T/wsp/out/o.txt"
git -C "$T/wsp" add out/o.txt
git "${G[@]}" -C "$T/wsp" commit -qm "add a folder outside the cone"
git -C "$T/wsp" sparse-checkout set --cone sub
mkdir -p "$T/wsp/out"
printf 'u\n' > "$T/wsp/out/new.txt"
stop "$T/wsp"
check "a cone sparse checkout with an untracked file outside the cone runs the check" 0 silent 1
git -C "$T/wsp" sparse-checkout disable
stop "$T/wsp"
check "the sparse checkout's key kept the entries outside the cone, so the full checkout reuses it" 0 silent 0
git -C "$E" worktree remove --force "$T/wsp"

git -C "$E" worktree add -q -b gitlink "$T/wl"
git -C "$T/wl" init -q -b main inner
printf 'i\n' > "$T/wl/inner/i.txt"
git -C "$T/wl/inner" add i.txt
git "${G[@]}" -C "$T/wl/inner" commit -qm inner
git -C "$T/wl" add inner 2> /dev/null
git "${G[@]}" -C "$T/wl" commit -qm "add an embedded repo as a gitlink"
stop "$T/wl"
check "a worktree with an embedded gitlink and no .gitmodules runs the check" 0 silent 1
stop "$T/wl"
check "a clean embedded gitlink reuses its passing key" 0 silent 0
printf 'dirty\n' >> "$T/wl/inner/i.txt"
stop "$T/wl"
check "a dirty embedded gitlink with no .gitmodules reruns the check though the key is the same" 0 silent 1
stop "$T/wl"
check "a dirty embedded gitlink never reads the cache" 0 silent 1
git -C "$T/wl/inner" checkout -q -- i.txt
: > "$T/wl/inner/untracked.txt"
stop "$T/wl"
check "an untracked file inside an embedded gitlink counts as dirty too" 0 silent 1
rm -rf "$T/wl"
git -C "$E" worktree prune

newrepo "$T/subrepo"
git -C "$E" worktree add -q -b subwork "$T/ws"
git -c protocol.file.allow=always -C "$T/ws" submodule add -q "$T/subrepo" mod > /dev/null 2>&1
git "${G[@]}" -C "$T/ws" commit -qm "add a submodule"
stop "$T/ws"
check "a clean submodule worktree runs the check" 0 silent 1
stop "$T/ws"
check "a clean submodule worktree reuses its passing key" 0 silent 0
printf 'dirty\n' >> "$T/ws/mod/f.txt"
stop "$T/ws"
check "a dirty submodule reruns the check though the key is the same" 0 silent 1
stop "$T/ws"
check "a dirty submodule never reads the cache" 0 silent 1

stop "$WT" PATH="$T/empty"
check "a missing jq exits 0 and says why in a systemMessage" 0 notice 0 "jq"
truth "a missing jq prints one stderr line" one_line
printf 'not json\n' > "$CFG"
edit k
stop "$WT"
check "an unreadable config exits 0 and says why in a systemMessage" 0 notice 0 "$CFG"
truth "an unreadable config prints one stderr line" one_line
set_check '"true"'
stop "$WT"
check "a check that is not an argv array exits 0 and says why in a systemMessage" 0 notice 0 "argv array"
truth "a malformed check prints one stderr line" one_line
set_check "$CHECK"

stop "$WT"
check "the restored check runs" 0 silent 1
SIGPROBE='if sh -c "kill -INT \$\$"; then echo ignored; else echo default; fi > "$1"'
set_check "$(jq -nc --arg p "$SIGPROBE" --arg f "$T/sigint" '["sh", "-c", $p, "_", $f]')"
stop "$WT"
truth "the check on-stop starts in the background sees SIGINT at its default, not the ignore it inherited" \
  grep -qx default "$T/sigint"
set_check "$CHECK"
git -C "$E" worktree remove --force "$T/w s"
rm -rf "$T/ws"
git -C "$E" worktree prune
git -C "$E" worktree add -q -b busy "$T/wt3"
printf '4\n' > "$T/delay"
N0="$(runs)"
input_for "$T/wt3" > "$T/bg.in"
start_bg "$T/bg.in"
await_runs $((N0 + 1)) || bad "the busy worktree's check never started"
git -C "$E" worktree remove --force "$T/wt3"
mkdir -p "$CACHE/no-record"
stop "$WT"
check "a stop past the early exit prunes while it runs" 0 silent 0
truth "the removed worktrees' folders are pruned; the busy, the unrecorded and the live ones are kept" \
  [ "$(folders)" = 3 ]
truth "a cache folder with no worktree record is kept" [ -d "$CACHE/no-record" ]
wait "$BGPID" || true
BGPID=""
rm -f "$T/delay"
stop "$WT"
check "once its stop has finished, a removed worktree's folder is pruned too" 0 silent 0
truth "only the worktree's folder and the unrecorded one are left" [ "$(folders)" = 2 ]
rm -rf "$CACHE/no-record"

truth "no call changed a worktree's status or a file under the clone's git folders ($calls calls)" [ "$changed" = 0 ]
truth "the cache holds one folder, for the linked worktree" [ "$(folders)" = 1 ]
truth "no lock, temporary index, object folder or run file is left in the cache" \
  [ -z "$(find "$CACHE" \( -name '*.lock' -o -name 'index.*' -o -name 'objects.*' -o -name 'run.*' \) -print)" ]
truth "no slot is left held" slot_free

printf '%s passed, %s failed\n' "$pass" "$fails"
[[ "$fails" -eq 0 && "$pass" -eq 104 ]]
