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

# Runs the launch's done-check at COMMIT through start_check into the scratch log, with EM_GATE_TIP
# set to COMMIT and EM_GATE_BASE unset whatever the caller exported, and sets RC. Job
# control puts the check in a process group of its own, which on_signal ends as a whole, and which
# a runner's exit ends too, so nothing it started outlives the report.
run_check() {
  local report_profiles=false argv=() x release_digest="" release="" report_expected="" scratch_parent
  while IFS= read -r -d '' x; do argv+=("$x"); done < <(printf '%s' "$LAUNCH" | jq -j '.done_check[] | (., "\u0000")')
  scratch_parent="$(CDPATH="" cd -P -- "${TMPDIR:-/tmp}" && pwd -P)" || die "cannot resolve the report temp directory"
  SCRATCH="$(mktemp -d "${scratch_parent%/}/wip-gate.XXXXXX")"
  trap scratch_cleanup EXIT
  trap 'on_signal 143' TERM
  trap 'on_signal 130' INT
  trap 'on_signal 129' HUP
  make_copy "${argv[@]}"
  recheck_runner
  report_current "$LEDGER" || die "launch changed or closed before dispatch, so no check ran"
  RC=0
  set -m
  (cd "$SCRATCH/wt" && start_report "${argv[@]}") \
    < /dev/null > "$SCRATCH/check.log" 2>&1 &
  CHILD=$!
  set +m
  wait "$CHILD" || RC=$?
  [[ -z "$RUNNER" ]] || end_group "$CHILD"
  CHILD=""
  if [[ -n "$report_tier" && "$RC" == 0 ]] && ! report_evidence "$report_expected"; then
    printf "%s\n" "wip-gate: target moved or required gate evidence missing" >> "$SCRATCH/check.log"
    RC=1
  fi
  if [[ -n "$release_digest" && "$RC" == 0 ]] && ! release_matches "$release_digest" "$report_expected"; then
    printf "%s\n" "wip-gate: the check changed its release snapshot" >> "$SCRATCH/check.log"
    RC=1
  fi
}

# Makes the clean copy at $SCRATCH/wt: fetches the launch's branch into the clone's store, then
# checks the commit out in this report's own repository, which borrows the store's objects.
make_copy() {
  local store fetched gate filters extra=() history=()
  store="$(em_gate_store "$REPO")" || exit 1
  filters="$(em_gate_filters "$REPO")" || die "the done-check did not run and nothing was recorded"
  if [[ -e "$store.release-tags.json" || -L "$store.release-tags.json" || -e "$store.release-state.json" || -L "$store.release-state.json" ]]; then
    release=1
    if jq -e 'has("report_gate")' "$store.release-tags.json" >/dev/null; then
      [[ $# == 2 && $1 == make && ( $2 == gate || $2 == fast ) ]] || die "the report gate requires make gate or make fast"
      report_tier=$2
      extra=("$TARGET")
    fi
  fi
  fetched="$(em_gate_fetch "$store" "$REPO" "$BRANCH" ${extra[@]+"${extra[@]}"})" ||
    die "the commit could not be fetched as the reason above says, so the done-check did not run and nothing was recorded"
  if [[ -n "$report_tier" ]]; then
    report_base="${fetched#*$'\n'}"
    fetched="${fetched%%$'\n'*}"
    [[ "$fetched" == "$COMMIT" && "$report_base" =~ ^[a-f0-9]{40}$ ]] || die "report head or target changed"
    history=("$TARGET" "$report_base")
  fi
  gate="$(em_gate_repo "$SCRATCH" "$store")" || exit 1
  em_gate_git "$gate" merge-base --is-ancestor "$COMMIT" "$fetched" ||
    die "$COMMIT is not $BRANCH as the gate fetched it, $fetched, nor an ancestor of it, so the branch moved during the report; report its tip again"
  em_gate_copy "$gate" "$COMMIT" "$SCRATCH/wt" "$filters" ||
    die "the done-check did not run and nothing was recorded; fix what the reason above names, then report again"
  if [[ -n "$release" ]]; then
    release_digest="$(/usr/bin/python3 -IB "$HERE/lib/report_tags.py" consume "$REPO" "$store" "$SCRATCH/wt.git" "$COMMIT" ${history[@]+"${history[@]}"})" &&
      [[ "$release_digest" =~ ^[0-9a-f]{64}$ ]] ||
      die "release snapshot unavailable, so the done-check did not run and nothing was recorded"
  fi
  if [[ -n "$report_tier" ]]; then
    report_expected="$(report_evidence prepare "$BRANCH")" || die "cannot establish the pinned gate requirements, so no check ran"
    [[ -n "$report_expected" ]] || die "empty gate requirements"
    if [[ "$report_tier" == fast ]]; then
      report_profiles=$(printf "%s" "$report_expected" | jq -sr 'if length == 1 and (.[0].profiles | type) == "boolean" then .[0].profiles else error("missing coverage plan") end') ||
        die "invalid coverage plan, so no check ran"
    fi
  fi
}

start_report() {
  unset EM_GATE_BASE
  export EM_GATE_TIP="$COMMIT"
  case "$report_tier" in
    gate) set -- /bin/bash -c "make gate && /bin/bash scripts/gate-passed.sh \"\$EM_GATE_TIP\"" ;;
    fast)
      if [[ "$report_profiles" == true ]]; then
        set -- /bin/bash -c '
          if [[ ! -f scripts/go.sh || -L scripts || -L scripts/go.sh ]]; then
            echo "report gate: missing or linked scripts/go.sh" >&2
            exit 1
          fi
          /bin/bash scripts/go.sh test --touched || exit 1
          exec make fast
        '
      fi
      ;;
  esac
  if [[ -n "$RUNNER" ]]; then export EM_REPORT_AGENT EM_REPORT_GENERATION; fi
  start_check "$@"
}

report_evidence() {
  /usr/bin/python3 -IB "$HERE/lib/report_gate.py" "$SCRATCH" "$COMMIT" "$TARGET" "$report_base" "$report_tier" "$@"
}

release_matches() {
  local bound_branch="" after
  if [[ -n "$2" ]]; then
    bound_branch="$(printf "%s" "$2" | jq -er '.branch | strings')" || return 1
  fi
  after="$(/usr/bin/python3 -IB "$HERE/lib/report_tags.py" inspect "$SCRATCH/wt.git" "$COMMIT" "$bound_branch")" || return 1
  [[ "$after" == "$1" ]]
}

report_direct_ref() {
  local row
  row=$(em__git "$REPO" for-each-ref --format="%(objectname) %(refname) %(symref)" "$1") || return 1
  [[ "$row" == "$2 $1 " ]]
}

report_refs_match() {
  report_direct_ref "refs/heads/$BRANCH" "$COMMIT" &&
    report_direct_ref "refs/heads/$TARGET" "$report_base" &&
    report_direct_ref "refs/remotes/origin/$TARGET" "$report_base"
}

append_report() {
  EM_LOCK_WAIT=600 em_ledger_lock "$LEDGER" || die "cannot lock $LEDGER to record the report; log: $LOG"
  trap 'em_ledger_unlock "$LEDGER" > /dev/null 2>&1 || true' EXIT
  report_current "$LEDGER" || die "launch changed or closed during the check; no report recorded. Log: $LOG"
  if [[ -n "$report_tier" && "$RC" == 0 ]] && ! report_refs_match; then
    die "the tip or target moved while the report was running, so it does not count; prepare and report again"
  fi
  em_ledger_append "$LEDGER" "$1" || die "cannot confirm the report write to $LEDGER; inspect the ledger before retrying. Log: $LOG"
  em_ledger_unlock "$LEDGER" || die "report recorded but the ledger lock could not be released; log: $LOG"
  trap - EXIT
}

# start_check ARGV...: replaces this subshell with the done-check ARGV at COMMIT in the scratch
# worktree, run by the check_runner if there is one, else by heavy-slot.sh, which marks the start.
# A runner gets ARGV as env EM_GATE_TIP=<commit> [EM_GATE_BASE=<commit>] ARGV, from the exported
# values, so the check knows it runs in a gate even on a machine the environment never reaches.
# Either starts with SIGINT and SIGQUIT at their default.
start_check() {
  local runner=() x slot_opts=() gate_env=(env "EM_GATE_TIP=$EM_GATE_TIP")
  if [[ -n "$RUNNER" ]]; then
    while IFS= read -r -d '' x; do runner+=("$x"); done < <(printf '%s' "$RUNNER" | jq -j '.[] | (., "\u0000")')
    unset EM_CHECK_WAIT_SECONDS
    [[ -z "$OPT_wait" ]] || export EM_CHECK_WAIT_SECONDS="$OPT_wait"
    export EM_CHECK_STARTED="$SCRATCH/started"
    [[ -z "${EM_GATE_BASE:-}" ]] || gate_env+=("EM_GATE_BASE=$EM_GATE_BASE")
    em_exec_default_signals "${runner[@]}" "$SCRATCH/wt" "$COMMIT" -- "${gate_env[@]}" "$@"
  fi
  unset EM_REPORT_AGENT EM_REPORT_GENERATION
  [[ -z "$OPT_wait" ]] || slot_opts=(--wait "$OPT_wait")
  [[ -z "${OPT_max:-}" ]] || slot_opts+=(--max "$OPT_max")
  # shellcheck disable=SC2016 # sh -c expands its own $0 and $@
  exec "$HEAVY" run ${slot_opts[@]+"${slot_opts[@]}"} -- sh -c ': > "$0" && exec "$@"' "$SCRATCH/started" "$@"
}
