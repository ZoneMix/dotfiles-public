#!/usr/bin/env bash
# shellcheck disable=SC2015,SC2016,SC2154 # sourced: the caller defines the helpers
# test-heavy-slot-files.sh: the cases of test-heavy-slot.sh for run files that go or are planted,
# a double loss, what the limiter cannot know of a STALE holder, abandon after a place collision, a
# child born during the grace, a stale state copy, stray files and folders, planted counters, and
# the one send, sourced by test-heavy-slot-loss.sh.
set -euo pipefail

# field_of <wrapper pid> <place|command>: the place or command PID status shows for that wrapper.
field_of() {
  local out
  out="$("${HS[@]}" status 2> /dev/null || true)"
  if [[ "$2" == place ]]; then
    sed -n "s/.*place \([0-9]*\), .*wrapper pid $1, .*/\1/p" <<< "$out"
  else
    sed -n "s/.*wrapper pid $1, command pid \([0-9]*\):.*/\1/p" <<< "$out"
  fi
}

# locked_file <place> <record JSON>: puts a run file holding the record at that place, already
# locked by a process this suite starts, in 1 rename. Sets LOCKER to its PID.
locked_file() {
  rm -f "$T/locked.ready"
  set -m
  python3 "$KIT" lock "$STATE/$1.run" "$2" "$T/locked.ready" &
  LOCKER=$!
  set +m
  BG="$BG $LOCKER"
  await_file "$T/locked.ready" || bad "the run file at place $1 was never locked"
}

record_at() {
  printf '{"id":%s,"n":1,"weight":1,"label":"%s","wrapper":%s,"wrapper_start":1,"queued":1,"started":1,"pgid":%s,"cmd_start":1,"cmd":"planted"}' \
    "$1" "$2" "$3" "$4"
}

case_runfile_holder() {
  export EM_SLOTS=1
  hold rf
  local a=$HOLDER p
  await_file "$T/started.rf" || bad "holder rf never started"
  p="$(field_of "$a" place)"
  rm -f "$STATE/$p.run"
  sleep 1
  [[ -f "$STATE/$p.run" ]] && ok "a holder puts back its own run file within a poll" ||
    bad "holder rf did not put back its run file $p.run"
  rm -f "$STATE/state.json"
  hs run --wait 1 -- true
  check "a run arriving after a holder's run file and then the state file were lost still waits" 75 \
    "rebuilt the state" "pid $a"
  finish rf "$a"
}

case_runfile_waiter() {
  export EM_SLOTS=1
  hold rwh
  local h=$HOLDER w p
  await_file "$T/started.rwh" || bad "holder rwh never started"
  start "$T/q.rw" run --wait 60 -- sh -c 'exit 7'
  w=$LAST
  await_queued rw
  p="$(field_of "$w" place)"
  rm -f "$STATE/$p.run"
  sleep 1
  hs status
  check "a waiter whose run file was removed keeps its place" 0 "waiter 1, place $p," "wrapper pid $w"
  finish rwh "$h"
  exits "$w"
  [[ "$RC" == 7 ]] && ! grep -q 'exit 70\|system call' "$T/q.rw" &&
    ok "that waiter later runs and exits with its command's status" || bad "that waiter gave exit $RC: $(cat "$T/q.rw")"
}

case_runfile_storm() {
  local plan="1:runfile,1.5:runfile,2:delete,2.5:runfile,3:runfile,3.5:truncate,4:runfile,4.5:runfile"
  plan="$plan,5:object,5.5:runfile,6:runfile,6.5:delete,7:runfile,7.5:runfile,8:truncate"
  RC=0
  python3 "$KIT" storm --seed 505 --runs 40 --slots 3 --out "$T/storm-files" --lose "$plan" \
    -- "${HS[@]}" > "$T/out" 2>&1 || RC=$?
  check "10 run files and 5 state files lost mid-storm, 0.5 s apart: the cap and order hold and no run exits 70: $(cat "$T/out")" 0
}

# The planted run at place 999 names the real CMD's PID with a wrong start time, and a process of
# this suite holds its run file, so stop's TERM and its KILL after the grace both reach the send.
case_send() {
  export EM_SLOTS=1
  start "$T/hold.sd" run --wait 30 --label lab-right -- sleep 300
  local w=$LAST c="" i=0
  while [[ -z "$c" && $i -lt 100 ]]; do
    c="$(field_of "$w" command)"
    sleep 0.1
    i=$((i + 1))
  done
  locked_file 999 "$(record_at 999 lab-send "$c" "$c")"
  hs stop --label lab-send --grace 1
  check "stop on a record naming a live PID with a wrong start time ties nothing and exits 3" 3
  ! gone "$c" && ok "a PID whose start time does not match gets neither TERM nor KILL" ||
    bad "stop signalled PID $c, whose start time did not match"
  kill -KILL "$LOCKER" 2> /dev/null || true
  { wait "$LOCKER" || true; } 2> /dev/null
  hs stop --label lab-right --grace 1
  check "stop on the record with that PID's right start time exits 0" 0
  await_gone "$c" && ok "the same PID with its right start time is stopped" || bad "PID $c survived its own stop"
  { wait "$w" || true; } 2> /dev/null
}

case_same_place() {
  export EM_SLOTS=1
  hold sp
  local a=$HOLDER p q
  await_file "$T/started.sp" || bad "holder sp never started"
  p="$(field_of "$a" place)"
  locked_file "$p" "$(record_at "$p" lab-other 1 1)"
  sleep 1
  q="$(field_of "$a" place)"
  [[ -n "$q" && "$q" -gt "$p" ]] && grep -q "moves to place $q" "$T/hold.sp" &&
    ok "a holder whose place another file took records itself at a new place" ||
    bad "holder sp, at place $p, then showed place '$q': $(cat "$T/hold.sp")"
  kill -KILL "$LOCKER" 2> /dev/null || true
  { wait "$LOCKER" || true; } 2> /dev/null
  rm -f "$STATE/state.json"
  hs run --wait 1 -- true
  check "once the other run ends and the state file goes, a later run still waits for the moved holder" 75
  start "$T/q.sp" run --wait 60 -- true
  local w=$LAST r
  await_queued sp
  r="$(field_of "$w" place)"
  kill -STOP "$w"
  locked_file "$r" "$(record_at "$r" lab-other 1 1)"
  kill -TERM "$w"
  kill -CONT "$w"
  exits "$w"
  grep -q lab-other "$STATE/$r.run" 2> /dev/null && ok "a waiter's exit before its next check leaves the other run's file at its place" ||
    bad "the exit of waiter sp, rc $RC, removed the other run's file $r.run: $(cat "$T/q.sp")"
  finish sp "$a"
  [[ "$RC" == 0 ]] && ok "the moved holder ends with its command's status" || bad "holder sp gave exit $RC: $(cat "$T/hold.sp")"
  kill -KILL "$LOCKER" 2> /dev/null || true
  { wait "$LOCKER" || true; } 2> /dev/null
}

# 5 times, the holder's run file and the state file go at once, a run starts at once and may take
# the holder's place in that gap, and a run 0.5 s later must wait.
case_double_loss() {
  export EM_SLOTS=1
  hold dl
  local a=$HOLDER k p shown_again=0 waited=0
  await_file "$T/started.dl" || bad "holder dl never started"
  for k in 1 2 3 4 5; do
    p="$(field_of "$a" place)"
    rm -f "$STATE/$p.run" "$STATE/state.json"
    "${HS[@]}" run --wait 0 -- true > /dev/null 2>&1 || true
    sleep 0.5
    [[ -n "$(field_of "$a" place)" ]] && shown_again=$((shown_again + 1))
    hs run --wait 1 -- true
    [[ "$RC" == 75 ]] && waited=$((waited + 1))
  done
  [[ $shown_again == 5 ]] && ok "after its run file and the state file go at once, a holder shows in status again within 2 polls" ||
    bad "the holder showed again in $shown_again of 5 tries"
  [[ $waited == 5 ]] && ok "a run that starts 0.5 s after that double loss waits for the holder" ||
    bad "a run waited in $waited of 5 tries"
  finish dl "$a"
}

# kill_wrapper <tag> <wrapper pid>: KILLs a holder's wrapper, leaving its command running.
kill_wrapper() {
  kill -KILL "$2" 2> /dev/null || true
  { wait "$2" || true; } 2> /dev/null
}

# end_command <tag>: ends the command of a holder started with hold, and its background sleep.
end_command() {
  kill -KILL "$(cat "$T/bg.$1")" 2> /dev/null || true
  touch "$T/release.$1"
  await_gone "$(cat "$T/pid.$1")" || bad "the command of $1 never ended"
}

case_stale_forgotten() {
  export EM_SLOTS=1
  hold sf
  local a=$HOLDER p
  await_file "$T/started.sf" || bad "holder sf never started"
  p="$(field_of "$a" place)"
  kill_wrapper sf "$a"
  hs run --wait 1 -- true
  check "a STALE holder whose wrapper was KILLed holds its slot" 75
  rm -f "$STATE/$p.run" "$STATE/state.json"
  hs status
  check "deleting a STALE holder's run file and the state file makes the limiter forget it" 0 "1 of 1 free"
  end_command sf
}

case_new_file_dies() {
  export EM_SLOTS=1
  hold nf
  local a=$HOLDER p
  await_file "$T/started.nf" || bad "holder nf never started"
  p="$(field_of "$a" place)"
  rm -f "$STATE/$p.run"
  sleep 1
  [[ -f "$STATE/$p.run" ]] || bad "holder nf did not make its run file again"
  kill_wrapper nf "$a"
  hs status
  check "once its wrapper made a new run file and then died, its file is not held" 0 "STALE" "has members" \
    "its run file is not held"
  hs run --wait 1 -- true
  check "that holder's command group alone still holds the slot" 75
  end_command nf
  hs run --wait 3 -- true
  check "once that group is empty, the slot frees" 0
}

case_abandon_collision() {
  export EM_SLOTS=1
  hold ac --label lab-ac
  local a=$HOLDER p
  await_file "$T/started.ac" || bad "holder ac never started"
  p="$(field_of "$a" place)"
  kill_wrapper ac "$a"
  rm -f "$STATE/$p.run"
  locked_file "$p" "$(record_at "$p" lab-other 1 1)"
  hs status
  check "a STALE holder whose place another run's file took has no run file of its own" 0 "STALE" \
    "it has no run file of its own"
  ! grep -q "lab-ac.*is still held" "$T/out" && ok "its line does not report the other run's lock as its own" ||
    bad "the STALE line of lab-ac reported the other run's file as held"
  hs stop --label lab-ac --abandon
  check "abandon frees that holder" 0 "abandoned"
  grep -q lab-other "$STATE/$p.run" 2> /dev/null && ok "abandon leaves the other run's file at that place" ||
    bad "abandon removed the other run's file $p.run"
  end_command ac
  kill -KILL "$LOCKER" 2> /dev/null || true
  { wait "$LOCKER" || true; } 2> /dev/null
}

# The command starts a child 1 s after each TERM and ignores the TERM, so only the KILL after the
# grace ends it, and that KILL must reach the children born during the grace.
case_late_child() {
  export EM_SLOTS=1
  LATE='late() { sleep 1; sleep 300 & echo $! >> "$D/late.kids"; }; D=$1; trap late TERM; touch "$D/late.up"; while :; do sleep 0.1; done'
  start "$T/hold.late" run --wait 30 --label lab-late -- bash -c "$LATE" _ "$T"
  local w=$LAST k left=""
  await_file "$T/late.up" || bad "the late-child command never started"
  hs stop --label lab-late --grace 3
  check "stop ends a command that ignores TERM" 0
  while read -r k; do
    BG="$BG $k"
    await_gone "$k" || left="$left $k"
  done < <(cat "$T/late.kids" 2> /dev/null || true)
  [[ -s "$T/late.kids" && -z "$left" ]] && ok "every child born during the grace is stopped" ||
    bad "children born during the grace: $(cat "$T/late.kids" 2> /dev/null | tr '\n' ' '), survivors:$left"
  { wait "$w" || true; } 2> /dev/null
}

case_stale_copy() {
  export EM_SLOTS=1
  hold sc1
  local h=$HOLDER w
  await_file "$T/started.sc1" || bad "holder sc1 never started"
  start "$T/q.sc" run --wait 60 -- bash -c "$HOLD" _ "$T" sc2
  w=$LAST
  await_queued sc
  cp "$STATE/state.json" "$T/state.copy"
  finish sc1 "$h"
  await_file "$T/started.sc2" || bad "the waiter never became a holder"
  cp "$T/state.copy" "$STATE/state.json"
  hs status
  check "a stale state copy cannot show a running command as waiting" 0 "0 of 1 free" "1 holding, 0 waiting"
  finish sc2 "$w"
}

# strays <name>: points the suite at a state folder of its own for that case.
strays() {
  export XDG_STATE_HOME="$T/strays-$1"
  STATE="$XDG_STATE_HOME/eng-mode/slots/state"
  mkdir -p "$STATE"
}

case_strays() {
  export EM_SLOTS=1
  strays empty
  : > "$STATE/1000000000.run"
  hs status
  check "status counts a stray empty run file at the last place as nothing" 0 "1 of 1 free"
  hs run --wait 2 -- true
  check "a run removes a stray run file with no valid record, saying so, and goes ahead" 0 \
    "removed 1 run files" "1000000000.run"
  [[ ! -e "$STATE/1000000000.run" ]] && ok "the stray run file is gone" || bad "the stray run file survived"
  strays folder
  mkdir "$STATE/7.run"
  hs run --wait 2 -- true
  check "a folder named like a run file does not stop a run" 0 "left alone 7.run"
  [[ "$(grep -c 'left alone' "$T/out")" == 1 && -d "$STATE/7.run" ]] &&
    ok "that folder is reported once and left alone" || bad "the folder 7.run: $(cat "$T/out")"
  local at extra answers=""
  for at in 1000000000 1000000001 9007199254740993; do
    for extra in none file folder; do
      strays "counter-$at-$extra"
      printf '{"next": %s, "runs": [%s]}' "$at" "$(record_at $((at - 1)) lab-dead 1 1)" > "$STATE/state.json"
      [[ $extra != file ]] || : > "$STATE/$((at - 2)).run"
      [[ $extra != folder ]] || mkdir "$STATE/$((at - 2)).run"
      hs status
      answers="$answers $at-$extra:status=$RC"
      hs run --wait 2 -- true
      answers="$answers,run=$RC"
      hs run --wait 2 -- true
      answers="$answers,after=$RC"
    done
  done
  [[ "$answers" != *=[1-9]* ]] && ok "a counter at 10^9, 10^9+1 or 2^53+1, with or without stray files and folders: status and run both exit 0, and a normal run works after" ||
    bad "planted counters gave:$answers"
  export XDG_STATE_HOME="$T/state"
  STATE="$XDG_STATE_HOME/eng-mode/slots/state"
}

# bound_try <counter>: with the counter planted, a holder A, a waiter B and a run C with --wait 1
# at a limit of 1. Prints each exit code, status's exit code, how many of A and B status shows, and
# whether B's command ran while A's still ran.
bound_try() {
  local tag="bd$1" a b i=0 shown rc_a rc_b rc_c rc_s
  strays "bound-$1"
  printf '{"next": %s, "runs": []}' "$1" > "$STATE/state.json"
  hold "$tag"
  a=$HOLDER
  await_file "$T/started.$tag" || bad "holder $tag never started"
  start "$T/q.$tag" run --wait 30 -- sh -c 'test -e "$1/release.$2" || : > "$1/overlap.$2"' _ "$T" "$tag"
  b=$LAST
  until grep -q 'in the queue' "$T/q.$tag" 2> /dev/null || gone "$b" || [[ $i -ge 300 ]]; do
    sleep 0.1
    i=$((i + 1))
  done
  hs run --wait 1 -- true
  rc_c=$RC
  rc_s=0
  "${HS[@]}" status > "$T/st.$tag" 2>&1 || rc_s=$?
  shown="$(grep -c -e "wrapper pid $a," -e "wrapper pid $b," "$T/st.$tag" || true)"
  finish "$tag" "$a"
  rc_a=$RC
  exits "$b"
  rc_b=$RC
  printf 'a=%s b=%s c=%s status=%s shown=%s overlap=%s' "$rc_a" "$rc_b" "$rc_c" "$rc_s" "$shown" \
    "$([[ -e "$T/overlap.$tag" ]] && echo yes || echo no)"
}

case_bound() {
  export EM_SLOTS=1
  local got
  got="$(bound_try 9007199254740991)"
  [[ "$got" == "a=0 b=0 c=70 status=70 shown=2 overlap=no" ]] &&
    ok "with the counter at 2^53-1, 2 runs take the last 2 places, the 3rd exits 70, status shows both and exits 70, never 2 together" ||
    bad "with the counter at 2^53-1: $got"
  got="$(bound_try 9007199254740992)"
  [[ "$got" == "a=0 b=70 c=70 status=70 shown=1 overlap=no" ]] &&
    ok "with the counter at 2^53, 1 run takes the last place, the others exit 70, and status shows it and exits 70" ||
    bad "with the counter at 2^53: $got"
  got="$(bound_try 9007199254740993)"
  [[ "$got" == "a=0 b=0 c=75 status=0 shown=2 overlap=no" ]] &&
    ok "with the counter at 2^53+1, the counter is rebuilt from the live runs and the 3 runs queue as usual" ||
    bad "with the counter at 2^53+1: $got"
  export XDG_STATE_HOME="$T/state"
  STATE="$XDG_STATE_HOME/eng-mode/slots/state"
}

for c in runfile_holder runfile_waiter runfile_storm send same_place double_loss stale_forgotten \
  new_file_dies abandon_collision late_child stale_copy strays bound; do
  if want "$c"; then "case_$c"; fi
done
# shellcheck source=SCRIPTDIR/test-heavy-slot-previous.sh
. "$(dirname "$KIT")/test-heavy-slot-previous.sh"
