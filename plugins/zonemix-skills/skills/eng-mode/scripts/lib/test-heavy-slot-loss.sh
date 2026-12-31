#!/usr/bin/env bash
# shellcheck disable=SC2015,SC2016,SC2154 # sourced: the caller defines the helpers
# test-heavy-slot-loss.sh: the cases of test-heavy-slot.sh for a lost or odd state, bad records,
# odd bytes in a command, STALE holders, the Python grammar and the pure functions, sourced by
# test-heavy-slot-cases.sh.
set -euo pipefail

# rebuilt_from <name> <setup words...>: in a state folder of its own, runs the setup, then a run,
# and checks the state was rebuilt and the run went ahead.
rebuilt_from() {
  local name="$1"
  shift
  export XDG_STATE_HOME="$T/rebuild-$name"
  mkdir -p "$XDG_STATE_HOME/eng-mode/slots/state"
  "$@"
  hs_timed run --wait 2 -- sh -c ': > "$1/ran.$2"' _ "$T" "rb-$name"
  [[ "$RC" == 0 && -e "$T/ran.rb-$name" ]] && grep -q 'rebuilt the state' "$T/out" &&
    ok "a state file that is $name is rebuilt from the run files and the run goes ahead" ||
    bad "with a state file that is $name the run gave exit $RC: $(cat "$T/out")"
  export XDG_STATE_HOME="$T/state"
}

case_rebuild() {
  export EM_SLOTS=1
  local s=eng-mode/slots/state/state.json
  rebuilt_from garbage cp "$KIT" "$T/rebuild-garbage/$s"
  rebuilt_from empty touch "$T/rebuild-empty/$s"
  rebuilt_from object sh -c 'printf "{}" > "$1"' _ "$T/rebuild-object/$s"
  rebuilt_from a-wild-counter sh -c 'printf "{\"next\": 9007199254740994, \"runs\": []}" > "$1"' _ \
    "$T/rebuild-a-wild-counter/$s"
  export XDG_STATE_HOME="$T/rebuild-unreadable"
  mkdir -p "$XDG_STATE_HOME/eng-mode/slots/state"
  printf '{"next": 1, "runs": []}' > "$XDG_STATE_HOME/$s"
  chmod 000 "$XDG_STATE_HOME/$s"
  hs run --wait 1 -- true
  check "a state file at mode 000 makes a run exit 70" 70 "cannot be read"
  hs status
  check "and status exit 70 too" 70 "cannot be read"
  chmod 600 "$XDG_STATE_HOME/$s"
  export XDG_STATE_HOME="$T/state"
}

# The holder A keeps an act file while it runs, and every later run counts the act files beside
# its own, so a run that starts beside A records a peak of 2.
case_move_aside() {
  export EM_SLOTS=1
  mkdir -p "$T/ma"
  MA='touch "$1/act.A" "$1/up.A"; while [ ! -e "$1/release.A" ]; do sleep 0.1; done; rm -f "$1/act.A"'
  start "$T/hold.ma" run --wait 30 -- bash -c "$MA" _ "$T/ma"
  local a=$LAST k pids=""
  await_file "$T/ma/up.A" || bad "holder A never started"
  mv "$STATE/state.json" "$T/state.json.aside"
  hs run --wait 1 -- true
  check "after the state file is moved aside, a new run waits for the old holder, and no busy lock is a failed call" \
    75 "rebuilt the state" "pid $a"
  hs status
  check "the old holder still holds its slot in the rebuilt state" 0 "0 of 1 free" "wrapper pid $a"
  for k in 1 2 3; do
    start "$T/ma.out.$k" run --wait 60 -- bash -c "$OVL" _ "$T/ma"
    pids="$pids $LAST"
  done
  sleep 1
  [[ -z "$(find "$T/ma" -name 'peak.*')" ]] && ok "no run starts beside the holder of a lost state file" ||
    bad "a run started beside holder A once the state file was moved aside"
  touch "$T/ma/release.A"
  exits "$a"
  for k in $pids; do exits "$k"; done
  [[ "$(cat "$T/ma"/peak.* | sort -n | tail -1)" == 1 && "$(find "$T/ma" -name 'peak.*' | wc -l | tr -d ' ')" == 3 ]] &&
    ok "the cap of 1 holds at every instant after the move, and every later run still runs" ||
    bad "after the move the peaks were $(cat "$T/ma"/peak.* 2> /dev/null | tr '\n' ' ')"
}

# An older copy of the state put back by hand lacks the later waiter W, and its counter names W's
# place, so the next run must neither reuse W's place nor wait on W's run file.
case_restore_old() {
  export EM_SLOTS=1
  hold ro
  local a=$HOLDER w
  await_file "$T/started.ro" || bad "holder ro never started"
  cp "$STATE/state.json" "$T/state.old"
  start "$T/q.ro" run --wait 60 -- sh -c ': > "$1/ran.ro"' _ "$T"
  w=$LAST
  LAST=$w await_queued ro
  cp "$T/state.old" "$STATE/state.json"
  hs_timed run --wait 1 -- true
  check "after an older state file is put back, a new run takes a fresh place and waits, with no hang" 75
  grep -q "put back [12] live runs" "$T/out" "$T/q.ro" && ok "the waiter the older file lacked is put back in the state" ||
    bad "no run put back the waiter the older file lacked: $(cat "$T/q.ro")"
  finish ro "$a"
  exits "$w"
  [[ "$RC" == 0 && -e "$T/ran.ro" ]] && ok "the waiter the older file lacked still gets its turn" ||
    bad "the waiter the older file lacked gave exit $RC: $(cat "$T/q.ro")"
}

case_loss_storm() {
  RC=0
  python3 "$KIT" storm --seed 404 --runs 30 --slots 3 --out "$T/storm-loss" --lose 2:delete,4:truncate,6:object \
    -- "${HS[@]}" > "$T/out" 2>&1 || RC=$?
  check "the state file deleted, truncated and replaced by {} mid-storm: the cap and order hold: $(cat "$T/out")" 0
}

BAD_FIELDS='id:"1" id:0 id:true id:1.5 id:-3 id:9007199254740993 n:"1" n:0 n:1001 n:null weight:"08" weight:-1
weight:2 weight:18446744073709551615 wrapper:"x" wrapper:0 wrapper:null wrapper:2147483648
wrapper_start:"x" wrapper_start:-1 wrapper_start:1.5 queued:"" queued:[] queued:-1 queued:1e11
queued:null started:"" started:[] started:{} started:-1 started:true pgid:"x" pgid:0 pgid:1.5
cmd_start:"x" cmd_start:-1 label:5 label:"a/b" label:"" cmd:5 cmd:[] cmd:null'

# bad_record <field:value>: plants a record with that 1 bad field beside a live holder, then runs
# status, run and stop, and sets BAD to what went wrong, if anything.
bad_record() {
  local field="${1%%:*}" value="${1#*:}" kv k v rec="" out
  for kv in n:1 weight:1 wrapper:1 wrapper_start:1 queued:1 started:1 cmd:'"planted"'; do
    k="${kv%%:*}" v="${kv#*:}"
    [[ "$k" != "$field" ]] || v="$value"
    rec="$rec,\"$k\":$v"
  done
  [[ " n weight wrapper wrapper_start queued started cmd " == *" $field "* ]] || rec="$rec,\"$field\":$value"
  plant "{${rec#,}}"
  out="$("${HS[@]}" status 2>&1)" && grep -q 'dropped 1 broken record' <<< "$out" || BAD="$BAD status:$1"
  "${HS[@]}" run --wait 0 -- true > "$T/bad.run" 2>&1 && BAD="$BAD run-ran:$1" || [[ $? == 75 ]] || BAD="$BAD run:$1"
  "${HS[@]}" stop --label nope > "$T/bad.stop" 2>&1 || [[ $? == 1 ]] || BAD="$BAD stop:$1"
  ! grep -q Traceback <<< "$out$(cat "$T/bad.run" "$T/bad.stop")" || BAD="$BAD traceback:$1"
}

case_bad_records() {
  export EM_SLOTS=1
  hold br
  await_file "$T/started.br" || bad "holder br never started"
  local spec n=0
  BAD=""
  for spec in $BAD_FIELDS; do
    n=$((n + 1))
    bad_record "$spec"
  done
  for spec in '"x"' '[]' 'null'; do
    plant "$spec"
    "${HS[@]}" status > "$T/out" 2>&1 && grep -q 'dropped 1 broken record' "$T/out" && ! grep -q Traceback "$T/out" ||
      BAD="$BAD whole-record:$spec"
    "${HS[@]}" run --wait 0 -- true > /dev/null 2>&1 || true
  done
  [[ -z "$BAD" ]] && ok "$n records with 1 bad field each, and 3 that are not objects, are dropped with no crash in run, status or stop" ||
    bad "bad records broke:$BAD"
  finish br "$HOLDER"
}

case_odd_bytes() {
  export EM_SLOTS=1
  printf '%s\n' '#!/bin/sh' 'touch "$ODD_DIR/started.odd"' \
    'while [ ! -e "$ODD_DIR/release.odd" ]; do sleep 0.1; done' > "$T/oddhold.sh"
  chmod +x "$T/oddhold.sh"
  ODD_DIR="$T" start "$T/hold.odd" run --wait 30 --label lab-odd -- "$T/oddhold.sh" $'bad\377byte' \
    $'esc\033[31m' $'cr\rx' $'tab\tx' $'nl\nx' $'back\\x'
  local odd=$LAST
  await_file "$T/started.odd" || bad "the holder with odd bytes never started"
  hs status
  [[ "$RC" == 0 ]] && ! LC_ALL=C grep -q '[^ -~]' "$T/out" && grep -qF 'bad\xffbyte esc\x1b[31m cr\x0dx tab\x09x nl\x0ax back\x5cx' "$T/out" &&
    ok "status shows a command with a non-UTF-8 byte, ESC, CR, TAB, a newline and a backslash as printable ASCII" ||
    bad "status with odd bytes in a command gave exit $RC: $(LC_ALL=C cat -v "$T/out")"
  XDG_STATE_HOME="$T/odd"$'\033'"dir" hs status
  [[ "$RC" == 0 ]] && ! LC_ALL=C grep -q '[^ -~]' "$T/out" && grep -qF 'odd\x1bdir' "$T/out" &&
    ok "status shows a state folder path with ESC in it as printable ASCII" ||
    bad "status with ESC in the path gave exit $RC: $(LC_ALL=C cat -v "$T/out")"
  finish odd "$odd"
}

case_stale() {
  export EM_SLOTS=1
  printf '%s\n' 'import os, sys, time' 'os.setsid()' \
    'open(sys.argv[1] + "/pid.daemon", "w").write(str(os.getpid()))' \
    'while not os.path.exists(sys.argv[1] + "/release.daemon"): time.sleep(0.1)' > "$T/daemon.py"
  DS='python3 "$1/daemon.py" "$1" & echo $$ > "$1/pid.dsh"; while [ ! -e "$1/pid.daemon" ]; do sleep 0.1; done; while [ ! -e "$1/release.dsh" ]; do sleep 0.1; done'
  start "$T/hold.stale" run --wait 30 --label lab-stale -- bash -c "$DS" _ "$T"
  local w=$LAST want
  await_file "$T/pid.daemon" || bad "the daemon never started"
  kill -KILL "$w" 2> /dev/null || true
  { wait "$w" || true; } 2> /dev/null
  touch "$T/release.dsh"
  await_gone "$(cat "$T/pid.dsh")" || bad "the daemon's shell never ended"
  want="is still held"
  ! command -v lsof > /dev/null || want="is still held by PIDs $(cat "$T/pid.daemon")"
  hs status
  check "status says a STALE holder's group has no members and which PID holds its run file" 0 "STALE" \
    "has no members" "$want" "--abandon"
  mkdir -p "$T/slowlsof"
  printf '%s\n' '#!/bin/sh' 'sleep 5' > "$T/slowlsof/lsof"
  chmod +x "$T/slowlsof/lsof"
  local t0 t1
  t0="$(now_ms)"
  PATH="$T/slowlsof:$PATH" hs status
  t1="$(now_ms)"
  [[ "$RC" == 0 && $((t1 - t0)) -lt 4000 ]] && grep -q 'lsof timed out' "$T/out" &&
    ok "status gives lsof 2 s in all, then says it timed out ($((t1 - t0)) ms)" ||
    bad "status with a slow lsof gave exit $RC after $((t1 - t0)) ms: $(cat "$T/out")"
  hs run --wait 1 -- true
  check "a daemon that left the group but kept the run file holds the slot" 75
  hs stop --label lab-stale --grace 3
  check "stop on that holder can tie no PID and exits 3, and its grace spends none of lsof's time" 3 \
    "no live PID can be tied" "$want"
  ! grep -q 'lsof timed out' "$T/out" && ok "stop says lsof timed out only when lsof ran out of time" ||
    bad "stop said lsof timed out after its grace: $(cat "$T/out")"
  mkdir -p "$T/fastlsof"
  printf '%s\n' '#!/bin/sh' 'exit 0' > "$T/fastlsof/lsof"
  chmod +x "$T/fastlsof/lsof"
  local ab t_status t_abandon
  (
    PATH="$T/slowlsof:$PATH" "${HS[@]}" stop --label lab-stale --abandon > "$T/out" 2>&1
    echo $? > "$T/abandon.rc"
    now_ms > "$T/abandon.end"
  ) &
  ab=$!
  sleep 0.3
  PATH="$T/fastlsof:$PATH" "${HS[@]}" status > "$T/status.during" 2>&1 || true
  t_status="$(now_ms)"
  wait "$ab" || true
  t_abandon="$(cat "$T/abandon.end")"
  RC="$(cat "$T/abandon.rc")"
  check "stop --abandon frees a STALE holder" 0 "abandoned" "signalled nothing"
  [[ $((t_abandon - t_status)) -ge 700 ]] &&
    ok "a status started during abandon returns $((t_abandon - t_status)) ms before abandon, whose slow lsof runs outside the lock" ||
    bad "a status during abandon returned only $((t_abandon - t_status)) ms before abandon ended"
  ! gone "$(cat "$T/pid.daemon")" && ok "--abandon signals nothing" || bad "--abandon killed the daemon"
  hs run --wait 2 -- true
  check "the abandoned slot is free" 0
  touch "$T/release.daemon"
  hold live --label lab-live
  await_file "$T/started.live" || bad "holder live never started"
  hs stop --label lab-live --abandon
  check "--abandon refuses a run whose wrapper is alive" 2 "refused"
  ! gone "$HOLDER" && ok "a refused --abandon leaves the live run alone" || bad "a refused --abandon ended the run"
  finish live "$HOLDER"
}

case_grammar() {
  local f bad_files=""
  for f in "$(dirname "$S")"/heavy_slot*.py; do
    /usr/bin/python3 -X oldparser -m py_compile "$f" 2> "$T/out" || bad_files="$bad_files ${f##*/}"
  done
  [[ -z "$bad_files" ]] && ok "every heavy-slot module compiles with the Python 3.9 grammar" ||
    bad "these modules need a newer grammar than 3.9:$bad_files"
}

for c in rebuild move_aside restore_old loss_storm bad_records odd_bytes stale grammar; do
  if want "$c"; then "case_$c"; fi
done
# shellcheck source=SCRIPTDIR/test-heavy-slot-files.sh
. "$(dirname "$KIT")/test-heavy-slot-files.sh"
