#!/usr/bin/env bash
# test-heavy-slot.sh: behaviour proof for heavy-slot.sh, driven only through its entry point, against
# a scratch state folder.
# Usage: test-heavy-slot.sh [path to heavy-slot.sh, or to heavy_slot.py to run it with python3 on
# PATH]. TEST_ONLY=REGEX runs only the case groups whose names match. Exits 1 unless every case passes.
# XDG_STATE_HOME points at a temp dir, so the real slots are never touched, and most waits are on
# marker files, so a busy machine slows the test but can't fail it. The storms and the 1 and 2 second
# bounds are timing claims of the contract: run the suite at a 1-minute load at or below 32.
# shellcheck disable=SC2015,SC2016 # ok always succeeds, and single quotes hold bash -c scripts
set -euo pipefail
S="${1:-$(dirname "${BASH_SOURCE[0]}")/heavy-slot.sh}"
S="$(cd "$(dirname "$S")" && pwd)/$(basename "$S")"
[[ -f "$S" ]] || {
  printf 'FAIL %s does not exist; pass the path to heavy-slot.sh\n' "$S"
  exit 1
}
case "$S" in
  *.py) HS=(python3 "$S") ;;
  *) HS=("$BASH" "$S") ;;
esac
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/heavy-slot-testkit.py"
unset EM_SLOTS_HELD MAKEFLAGS CARGO_BUILD_JOBS PYTEST_XDIST_AUTO_NUM_WORKERS GOMAXPROCS
export EM_MIN_FREE_MEM_PCT=0 EM_MIN_FREE_DISK_GIB=0
T="$(mktemp -d "${TMPDIR:-/tmp}/heavy-slot-test.XXXXXX")"
T="$(cd "$T" && pwd -P)"
export XDG_STATE_HOME="$T/state"
STATE="$XDG_STATE_HOME/eng-mode/slots/state"
BG=""
cleanup() {
  local p
  for p in $BG; do kill -KILL -- "-$p" "$p" 2> /dev/null || true; done
  for p in "$T"/pid.* "$T"/bg*; do
    [[ ! -f "$p" ]] || kill -KILL -- "-$(cat "$p")" "$(cat "$p")" 2> /dev/null || true
  done
  rm -rf "$T"
}
trap cleanup EXIT
pass=0
fails=0

ok() {
  printf 'PASS %s\n' "$1"
  pass=$((pass + 1))
}

bad() {
  printf 'FAIL %s\n' "$1"
  [[ ! -f "$T/out" ]] || sed 's/^/    /' "$T/out"
  fails=$((fails + 1))
}

want() {
  [[ -z "${TEST_ONLY:-}" || "$1" =~ ${TEST_ONLY} ]]
}

# Runs heavy-slot with the given args into $T/out and stores its exit code in RC.
hs() {
  RC=0
  "${HS[@]}" "$@" > "$T/out" 2>&1 || RC=$?
}

# hs_timed <heavy-slot args...>: hs, but a call still running after 20 s is killed with RC 124, so a
# run that hangs fails its case instead of the suite.
hs_timed() {
  local p i=0
  "${HS[@]}" "$@" > "$T/out" 2>&1 &
  p=$!
  while ! gone "$p" && [[ $i -lt 200 ]]; do
    sleep 0.1
    i=$((i + 1))
  done
  RC=0
  if gone "$p"; then
    wait "$p" || RC=$?
  else
    kill -KILL "$p" 2> /dev/null || true
    { wait "$p" || true; } 2> /dev/null
    RC=124
  fi
}

# check <name> <exit code> [phrase...]: the last hs call exited with the code and printed each phrase.
check() {
  local name="$1" want="$2" phrase
  shift 2
  if [[ "$RC" != "$want" ]]; then
    bad "$name: wanted exit $want, got $RC"
    return 0
  fi
  for phrase in "$@"; do
    if ! grep -qiF -- "$phrase" "$T/out"; then
      bad "$name: output lacks '$phrase'"
      return 0
    fi
  done
  ok "$name"
}

await_file() {
  local i=0
  while [[ ! -e "$1" ]]; do
    [[ $i -lt 600 ]] || return 1
    sleep 0.1
    i=$((i + 1))
  done
}

# True when process $1 has exited, counting a zombie awaiting its reaper as exited.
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

# free_is <free> <of>: status says that many of that many slots are free.
free_is() {
  local out
  out="$("${HS[@]}" status 2> /dev/null || true)"
  [[ "$out" == "heavy-slot: $1 of $2 free"* ]]
}

ENVQ='printf "%s %s %s %s %s\n" "$EM_SLOTS_HELD" "${MAKEFLAGS-unset}" "${CARGO_BUILD_JOBS-unset}" "${PYTEST_XDIST_AUTO_NUM_WORKERS-unset}" "${GOMAXPROCS-unset}"'

# start <output file> <heavy-slot args...>: starts a run in the background, in its own process
# group as a terminal job would be. Sets LAST to its PID.
start() {
  local out="$1"
  shift
  set -m
  "${HS[@]}" "$@" > "$out" 2>&1 &
  LAST=$!
  set +m
  BG="$BG $LAST"
}

HOLD='sleep 300 & echo $! > "$1/bg.$2"; echo $$ > "$1/pid.$2"; touch "$1/started.$2"; i=0; while [ ! -e "$1/release.$2" ] && [ $i -lt 2900 ]; do sleep 0.1; i=$((i + 1)); done'

# hold <tag> <heavy-slot args...>: starts a run whose command starts a background sleep and waits
# for $T/release.<tag>. Sets HOLDER to its PID.
hold() {
  local tag="$1"
  shift
  start "$T/hold.$tag" run --wait 30 "$@" -- bash -c "$HOLD" _ "$T" "$tag"
  HOLDER=$LAST
}

# finish <tag> <pid>: releases a held command and stores the run's exit code in RC.
finish() {
  touch "$T/release.$1"
  exits "$2"
}

# exits <pid>: waits for a run and stores its exit code in RC.
exits() {
  RC=0
  wait "$1" || RC=$?
}

# await_queued <tag>: returns once the run started into $T/q.<tag>, whose PID is LAST, says it holds
# a place in the queue.
await_queued() {
  local i=0
  until grep -q 'in the queue' "$T/q.$1" 2> /dev/null; do
    if [[ $i -ge 600 ]] || gone "$LAST"; then
      bad "waiter $1 never took a place in the queue: $(cat "$T/q.$1" 2> /dev/null)"
      return 0
    fi
    sleep 0.1
    i=$((i + 1))
  done
}

# queue_up <tag> <heavy-slot run options...>: starts a waiter whose command appends the tag to
# $T/order, and returns once it holds a place, so waiters queued one call after another arrive in
# the order of the calls. Sets LAST to its PID.
queue_up() {
  local tag="$1"
  shift
  start "$T/q.$tag" run "$@" -- bash -c 'printf "%s " "$2" >> "$1/order"' _ "$T" "$tag"
  await_queued "$tag"
}

# plant <record JSON...>: adds records to the state file as given, under its lock.
plant() {
  python3 "$KIT" plant "$STATE" "$@" > /dev/null
}

# unrelated <tag>: starts a sleep in its own process group that no run knows of. Sets LAST.
unrelated() {
  set -m
  sleep 300 &
  LAST=$!
  set +m
  echo "$LAST" > "$T/pid.$1"
}

now_ms() { perl -MTime::HiRes=time -e 'printf "%d", time * 1000'; }

on_tty() {
  if script --version > /dev/null 2>&1; then
    script -q -e -c "$(printf '%q ' "$@")" /dev/null
  else
    script -q /dev/null "$@"
  fi
}

OVL='touch "$1/act.$$"; ls "$1" | grep -c "^act\." > "$1/peak.$$"; sleep 1; rm -f "$1/act.$$"'

# overlap <tag> <runs> [run options...]: starts that many runs at once, with --wait 90 unless other
# options are given, and checks that no more than N commands, counting any act.* file already in
# $T/<tag>, overlapped (EM_SLOTS, else 3), that every run passed and that none reported a takeover.
overlap() {
  local tag="$1" runs="$2" k pids="" p rc=0 peak limit="${EM_SLOTS:-3}"
  shift 2
  [[ $# -gt 0 ]] || set -- --wait 90
  mkdir -p "$T/$tag"
  for ((k = 1; k <= runs; k++)); do
    start "$T/$tag.out.$k" run "$@" -- bash -c "$OVL" _ "$T/$tag"
    pids="$pids $LAST"
  done
  for p in $pids; do wait "$p" || rc=$?; done
  peak="$(cat "$T/$tag"/peak.* 2> /dev/null | sort -n | tail -1 || true)"
  peak="${peak:-0}"
  [[ $rc -eq 0 && "$(find "$T/$tag" -name 'peak.*' | wc -l | tr -d ' ')" == "$runs" ]] &&
    ok "$tag: all $runs runs passed" || bad "$tag: a run failed (last bad exit $rc)"
  [[ "$peak" -le "$limit" ]] && ok "$tag: at most $limit of $runs overlapped (peak $peak)" ||
    bad "$tag: $peak commands overlapped at $limit slots"
  ! grep -l 'took over' "$T/$tag".out.* > /dev/null && ok "$tag: no honest run reported a takeover" ||
    bad "$tag: $(grep -l 'took over' "$T/$tag".out.* | wc -l | tr -d ' ') runs reported a false takeover"
}

# shellcheck source=SCRIPTDIR/lib/test-heavy-slot-cases.sh
. "$(dirname "$KIT")/test-heavy-slot-cases.sh"

printf '%s passed, %s failed\n' "$pass" "$fails"
[[ "$fails" -eq 0 ]] && { [[ -n "${TEST_ONLY:-}" ]] || [[ "$pass" -eq "$EXPECTED" ]]; }
