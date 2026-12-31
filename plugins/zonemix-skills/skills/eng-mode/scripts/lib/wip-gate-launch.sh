#!/usr/bin/env bash
# wip-gate-launch.sh: makes one launch's folder, branch and worktree and appends its ledger line as
# one unit, undoing what this launch took when a step fails or a signal stops it, and naming, with
# its remove command, anything the undo could not remove.
# Usage: sourced by wip-gate.sh, whose make_launch it defines. It reads that script's REPO, WT,
# BASE, LEDGER, RULES, CLAIMS, BRIEF, STARTED, RUNNER and OPT_* values, keeps MADE, and calls its die.
# shellcheck disable=SC2154 # the values above are set by wip-gate.sh before make_launch runs
set -euo pipefail
MADE="" LEFT="" STEP_SIG="" STEP_RC=0

branch_exists() {
  git -C "$REPO" rev-parse --verify --quiet "refs/heads/$OPT_branch" > /dev/null
}

# Deletes the launch's branch, retrying for up to 2 s while a git this launch started and a signal
# killed may still hold the branch's ref lock.
drop_branch() {
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    git -C "$REPO" branch -D "$OPT_branch" > /dev/null 2>&1 || true
    branch_exists || return 0
    [[ "$i" -lt 10 ]] || return 0
    sleep 0.2
    git -C "$REPO" worktree prune > /dev/null 2>&1 || true
  done
}

# Undoes the steps in MADE and sets LEFT to what of them still exists, each with its remove command.
# The double --force also removes a worktree git left locked while setting it up.
undo_launch() {
  local was=" $MADE " wts
  MADE="" LEFT=""
  case "$was" in *" worktree "*) git -C "$REPO" worktree remove --force --force "$WT" > /dev/null 2>&1 || true ;; esac
  git -C "$REPO" worktree prune > /dev/null 2>&1 || true
  case "$was" in *" folder "*) rmdir "$WT" 2> /dev/null || true ;; esac
  case "$was" in *" branch "*) drop_branch ;; esac
  wts="$(git -C "$REPO" worktree list --porcelain 2> /dev/null || true)"
  if [[ "$was" == *" worktree "* && $'\n'"$wts"$'\n' == *$'\n'"worktree $WT"$'\n'* ]]; then
    LEFT="$LEFT; the worktree registration, removed by git -C $REPO worktree remove --force $WT"
  fi
  if [[ "$was" == *" branch "* ]] && branch_exists; then
    LEFT="$LEFT; the branch $OPT_branch, removed by git -C $REPO branch -D $OPT_branch"
  fi
  if [[ "$was" == *" folder "* && -e "$WT" ]]; then
    LEFT="$LEFT; the folder $WT, removed by rm -r $WT once you have checked it holds no work"
  fi
  LEFT="${LEFT#; }"
}

undone() {
  if [[ -n "$LEFT" ]]; then
    printf 'nothing was recorded, but the undo could not remove: %s' "$LEFT"
  else
    printf 'what this launch made was removed and nothing was recorded'
  fi
}

fail_launch() {
  undo_launch
  die "$1, as the error above says; $(undone), so fix the cause and launch again"
}

stop_launch() {
  undo_launch
  printf 'wip-gate: the launch was stopped by a signal; %s\n' "$(undone)" >&2
  exit "$1"
}

launch_line() {
  jq -L "$RULES" -nc --arg agent "$OPT_agent" --arg role "$OPT_role" --arg ticket "$OPT_ticket" --arg repo "$REPO" \
    --arg branch "$OPT_branch" --arg base "$BASE" --arg worktree "$WT" --arg brief "$BRIEF" --argjson claims "$CLAIMS" \
    --argjson done_check "$OPT_done_check" --arg pid "$OPT_pid" --arg started "$STARTED" --arg model "$OPT_model" \
    --arg estimate_usd "$OPT_estimate_usd" --arg check_runner "$RUNNER" 'include "wip-gate"; launch_line'
}

undo_on_signal() {
  trap 'stop_launch 143' TERM
  trap 'stop_launch 130' INT
  trap 'stop_launch 129' HUP
}

# run_step CMD...: runs one make step with TERM, INT and HUP deferred, setting STEP_RC to its exit
# and STEP_SIG to the exit a signal that came meanwhile asks for, so MADE can be set before settle.
run_step() {
  STEP_SIG="" STEP_RC=0
  trap 'STEP_SIG=143' TERM
  trap 'STEP_SIG=130' INT
  trap 'STEP_SIG=129' HUP
  "$@" || STEP_RC=$?
}

# settle <what failed>: restores the undo traps, then stops on a deferred signal or fails a step.
settle() {
  undo_on_signal
  if [[ -n "$STEP_SIG" ]]; then stop_launch "$STEP_SIG"; fi
  [[ "$STEP_RC" -eq 0 ]] || fail_launch "$1"
}

# The folder and the branch count as made when their step succeeded or a signal killed it, since
# it may have made them first; a step that failed by itself, exiting 128 or less, may have met
# someone else's. The undo removes the folder only while it is empty. Once the folder is ours, the
# worktree is marked before its step, since git can register it and still fail or be killed. The
# append is the commit point, so signals are ignored from just before it, and cmd_launch restores
# them once it has printed the launch.
make_launch() {
  undo_on_signal
  run_step mkdir "$WT"
  if [[ "$STEP_RC" -eq 0 || (-n "$STEP_SIG" && "$STEP_RC" -gt 128) ]]; then MADE="folder"; fi
  settle "can't create the worktree folder $WT, which may have been made since the check"
  run_step git -C "$REPO" branch "$OPT_branch" "$BASE"
  if [[ "$STEP_RC" -eq 0 || (-n "$STEP_SIG" && "$STEP_RC" -gt 128) ]]; then MADE="$MADE branch"; fi
  settle "git could not create the branch $OPT_branch"
  MADE="$MADE worktree"
  run_step git -C "$REPO" worktree add -q "$WT" "$OPT_branch"
  settle "git could not add the worktree $WT"
  trap '' TERM INT HUP
  em_ledger_append "$LEDGER" "$(launch_line)" || { undo_on_signal; fail_launch "the launch line could not be appended to $LEDGER"; }
  MADE=""
}
