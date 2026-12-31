#!/usr/bin/env bash
# shellcheck disable=SC2015,SC2016,SC2154 # sourced: the caller defines the helpers
# test-heavy-slot-floor.sh: the floor and --single cases of test-heavy-slot.sh, sourced by
# test-heavy-slot-cases.sh. The floors are read from the real probes, with floors no machine can
# meet, and the suite's own floors are 0 so the other cases never wait on this machine.
set -euo pipefail

RAN='touch "$1/ran.$2"'
BESIDE='if kill -0 "$(cat "$1/pid.$2")" 2> /dev/null; then touch "$1/early.$3"; fi; touch "$1/ran.$3"'
SEEN='printf "%s\n" "${EM_SINGLE_HELD-unset}" > "$1/single.$2"'
NO_DISK=1000000000

# fast <name> <t0> <t1>: the last call exited 0 within 2.5 s.
fast() {
  [[ "$RC" == 0 && $(($3 - $2)) -le 2500 ]] && ok "$1 ($(($3 - $2)) ms)" ||
    bad "$1: exit $RC after $(($3 - $2)) ms"
}

# says <file> <phrase>: returns once the file holds the phrase, or fails after 20 s.
says() {
  local i=0
  until grep -qF -- "$2" "$1" 2> /dev/null; do
    [[ $i -lt 200 ]] || return 1
    sleep 0.1
    i=$((i + 1))
  done
}

GO='d=$1; t=$2; shift 2; until [ -e "$d/go.$t" ]; do sleep 0.1; done; exec "$@"'

# parent <tag> <inner run args...>: starts a run, into $T/q.<tag>, whose command waits for
# $T/go.<tag> and then makes the inner run given, and returns once that run holds its slot. Sets
# LAST to its PID.
parent() {
  local tag="$1" k=0
  shift
  start "$T/q.$tag" run --wait 30 --label "par-$tag" -- bash -c "$GO" _ "$T" "$tag" "${HS[@]}" run "$@"
  until "${HS[@]}" status 2> /dev/null | grep -q "label par-$tag, weight 1, since" || [[ $k -ge 200 ]]; do
    sleep 0.1
    k=$((k + 1))
  done
}

NO_MP=(env)
[[ "$(uname)" != Darwin ]] ||
  NO_MP=(sandbox-exec -p '(version 1)(allow default)(deny process-exec (literal "/usr/bin/memory_pressure"))')

# unreadable <tag> <heavy-slot args...>: runs heavy-slot from a folder of mode 000, which no probe
# of its free disk can read, and on macOS with memory_pressure denied, into $T/out, and stores the
# exit code in RC.
unreadable() {
  mkdir -p "$T/np.$1"
  RC=0
  (cd "$T/np.$1" && chmod 000 . && "${NO_MP[@]}" "${HS[@]}" "${@:2}") > "$T/out" 2>&1 || RC=$?
  chmod 700 "$T/np.$1"
}

case_floors() {
  export EM_SLOTS=3
  EM_MIN_FREE_MEM_PCT=100 hs_timed run --wait 2 -- sh -c "$RAN" _ "$T" mem
  check "a run under the memory floor exits 75 once its wait runs out, naming memory, its value and floor" 75 \
    "waited 2s and was still held back" "free memory is" "floor of 100%" "nothing ran"
  [[ ! -e "$T/ran.mem" ]] && ok "a run under the memory floor never runs its command" ||
    bad "a run under the memory floor ran its command"
  EM_MIN_FREE_DISK_GIB=$NO_DISK hs_timed run --wait 2 -- sh -c "$RAN" _ "$T" disk
  check "a run under the disk floor exits 75 once its wait runs out, naming disk, its value and floor" 75 \
    "free disk is" "GiB, under the floor of $NO_DISK GiB" "nothing ran"
  [[ ! -e "$T/ran.disk" ]] && ok "a run under the disk floor never runs its command" ||
    bad "a run under the disk floor ran its command"
  EM_SLOTS_HELD=1 hs_timed run --min-free-mem 100 --min-free-disk $NO_DISK --wait 0 -- sh -c "$RAN" _ "$T" inner
  [[ "$RC" == 0 && -e "$T/ran.inner" ]] && ok "an inner run starts at once under floors no machine meets" ||
    bad "an inner run under failing floors gave exit $RC: $(cat "$T/out")"
  hs run --min-free-mem x -- true
  check "a memory floor that is not a whole number is refused, naming it" 64 "--min-free-mem must be a whole number"
  hs run --min-free-mem 101 --wait 0 -- true
  check "a memory floor above 100 percent is refused" 64 "--min-free-mem must be a whole number from 0 to 100"
  start "$T/q.fl" run --min-free-mem 100 --wait 60 --label lab-floor -- sh -c "$RAN" _ "$T" fl
  FL=$LAST
  await_queued fl
  grep -q "in the queue, waiting up to 60s; held back: free memory is [0-9]*%, under the floor of 100%" "$T/q.fl" &&
    ! grep -q "slots" "$T/q.fl" && ok "a waiter a floor holds back says why, with the value and floor, and not slots" ||
    bad "the waiter's first line does not give the floor as its reason: $(cat "$T/q.fl")"
  t0="$(now_ms)"
  hs_timed run --wait 5 -- true
  fast "a later run passes a waiter its memory floor holds back, with free slots" "$t0" "$(now_ms)"
  env -u EM_MIN_FREE_MEM_PCT -u EM_MIN_FREE_DISK_GIB "${HS[@]}" status > "$T/out" 2>&1 && RC=0 || RC=$?
  check "status prints the free memory and disk beside the default floors" 0 "free memory" "(floor 20%)" \
    "free disk" "(floor 20 GiB)" "held back by its memory floor"
  hs stop --label lab-floor --grace 1
  exits "$FL"
  [[ ! -e "$T/ran.fl" ]] && ok "the waiter held back by its floor never ran" || bad "the held-back waiter ran"
}

case_probes() {
  export EM_SLOTS=3
  EM_MIN_FREE_DISK_GIB=$NO_DISK unreadable np run --wait 2 -- sh -c "$RAN" _ "$T" np
  [[ "$RC" == 0 && -e "$T/ran.np" && "$(grep -c 'cannot read' "$T/out")" == 1 ]] &&
    grep -q "cannot read free disk of the current folder" "$T/out" &&
    ok "a disk probe that cannot read the folder says so once, counts as met, and the run starts" ||
    bad "a run whose disk probe could not read its folder gave exit $RC"
  EM_MIN_FREE_MEM_PCT=100 EM_MIN_FREE_DISK_GIB=$NO_DISK unreadable off run --min-free-mem 0 --min-free-disk 0 \
    --wait 2 -- sh -c "$RAN" _ "$T" off
  [[ "$RC" == 0 && -e "$T/ran.off" ]] && ! grep -q 'cannot read' "$T/out" &&
    ok "floors of 0 turn both checks off without reading either probe, and the flags win over the variables" ||
    bad "a run with floors of 0 gave exit $RC"
  python3 "$KIT" plant "$T/held/eng-mode/slots/state" \
    '{"n":3,"weight":1,"wrapper":1,"wrapper_start":1,"queued":1,"started":null,"cmd":"planted","held":"later"}' \
    '{"n":3,"weight":1,"wrapper":1,"wrapper_start":1,"queued":1,"started":null,"cmd":"planted","held":[]}' > /dev/null
  XDG_STATE_HOME="$T/held" hs status
  check "a record whose held-back kind is unknown reads as not held back, and is not dropped" 0
  ! grep -q "broken record" "$T/out" && ok "status drops no record for an unknown held-back kind" ||
    bad "status dropped a record with an unknown held-back kind"
}

case_single() {
  export EM_SLOTS=3
  hs run --single a/b --wait 0 -- true
  check "a --single name with a slash is refused" 64 "--single" "1 to 64"
  hold s1 --single browser
  S1=$HOLDER
  await_file "$T/started.s1" || bad "the first browser run never started"
  start "$T/q.s2" run --single browser --wait 60 -- bash -c "$BESIDE" _ "$T" s1 s2
  S2=$LAST
  await_queued s2
  grep -q "held back: place [0-9]* (pid $S1, .*still runs with --single browser" "$T/q.s2" &&
    ! grep -q "slots" "$T/q.s2" && ok "a waiter its name holds back says so, naming the holder, and not slots" ||
    bad "the name waiter's first line does not name the holder: $(cat "$T/q.s2")"
  t0="$(now_ms)"
  hs_timed run --single other --wait 5 -- true
  fast "a run with another --single name starts at once beside a held one" "$t0" "$(now_ms)"
  t0="$(now_ms)"
  hs_timed run --wait 5 -- true
  fast "a run with no --single name starts at once" "$t0" "$(now_ms)"
  hs status
  check "status marks the holder's and the waiter's single name, with 2 of 3 slots free" 0 "2 of 3 free" \
    "weight 1, single browser, since" "single browser, held back by its --single name"
  [[ ! -e "$T/ran.s2" ]] && ok "a second run with --single browser waits while the first runs" ||
    bad "the second browser run started beside the first"
  finish s1 "$S1"
  exits "$S2"
  [[ "$RC" == 0 && -e "$T/ran.s2" && ! -e "$T/early.s2" ]] &&
    ok "the second --single browser run starts once the first ends" ||
    bad "the second browser run gave exit $RC, early: $([[ -e "$T/early.s2" ]] && echo yes || echo no)"
  EM_SINGLE_HELD=stale hs run --single gpu --wait 5 -- sh -c "$SEEN" _ "$T" named
  EM_SINGLE_HELD=stale hs run --wait 5 -- sh -c "$SEEN" _ "$T" none
  [[ "$(cat "$T/single.named" 2> /dev/null)" == gpu && "$(cat "$T/single.none" 2> /dev/null)" == unset ]] &&
    ok "CMD sees EM_SINGLE_HELD as its --single name, and a run without --single hides the caller's" ||
    bad "EM_SINGLE_HELD reached CMD as '$(cat "$T/single.named" 2> /dev/null)' with --single gpu and '$(cat "$T/single.none" 2> /dev/null)' without"
}

case_single_order() {
  export EM_SLOTS=3
  local k wrong=0
  for ((k = 1; k <= 8; k++)); do
    hold "o$k" --single order
    O=$HOLDER
    await_file "$T/started.o$k" || bad "holder o$k never started"
    : > "$T/order"
    queue_up a --single order --wait 20
    QA=$LAST
    queue_up b --single order --wait 20
    QB=$LAST
    finish "o$k" "$O"
    exits "$QA"
    ra=$RC
    exits "$QB"
    [[ "$ra$RC" == 00 && "$(cat "$T/order")" == "a b " ]] || wrong=$((wrong + 1))
    [[ $wrong == 0 ]] || break
  done
  [[ $wrong == 0 ]] && ok "2 waiters with 1 --single name start in the order they queued, over 8 hand-offs" ||
    bad "in hand-off $k the waiters gave exits $ra and $RC and started as '$(cat "$T/order")', not 'a b '"
  hold h5 --single talk
  H5=$HOLDER
  await_file "$T/started.h5" || bad "holder h5 never started"
  hold a5 --single talk
  A5=$HOLDER
  says "$T/hold.a5" "in the queue" || bad "waiter a5 never queued"
  start "$T/q.b5" run --single talk --wait 30 -- true
  B5=$LAST
  await_queued b5
  finish h5 "$H5"
  await_file "$T/started.a5" || bad "waiter a5 never started"
  says "$T/q.b5" "held back: place" && says "$T/q.b5" "(pid $A5, label -: bash -c" &&
    [[ "$(grep -c 'held back' "$T/q.b5")" -ge 2 ]] &&
    ok "a waiter says so in a new line when another run comes to hold its name" ||
    bad "the waiter did not say that a5 holds its name now: $(cat "$T/q.b5")"
  finish a5 "$A5"
  exits "$B5"
  start "$T/q.fm" run --single fm --min-free-mem 100 --wait 30 --label lab-fm -- sh -c "$RAN" _ "$T" fm
  FM=$LAST
  await_queued fm
  t0="$(now_ms)"
  hs_timed run --single fm --wait 5 -- true
  fast "a run passes an earlier waiter with its --single name that a floor holds back" "$t0" "$(now_ms)"
  hs stop --label lab-fm --grace 1
  exits "$FM"
  export EM_SLOTS=1
  hold hx --single px
  HX=$HOLDER
  await_file "$T/started.hx" || bad "holder hx never started"
  : > "$T/order"
  queue_up ax --single px --wait 60
  AX=$LAST
  kill -STOP "$AX"
  finish hx "$HX"
  hs run --wait 1 -- true
  check "with the slot free, a new run does not pass a stopped waiter whose name's holder has ended" 75 \
    "1 runs are queued ahead"
  kill -CONT "$AX"
  exits "$AX"
  [[ "$RC" == 0 && "$(cat "$T/order")" == "ax " ]] && ok "the stopped waiter then takes its name and slot" ||
    bad "the stopped name waiter gave exit $RC"
}

case_single_nested() {
  export EM_SLOTS=3
  hold s3 --single browser
  S3=$HOLDER
  await_file "$T/started.s3" || bad "the browser run s3 never started"
  hs_timed run --wait 10 -- "${HS[@]}" run --single browser --wait 1 -- sh -c "$RAN" _ "$T" nest1
  check "an inner run with a --single name its parent lacks waits for it and runs out at 75" 75 \
    "still runs with --single browser" "nothing ran"
  start "$T/q.nest" run --wait 30 -- "${HS[@]}" run --single browser --wait 60 -- bash -c "$BESIDE" _ "$T" s3 nest
  NEST=$LAST
  await_queued nest
  hs status
  check "status shows the inner run as a weight 0 waiter held back by its --single name" 0 \
    "weight 0, single browser, held back by its --single name"
  finish s3 "$S3"
  exits "$NEST"
  [[ "$RC" == 0 && -e "$T/ran.nest" && ! -e "$T/early.nest" && ! -e "$T/ran.nest1" ]] &&
    ok "an inner run with --single browser starts only once the top-level browser run ends" ||
    bad "the inner browser run gave exit $RC, early: $([[ -e "$T/early.nest" ]] && echo yes || echo no)"
  EM_SLOTS_HELD=1 EM_MIN_FREE_MEM_PCT=100 EM_MIN_FREE_DISK_GIB=$NO_DISK hs_timed run --single free1 --wait 2 -- \
    sh -c "$RAN" _ "$T" free1
  [[ "$RC" == 0 && -e "$T/ran.free1" ]] && ok "an inner run that waits for a --single name still skips the floors" ||
    bad "an inner --single run under failing floors gave exit $RC"
  hold hy --single py
  HY=$HOLDER
  await_file "$T/started.hy" || bad "holder hy never started"
  parent iy --single py --wait 2 -- sh -c "$RAN" _ "$T" iy
  IY=$LAST
  queue_up ay --single py --wait 60
  AY=$LAST
  kill -STOP "$AY"
  finish hy "$HY"
  touch "$T/go.iy"
  exits "$IY"
  cp "$T/q.iy" "$T/out"
  check "an inner run does not pass an earlier waiter with its --single name that could start now" 75 \
    "(pid $AY, " "waits ahead of it for --single py"
  kill -CONT "$AY"
  exits "$AY"
  hs run --single gpu --wait 5 -- "${HS[@]}" run --single gpu --wait 0 -- sh -c "$SEEN" _ "$T" same
  check "an inner run with its parent's --single name starts at once" 0 "no new slot"
  hs run --single gpu --wait 5 -- "${HS[@]}" run --wait 0 -- sh -c "$SEEN" _ "$T" inner
  [[ "$(cat "$T/single.same" 2> /dev/null)" == gpu && "$(cat "$T/single.inner" 2> /dev/null)" == gpu ]] &&
    ok "an inner run, with the parent's --single name or none, keeps the parent's EM_SINGLE_HELD" ||
    bad "inner runs saw EM_SINGLE_HELD as '$(cat "$T/single.same" 2> /dev/null)' and '$(cat "$T/single.inner" 2> /dev/null)'"
  export EM_SLOTS=1
  parent dl --single browser --wait 20 -- sh -c "$RAN" _ "$T" dl
  DL=$LAST
  start "$T/q.top" run --single browser --wait 30 -- sh -c "$RAN" _ "$T" top
  TOP=$LAST
  await_queued top
  touch "$T/go.dl"
  exits "$DL"
  dl=$RC
  exits "$TOP"
  [[ "$dl$RC" == 00 && -e "$T/ran.dl" && -e "$T/ran.top" ]] &&
    ok "an inner browser run passes an earlier browser waiter that waits on its parent's slot" ||
    bad "the inner browser run gave exit $dl and the top-level one $RC: $(cat "$T/q.dl")"
}

case_floor_lines() {
  export EM_SLOTS=3
  local k f
  pushd "$T" > /dev/null
  start "$T/q.lines" run --min-free-disk $NO_DISK --wait 20 -- sh -c "$RAN" _ "$T" lines
  popd > /dev/null
  LINES_PID=$LAST
  await_queued lines
  for k in 1 2; do
    for f in a b; do
      dd if=/dev/zero of="$T/fill.$f" bs=1048576 count=300 2> /dev/null
      sleep 2
    done
    for f in a b; do
      rm -f "$T/fill.$f"
      sleep 2
    done
  done
  exits "$LINES_PID"
  [[ "$RC" == 75 && "$(grep -c 'is held back' "$T/q.lines")" == 0 ]] &&
    ok "a waiter names its floor once and not again within a minute while the free disk changes" ||
    bad "the disk waiter gave exit $RC and said: $(cat "$T/q.lines")"
}

# from_main <folder>: writes main's heavy_slot modules into the folder, so a case can run the
# version a landing replaces against the same state.
from_main() {
  local src f
  src="$(dirname "$KIT")/.."
  mkdir -p "$1"
  for f in $(git -C "$src" ls-tree --name-only main ./ 2> /dev/null | grep '^heavy_slot.*\.py$'); do
    git -C "$src" show "main:./$f" > "$1/$f" || return 1
  done
  [[ -f "$1/heavy_slot.py" ]]
}

case_single_mixed() {
  export EM_SLOTS=3 XDG_STATE_HOME="$T/mixed"
  local iw mrc=0
  from_main "$T/main" || bad "cannot read main's heavy_slot modules; run the suite in a checkout with a main branch"
  parent mx --single m8 --label in-mx --wait 30 -- bash -c "$HOLD" _ "$T" mx
  MX=$LAST
  touch "$T/go.mx"
  await_file "$T/started.mx" || bad "the inner run mx never started"
  iw="$("${HS[@]}" status --label in-mx 2> /dev/null || true)"
  if [[ "$iw" =~ ^[0-9]+$ ]]; then kill -STOP "$iw"; else bad "no wrapper PID for in-mx: '$iw'"; fi
  python3 "$T/main/heavy_slot.py" run --wait 5 -- true > "$T/main.out" 2>&1 || mrc=$?
  hs_timed run --single m8 --wait 1 -- sh -c "$RAN" _ "$T" m8b
  [[ ! "$iw" =~ ^[0-9]+$ ]] || kill -CONT "$iw"
  check "after main's wrapper rewrote the state, a run still waits for a name an inner run holds" 75 \
    "still runs with --single m8" "nothing ran"
  [[ $mrc == 0 ]] && ! grep -qE 'removed|dropped' "$T/main.out" &&
    ok "main's wrapper keeps an inner --single run's record and run file" ||
    bad "main's wrapper gave exit $mrc and said: $(cat "$T/main.out")"
  finish mx "$MX"
  export XDG_STATE_HOME="$T/state"
}

for c in floors probes single single_order single_nested floor_lines single_mixed; do
  if want "$c"; then "case_$c"; fi
done
