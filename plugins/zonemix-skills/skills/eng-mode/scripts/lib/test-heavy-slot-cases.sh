#!/usr/bin/env bash
# shellcheck disable=SC2015,SC2016,SC2034,SC2154 # sourced: the caller defines the helpers and reads EXPECTED
# test-heavy-slot-cases.sh: the cases test-heavy-slot.sh runs, in groups TEST_ONLY can pick, sourced
# after its helpers. EXPECTED is the pass count of a full run, so a case that silently stops running
# fails the suite.
set -euo pipefail
EXPECTED=244

case_usage() {
  export EM_SLOTS=2
  hs run --weight 3 -- true
  check "a run needing more slots than exist is refused at once" 64 "needs 3" "only 2"
  hs run --weight 0 -- true
  check "a weight of 0 is refused" 64 "--weight"
  hs run --weight 1
  check "a run with no command is refused" 64 "usage"
  EM_SLOTS=x hs run -- true
  check "an EM_SLOTS that is not a number is refused, naming it" 64 "EM_SLOTS"
  hs run --label a/b --wait 0 -- true
  check "a label with a slash is refused" 64 "1 to 64"
  hs run --label $'a\nb' --wait 0 -- true
  check "a label with a newline is refused" 64 "1 to 64"
  hs run --label "$(printf 'x%.0s' {1..65})" --wait 0 -- true
  check "a label over 64 characters is refused" 64 "1 to 64"
  hs stop
  check "stop without a label is refused" 64 "--label"
}

case_basics() {
  export EM_SLOTS=3
  hold a --weight 2
  H1=$HOLDER
  await_file "$T/started.a" || bad "holder a never started"
  hs status
  check "status names the holder and the free count" 0 "wrapper pid $H1" "1 of 3 free" "since"
  hs run --weight 2 --wait 0 -- true
  check "two slots wanted with one free runs out at once, naming the holder" 75 "pid $H1" "bash -c" "since"
  hs run --weight 1 --wait 0 -- true
  check "one slot wanted with one free runs" 0
  start "$T/race.b" run --wait 0 -- bash -c "$HOLD" _ "$T" b
  RB=$LAST
  start "$T/race.c" run --wait 0 -- bash -c "$HOLD" _ "$T" c
  RC2=$LAST
  i=0
  while ! gone "$RB" && ! gone "$RC2" && [[ $i -lt 600 ]]; do
    sleep 0.1
    i=$((i + 1))
  done
  await_file "$T/started.b" || await_file "$T/started.c" || true
  won="$(find "$T" -maxdepth 1 -name 'started.[bc]' | wc -l | tr -d ' ')"
  [[ "$won" == 1 ]] && ok "two runs racing for the last slot: one got it" || bad "racing runs: $won got the last slot"
  finish b "$RB"
  rb=$RC
  finish c "$RC2"
  [[ "$rb$RC" == 075 || "$rb$RC" == 750 ]] && ok "the race loser exited 75" || bad "race exit codes were $rb and $RC"
  EARLY='if kill -0 "$(cat "$1/pid.a")" 2> /dev/null; then touch "$1/waited.early"; else touch "$1/waited"; fi'
  start "$T/waiter" run --weight 2 --wait 60 -- bash -c "$EARLY" _ "$T"
  WT=$LAST
  sleep 1
  finish a "$H1"
  exits "$WT"
  [[ ! -e "$T/waited.early" ]] && ok "a waiter does not run while slots are short" || bad "the waiter ran while the holder's command still ran"
  [[ "$RC" == 0 && -e "$T/waited" ]] && ok "the waiter ran once the holder exited" || bad "waiter exit $RC"
  free_is 3 3 && ok "every slot is free after the runs" || bad "slots left held: $("${HS[@]}" status)"
}

case_exits() {
  export EM_SLOTS=1
  hs run --wait 30 -- true
  check "a command's exit 0 passes through" 0
  hs run --wait 30 -- bash -c 'sleep 300 & echo $! > "$1/bg"; exit 7' _ "$T"
  check "the command's exit code is passed through" 7
  await_gone "$(cat "$T/bg")" && ok "a background child is killed when the command exits" || bad "the background child outlived the command"
  free_is 1 1 && ok "slots are freed when the command exits" || bad "slots left after exit"
  hs run --wait 30 -- bash -c 'kill -TERM $$'
  check "a command killed by TERM passes 143 through" 143
  hs run --wait 30 -- bash -c 'kill -KILL $$'
  check "a command killed by KILL passes 137 through" 137
  hs run --wait 30 -- "$T/no such command"
  check "a command that does not exist exits 127" 127 "cannot run"
  hs run --max 1 --wait 30 -- bash -c 'sleep 300 & echo $! > "$1/bg.max"; echo $$ > "$1/pid.max"; sleep 300' _ "$T"
  check "--max stops a command that runs past it with 124" 124
  await_gone "$(cat "$T/pid.max")" && await_gone "$(cat "$T/bg.max")" && free_is 1 1 &&
    ok "--max leaves no part of the command's tree and frees the slot" || bad "--max left part of the tree or the slot"
}

case_killed_wrapper() {
  export EM_SLOTS=1
  hold d
  H2=$HOLDER
  await_file "$T/started.d" || bad "holder d never started"
  hs run --wait 1 -- true
  check "a wait that runs out exits 75 and names the holder" 75 "pid $H2" "since" "bash -c" "1s"
  kill -KILL "$H2" 2> /dev/null || true
  { wait "$H2" || true; } 2> /dev/null
  await_gone "$H2" || bad "holder d survived SIGKILL"
  GROUP="$(cat "$T/pid.d")"
  hs run --wait 1 -- true
  check "a slot whose wrapper was killed waits while its command runs, naming its wrapper PID as gone" 75 \
    "held by pid gone"
  ! grep -q "pid $H2 " "$T/out" && ok "the waiting message names no PID that is no longer the run's" ||
    bad "the waiting message named the dead wrapper's PID $H2: $(cat "$T/out")"
  hs status
  check "status marks a holder whose wrapper is gone and says what to do" 0 "STALE" "wrapper pid gone" \
    "wrapper is gone" "command group $GROUP has members" "is still held" "command pid $GROUP still runs"
  kill -KILL -- "-$GROUP" 2> /dev/null || true
  await_gone "$GROUP" && await_gone "$(cat "$T/bg.d")" || bad "the orphaned group survived SIGKILL"
  hs run --wait 2 -- true
  check "a slot whose wrapper and tree are both gone is taken over" 0 "took over"
}

# A holder's command starts a child that closes every inherited file, so only the command group
# keeps the slot held, then its shell exits, so the group has no leader left either.
case_orphan_tree() {
  export EM_SLOTS=2
  mkdir -p "$T/ko"
  printf '%s\n' 'import os, sys, time' 'os.closerange(3, 65536)' \
    'act = os.path.join(sys.argv[1], "act.orphan")' 'open(act, "w").close()' \
    'open(os.path.join(sys.argv[2], "pid.closer"), "w").write(str(os.getpid()))' \
    'while not os.path.exists(os.path.join(sys.argv[2], "release.closer")): time.sleep(0.1)' \
    'os.unlink(act)' > "$T/closer.py"
  KO='python3 "$1/closer.py" "$1/ko" "$1" & echo $$ > "$1/pid.ko"; while [ ! -e "$1/pid.closer" ]; do sleep 0.1; done; while [ ! -e "$1/release.koshell" ]; do sleep 0.1; done'
  start "$T/hold.ko" run --wait 30 --label lab-ko -- bash -c "$KO" _ "$T"
  KW=$LAST
  await_file "$T/pid.closer" || bad "the descriptor-closing child never started"
  kill -KILL "$KW" 2> /dev/null || true
  { wait "$KW" || true; } 2> /dev/null
  touch "$T/release.koshell"
  await_gone "$(cat "$T/pid.ko")" || bad "the orphaned command's shell never exited"
  hs run --weight 2 --wait 1 -- true
  check "a KILLed wrapper's slot stays held by a child that closed its files after its shell exited" 75
  RC=0
  "${HS[@]}" status --label lab-ko > "$T/out" 2> "$T/err" || RC=$?
  [[ "$RC" == 3 && ! -s "$T/out" ]] && grep -q 'no live PID can be tied' "$T/err" &&
    ok "status --label prints no PID for a held slot whose wrapper and command are gone, and exits 3" ||
    bad "status --label lab-ko gave exit $RC, '$(cat "$T/out")' and '$(cat "$T/err")'"
  overlap ko 6
  touch "$T/release.closer"
  await_gone "$(cat "$T/pid.closer")" || bad "the descriptor-closing child never exited"
  t0="$(now_ms)"
  hs run --weight 2 --wait 5 -- true
  t1="$(now_ms)"
  [[ "$RC" == 0 && $((t1 - t0)) -le 2500 ]] && ok "the slot frees within 2 s of the tree's last process ending ($((t1 - t0)) ms)" ||
    bad "after the last process ended, a run gave exit $RC after $((t1 - t0)) ms"
}

case_reused_pid() {
  export EM_SLOTS=1
  unrelated w
  X1=$LAST
  unrelated c
  X2=$LAST
  BG="$BG $X1 $X2"
  plant "{\"n\":1,\"weight\":1,\"label\":\"lab-reused\",\"wrapper\":$X1,\"wrapper_start\":1,\"queued\":1,\"started\":1,\"pgid\":$X2,\"cmd_start\":1,\"cmd\":\"planted\"}"
  hs status --label lab-reused
  [[ "$RC" == 1 && ! -s "$T/out" ]] && ok "a planted holder whose PIDs now belong to unrelated processes prints no PID" ||
    bad "status --label for reused PIDs gave exit $RC and '$(cat "$T/out")'"
  hs stop --label lab-reused --grace 1
  check "stop finds no run in a planted holder whose PIDs were reused, and exits 1" 1
  ! gone "$X1" && ! gone "$X2" && ok "neither unrelated process was signalled" || bad "an unrelated process was killed"
  hs run --wait 2 -- true
  check "a slot whose PIDs were reused is taken over" 0 "took over"
  plant "{\"n\":1,\"weight\":1,\"wrapper\":$$,\"wrapper_start\":1,\"queued\":1,\"cmd\":\"planted\"}"
  t0="$(now_ms)"
  hs run --wait 5 -- true
  t1="$(now_ms)"
  [[ "$RC" == 0 && $((t1 - t0)) -le 2000 ]] && grep -q 'dropped place' "$T/out" &&
    ok "a dead place whose PID is live again holds a run less than 2 s ($((t1 - t0)) ms)" ||
    bad "a dead place with a reused PID gave exit $RC after $((t1 - t0)) ms"
  set -m
  sh -c 'sleep 300 & echo $! > "$1/pid.member"' _ "$T" &
  G=$!
  set +m
  wait "$G" || true
  plant "{\"n\":1,\"weight\":1,\"label\":\"lab-orphan\",\"wrapper\":$X1,\"wrapper_start\":1,\"queued\":1,\"started\":1,\"pgid\":$G,\"cmd_start\":1,\"cmd\":\"planted\"}"
  RC=0
  "${HS[@]}" status --label lab-orphan > "$T/out" 2> "$T/err" || RC=$?
  [[ "$RC" == 3 && ! -s "$T/out" ]] && grep -q 'no live PID can be tied' "$T/err" &&
    ok "a holder whose group still runs with no PID tied to it prints nothing and exits 3" ||
    bad "status --label lab-orphan gave exit $RC, '$(cat "$T/out")' and '$(cat "$T/err")'"
  hs stop --label lab-orphan --grace 1
  check "stop on a held slot it can tie no PID to exits 3" 3 "no live PID can be tied"
  ! gone "$(cat "$T/pid.member")" && ok "stop signalled no member of a group it could not tie" ||
    bad "stop killed a process of a group it could not tie"
  hs status
  check "status prints gone for a wrapper and command PID that now belong to strangers" 0 \
    "wrapper pid gone, command pid gone" "has members"
  ! grep -q "pid $X1" "$T/out" && ok "status prints no stranger's PID" || bad "status printed stranger $X1"
  hs stop --label lab-orphan --abandon
  check "stop --abandon frees a holder whose leaderless group strangers may have reused" 0 "abandoned"
  ! gone "$(cat "$T/pid.member")" && ok "--abandon signalled no member of that group" ||
    bad "--abandon killed a process of a group it could not tie"
  hs run --wait 2 -- true
  check "the abandoned slot is free" 0
  kill -KILL "$(cat "$T/pid.member")" "$X1" "$X2" 2> /dev/null || true
  { wait "$X1" "$X2" || true; } 2> /dev/null
}

case_tz_and_n() {
  export EM_SLOTS=1
  TZ=Asia/Tokyo hold tz
  await_file "$T/started.tz" || bad "holder tz never started"
  TZ=UTC hs run --wait 0 -- true
  check "a live holder started in another time zone keeps its slot" 75 "pid $HOLDER"
  finish tz "$HOLDER"
  EM_SLOTS=3 hold n
  await_file "$T/started.n" || bad "holder n never started"
  EM_SLOTS=2 hs run --wait 0 -- true
  check "a run counting other slots than a live holder is refused, naming it" 64 "N=2" "N=3" "pid $HOLDER"
  finish n "$HOLDER"
}

case_status_readonly() {
  export EM_SLOTS=2
  hold e
  await_file "$T/started.e" || bad "holder e never started"
  plant "{\"n\":2,\"weight\":1,\"wrapper\":$$,\"wrapper_start\":1,\"queued\":1,\"started\":1,\"cmd\":\"planted\"}"
  snapshot() { find "$STATE" -print -type f -exec cat {} + | cksum; }
  before="$(snapshot)"
  hs status
  check "status counts a gone holder's slot as free" 0 "1 of 2 free" "1 holding"
  [[ "$(snapshot)" == "$before" ]] && ok "status changes nothing" || bad "status changed the state folder"
  finish e "$HOLDER"
  hs run --wait 2 -- true
  check "the next run takes the gone holder's slot over" 0 "took over"
}

case_signals() {
  export EM_SLOTS=1
  for sig in TERM INT; do
    hold "$sig"
    await_file "$T/started.$sig" || bad "holder $sig never started"
    kill "-$sig" "$HOLDER"
    exits "$HOLDER"
    want=143
    [[ "$sig" == TERM ]] || want=130
    [[ "$RC" == "$want" ]] && ok "$sig to heavy-slot exits $want" || bad "$sig gave exit $RC"
    await_gone "$(cat "$T/pid.$sig")" && await_gone "$(cat "$T/bg.$sig")" &&
      ok "$sig kills the command and its background child" || bad "$sig left part of the command's tree running"
    free_is 1 1 && ok "$sig frees the slots" || bad "$sig left slots"
  done
  IGN='trap "" TERM; echo $$ > "$1/pid.$2"; touch "$1/started.$2"; i=0; while [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done'
  for n in 1 2; do
    start "$T/ign.$n" run --wait 30 -- bash -c "$IGN" _ "$T" "ign$n"
    await_file "$T/started.ign$n" || bad "TERM-ignoring holder $n never started"
    kill -TERM "$LAST"
    [[ $n -eq 1 ]] || { sleep 0.3 && kill -TERM "$LAST" 2> /dev/null || true; }
    { wait "$LAST" || true; } 2> /dev/null
    gone "$(cat "$T/pid.ign$n")" && free_is 1 1 &&
      ok "$n TERM to a run whose command ignores TERM leave the command dead and the slot free" ||
      bad "$n TERM left the TERM-ignoring command running or its slot held"
  done
  STRAG='bash -c "$2" _ "$1" strag & while [ ! -e "$1/started.strag" ]; do sleep 0.1; done'
  start "$T/strag" run --wait 30 -- bash -c "$STRAG" _ "$T" "$IGN"
  await_file "$T/started.strag" || bad "the straggler never started"
  sleep 0.5
  kill -TERM "$LAST" 2> /dev/null || true
  { wait "$LAST" || true; } 2> /dev/null
  gone "$(cat "$T/pid.strag")" && free_is 1 1 &&
    ok "TERM during the cleanup after the command exits still kills a TERM-ignoring straggler" ||
    bad "TERM during cleanup left a TERM-ignoring straggler running or its slot held"
}

case_nested() {
  export EM_SLOTS=1
  hs run --wait 2 -- "${HS[@]}" run --wait 0 -- true
  check "a nested run starts at once while its parent holds every slot" 0 "no new slot"
  EM_SLOTS_HELD=1 "${HS[@]}" run -- sh -c 'echo $$ > "$1/n.tmp"; mv "$1/n.tmp" "$1/pid.nest"; exec sleep 300' _ "$T" \
    > "$T/out" 2>&1 &
  NEST=$!
  BG="$BG $NEST"
  await_file "$T/pid.nest" || bad "the nested command never started"
  kill -TERM "$NEST" 2> /dev/null || true
  { wait "$NEST" || true; } 2> /dev/null
  [[ "$(cat "$T/pid.nest")" == "$NEST" ]] && await_gone "$NEST" &&
    ok "a nested run's command keeps the run's PID, so a TERM to that PID stops it" ||
    bad "the nested command ran as PID $(cat "$T/pid.nest"), not the run's $NEST, or outlived a TERM to it"
}

case_sigint() {
  export EM_SLOTS=1
  SIGPROBE='for s in INT QUIT; do if sh -c "kill -$s \$\$"; then printf "%s:ignored " $s; else printf "%s:default " $s; fi; done > "$1"'
  "${HS[@]}" run --wait 30 -- sh -c "$SIGPROBE" _ "$T/sig.run" > "$T/out" 2>&1 &
  wait "$!" || true
  EM_SLOTS_HELD=1 "${HS[@]}" run -- sh -c "$SIGPROBE" _ "$T/sig.nested-run" > "$T/out" 2>&1 &
  wait "$!" || true
  for kind in run nested-run; do
    got="$(cat "$T/sig.$kind" 2> /dev/null || echo unrecorded)"
    [[ "$got" == "INT:default QUIT:default " ]] &&
      ok "a ${kind/-/ } started as a background job gives its command SIGINT and SIGQUIT at their default" ||
      bad "a ${kind/-/ } started as a background job left its command's signals as '$got', as the job inherited them"
  done
}

case_argv_and_env() {
  export EM_SLOTS=1
  mkdir -p "$T/sp ace"
  printf '%s\n' '#!/bin/sh' 'printf "%s:" "$#"' 'printf "[%s]" "$@"' 'echo' > "$T/sp ace/args"
  chmod +x "$T/sp ace/args"
  hs run --wait 30 -- "$T/sp ace/args" "a b" "" -n
  check "a command's path with a space, an empty argument and a leading dash reach it unchanged" 0 "3:[a b][][-n]"
  hs run --wait 30 -- "$T/sp ace/args"
  check "a command given alone, with a space in its path, runs as one word" 0 "0:[]"
  on_tty "${HS[@]}" run --wait 30 -- bash -c 'echo $$ > "$1/pid.tty"; read -r x; echo "read done"' _ "$T" > "$T/tty.out" 2>&1 < /dev/null &
  TP=$!
  BG="$BG $TP"
  i=0
  while ! gone "$TP" && [[ $i -lt 150 ]]; do
    sleep 0.1
    i=$((i + 1))
  done
  gone "$TP" && grep -q 'read done' "$T/tty.out" && ok "a command reading a terminal gets /dev/null and ends" ||
    bad "a command reading a terminal hung: $(tr -d '\r' < "$T/tty.out")"
  ncpu="$(sysctl -n hw.ncpu 2> /dev/null || getconf _NPROCESSORS_ONLN)"
  EM_SLOTS="$ncpu" hs run --weight 2 --wait 30 -- bash -c "$ENVQ"
  check "with one core per slot, two slots export two jobs" 0 "2 -j2 2 2 2"
  hs run --wait 30 -- bash -c "$ENVQ"
  check "the only slot exports every core" 0 "1 -j$ncpu $ncpu $ncpu $ncpu"
  MAKEFLAGS=-j99 GOMAXPROCS=7 hs run --keep-env --wait 30 -- bash -c "$ENVQ"
  check "--keep-env leaves the job variables as the caller set or unset them" 0 "1 -j99 unset unset 7"
  mkdir -p "$T/wd"
  (cd "$T/wd" && GOCACHE="$T/gocache" "${HS[@]}" run --wait 30 -- sh -c 'printf "%s %s\n" "$(pwd -P)" "$GOCACHE"') > "$T/out" 2>&1 && RC=0 || RC=$?
  check "the command runs in the caller's folder with the caller's variables" 0 "$T/wd $T/gocache"
}

for c in usage basics exits killed_wrapper orphan_tree reused_pid tz_and_n status_readonly signals nested \
  sigint argv_and_env; do
  want "$c" && "case_$c"
done
# shellcheck source=SCRIPTDIR/test-heavy-slot-queue.sh
. "$(dirname "$KIT")/test-heavy-slot-queue.sh"
# shellcheck source=SCRIPTDIR/test-heavy-slot-loss.sh
. "$(dirname "$KIT")/test-heavy-slot-loss.sh"
# shellcheck source=SCRIPTDIR/test-heavy-slot-floor.sh
. "$(dirname "$KIT")/test-heavy-slot-floor.sh"
