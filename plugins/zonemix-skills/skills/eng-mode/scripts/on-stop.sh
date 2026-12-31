#!/usr/bin/env bash
# on-stop.sh: a Claude Code Stop hook that runs an enrolled clone's fast check on a builder's
# worktree and blocks the stop while the check fails, so the builder hears its branch is red before
# it reports done. It is early feedback only: the merge gate still decides.
# Usage: on-stop.sh < Stop hook JSON. Run by hand, it reads no input from a terminal and uses $PWD.
# It handles the Stop event only: any other hook_event_name exits 0 at once and silently, and an
# absent one counts as Stop. A builder run as a subagent is not checked here, since its folder is
# its parent's; wip-gate.sh report is its check.
# The folder is the input's cwd, else $PWD when stdin is empty or not JSON. It exits 0 at once and
# prints nothing unless that folder is in a linked worktree, not the clone's main one, with a branch
# checked out, in a clone enrolled with enroll.sh whose config has a check, an argv array of strings.
# A worktree whose path holds a newline is skipped. An inherited GIT_DIR, GIT_WORK_TREE,
# GIT_COMMON_DIR, GIT_INDEX_FILE, GIT_OBJECT_DIRECTORY or GIT_PREFIX is ignored.
# The key is the worktree's tree as it stands, tracked changes and untracked files but not ignored
# ones, staged through a temporary index and object folder so neither the worktree, its git folder
# nor the clone's object store changes, combined with the check's argv. A sparse checkout's skipped
# entries stay in that tree, as in a full checkout. Each stop hashes the untracked files, so a large
# one (100 MB took 14 s) slows the first stop after it changes; ignore it in git. A gitlink whose
# repository has changes or untracked files, with or without .gitmodules, is not in that tree, so
# while one exists the check runs and the cache is neither read nor written.
# Results live per worktree in a folder under ${XDG_STATE_HOME:-$HOME/.local/state}/eng-mode/on-stop/,
# which records the worktree's path and keeps the newest 10 keys, the full logs and the counts of
# blocks in a row of the newest 10 sessions. Each run past the early exit removes the folders whose
# recorded worktree is gone, unless their lock is held. A lock makes a second stop in the same
# worktree wait up to EM_STOP_LOCK_WAIT (default 60 s) for the first and reuse its result.
# A key seen passing exits 0, and one seen failing blocks again, without rerunning the check.
# Otherwise the check runs in the worktree root with stdin from /dev/null through heavy-slot.sh run
# --wait EM_STOP_SLOT_WAIT (default 20 s), and is stopped after EM_STOP_TIME_LIMIT seconds (default
# 300) by a TERM to heavy-slot, which stops the check's process tree and frees its slot.
# Known limit: inside a heavy-slot run (EM_SLOTS_HELD set) heavy-slot runs the check directly, so
# the time limit's TERM reaches only the check's own process, not its children.
# Exit codes: 0 when the check passes. 2 when it fails, with {"decision":"block","reason":...} on
# stdout and the same text on stderr, at most 8000 characters: the check, cut to 1000 characters in
# every message, and its exit code, the end of the last 40 lines of its output, the full log's path,
# and to fix it or say in the report that the red state is intended. 0 with NOT RUN when heavy-slot
# gave no slot in time or refused before the check started, the time limit hit or the lock wait ran
# out, which is never cached. After 3 blocks in a row in one session, whatever their keys, a failing
# check exits 0 saying it still fails and the merge gate will refuse the branch, until a pass in that
# session resets its count. Any error in this script exits 0 too, so a broken hook never traps an
# agent. Those exit-0 notes and errors print as {"systemMessage":...} on stdout and as one stderr
# line, so the person at the terminal sees why a stop was allowed; the early exits print nothing.
set -euo pipefail

STATE="${XDG_STATE_HOME:-$HOME/.local/state}/eng-mode/on-stop"
MAX_BLOCKS=3 KEEP=10 TAIL=40 CAP=8000 SHOWN_MAX=1000
TOP="" CACHE="" RUN="" KEY="" CHECK_JSON="" TMP_INDEX="" TMP_OBJECTS="" HS_PID="" TIMER_PID="" SHOWN="" BLOCKS=""
DIR="" EVENT="" SESSION="" LOCKED=0 BLOCKED=0 NOCACHE=0
SLOT_WAIT=20 LIMIT=300 LOCK_WAIT=60 RAN_RC=0 HERE=.
ARGV=()

say() {
  printf 'on-stop: %s\n' "$*" >&2
}

# Prints $1 as one stderr line and as a systemMessage on stdout, escaped by hand when jq is missing.
tell() {
  local m="on-stop: $1"
  say "$1"
  if command -v jq > /dev/null 2>&1; then
    jq -nc --arg m "$m" '{systemMessage: $m}' || true
    return 0
  fi
  m="${m//\\/\\\\}"
  m="${m//\"/\\\"}"
  printf '{"systemMessage":"%s"}\n' "${m//[[:cntrl:]]/ }"
}

oops() {
  tell "$*; this stop is allowed"
  exit 0
}

notice() {
  tell "$1"
  exit 0
}

stop_run() {
  if [[ -n "$TIMER_PID" ]]; then
    kill -TERM "$TIMER_PID" 2> /dev/null || true
    wait "$TIMER_PID" 2> /dev/null || true
    TIMER_PID=""
  fi
  if [[ -n "$HS_PID" ]]; then
    kill -TERM "$HS_PID" 2> /dev/null || true
    wait "$HS_PID" 2> /dev/null || true
    HS_PID=""
  fi
}

# shellcheck disable=SC2329 # the EXIT trap runs it
on_exit() {
  local rc=$?
  trap - EXIT
  stop_run
  [[ -z "$TMP_INDEX$TMP_OBJECTS" ]] || rm -rf "$TMP_INDEX" "$TMP_OBJECTS"
  [[ -z "$RUN" ]] || rm -f "$RUN.started" "$RUN.timeout" "$RUN.log"
  [[ $LOCKED -eq 0 ]] || em_unlock "$CACHE/state" 2> /dev/null || true
  if [[ $rc -eq 0 || ($rc -eq 2 && $BLOCKED -eq 1) ]]; then exit "$rc"; fi
  tell "failed inside itself with exit $rc, so this stop is allowed; run it by hand in the worktree to see why"
  exit 0
}

sha() {
  if command -v shasum > /dev/null 2>&1; then shasum -a 256; else sha256sum; fi | cut -d' ' -f1
}

# Sets DIR, EVENT and SESSION from the first JSON object on stdin, each empty when absent.
read_input() {
  if [[ -t 0 ]]; then return 0; fi
  { IFS= read -r -d '' DIR && IFS= read -r -d '' EVENT && IFS= read -r -d '' SESSION; } < <(jq -jn \
    'first(inputs | objects) | [.cwd, .hook_event_name, .session_id] | .[] | (strings // ""), "\u0000"' \
    2> /dev/null) || true
}

# Sets TOP when folder $1 is in a linked worktree on a branch of an enrolled clone.
eligible() {
  local paths lines gitdir common cfg
  [[ -d "$1" ]] || return 1
  paths="$(git -C "$1" rev-parse --path-format=absolute --show-toplevel --git-dir --git-common-dir 2> /dev/null)" ||
    return 1
  lines="${paths//[!$'\n']/}"
  [[ ${#lines} -eq 2 ]] || return 1
  TOP="${paths%%$'\n'*}"
  common="${paths##*$'\n'}"
  gitdir="${paths#*$'\n'}"
  gitdir="${gitdir%%$'\n'*}"
  [[ "$gitdir" != "$common" ]] || return 1
  git -C "$TOP" symbolic-ref -q HEAD > /dev/null 2>&1 || return 1
  cfg="$(em_config_path "$TOP" 2> /dev/null)" || return 1
  [[ -f "$cfg" ]] || return 1
  CHECK_JSON="$(em_config "$TOP" '.check // empty | tojson' 2> /dev/null)" ||
    oops "can't read the eng-mode config $cfg; fix it or rewrite it with enroll.sh"
  [[ -n "$CHECK_JSON" ]] || return 1
  printf '%s' "$CHECK_JSON" | jq -e 'type == "array" and length > 0 and all(.[]; type == "string")' > /dev/null ||
    oops "the check in $cfg is not an argv array of strings; rewrite it with enroll.sh --check '[\"scripts/check.sh\"]' --force"
}

load_settings() {
  local a
  SLOT_WAIT="${EM_STOP_SLOT_WAIT:-20}"
  LIMIT="${EM_STOP_TIME_LIMIT:-300}"
  LOCK_WAIT="${EM_STOP_LOCK_WAIT:-60}"
  case "$SLOT_WAIT$LIMIT$LOCK_WAIT" in
    *[!0-9]*) oops "EM_STOP_SLOT_WAIT, EM_STOP_TIME_LIMIT and EM_STOP_LOCK_WAIT must be whole seconds" ;;
  esac
  while IFS= read -r -d '' a; do ARGV+=("$a"); done < <(printf '%s' "$CHECK_JSON" | jq -j '.[] | (., "\u0000")')
  SHOWN="${ARGV[*]}"
  [[ ${#SHOWN} -le $SHOWN_MAX ]] || SHOWN="${SHOWN:0:$SHOWN_MAX}..."
  CACHE="$STATE/${TOP##*/}-$(printf '%s' "$TOP" | sha | cut -c1-16)"
  RUN="$CACHE/run.$$"
  BLOCKS="$CACHE/blocks.$(printf '%s' "$SESSION" | sha | cut -c1-16)"
  mkdir -p "$CACHE" || oops "can't create the cache folder $CACHE"
  [[ -f "$CACHE/worktree" ]] || printf '%s\n' "$TOP" > "$CACHE/worktree"
}

# Removes the cache folders whose recorded worktree is gone, never one with no record or a held lock.
prune_gone() {
  local d wt
  for d in "$STATE"/*/; do
    d="${d%/}"
    wt="$(cat "$d/worktree" 2> /dev/null)" || continue
    [[ -n "$wt" && ! -d "$wt" ]] || continue
    (EM_LOCK_WAIT=0 em_lock "$d/state" 2> /dev/null && rm -rf "$d") || true
  done
}

# Removes the run files left by a KILLed run: those whose process is gone and those with this PID.
sweep_runs() {
  local f pid
  for f in "$CACHE"/run.*; do
    pid="${f##*/run.}"
    pid="${pid%%.*}"
    if [[ -e "$f" ]] && { [[ "$pid" == "$$" ]] || ! kill -0 "$pid" 2> /dev/null; }; then rm -f "$f"; fi
  done
  return 0
}

# Sets KEY from the worktree's tree, staged into a copy of its index and a temporary object folder.
tree_key() {
  local paths tree
  paths="$(git -C "$TOP" rev-parse --path-format=absolute --git-path index --git-path objects)"
  TMP_INDEX="$(mktemp "$CACHE/index.XXXXXX")"
  TMP_OBJECTS="$(mktemp -d "$CACHE/objects.XXXXXX")"
  if [[ -f "${paths%%$'\n'*}" ]]; then cp "${paths%%$'\n'*}" "$TMP_INDEX"; else rm -f "$TMP_INDEX"; fi
  tree="$(export GIT_INDEX_FILE="$TMP_INDEX" GIT_OBJECT_DIRECTORY="$TMP_OBJECTS" \
    GIT_ALTERNATE_OBJECT_DIRECTORIES="${paths##*$'\n'}"
    git -C "$TOP" -c core.splitIndex=false add -A --sparse > /dev/null 2>&1 &&
      git -C "$TOP" -c core.splitIndex=false write-tree 2> /dev/null)" ||
    oops "git could not stage $TOP into a temporary index, so the check did not run"
  rm -rf "$TMP_INDEX" "$TMP_OBJECTS"
  TMP_INDEX="" TMP_OBJECTS=""
  KEY="$(printf '%s\n%s' "$tree" "$CHECK_JSON" | sha)"
  if dirty_gitlink; then NOCACHE=1; fi
}

# True when a gitlink in the worktree, with or without .gitmodules, has changes or untracked files.
dirty_gitlink() {
  local st re=$'\n''[12u] [^ ]+ S(.M|..U)'
  st="$(git -C "$TOP" --no-optional-locks status --porcelain=v2 --ignore-submodules=none 2> /dev/null)" || return 0
  [[ $'\n'"$st" =~ $re ]]
}

start_timer() {
  local flag="$RUN.timeout" target="$HS_PID" born
  born="$(em_pid_started "$HS_PID" 2> /dev/null || true)"
  (
    s=""
    trap '[[ -z "$s" ]] || kill "$s" 2> /dev/null; exit 0' TERM
    sleep "$LIMIT" &
    s=$!
    wait "$s"
    [[ -n "$born" && "$(em_pid_started "$target" 2> /dev/null)" == "$born" ]] || exit 0
    : > "$flag"
    kill -TERM "$target" 2> /dev/null || true
  ) &
  TIMER_PID=$!
}

# Runs the check through heavy-slot and sets RAN_RC to its exit code. A wrapper touches
# $RUN.started first, so an exit from heavy-slot before the check starts is told apart from the check's.
run_check() {
  local rc=0
  # shellcheck disable=SC2016 # the -c script expands its own arguments
  (cd "$TOP" && exec "$BASH" "$HERE/heavy-slot.sh" run --wait "$SLOT_WAIT" -- \
    "$BASH" -c ': > "$1" && shift && exec "$@"' on-stop "$RUN.started" "${ARGV[@]}") \
    < /dev/null > "$RUN.log" 2>&1 &
  HS_PID=$!
  start_timer
  wait "$HS_PID" || rc=$?
  HS_PID=""
  stop_run
  RAN_RC="$rc"
}

not_run() {
  notice "the check $SHOWN was NOT RUN to the end in $TOP, since $1; this stop is allowed"
}

# Prints the cache folder's files named <prefix $1>*<suffix $2>, past the newest KEEP.
past_newest() {
  # shellcheck disable=SC2012 # these names are hex, so ls -t lists them safely
  ls -1t "$CACHE/$1"*"$2" | tail -n +$((KEEP + 1))
}

record() {
  local old
  printf '%s\n' "$1" > "$CACHE/$KEY.result"
  past_newest "" .result | while IFS= read -r old; do rm -f "$old" "${old%.result}.log"; done
}

passed() {
  rm -f "$BLOCKS"
  exit 0
}

block() {
  local rc="$1" log="$2" n="" head out foot room r old
  n="$(cat "$BLOCKS" 2> /dev/null || true)"
  [[ "$n" =~ ^[0-9]+$ ]] || n=0
  n=$((n + 1))
  if [[ $n -gt $MAX_BLOCKS ]]; then
    notice "the check $SHOWN still fails with exit $rc (log $log) after $MAX_BLOCKS blocked stops in a row, so this stop is allowed; the merge gate will refuse this branch until the check passes"
  fi
  printf '%s\n' "$n" > "$BLOCKS"
  past_newest blocks. "" | while IFS= read -r old; do rm -f "$old"; done
  head="on-stop: the check $SHOWN failed with exit $rc in $TOP. The end of the last $TAIL lines of its output:"
  out="$(tail -n "$TAIL" "$log" 2> /dev/null || true)"
  foot="on-stop: full log: $log"$'\n'"on-stop: fix it before you stop, or, if this red state is intended, say so in your report."
  room=$((CAP - ${#head} - ${#foot} - 2))
  [[ $room -gt 0 ]] || room=0
  [[ ${#out} -le $room ]] || out="${out:$((${#out} - room))}"
  r="$head"$'\n'"$out"$'\n'"$foot"
  r="${r:0:$CAP}"
  jq -nc --arg r "$r" '{decision: "block", reason: $r}'
  printf '%s\n' "$r" >&2
  BLOCKED=1
  exit 2
}

decide() {
  local result="" log="$CACHE/$KEY.log"
  [[ $NOCACHE -eq 1 || ! -f "$CACHE/$KEY.result" ]] || result="$(cat "$CACHE/$KEY.result")"
  [[ "$result" != pass ]] || passed
  if [[ "$result" =~ ^fail\ [0-9]+$ ]]; then block "${result#fail }" "$log"; fi
  run_check
  [[ ! -e "$RUN.timeout" ]] || not_run "it ran past EM_STOP_TIME_LIMIT of $LIMIT s and was stopped"
  if [[ ! -e "$RUN.started" ]]; then
    not_run "heavy-slot ended with exit $RAN_RC before the check started: $(grep '^heavy-slot:' "$RUN.log" 2> /dev/null | tail -n 1 || true)"
  fi
  [[ $NOCACHE -eq 0 ]] || log="$CACHE/uncached.log"
  mv -f "$RUN.log" "$log"
  if [[ $NOCACHE -eq 0 && "$RAN_RC" -eq 0 ]]; then record pass; fi
  if [[ $NOCACHE -eq 0 && "$RAN_RC" -ne 0 ]]; then record "fail $RAN_RC"; fi
  [[ "$RAN_RC" -ne 0 ]] || passed
  block "$RAN_RC" "$log"
}

main() {
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_PREFIX
  if ! command -v jq > /dev/null 2>&1 || ! type -P git > /dev/null 2>&1; then
    oops "it needs jq and git on PATH, so the check did not run"
  fi
  read_input
  [[ -z "$EVENT" || "$EVENT" == Stop ]] || exit 0
  SESSION="${SESSION:-none}"
  eligible "${DIR:-$PWD}" || exit 0
  load_settings
  prune_gone
  if ! EM_LOCK_WAIT="$LOCK_WAIT" em_lock "$CACHE/state" 2> /dev/null; then
    notice "the check $SHOWN was NOT RUN in $TOP, since another stop check is still running in that worktree after EM_STOP_LOCK_WAIT of $LOCK_WAIT s; this stop is allowed"
  fi
  LOCKED=1
  sweep_runs
  tree_key
  decide
}

trap on_exit EXIT
trap 'exit 0' TERM INT HUP
case "${BASH_SOURCE[0]}" in
  */*) HERE="${BASH_SOURCE[0]%/*}" ;;
  *) HERE=. ;;
esac
HERE="$(cd "$HERE" && pwd)"
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$HERE/lib/eng-mode-lib.sh"
main "$@"
