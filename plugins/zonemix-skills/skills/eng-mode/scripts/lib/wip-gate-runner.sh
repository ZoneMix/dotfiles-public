#!/usr/bin/env bash
# wip-gate-runner.sh: the check runner, the command an enrolled clone may name to run report
# done-checks on another machine. A launch fixes it from check-runners.json beside the ledger into
# its ledger line, and a report takes it from that line only. Neither reads the clone's config,
# which every builder can write, and both refuse a config that still holds check_runner.
# Usage: sourced by wip-gate.sh and gate-check.sh. It reads the sourcing script's REPO, LAUNCH,
# LEDGER, SCRATCH, COMMIT, HEAVY and OPT_* values, sets RUNNER and RUNNER_AT, and calls its die.
# OPT_max, when set, is the heavy-slot.sh --max of the check.
# shellcheck disable=SC2154 # the values above are set by wip-gate.sh before these run
set -euo pipefail

# Sets RUNNER to the clone's check runner from the file beside the ledger, as compact JSON, or
# empty, for the launch line to fix.
launch_runner() {
  em_no_config_runner "$REPO" || die "the launch was refused, so move the key first"
  RUNNER="$(em_runner_of "$REPO")" || exit 1
  [[ -z "$RUNNER" ]] || em_runner_valid "$REPO" "$RUNNER" "the check runner of $REPO in $(em_runner_file "$REPO")" ||
    die "the launch was refused, since its reports would run through that runner; ask the owner to re-enrol with a valid --check-runner, or with --no-check-runner"
}

# Prints the line that tells the coordinator where the launch's reports will run.
say_launch_runner() {
  if [[ -n "$RUNNER" ]]; then
    printf 'Its reports run through the check runner %s, from %s.\n' "$RUNNER" "$(em_runner_file "$REPO")"
  else
    printf 'Its reports run through heavy-slot.sh on this machine, since %s names no check runner for this clone.\n' \
      "$(em_runner_file "$REPO")"
  fi
}

# Refuses, once the clean copy exists, a fixed runner with a word in a worktree, the copy included.
recheck_runner() {
  [[ -z "$RUNNER" ]] || em_runner_outside "$REPO" "$RUNNER" "$SCRATCH/wt" ||
    die "the check runner fixed by the launch of $OPT_agent has a word in a worktree, so the done-check was not run; abandon the launch and launch it again with a runner outside every worktree"
}

# Sets RUNNER to the check_runner the launch line fixed and RUNNER_AT to its first word, both empty
# for a launch with none, and refuses one that can't run, since a report never falls back here.
load_runner() {
  em_no_config_runner "$REPO" || die "the report was refused, so move the key first"
  RUNNER="$(printf '%s' "$LAUNCH" | jq -c 'if has("check_runner") then .check_runner else empty end')" || exit 1
  [[ -n "$RUNNER" ]] || return 0
  em_runner_ok "$RUNNER" ||
    die "the check_runner in the launch line of $OPT_agent in $LEDGER is not a JSON array of non-empty strings with no control characters whose first is an absolute path, so the done-check was not run; abandon the launch and launch it again"
  RUNNER_AT="$(printf '%s' "$RUNNER" | jq -r '.[0]')"
  [[ -f "$RUNNER_AT" && -x "$RUNNER_AT" ]] ||
    die "check_runner $RUNNER_AT, fixed by the launch of $OPT_agent, is missing or not executable, so the done-check was not run; install the runner there, since a report never falls back to this machine"
  [[ -z "$OPT_wait" || "$OPT_wait" =~ ^[0-9]+$ ]] ||
    die "--wait must be whole seconds, not '$OPT_wait', since the check_runner is told it as EM_CHECK_WAIT_SECONDS"
}

# start_check ARGV...: replaces this subshell with the done-check ARGV at COMMIT in the scratch
# worktree, run by the check_runner if there is one, else by heavy-slot.sh, which marks the start.
# A runner gets ARGV as env EM_GATE_TIP=<commit> [EM_GATE_BASE=<commit>] ARGV, from the exported
# values, so the check knows it runs in a gate even on a machine the environment never reaches.
# Either starts with SIGINT and SIGQUIT at their default.
start_check() {
  local runner=() x slot_opts=() gate=(env "EM_GATE_TIP=$EM_GATE_TIP")
  if [[ -n "$RUNNER" ]]; then
    while IFS= read -r -d '' x; do runner+=("$x"); done < <(printf '%s' "$RUNNER" | jq -j '.[] | (., "\u0000")')
    unset EM_CHECK_WAIT_SECONDS
    [[ -z "$OPT_wait" ]] || export EM_CHECK_WAIT_SECONDS="$OPT_wait"
    export EM_CHECK_STARTED="$SCRATCH/started"
    [[ -z "${EM_GATE_BASE:-}" ]] || gate+=("EM_GATE_BASE=$EM_GATE_BASE")
    em_exec_default_signals "${runner[@]}" "$SCRATCH/wt" "$COMMIT" -- "${gate[@]}" "$@"
  fi
  [[ -z "$OPT_wait" ]] || slot_opts=(--wait "$OPT_wait")
  [[ -z "${OPT_max:-}" ]] || slot_opts+=(--max "$OPT_max")
  # shellcheck disable=SC2016 # sh -c expands its own $0 and $@
  exec "$HEAVY" run ${slot_opts[@]+"${slot_opts[@]}"} -- sh -c ': > "$0" && exec "$@"' "$SCRATCH/started" "$@"
}
