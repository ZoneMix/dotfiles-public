#!/usr/bin/env bash
# wip-gate.sh: the gate a coordinator launches builders through and takes their reports from. A
# launch makes the branch and worktree and refuses past the caps, and a report counts only when
# this script reran the launch's done-check itself on a clean copy of the commit.
# Usage: wip-gate.sh launch --repo R --agent A --role ROLE --ticket T --branch B --brief F
#          --claims 'p1,p2' --done-check '<argv json>' [--base REF] [--pid PID] [--model M]
#          [--estimate-usd N]
#        wip-gate.sh report --repo R --agent A --commit C [--wait SECONDS]
#        wip-gate.sh status --repo R --agent A --status S --reason TEXT
#        wip-gate.sh landed --repo R --agent A
#        wip-gate.sh triage --repo R, which runs branch-triage.sh
# Caps, claims and reports count only launches from this clone's main worktree; agent names are
# unique across the ledger. A launch is open until a later status line says merged or abandoned.
# max_open counts open builder launches, and max_builders those still building: all but those
# whose latest report passed at their branch's current tip. Claims are plain repo-relative paths,
# split on commas and newlines and compared case-insensitively; one overlaps another when its
# parts begin the other's, and "." is the whole repo. The worktree goes beside the main one as
# <repo folder>-wt-<branch with / as ->, from --base or the target. A launch given --pid is named
# stale, with the command that abandons it, once that process is gone and its worktree is clean.
# report runs the done-check in a temporary detached worktree, through the check_runner its launch
# fixed from the config when there was one and through heavy-slot.sh otherwise, and keeps the log as
# <ledger folder>/logs/<agent>-<short commit>-<UTC time>-<pid>.log. It exits 0 on a pass, 1 on a
# fail, and the runner's or heavy-slot's code, keeping no log or line, when the check never ran,
# or 1 for a runner's 0 with no started file. The copy is made by lib/gate-repo.sh: it fetches the
# branch and the remote-tracking branches, every object checked, into the clone's store beside the
# ledger, and checks the commit out in the report's own repository, whose only references are those
# remote-tracking branches, and which reads no git config of the clone. A fetch that fails, a commit
# that moved, or a filter named by the commit's attributes on a path the owner's list in the clone's
# git folder does not allow, refuses, recording nothing.
# landed records merged when the tip is in the target
# and its newest report passed.
# GIT_DIR and its kin are cleared. An environment that points tools at another tree, such as
# VIRTUAL_ENV, PYTHONPATH or an editable install, is not cleaned.
# shellcheck disable=SC2016 # single-quoted strings are jq filters and sh -c programs
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$HERE/lib/eng-mode-lib.sh"
# shellcheck source=SCRIPTDIR/lib/wip-gate-launch.sh
. "$HERE/lib/wip-gate-launch.sh"
# shellcheck source=SCRIPTDIR/lib/check-runner.sh
. "$HERE/lib/check-runner.sh"
# shellcheck source=SCRIPTDIR/lib/wip-gate-runner.sh
. "$HERE/lib/wip-gate-runner.sh"
# shellcheck source=SCRIPTDIR/lib/gate-repo.sh
. "$HERE/lib/gate-repo.sh"
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_PREFIX
SELF="$HERE/wip-gate.sh"
HEAVY="$HERE/heavy-slot.sh"
ROLES="builder reviewer"
STATUSES="launched running reported stopped abandoned taken-over"
REPO="" LEDGER="" TARGET="" OPEN="" OPEN_ALL="" SCRATCH="" CHILD="" RUNNER="" RUNNER_AT=""
OPT_repo="" OPT_agent="" OPT_role="" OPT_ticket="" OPT_branch="" OPT_brief="" OPT_claims=""
OPT_done_check="" OPT_base="" OPT_pid="" OPT_model="" OPT_estimate_usd="" OPT_commit="" OPT_wait=""
OPT_status="" OPT_reason=""

RULES="$HERE/lib"

die() { em_die wip-gate "$*"; }

# parse <allowed options> <required options> ARGS...: sets OPT_<name, with - as _> per --name value.
parse() {
  local allowed=" $1 " list="--${1// / --}" need="$2" key v
  shift 2
  while [[ $# -gt 0 ]]; do
    key="${1#--}"
    [[ "$1" == --* && "$allowed" == *" $key "* ]] || die "unknown option '$1'; this subcommand takes $list"
    [[ $# -ge 2 ]] || die "$1 needs a value"
    printf -v "OPT_$(printf '%s' "$key" | tr - _)" '%s' "$2"
    shift 2
  done
  for key in $need; do
    v="OPT_$(printf '%s' "$key" | tr - _)"
    [[ -n "${!v:-}" ]] || die "--$key is required; see the usage in the header of $SELF"
  done
}

# Sets REPO to the main worktree of --repo, and LEDGER and TARGET from the clone's config.
load_repo() {
  em_config "$OPT_repo" .v > /dev/null || exit 1
  REPO="$(git -C "$OPT_repo" worktree list --porcelain | awk 'NR == 1 { sub(/^worktree /, ""); print }')"
  [[ -d "$REPO" ]] || die "can't find the main worktree of $OPT_repo; pass a clone that is not bare"
  LEDGER="$(em_ledger "$REPO")" || exit 1
  TARGET="$(em_config "$REPO" '.target // empty')" || exit 1
  [[ -n "$TARGET" ]] || die "$REPO's eng-mode config names no target; rewrite it with enroll.sh $REPO --ledger $LEDGER --force"
}

load_open() {
  OPEN_ALL="$(em_ledger_query "$LEDGER" 'include "wip-gate"; open_launches' -c -L "$RULES")" || die "can't read the ledger $LEDGER; fix the line jq names above"
  OPEN="$(printf '%s' "$OPEN_ALL" | jq -c --arg r "$REPO" 'map(select(.repo == $r))')" || die "can't read the ledger $LEDGER"
}

jq_open() { printf '%s' "$OPEN" | jq "$@"; }

check_launch_args() {
  [[ "$OPT_agent" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] ||
    die "--agent '$OPT_agent' may hold only letters, digits, dots, dashes and underscores, since it names the report log; pick another name"
  [[ " $ROLES " == *" $OPT_role "* ]] ||
    die "unknown role '$OPT_role'; use one of: $ROLES, since a mistyped role would skip the caps and the claims check"
  [[ -f "$OPT_brief" && -s "$OPT_brief" ]] ||
    die "the brief $OPT_brief is missing or empty; save the launch prompt to that file first, so the launch can be audited and resumed"
  printf '%s' "$OPT_done_check" | jq -e 'type == "array" and length > 0 and all(.[]; type == "string" and length > 0)
    and (.[0] | startswith("-") | not)' > /dev/null 2>&1 ||
    die "--done-check must be a JSON array of non-empty strings whose first word is a command, such as '[\"scripts/check.sh\"]', not '$OPT_done_check'"
  git -C "$REPO" check-ref-format --branch "$OPT_branch" > /dev/null 2>&1 ||
    die "--branch '$OPT_branch' is not a valid branch name; pick one git accepts, such as feat/<ticket>"
  BASE="$(git -C "$REPO" rev-parse --verify --quiet "${OPT_base:-$TARGET}^{commit}")" ||
    die "--base ${OPT_base:-$TARGET} is not a commit in $REPO; pass a branch or commit that exists, or leave it out to use the target $TARGET"
  [[ -z "$OPT_estimate_usd" || "$OPT_estimate_usd" =~ ^[0-9]+([.][0-9]+)?$ ]] ||
    die "--estimate-usd must be a number of dollars, such as 4.50, not '$OPT_estimate_usd'"
  STARTED=""
  [[ -n "$OPT_pid" ]] || return 0
  STARTED="$(em_pid_started "$OPT_pid")" ||
    die "--pid $OPT_pid runs, but ps can't print its start time, so the launch could never be told stale; fix ps here, or leave --pid out"
  [[ -n "$STARTED" ]] || die "--pid $OPT_pid is not a running process; pass the agent's live PID, or leave --pid out"
}

check_claims() {
  local bad
  bad="$(jq -L "$RULES" -nr --arg c "$OPT_claims" 'include "wip-gate"; $c | bad_claim')"
  [[ -z "$bad" ]] ||
    die "the claim '$bad' is not a plain repo-relative path; claims are paths inside the repo such as src/auth, with no leading /, no .. part and no *, ? or ["
  CLAIMS="$(jq -L "$RULES" -nc --arg c "$OPT_claims" 'include "wip-gate"; $c | claims')"
  [[ "$OPT_role" != builder || "$CLAIMS" != '[]' ]] ||
    die "a builder launch needs --claims naming the paths it owns, such as 'src/auth,tests/auth', so two builders never edit the same files"
}

stale_note() {
  local agent pid started wt now
  printf '%s' "$1" | jq -r '.[] | select(.pid != null) | [.agent, (.pid | tostring), .started, .worktree] | @tsv' |
    while IFS=$'\t' read -r agent pid started wt; do
      now="$(em_pid_started "$pid" 2> /dev/null)" || continue
      [[ "$now" != "$started" ]] || continue
      [[ ! -d "$wt" || -z "$(git -C "$wt" status --porcelain 2> /dev/null || echo unreadable)" ]] || continue
      printf '\n%s looks stale: process %s is gone and its worktree %s is clean or gone. If its work is over, run: %s status --repo %q --agent %s --status abandoned --reason '\''process %s is gone and its worktree is clean'\''' \
        "$agent" "$pid" "$wt" "$SELF" "$REPO" "$agent" "$pid"
    done
}

# cap_check <launches json> <config key> <what they are> <what frees a place>
cap_check() {
  local n cap names
  cap="$(em_config "$REPO" ".$2")" || exit 1
  n="$(printf '%s' "$1" | jq length)" || exit 1
  [[ "$n" =~ ^[0-9]+$ && "$cap" =~ ^[0-9]+$ ]] || die "can't compare $n launches with $2 '$cap'; fix the ledger or rewrite the config with enroll.sh --force"
  [[ "$n" -ge "$cap" ]] || return 0
  names="$(printf '%s' "$1" | jq -r 'map(.agent) | join(", ")')"
  die "$n $3 ($names), at $2 $cap; wait until $4, or ask the owner to raise $2, since only the owner changes a clone's options$(stale_note "$1")"
}

building() {
  local agent branch passed tip ids=" "
  while IFS=$'\t' read -r agent branch passed; do
    tip="$(git -C "$REPO" rev-parse --verify --quiet "refs/heads/$branch^{commit}" || true)"
    [[ -n "$passed" && "$passed" == "$tip" ]] || ids="$ids$agent "
  done < <(jq_open -r '.[] | select(.role == "builder")
    | [.agent, .branch, ((.reports | last) as $r | if $r.gate == "pass" then $r.commit else "" end)] | @tsv')
  jq_open -c --arg ids "$ids" '[.[] | select(.role == "builder") | select(.agent as $a | $ids | contains(" \($a) "))]'
}

check_caps() {
  local busy open
  [[ "$OPT_role" == builder ]] || return 0
  busy="$(building)" || die "can't tell which builders are building from $LEDGER; fix the error above, since no launch passes the cap unchecked"
  open="$(jq_open -c '[.[] | select(.role == "builder")]')" || die "can't count the open builder launches in $LEDGER; fix the error above"
  cap_check "$busy" max_builders "builders are still building, with no passing report at their branch tip" \
    "one passes wip-gate.sh report, or is merged or abandoned"
  cap_check "$open" max_open "builder launches are open" \
    "one is merged by merge-reviewed.sh or wip-gate.sh landed, or abandoned with wip-gate.sh status"
}

check_free() {
  local held hit
  held="$(printf '%s' "$OPEN_ALL" | jq -r --arg a "$OPT_agent" '[.[] | select(.agent == $a)] | last | .branch // empty')"
  [[ -z "$held" ]] ||
    die "$OPT_agent already has an open launch on $held; report on it, or close it with wip-gate.sh status --status abandoned, before launching it again"
  hit="$(jq_open -L "$RULES" -r --argjson mine "$CLAIMS" 'include "wip-gate"; overlap($mine)')"
  [[ -z "$hit" ]] || die "$hit"
  if git -C "$REPO" rev-parse --verify --quiet "refs/heads/$OPT_branch" > /dev/null; then
    [[ -z "$(jq_open -r --arg b "$OPT_branch" '.[] | select(.branch == $b) | .agent')" ]] ||
      die "the branch $OPT_branch already exists in $REPO; pick a new branch name, or report on the launch that owns it"
    die "the branch $OPT_branch already exists in $REPO and no open launch in the ledger owns it, so it is left over or was made by hand; pick another branch name, or delete it with git -C $REPO branch -D $OPT_branch after checking it holds no work"
  fi
  [[ ! -e "$WT" ]] || die "the worktree path $WT already exists; pick another branch name, or remove that folder if nothing in it is needed"
}

cmd_launch() {
  parse "repo agent role ticket branch brief claims done-check base pid model estimate-usd" \
    "repo agent role ticket branch brief done-check" "$@"
  load_repo
  check_launch_args
  launch_runner
  check_claims
  BRIEF="$(cd "$(dirname "$OPT_brief")" && pwd -P)/$(basename "$OPT_brief")"
  em_durable "$BRIEF" "the brief $OPT_brief" "a durable records folder, such as <project>/coord/briefs/" || exit 1
  WT="$(dirname "$REPO")/$(basename "$REPO")-wt-$(printf '%s' "$OPT_branch" | tr / -)"
  em_ledger_lock "$LEDGER" || exit 1
  trap 'em_ledger_unlock "$LEDGER" > /dev/null 2>&1 || true' EXIT
  load_open
  check_free
  check_caps
  make_launch
  em_ledger_unlock "$LEDGER"
  trap - EXIT
  printf 'Launched %s on branch %s in %s. Brief it to work only in that worktree.\n' "$OPT_agent" "$OPT_branch" "$WT"
  say_launch_runner
  trap - TERM INT HUP
}

scratch_cleanup() {
  [[ -n "$SCRATCH" ]] || return 0
  rm -rf "$SCRATCH"
  SCRATCH=""
}

# end_group <pgid>: TERM to a check runner's process group, then KILL to what is left after 5 s.
end_group() {
  local i
  kill -TERM -- "-$1" 2> /dev/null || return 0
  for i in $(seq 1 50); do
    kill -0 -- "-$1" 2> /dev/null || return 0
    sleep 0.1
  done
  kill -KILL -- "-$1" 2> /dev/null || true
}

# Ends the check's process group, all of it for a runner and through heavy-slot's own stop otherwise.
on_signal() {
  if [[ -n "$CHILD" ]]; then
    if [[ -n "$RUNNER" ]]; then end_group "$CHILD"; else kill -TERM -- "-$CHILD" 2> /dev/null || true; fi
    wait "$CHILD" 2> /dev/null || true
  fi
  exit "$1"
}

# Runs the launch's done-check at COMMIT through start_check into the scratch log, with EM_GATE_TIP
# set to COMMIT and EM_GATE_BASE unset whatever the caller exported, and sets RC. Job
# control puts the check in a process group of its own, which on_signal ends as a whole, and which
# a runner's exit ends too, so nothing it started outlives the report.
run_check() {
  local argv=() x
  while IFS= read -r -d '' x; do argv+=("$x"); done < <(printf '%s' "$LAUNCH" | jq -j '.done_check[] | (., "\u0000")')
  SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/wip-gate.XXXXXX")"
  trap scratch_cleanup EXIT
  trap 'on_signal 143' TERM
  trap 'on_signal 130' INT
  trap 'on_signal 129' HUP
  make_copy
  recheck_runner
  RC=0
  set -m
  (cd "$SCRATCH/wt" && unset EM_GATE_BASE && export EM_GATE_TIP="$COMMIT" && start_check "${argv[@]}") \
    < /dev/null > "$SCRATCH/check.log" 2>&1 &
  CHILD=$!
  set +m
  wait "$CHILD" || RC=$?
  [[ -z "$RUNNER" ]] || end_group "$CHILD"
  CHILD=""
}

# Makes the clean copy at $SCRATCH/wt: fetches the launch's branch into the clone's store, then
# checks the commit out in this report's own repository, which borrows the store's objects.
make_copy() {
  local store fetched gate filters
  store="$(em_gate_store "$REPO")" || exit 1
  filters="$(em_gate_filters "$REPO")" || die "the done-check did not run and nothing was recorded"
  fetched="$(em_gate_fetch "$store" "$REPO" "$BRANCH")" ||
    die "the commit could not be fetched as the reason above says, so the done-check did not run and nothing was recorded"
  gate="$(em_gate_repo "$SCRATCH" "$store")" || exit 1
  em_gate_git "$gate" merge-base --is-ancestor "$COMMIT" "$fetched" ||
    die "$COMMIT is not $BRANCH as the gate fetched it, $fetched, nor an ancestor of it, so the branch moved during the report; report its tip again"
  em_gate_copy "$gate" "$COMMIT" "$SCRATCH/wt" "$filters" ||
    die "the done-check did not run and nothing was recorded; fix what the reason above names, then report again"
}

# True when RC is the done-check's own result: a pass, or an exit once the check began, except a
# runner's 75, which says it could not run the check now. A runner's result counts only once begun.
check_ran() {
  [[ -z "$RUNNER" || "$RC" -ne 75 ]] || return 1
  [[ -z "$RUNNER" || -e "$SCRATCH/started" ]] || return 1
  [[ "$RC" -eq 0 || -e "$SCRATCH/started" ]]
}

not_run() {
  local why code="$RC"
  cat "$SCRATCH/check.log" >&2
  case "${RUNNER:+runner}$RC" in
    runner0) code=1 why="the check_runner $RUNNER_AT exited 0 without marking the check as started, so nothing shows the check ran; make the runner create the EM_CHECK_STARTED file once the check begins, and report again" ;;
    runner75) why="the check_runner $RUNNER_AT could not run it now, such as with no host free or a lapsed sign-in; do what its output above asks, then report again later, or pass a longer --wait" ;;
    runner*) why="the check_runner $RUNNER_AT itself failed with exit $RC before the check started, as its output above says; fix the runner and report again" ;;
    75) why="no heavy slot came free in time; report again later, or pass a longer --wait" ;;
    64) why="heavy-slot refused a bad slot setting, such as EM_SLOTS or --wait; fix it and report again" ;;
    *) why="heavy-slot itself failed with exit $RC, as its output above says; fix that and report again" ;;
  esac
  printf 'wip-gate: the done-check was not run, so no log or line was kept: %s\n' "$why" >&2
  exit "$code"
}

keep_log() {
  local dir
  dir="$(dirname "$LEDGER")/logs"
  mkdir -p "$dir" || die "can't create $dir for the check log"
  LOG="$dir/$OPT_agent-$(git -C "$REPO" rev-parse --short "$COMMIT")-$(date -u +%Y%m%dT%H%M%SZ)-$$.log"
  [[ ! -e "$LOG" ]] || die "the log $LOG already exists, and an earlier log is never replaced; report again"
  mv "$SCRATCH/check.log" "$LOG" || die "can't move the check log to $LOG"
}

find_launch() {
  load_open
  LAUNCH="$(jq_open -c --arg a "$OPT_agent" '[.[] | select(.agent == $a)] | last // empty')"
  [[ -n "$LAUNCH" ]] ||
    die "$OPT_agent has no open launch from $REPO in $LEDGER; check the agent name and --repo, or launch it with wip-gate.sh launch"
  BRANCH="$(printf '%s' "$LAUNCH" | jq -r .branch)"
}

check_commit() {
  local tip
  COMMIT="$(git -C "$REPO" rev-parse --verify --quiet "$OPT_commit^{commit}")" ||
    die "$OPT_commit is not a commit in $REPO; pass the commit the builder reported"
  tip="$(git -C "$REPO" rev-parse --verify --quiet "refs/heads/$BRANCH^{commit}")" ||
    die "the launch branch $BRANCH no longer exists in $REPO; close the launch with wip-gate.sh status"
  [[ "$COMMIT" == "$tip" ]] ||
    die "$OPT_commit is not the tip of $BRANCH, which is $tip; commit the work to $BRANCH and report its tip"
  check_ahead "$COMMIT"
  if git -C "$REPO" merge-base --is-ancestor "$COMMIT" "refs/heads/$TARGET" &&
    ! printf '%s' "$LAUNCH" | jq -L "$RULES" -e --arg c "$COMMIT" 'include "wip-gate"; passed_at($c)' > /dev/null; then
    die "$COMMIT is already in $TARGET and has no passing report, so the branch holds no work of its own and there is nothing left to prove; commit the work, or abandon the launch"
  fi
}

check_ahead() {
  local base n
  base="$(printf '%s' "$LAUNCH" | jq -r '.base // empty')"
  [[ -n "$base" ]] || die "the launch of $OPT_agent predates base recording, so whether it committed anything is unknown; abandon it with wip-gate.sh status --status abandoned and launch it again"
  n="$(git -C "$REPO" rev-list --count "$base..$1")" || die "can't count the commits from the base $base to $1 in $REPO"
  [[ "$n" -gt 0 ]] ||
    die "$1 is not ahead of the launch's base $base, so nothing was committed and there is nothing to prove; commit the work in $(printf '%s' "$LAUNCH" | jq -r .worktree), or abandon the launch"
}

report_line() {
  local sha
  sha="$(if command -v shasum > /dev/null 2>&1; then shasum -a 256 "$LOG"; else sha256sum "$LOG"; fi | awk '{ print $1 }')"
  jq -L "$RULES" -nc --arg agent "$OPT_agent" --argjson launch "$LAUNCH" --arg commit "$COMMIT" --arg gate "$1" \
    --argjson exit "$RC" --arg runner "${RUNNER_AT:-heavy-slot}" --arg check_log "$LOG" --arg log_sha256 "$sha" --argjson added_lines "$2" 'include "wip-gate"; report_line'
}

cmd_report() {
  local added cap line gate=pass
  parse "repo agent commit wait" "repo agent commit" "$@"
  load_repo
  find_launch
  load_runner
  check_commit
  run_check
  check_ran || not_run
  keep_log
  scratch_cleanup
  [[ "$RC" -eq 0 ]] || gate=fail
  added="$(em_added_lines "$REPO" "$COMMIT")" || exit 1
  line="$(report_line "$gate" "$added")"
  EM_LOCK_WAIT=600 em_ledger_append "$LEDGER" "$line" ||
    die "the report could not be appended to $LEDGER, so it does not count yet; append this line to the ledger as it is: $line"
  cap="$(em_config "$REPO" .size_cap)" || exit 1
  [[ "$added" -le "$cap" ]] ||
    printf 'wip-gate: warning: %s adds %s lines, over size_cap %s, so the merge gate will refuse it unless a size ruling holds; split it\n' "$BRANCH" "$added" "$cap" >&2
  if [[ "$gate" == pass ]]; then
    printf 'PASS: %s at %s passed its done-check on a clean copy. Log: %s\n' "$OPT_agent" "$COMMIT" "$LOG"
    return 0
  fi
  printf 'FAIL: %s at %s: the done-check exited %s. Log: %s\nIts last lines:\n' "$OPT_agent" "$COMMIT" "$RC" "$LOG" >&2
  tail -n 20 "$LOG" >&2
  exit 1
}

append_status() {
  em_ledger_append "$LEDGER" "$(jq -nc --arg a "$OPT_agent" --arg s "$1" --arg r "$2" \
    '{event: "status", agent: $a, status: $s, reason: $r}')" || exit 1
  printf 'Recorded %s as %s.\n' "$OPT_agent" "$1"
}

cmd_status() {
  parse "repo agent status reason" "repo agent status reason" "$@"
  load_repo
  [[ "$OPT_status" != merged ]] ||
    die "merged is written when the branch lands, by the merge gate merge-reviewed.sh, or by wip-gate.sh landed for a project that lands with its own script"
  [[ " $STATUSES " == *" $OPT_status "* ]] || die "unknown status '$OPT_status'; use one of: $STATUSES"
  em_ledger_query "$LEDGER" 'any(.[]; .event == "launch" and .agent == $a)' -e --arg a "$OPT_agent" > /dev/null ||
    die "$OPT_agent has no launch in $LEDGER; check the name, since only a launched agent takes a status"
  append_status "$OPT_status" "$OPT_reason"
}

cmd_landed() {
  local tip missing=""
  parse "repo agent" "repo agent" "$@"
  load_repo
  find_launch
  tip="$(git -C "$REPO" rev-parse --verify --quiet "refs/heads/$BRANCH^{commit}")" ||
    die "the launch branch $BRANCH no longer exists in $REPO, so nothing shows it landed; close the launch with wip-gate.sh status --status abandoned"
  check_ahead "$tip"
  git -C "$REPO" merge-base --is-ancestor "$tip" "refs/heads/$TARGET" ||
    missing="the tip $tip of $BRANCH is not in $TARGET yet, so land it first"
  printf '%s' "$LAUNCH" | jq -L "$RULES" -e --arg c "$tip" 'include "wip-gate"; newest_passed_at($c)' > /dev/null ||
    missing="${missing:+$missing; and }there is no passing report as the newest for $tip, so run wip-gate.sh report on it first"
  [[ -z "$missing" ]] || die "$OPT_agent is not recorded as landed: $missing"
  append_status merged "landed: $tip is in $TARGET with a passing report"
}

main() {
  local verb="${1:-}"
  if [[ $# -gt 0 ]]; then shift; fi
  case "$verb" in
    launch) cmd_launch "$@" ;;
    report) cmd_report "$@" ;;
    status) cmd_status "$@" ;;
    landed) cmd_landed "$@" ;;
    triage) exec "$HERE/branch-triage.sh" "$@" ;;
    *) die "unknown subcommand '$verb'; usage: wip-gate.sh launch|report|status|landed|triage --repo R ..., as the header of $SELF lists" ;;
  esac
}

main "$@"
