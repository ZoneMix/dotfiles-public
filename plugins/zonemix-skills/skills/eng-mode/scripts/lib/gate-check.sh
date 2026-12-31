#!/usr/bin/env bash
# gate-check.sh: runs one check in a clean copy for land-queue.sh and planted-bugs.sh, and says
# whether it passed, failed, or gave no answer, since a check that never ran proves nothing.
# Usage: . "<eng-mode>/scripts/lib/gate-check.sh" after eng-mode-lib.sh, then call check_in with
# HEAVY, RUNNER, OPT_wait and OPT_max set, and trap signals with check_signals. It runs the check
# through start_check of wip-gate-runner.sh, so through heavy-slot.sh or the clone's check runner.
# shellcheck disable=SC2034,SC2154 # HEAVY, RUNNER and OPT_* are the sourcing script's
set -euo pipefail
# shellcheck source=SCRIPTDIR/wip-gate-runner.sh
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")/wip-gate-runner.sh"
CHECK_CHILD="" CHECK_RC=0 CHECK_STATE=""

# Stops the running check's process group, its whole tree, and waits for it.
check_stop() {
  local i
  [[ -n "$CHECK_CHILD" ]] || return 0
  kill -TERM -- "-$CHECK_CHILD" 2> /dev/null || true
  for i in $(seq 1 150); do
    kill -0 -- "-$CHECK_CHILD" 2> /dev/null || break
    [[ "$i" -lt 150 ]] || kill -KILL -- "-$CHECK_CHILD" 2> /dev/null || true
    sleep 0.1
  done
  wait "$CHECK_CHILD" 2> /dev/null || true
  CHECK_CHILD=""
}

check_signals() {
  trap 'check_stop; exit 143' TERM
  trap 'check_stop; exit 130' INT
  trap 'check_stop; exit 129' HUP
}

# check_state <began: 1 or 0> <exit status>: sets CHECK_RC to the status and CHECK_STATE to
#   pass    the check began and exited 0
#   fail    the check began and exited with any other status, 124 when OPT_max stopped it
#   killed  a signal ended the check, as when memory ran out, so its status says nothing of the code
#   unrun   it never began, as when no heavy slot came free or the check runner could not run it
check_state() {
  CHECK_RC="$2"
  if [[ "$1" -eq 0 ]]; then
    CHECK_STATE=unrun
  elif [[ "$2" -eq 0 ]]; then
    CHECK_STATE=pass
  elif [[ "$2" -gt 128 && "$2" -lt 160 ]]; then
    CHECK_STATE=killed
  else
    CHECK_STATE=fail
  fi
}

# check_in <folder> <commit> <base or empty> CMD...: runs CMD in <folder>/wt, the clean copy of
# <commit>, with its output in <folder>/check.log, EM_GATE_TIP set to <commit> and EM_GATE_BASE to
# <base>, then sets CHECK_RC and CHECK_STATE.
check_in() {
  local dir="$1" commit="$2" base="$3" rc=0 began=1
  shift 3
  rm -f "$dir/started"
  set -m
  (
    cd "$dir/wt" || exit 1
    unset EM_GATE_BASE
    export EM_GATE_TIP="$commit"
    [[ -z "$base" ]] || export EM_GATE_BASE="$base"
    SCRATCH="$dir" COMMIT="$commit"
    start_check "$@"
  ) < /dev/null > "$dir/check.log" 2>&1 &
  CHECK_CHILD=$!
  set +m
  wait "$CHECK_CHILD" || rc=$?
  if [[ -n "$RUNNER" ]]; then check_stop; fi
  CHECK_CHILD=""
  if [[ ! -e "$dir/started" || (-n "$RUNNER" && "$rc" -eq 75) ]]; then began=0; fi
  check_state "$began" "$rc"
}
