#!/usr/bin/env bash
# shellcheck disable=SC2015,SC2016,SC2034,SC2154 # sourced: the caller defines the helpers and reads STATE
# test-heavy-slot-previous.sh: the cases of test-heavy-slot.sh for live runs of the previous
# heavy-slot.sh, which kept 1 slot-N folder per held slot, sourced by test-heavy-slot-files.sh.
# Every case plants those folders in a state folder of its own and only processes this suite
# started.
set -euo pipefail

# previous <name>: points the suite at a state folder of its own. Sets OLD to the slots folder in
# which the previous limiter kept its slot-N folders.
previous() {
  export XDG_STATE_HOME="$T/previous-$1"
  STATE="$XDG_STATE_HOME/eng-mode/slots/state"
  OLD="$XDG_STATE_HOME/eng-mode/slots"
  mkdir -p "$OLD"
}

# lstart_of <pid>: the start time the previous limiter recorded for a PID.
lstart_of() { LC_ALL=C TZ=UTC ps -o lstart= -p "$1" | sed -e 's/^ *//' -e 's/ *$//'; }

# old_owner <slot> <pid> <started> <weight>: an owner file as the previous limiter wrote it.
old_owner() {
  mkdir -p "$OLD/slot-$1"
  printf 'pid=%s\nstarted=%s\nsince=2026-12-20T00:00:00Z\nweight=%s\nn=3\ncmd=old run\n' \
    "$2" "$3" "$4" > "$OLD/slot-$1/owner"
}

fingerprint() { python3 "$KIT" fingerprint "$OLD" | grep '/slot-' || true; }

# unchanged <name>: the previous limiter's folders are byte for byte as $T/fp.<name> recorded.
unchanged() {
  [[ "$(fingerprint)" == "$(cat "$T/fp.$1")" ]] && ok "$1: the previous limiter's folders and owner files are unchanged" ||
    bad "$1: the previous limiter's folders changed"
}

case_previous_live() {
  export EM_SLOTS=1
  previous live
  unrelated oldlive
  local p=$LAST w
  old_owner 1 "$p" "$(lstart_of "$p")" 1
  fingerprint > "$T/fp.live"
  hs run --wait 1 -- true
  check "a live run of the previous limiter at weight 1 of 1 makes a new run wait" 75 \
    "runs of the previous limiter hold 1 of the slots"
  hs status
  check "status counts it in 1 line, with 0 free" 0 "0 of 1 free" "runs of the previous limiter hold 1 of the slots"
  start "$T/q.prev" run --wait 30 -- sh -c ': > "$1/ran.prev"' _ "$T"
  w=$LAST
  await_queued prev
  [[ ! -e "$T/ran.prev" ]] && ok "no run starts beside it" || bad "a run started beside a live run of the previous limiter"
  kill -KILL "$p" 2> /dev/null || true
  { wait "$p" || true; } 2> /dev/null
  exits "$w"
  [[ "$RC" == 0 && -e "$T/ran.prev" ]] && ok "once that run's process ends, the waiting run starts" ||
    bad "the waiting run gave exit $RC: $(cat "$T/q.prev")"
  unchanged live
}

# The previous limiter wrote 1 folder per slot, each naming the run's whole weight.
case_previous_weight() {
  export EM_SLOTS=3
  previous weight
  unrelated oldweight
  local p=$LAST started
  started="$(lstart_of "$p")"
  old_owner 1 "$p" "$started" 2
  old_owner 2 "$p" "$started" 2
  fingerprint > "$T/fp.weight"
  hold pw
  await_file "$T/started.pw" && ok "beside a run of weight 2 of 3 of the previous limiter, a run of weight 1 starts" ||
    bad "a run of weight 1 did not start: $(cat "$T/hold.pw")"
  hs run --wait 1 -- true
  check "and a second one waits" 75 "runs of the previous limiter hold 2 of the slots"
  finish pw "$HOLDER"
  kill -KILL "$p" 2> /dev/null || true
  { wait "$p" || true; } 2> /dev/null
  unchanged weight
}

case_previous_dead() {
  export EM_SLOTS=1
  previous dead
  unrelated olddead
  local p=$LAST
  old_owner 1 "$p" "Thu Jan  1 00:00:00 1970" 1
  mkdir -p "$OLD/slot-2"
  printf 'started=%s\nweight=1\nn=1\ncmd=no pid\n' "$(lstart_of "$p")" > "$OLD/slot-2/owner"
  old_owner 3 "$p" "$(lstart_of "$p")" 1
  chmod 000 "$OLD/slot-3/owner"
  mkdir -p "$OLD/slot-4"
  fingerprint > "$T/fp.dead"
  hs run --wait 1 -- true
  check "a reused PID, an owner with no pid, an unreadable owner and an empty folder count for nothing" 0
  hs status
  check "status shows all slots free" 0 "1 of 1 free"
  ! grep -q "previous limiter" "$T/out" && ok "and no line for the previous limiter" ||
    bad "status counted a dead run of the previous limiter: $(cat "$T/out")"
  unchanged dead
  chmod 600 "$OLD/slot-3/owner"
  kill -KILL "$p" 2> /dev/null || true
  { wait "$p" || true; } 2> /dev/null
}

for c in previous_live previous_weight previous_dead; do
  if want "$c"; then "case_$c"; fi
done
export XDG_STATE_HOME="$T/state"
STATE="$XDG_STATE_HOME/eng-mode/slots/state"
