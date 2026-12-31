#!/usr/bin/env bash
# shellcheck disable=SC2015,SC2016,SC2154 # sourced: the caller defines the helpers
# test-heavy-slot-queue.sh: the queue, label, stop, hostile-state and storm cases of
# test-heavy-slot.sh, sourced by test-heavy-slot-cases.sh.
set -euo pipefail

case_fifo() {
  export EM_SLOTS=1
  hold fifo
  await_file "$T/started.fifo" || bad "holder fifo never started"
  : > "$T/order"
  queue_up a --wait 90
  QA=$LAST
  queue_up b --wait 90
  QB=$LAST
  queue_up c --wait 90
  QC=$LAST
  hs status
  check "status lists the waiters in arrival order" 0 "3 waiting" "waiter 1, place" "wrapper pid $QA" \
    "waiter 3, place"
  grep -n "wrapper pid" "$T/out" | grep -q "^3:.*pid $QA, command pid -:" &&
    grep -q "^waiter 3, .*pid $QC, command pid -:" "$T/out" &&
    ok "the first waiter is listed first and the last last" || bad "waiters out of order in: $(cat "$T/out")"
  kill -STOP "$QA" "$QB" "$QC"
  finish fifo "$HOLDER"
  hs run --wait 0 -- true
  check "with the slot free, a new run does not pass 3 stopped waiters, which keep their places" 75 \
    "3 runs are queued ahead"
  kill -CONT "$QC"
  sleep 2
  kill -CONT "$QB"
  sleep 2
  kill -CONT "$QA"
  for p in $QA $QB $QC; do exits "$p"; done
  [[ "$(cat "$T/order")" == "a b c " ]] && ok "3 waiters continued last first still take the slot in arrival order" ||
    bad "3 waiters took the slot in the order '$(cat "$T/order")', not 'a b c '"
}

# The planted gone holder sends the new run to prune and claim, so only the claim's head and room
# checks keep the stopped weight 2 waiter ahead from being passed when 2 slots free.
case_stopped_head() {
  export EM_SLOTS=2
  hold c1
  C1=$HOLDER
  hold c2
  C2=$HOLDER
  await_file "$T/started.c1" && await_file "$T/started.c2" || bad "holders c1 and c2 never started"
  : > "$T/order"
  queue_up cw --weight 2 --wait 90
  QCW=$LAST
  kill -STOP "$QCW"
  finish c1 "$C1"
  finish c2 "$C2"
  plant "{\"n\":2,\"weight\":1,\"wrapper\":$$,\"wrapper_start\":1,\"queued\":1,\"started\":1,\"cmd\":\"planted\"}"
  hs run --wait 0 -- true
  check "a run that takes a gone slot over still leaves 2 free slots to the stopped weight 2 waiter ahead" 75 \
    "took over" "1 runs are queued ahead"
  kill -CONT "$QCW"
  exits "$QCW"
  [[ "$RC" == 0 && "$(cat "$T/order")" == "cw " ]] && ok "the weight 2 waiter then takes both slots" ||
    bad "the weight 2 waiter gave exit $RC"
}

case_weights() {
  export EM_SLOTS=2
  hold x
  HX=$HOLDER
  hold y
  HY=$HOLDER
  await_file "$T/started.x" && await_file "$T/started.y" || bad "holders x and y never started"
  : > "$T/order"
  queue_up dt --wait 90
  QDT=$LAST
  queue_up dk --wait 90
  QDK=$LAST
  queue_up two --weight 2 --wait 90
  QTWO=$LAST
  queue_up one --wait 90
  QONE=$LAST
  kill -TERM "$QDT" 2> /dev/null || true
  exits "$QDT"
  [[ "$RC" == 143 ]] && ok "TERM to a waiter exits 143" || bad "TERM to a waiter gave exit $RC"
  kill -KILL "$QDK" 2> /dev/null || true
  { wait "$QDK" || true; } 2> /dev/null
  finish x "$HX"
  sleep 3
  finish y "$HY"
  exits "$QTWO"
  exits "$QONE"
  [[ "$(cat "$T/order")" == "two one " ]] &&
    ok "a weight 1 waiter does not take 1 free slot ahead of a weight 2 waiter, and waiters gone by TERM or KILL hold neither back" ||
    bad "with 1 slot free for 3 s and then 2, the waiters ran as '$(cat "$T/order")', not 'two one '"
  grep -q "dropped place" "$T/q.two" "$T/q.one" && ok "a waiter behind a KILLed one drops its place" ||
    bad "no waiter dropped the KILLed waiter's place: $(cat "$T/q.two" "$T/q.one")"
}

case_labels() {
  export EM_SLOTS=1
  hold lab --label lab-hold
  HL=$HOLDER
  await_file "$T/started.lab" || bad "the labelled holder never started"
  queue_up lw --wait forever --label lab-wait
  WL=$LAST
  hs status
  check "status shows each holder and waiter with its label, weight, PID and time" 0 "label lab-hold, weight 1, since" \
    "wrapper pid $HL" "label lab-wait, weight 1, queued" "wrapper pid $WL, command pid -:"
  for kind in waiter holder; do
    if [[ "$kind" == waiter ]]; then label=lab-wait pid=$WL; else label=lab-hold pid=$HL; fi
    hs status --label "$label"
    [[ "$RC" == 0 && "$(cat "$T/out")" == "$pid" ]] && ok "status --label prints only a $kind's wrapper PID" ||
      bad "status --label $label gave exit $RC and '$(cat "$T/out")', not $pid"
  done
  hs status --label lab
  [[ "$RC" == 1 && ! -s "$T/out" ]] && ok "status --label matches no label it is only the prefix of" ||
    bad "status --label lab gave exit $RC and '$(cat "$T/out")'"
  hs status --label nope
  check "status --label exits 1 for a label no run has" 1
  hs status --label lab-wait
  kill -TERM "$(cat "$T/out")" 2> /dev/null || true
  exits "$WL"
  hs status
  [[ "$RC" == 0 ]] && grep -q '0 waiting' "$T/out" && ! grep -q '^waiter ' "$T/out" &&
    ok "a waiter ended by TERM to its printed PID leaves no place behind" || bad "the TERMed waiter left its place: $(cat "$T/out")"
  hs status --label lab-hold
  found="$(cat "$T/out")"
  kill -TERM "$found" 2> /dev/null || true
  exits "$HL"
  [[ "$found" == "$HL" && "$RC" == 143 ]] && await_gone "$(cat "$T/pid.lab")" && await_gone "$(cat "$T/bg.lab")" &&
    free_is 1 1 && ok "TERM to the PID status --label prints for a holder kills its tree and frees its slot" ||
    bad "status --label printed '$found' for holder $HL, whose run gave exit $RC and left its tree or slot"
  hold kw --label lab-kw
  await_file "$T/started.kw" || bad "holder kw never started"
  kill -KILL "$HOLDER" 2> /dev/null || true
  { wait "$HOLDER" || true; } 2> /dev/null
  hs status --label lab-kw
  found="$(cat "$T/out")"
  [[ "$RC" == 0 && "$found" == "$(cat "$T/pid.kw")" ]] &&
    ok "status --label prints the command's root PID once a holder's wrapper is dead" ||
    bad "status --label for a holder whose wrapper died gave exit $RC and '$found', not $(cat "$T/pid.kw")"
  pkill -TERM -P "$found" 2> /dev/null || true
  kill -TERM "$found" 2> /dev/null || true
  hs run --wait 10 -- true
  check "TERM to that PID and its descendants ends the tree, and the next run takes the slot over" 0 "took over"
}

case_killed_waiter() {
  export EM_SLOTS=1
  hold kqh
  await_file "$T/started.kqh" || bad "holder kqh never started"
  start "$T/q.kq" run --wait 90 --label lab-killed -- true
  KQ=$LAST
  await_queued kq
  start "$T/q.kb" run --wait 90 -- sh -c ': > "$1/started.kb"' _ "$T"
  KB=$LAST
  await_queued kb
  kill -KILL "$KQ" 2> /dev/null || true
  { wait "$KQ" || true; } 2> /dev/null
  hs status --label lab-killed
  [[ "$RC" == 1 && ! -s "$T/out" ]] && ok "status --label prints no PID for a waiter killed with KILL" ||
    bad "status --label for a KILLed waiter gave exit $RC and '$(cat "$T/out")'"
  touch "$T/release.kqh"
  await_gone "$(cat "$T/pid.kqh")" || bad "holder kqh's command never ended"
  t0="$(now_ms)"
  await_file "$T/started.kb" || true
  t1="$(now_ms)"
  [[ -e "$T/started.kb" && $((t1 - t0)) -le 2000 ]] &&
    ok "a KILLed waiter ahead holds the next run less than 2 s ($((t1 - t0)) ms)" ||
    bad "the run behind a KILLed waiter started after $((t1 - t0)) ms"
  exits "$HOLDER"
  exits "$KB"
}

# found_within <label>: polls status --label from the moment the run in LAST started until it
# prints that run's PID, and sets FOUND_MS.
found_within() {
  local t0
  t0="$(now_ms)"
  while ! { "${HS[@]}" status --label "$1" > "$T/fw" 2>&1 && [[ "$(cat "$T/fw")" == "$LAST" ]]; }; do
    [[ $(($(now_ms) - t0)) -lt 10000 ]] || break
  done
  FOUND_MS=$(($(now_ms) - t0))
}

case_found_fast() {
  export EM_SLOTS=1
  start "$T/hold.fw" run --label fw-hold --wait 30 -- bash -c "$HOLD" _ "$T" fwh
  FWH=$LAST
  found_within fw-hold
  [[ $FOUND_MS -le 1000 ]] && ok "status --label finds a run that claims at once within 1 s (${FOUND_MS} ms)" ||
    bad "status --label took ${FOUND_MS} ms to find a run that claimed at once"
  start "$T/q.fww" run --label fw-wait --wait 30 -- true
  FWW=$LAST
  found_within fw-wait
  [[ $FOUND_MS -le 1000 ]] && ok "status --label finds a waiter within 1 s of its start (${FOUND_MS} ms)" ||
    bad "status --label took ${FOUND_MS} ms to find a waiter"
  await_file "$T/started.fwh" || bad "holder fwh never started"
  finish fwh "$FWH"
  exits "$FWW"
}

# A 3-deep tree whose deepest shell ignores TERM, so only KILL after the grace ends it.
case_stop() {
  export EM_SLOTS=1
  printf '%s\n' '#!/bin/bash' 'echo $$ > "$2/pid.tree$1"' \
    'if [ "$1" -lt 3 ]; then "$0" $(($1 + 1)) "$2" & wait; exit; fi' \
    "trap '' TERM" 'touch "$2/tree.up"' 'i=0; while [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done' > "$T/tree.sh"
  chmod +x "$T/tree.sh"
  start "$T/hold.tree" run --label lab-tree --wait 30 -- "$T/tree.sh" 1 "$T"
  TW=$LAST
  await_file "$T/tree.up" || bad "the 3-deep tree never started"
  start "$T/q.sw" run --label lab-sw --wait 90 -- true
  SW=$LAST
  await_queued sw
  hs stop --label lab-sw --grace 1
  check "stop on a waiter exits 0" 0
  exits "$SW"
  hs status
  [[ "$RC" == 0 ]] && grep -q '0 waiting' "$T/out" && ok "a stopped waiter gives up its place" ||
    bad "the stopped waiter kept its place: $(cat "$T/out")"
  { hs stop --label lab-tree --grace 1 && gone "$TW" && wait "$TW"; } 2> /dev/null || true
  check "stop on a holder whose tree ignores TERM exits 0" 0
  gone "$(cat "$T/pid.tree1")" && gone "$(cat "$T/pid.tree2")" && gone "$(cat "$T/pid.tree3")" && gone "$TW" &&
    ok "stop leaves no part of a 3-deep tree after the grace, the TERM-ignoring shell included" ||
    bad "stop left part of the tree running"
  free_is 1 1 && ok "stop frees the holder's slot" || bad "stop left the slot held: $("${HS[@]}" status)"
  hs stop --label lab-none
  check "stop on a label no run has exits 1" 1
}

# hostile <name> <setup words...>: in a state folder of its own, runs the setup, then a run with a
# 20 s bound, and checks it exits 70 without its command running or anything changing outside.
hostile() {
  local name="$1"
  shift
  export XDG_STATE_HOME="$T/hostile-$name"
  STATE="$XDG_STATE_HOME/eng-mode/slots/state"
  mkdir -p "$STATE/runs" "$T/outside-$name"
  : > "$T/outside-$name/marker"
  "$@"
  hs_timed run --wait 2 -- sh -c ': > "$1/ran.$2"' _ "$T" "$name"
  check "a state that is $name stops a run with 70, without a hang" 70 "cannot count the slots safely"
  [[ ! -e "$T/ran.$name" && "$(ls -A "$T/outside-$name")" == marker ]] &&
    ok "a state that is $name runs no command and writes nothing outside the state folder" ||
    bad "with a state that is $name the command ran or the outside folder changed: $(ls -A "$T/outside-$name")"
  export XDG_STATE_HOME="$T/state"
  STATE="$XDG_STATE_HOME/eng-mode/slots/state"
}

case_hostile() {
  export EM_SLOTS=1
  hostile symlink ln -s "$T/outside-symlink" "$T/hostile-symlink/eng-mode/slots/state/state.json"
  hostile folder mkdir "$T/hostile-folder/eng-mode/slots/state/state.json"
  hostile fifo mkfifo "$T/hostile-fifo/eng-mode/slots/state/state.json"
  hostile linked-folder sh -c 'rm -rf "$1/state" && ln -s "$2" "$1/state"' _ "$T/hostile-linked-folder/eng-mode/slots" \
    "$T/outside-linked-folder"
  hostile fifo-lock mkfifo "$T/hostile-fifo-lock/eng-mode/slots/state/lock"
  hold hr
  await_file "$T/started.hr" || bad "holder hr never started"
  plant '{"n":1,"weight":"08","wrapper":1,"queued":1,"started":1,"cmd":"planted"}' \
    '{"n":1,"weight":18446744073709551615,"wrapper":1,"queued":1,"started":1,"cmd":"planted"}' \
    '{"id":-3,"n":1,"weight":1,"wrapper":1,"queued":1,"started":1,"cmd":"planted"}'
  hs_timed run --wait 1 -- true
  check "records with weight 08, a 20-digit weight or a negative id are dropped and the live holder still counts" \
    75 "dropped 3 broken records" "pid $HOLDER"
  finish hr "$HOLDER"
  hs_timed run --wait 2 -- true
  check "once the holder ends the slot is free" 0
}

case_overlap() {
  export EM_SLOTS=3
  overlap overlap 12
  unset EM_SLOTS
  overlap default-n 9 --wait 120 --label race
}

case_defaults() {
  unset EM_SLOTS
  ncpu="$(sysctl -n hw.ncpu 2> /dev/null || getconf _NPROCESSORS_ONLN)"
  hs run --weight 4 -- true
  check "slots default to 3" 64 "only 3"
  hs run --weight 3 --wait 30 -- bash -c "$ENVQ"
  check "3 default slots export every core to a run holding all 3" 0 "3 -j$ncpu $ncpu $ncpu $ncpu"
  EM_SLOTS=2 hs run --slots 5 --weight 5 --wait 30 -- true
  check "--slots overrides EM_SLOTS and the default" 0
}

case_storm() {
  local seed
  for seed in 101 202 303; do
    RC=0
    python3 "$KIT" storm --seed "$seed" --runs 40 --slots 3 --out "$T/storm-$seed" -- "${HS[@]}" > "$T/out" 2>&1 || RC=$?
    check "storm $seed: the cap holds, no waiter is passed and no run takes over 2 s to claim its slots once its turn came: $(cat "$T/out")" 0
  done
}

if want forever; then
  FOREVER='echo $$ > "$1/pid.fv"; touch "$1/started.fv"; i=0; while [ ! -e "$1/release.fv" ] && [ $i -lt 3000 ]; do sleep 0.2; i=$((i + 1)); done'
  XDG_STATE_HOME="$T/state-forever" EM_SLOTS=1 start "$T/hold.fv" run --wait 30 -- bash -c "$FOREVER" _ "$T"
  FVH=$LAST
  await_file "$T/started.fv" || bad "the holder for the --wait forever case never started"
  XDG_STATE_HOME="$T/state-forever" EM_SLOTS=1 start "$T/q.fv" run --wait forever -- sh -c ': > "$1/ran.fv"' _ "$T"
  FVW=$LAST
  FV_START=$SECONDS
  await_queued fv
fi
for c in fifo stopped_head weights labels killed_waiter found_fast stop hostile overlap defaults storm; do
  want "$c" && "case_$c"
done
if want forever; then
  ! gone "$FVW" && ok "a --wait forever waiter still waits after $((SECONDS - FV_START)) s" ||
    bad "the --wait forever waiter ended after at most $((SECONDS - FV_START)) s: $(cat "$T/q.fv")"
  touch "$T/release.fv"
  exits "$FVW"
  [[ "$RC" == 0 && -e "$T/ran.fv" ]] && ok "the --wait forever waiter then gets its slot and runs" ||
    bad "the --wait forever waiter gave exit $RC once its slot came free"
  exits "$FVH"
fi
