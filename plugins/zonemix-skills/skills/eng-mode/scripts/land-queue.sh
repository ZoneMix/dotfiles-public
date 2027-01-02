#!/usr/bin/env bash
# land-queue.sh: the 1 serialized writer to an enrolled clone's target branch. It tests reviewed
# branches together in batches of at most 3, lands what passed through merge-reviewed.sh, and
# bounces the branch at fault when a batch fails.
# Usage: land-queue.sh <repo> [--wait SECONDS] <branch> <review-file> [<branch> <review-file>...] -- <check command...>
# The clone needs its target checked out with no uncommitted change. The run holds the lock
# land-queue.lock in the clone's common git folder until it ends, and a second run waits
# EM_LOCK_WAIT seconds (30) for it, then refuses.
# 1. Every branch first passes merge-reviewed.sh --check-only, which reads its review, round, report
#    and size, or is bounced with that refusal.
# 2. A batch is the next branches in the order given, up to 3. A branch that changes, or whose merge
#    would change, a path matched by the config's core_paths, git pathspecs read from the repo's root
#    that enroll.sh --core-paths sets, is a batch of its own. A branch that conflicts with an earlier
#    one of its batch, or rests on the same ruling as one, waits for the next batch, and one that
#    conflicts with the target is bounced.
# 3. The batch is merged in the gate's own repository, and the check runs in a clean copy of that
#    exact combined tree, through heavy-slot.sh, or the clone's check runner where it names one,
#    with EM_GATE_TIP the combined commit and EM_GATE_BASE the target before it.
# 4. Check each intermediate tree before the first merge. Each merge-reviewed.sh call moves the target
#    only from the commit this queue left it at, and each landing must be the tree the gate built for
#    it, so the last one is the tree that passed. A branch whose tip an earlier landing already
#    holds counts as landed, and is recorded as wip-gate.sh landed records one.
# 5. On a fail the check runs on the target alone, unless this run already saw that tree pass. A
#    target that fails stops the run, since no branch is at fault. Otherwise the run halves the batch
#    until it finds the first branch whose addition fails, lands the branches before it, whose
#    combined tree passed, bounces that one with its log, and queues the rest again.
# It fails closed: a check that never began or was killed by a signal, a target that moved, a branch
# whose tip changed, and a tree that differs after a landing each stop the run, and the batch in hand
# lands nothing. Only when merge-reviewed.sh refuses the second or third branch of a batch, as when
# someone else commits to the target between 2 landings, does part of it stay landed, and the message
# then says so. An undo it prints is a reset only while the target's tip is the queue's own landing,
# and else a revert, so it never drops another's commit.
# A land branch, whose review file has a "Lands:" line, must hold the target's tip, so land branches
# go first, each alone, and merge-reviewed.sh runs the check on the target and on its tip itself, by
# the same rules: only a check that began and failed on the tip bounces it. A TERM during that check
# takes effect once merge-reviewed.sh returns. Where the clone names a check runner such a branch is
# bounced, since merge-reviewed.sh runs checks on this machine.
# Every check is a real run, and none is ever taken from a cache. Each writes a queue-check line to
# the ledger, with the tree, the branches, the result and its log in logs/ beside the ledger, and
# each bounce a bounce line.
# Exit: 0 when every branch landed, 2 when at least 1 was bounced and the run finished, 1 when it was
# refused or stopped. The last lines say what landed, read from the target, was bounced and was left.
# shellcheck disable=SC2016 # jq and sh -c expand their own words
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_PREFIX
unset GIT_LITERAL_PATHSPECS GIT_GLOB_PATHSPECS GIT_NOGLOB_PATHSPECS GIT_ICASE_PATHSPECS
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$HERE/lib/eng-mode-lib.sh"
# shellcheck source=SCRIPTDIR/lib/gate-repo.sh
. "$HERE/lib/gate-repo.sh"
# shellcheck source=SCRIPTDIR/lib/check-runner.sh
. "$HERE/lib/check-runner.sh"
# shellcheck source=SCRIPTDIR/lib/gate-check.sh
. "$HERE/lib/gate-check.sh"
# shellcheck source=SCRIPTDIR/lib/review-file.sh
. "$HERE/lib/review-file.sh"
# shellcheck source=SCRIPTDIR/lib/land-queue-batch.sh
. "$HERE/lib/land-queue-batch.sh"

HEAVY="$HERE/heavy-slot.sh" MERGE="$HERE/merge-reviewed.sh"
REPO="" TARGET="" LEDGER="" STORE="" GATE="" LOCK="" SCRATCH="" FILTERS="" BASE="" LAST_LOG="" GREEN=" "
RUNNER="" OPT_wait="" CHECKS=0
BRANCHES=() REVIEWS=() TIPS=() STATE=() WAIVED=() QUEUE=() BATCH=() COMBINED=() CHECK=()

die() {
  printf 'land-queue: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  check_stop
  [[ -z "$SCRATCH" ]] || rm -rf "$SCRATCH"
  [[ -z "$LOCK" ]] || em_unlock "$LOCK" || true
}

# True when the target holds branch <index>'s tip now.
in_target() { [[ -n "${TIPS[$1]}" ]] && git -C "$REPO" merge-base --is-ancestor "${TIPS[$1]}" "refs/heads/$TARGET" 2> /dev/null; }

summary() {
  local i
  for i in "${!BRANCHES[@]}"; do
    if [[ -z "${STATE[i]}" ]] && in_target "$i"; then STATE[i]="landed ${TIPS[i]}, but this run stopped before it was recorded"; fi
    printf '%s: %s\n' "${BRANCHES[i]}" "${STATE[i]:-left, not landed}"
  done
}

# stop <why>: ends the run with nothing more landed.
stop() {
  printf 'land-queue: stopped: %s\n' "$*" >&2
  summary
  exit 1
}

parse() {
  local i
  REPO="${1:-}"
  [[ -n "$REPO" && "$REPO" != -* ]] ||
    die "usage: land-queue.sh <repo> [--wait SECONDS] <branch> <review-file>... -- <check command...>"
  shift
  if [[ "${1:-}" == --wait ]]; then
    [[ "${2:-}" =~ ^[0-9]+$ ]] || die "--wait must be whole seconds, not '${2:-}'"
    OPT_wait="$2"
    shift 2
  fi
  while [[ $# -gt 0 && "$1" != -- ]]; do
    [[ $# -ge 2 && "$2" != -- ]] || die "$1 has no review file after it; pass each branch with the file of its passing review"
    for i in ${BRANCHES[@]+"${BRANCHES[@]}"}; do [[ "$i" != "$1" ]] || die "$1 is given twice; a branch lands once"; done
    BRANCHES+=("$1") REVIEWS+=("$2") STATE+=("") TIPS+=("") WAIVED+=("")
    shift 2
  done
  [[ "${#BRANCHES[@]}" -gt 0 ]] || die "no branch was given; pass <branch> <review-file> for each one"
  [[ $# -ge 2 ]] || die "no check command was given after --, and the queue lands only what a check passed"
  shift
  CHECK=("$@")
}

load_clone() {
  local cfg
  cfg="$(em_config_path "$REPO")" || exit 1
  TARGET="$(em_config "$REPO" .target)" || exit 1
  LEDGER="$(em_ledger "$REPO")" || exit 1
  STORE="$(em_gate_store "$REPO")" || exit 1
  FILTERS="$(em_gate_filters "$REPO")" || exit 1
  em_no_config_runner "$REPO" || exit 1
  RUNNER="$(em_runner_of "$REPO")" || exit 1
  [[ -z "$RUNNER" ]] || em_runner_valid "$REPO" "$RUNNER" "the check runner of $REPO in $(em_runner_file "$REPO")" || exit 1
  [[ "$(git -C "$REPO" branch --show-current)" == "$TARGET" ]] ||
    die "$REPO does not have its target $TARGET checked out, and work lands only there; run git -C $REPO switch $TARGET, then retry"
  em_lock "$(dirname "$cfg")/land-queue" || die "another landing queue holds this clone, as the reason above says, and only 1 may write to $TARGET"
  LOCK="$(dirname "$cfg")/land-queue"
  [[ -z "$(git -C "$REPO" status --porcelain --untracked-files=no)" ]] ||
    die "$REPO has uncommitted changes, so no landing could finish; commit or move them first"
  mkdir -p "$(dirname "$LEDGER")/logs" || die "can't create the logs folder beside $LEDGER"
  SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/land-queue.XXXXXX")" || die "can't make a scratch folder"
}

record() {
  em_ledger_append "$LEDGER" "$1" || stop "the ledger $LEDGER could not take a line, for the reason above; once that is fixed, append it as it is: $1"
}

# bounce <index> <reason> [log]: takes a branch out of the run and records why.
bounce() {
  STATE[$1]="bounced at ${TIPS[$1]:-no tip}: $2${3:+; log: $3}"
  printf 'Bounced %s: %s%s\n' "${BRANCHES[$1]}" "$2" "${3:+; log: $3}"
  record "$(jq -nc --arg b "${BRANCHES[$1]}" --arg t "${TIPS[$1]}" --arg r "$2" --arg l "${3:-}" \
    '{event: "bounce", agent: "coordinator", branch: $b, tip: $t, reason: $r} + (if $l == "" then {} else {check_log: $l} end)')"
}

lands() { [[ -f "${REVIEWS[$1]}" && -n "$(lands_of "${REVIEWS[$1]}")" ]]; }

# admit_one <index>: bounces the branch when merge-reviewed.sh refuses its records, and else keeps the
# decisions that waive a check of it in WAIVED.
admit_one() {
  local out
  if ! out="$("$MERGE" --check-only "$REPO" "${BRANCHES[$1]}" "${REVIEWS[$1]}" 2>&1)"; then
    bounce "$1" "${out##*merge-reviewed: }"
    return 1
  fi
  WAIVED[$1]="$(printf '%s\n' "$out" | sed -n 's/^The .* check is waived by decision \([^ ]*\) in .*/\1/p' | tr '\n' ' ')"
}

# Reads each branch's tip and its records, and queues the ones that may land, land branches first.
admit() {
  local i first=() rest=()
  em_config "$REPO" '.core_paths | if type == "array" and all(.[]; type == "string") then empty else error("not strings") end' > /dev/null 2>&1 ||
    die "core_paths in $(em_config_path "$REPO") is not an array of strings, so which branches land alone is unknown; set it with enroll.sh --force --core-paths"
  for i in "${!BRANCHES[@]}"; do
    TIPS[i]="$(git -C "$REPO" rev-parse --verify --quiet "refs/heads/${BRANCHES[i]}^{commit}" || true)"
    admit_one "$i" || continue
    if lands "$i"; then first+=("$i"); else rest+=("$i"); fi
  done
  QUEUE=(${first[@]+"${first[@]}"} ${rest[@]+"${rest[@]}"})
}

# answer <what> <commit> <tree>: records the check whose end CHECK_STATE and CHECK_RC hold and whose log
# is LAST_LOG, and is true on a pass. A check that gave no answer stops the run.
answer() {
  record "$(jq -nc --arg base "$BASE" --arg c "$2" --arg tree "$3" --arg b "$1" --arg s "$CHECK_STATE" \
    --argjson rc "$CHECK_RC" --arg l "$LAST_LOG" '{event: "queue-check", agent: "coordinator", base: $base, commit: $c, tree: $tree,
      branches: ($b | split(", ")), gate: $s, exit: $rc, check_log: $l}')"
  case "$CHECK_STATE" in
    pass) GREEN="$GREEN$3 " && return 0 ;;
    fail) return 1 ;;
    killed) stop "the check on $1 was killed by signal $((CHECK_RC - 128)), so it says nothing of the code; read $LAST_LOG, then run the queue again" ;;
    *) stop "the check on $1 never ran, with exit $CHECK_RC, so it proves nothing; read $LAST_LOG, then run the queue again" ;;
  esac
}

red_target() { stop "the check fails on $TARGET alone, so no branch is at fault; fix $TARGET first. Log: $LAST_LOG"; }

# test_step <n>: runs the check on the target with the first <n> branches of the batch, keeps the log
# in LAST_LOG, and answers.
test_step() {
  local commit="${COMBINED[$1]}" dir what
  what="$(names "$1")" CHECKS=$((CHECKS + 1))
  dir="$SCRATCH/check-$CHECKS"
  mkdir "$dir"
  em_gate_copy "$GATE" "$commit" "$dir/wt" "$FILTERS" || stop "the gate can't copy $what, as the reason above says"
  [[ -z "$RUNNER" ]] || em_runner_outside "$REPO" "$RUNNER" "$dir/wt" || stop "the check runner has a word in the copy it would check"
  printf 'Checking %s: %s\n' "$what" "${CHECK[*]}"
  check_in "$dir" "$commit" "$BASE" "${CHECK[@]}"
  LAST_LOG="$(dirname "$LEDGER")/logs/land-queue-$(date -u +%Y%m%dT%H%M%SZ)-$$-$CHECKS.log"
  mv "$dir/check.log" "$LAST_LOG" || stop "can't keep the check's log as $LAST_LOG"
  rm -rf "$dir/wt" "$dir/wt.git"
  answer "$what" "$commit" "$(tree_of "$commit")"
}

# contained <index> <commit>: counts a branch whose reviewed tip <commit>, a landing, already holds.
contained() {
  local agent
  agent="$(em_ledger_query "$LEDGER" '[.[] | select(.event == "launch" and .branch == $b)] | last | .agent // "coordinator"' \
    -r --arg b "${BRANCHES[$1]}")" || stop "can't read the ledger $LEDGER, as jq's error above says"
  STATE[$1]="landed ${TIPS[$1]} inside $2"
  printf 'Landed %s inside %s\n' "${BRANCHES[$1]}" "$2"
  record "$(jq -nc --arg a "$agent" --arg r "landed: ${TIPS[$1]} is in $TARGET through $2, which land-queue.sh landed" \
    '{event: "status", agent: $a, status: "merged", reason: $r}')"
}

# made_in <text>: the commit merge-reviewed.sh says it moved the target to, or nothing.
made_in() { printf '%s\n' "$1" | sed -n 's/^Merged .* as \([0-9a-f]*\)\. Logged to .*/\1/p'; }

# verify_landing <index> <commit> <from> <tree>: stops unless <commit>, the landing of branch <index>,
# is in the target, was made on <from> and holds <tree>. The reset it names goes to the commit the
# landing was made on, so a commit another writer put under it stays.
verify_landing() {
  local at="$2" now undo where
  where="$(printf %q "$REPO")"
  now="$(git -C "$REPO" rev-parse "refs/heads/$TARGET")"
  if ! git -C "$REPO" merge-base --is-ancestor "$at" "$now"; then
    STATE[$1]="merged as $at, which $TARGET no longer holds"
    stop "$TARGET is at $now, which does not hold $at, the landing of ${BRANCHES[$1]}, so something rewrote it; git -C $where reflog show $TARGET says what"
  fi
  [[ "$(git -C "$REPO" rev-parse "$at^1")" != "$3" || "$(git -C "$REPO" rev-parse "$at^{tree}")" != "$4" ]] || return 0
  undo="git -C $where revert -m 1 $at"
  [[ "$now" != "$at" ]] || undo="git -C $where reset --keep $(git -C "$REPO" rev-parse "$at^1")"
  stop "$at, the landing of ${BRANCHES[$1]}, is not the tree the gate tested; undo it with $undo, and find what else writes to $TARGET"
}

# unfinished <index> <output> [note]: stops on a landing merge-reviewed.sh did not finish, saying
# whether the target holds the branch all the same.
unfinished() {
  local why="${2##*merge-reviewed: }${3:-}"
  ! in_target "$1" || stop "merge-reviewed.sh landed ${BRANCHES[$1]} but could not finish: $why"
  stop "merge-reviewed.sh refused ${BRANCHES[$1]}: $why"
}

# land_first <n>: lands the first <n> branches of the batch, whose combined tree passed.
land_first() {
  local i j prev="$BASE" made held kept out rc
  for ((j = 1; j < $1; j++)); do
    [[ "$GREEN" == *" $(tree_of "${COMBINED[j]}") "* ]] && continue
    test_step "$j" || stop "$(names "$j") failed as an intermediate tree; no part of this batch landed. Log: $LAST_LOG"
  done
  [[ "$(git -C "$REPO" rev-parse "refs/heads/$TARGET")" == "$BASE" ]] ||
    stop "$TARGET moved during the check, so the tree that passed is not the one that would land"
  for ((j = 0; j < $1; j++)); do
    i="${BATCH[j]}"
    [[ "$(git -C "$REPO" rev-parse --verify --quiet "refs/heads/${BRANCHES[i]}" || true)" == "${TIPS[i]}" ]] ||
      stop "${BRANCHES[i]} moved during the check, so the tree that passed is not the one that would land"
  done
  for ((j = 0; j < $1; j++)); do
    i="${BATCH[j]}" rc=0
    if git -C "$REPO" merge-base --is-ancestor "${TIPS[i]}" "$prev"; then
      contained "$i" "$prev"
      continue
    fi
    out="$("$MERGE" --expect-target "$prev" "$REPO" "${BRANCHES[i]}" "${REVIEWS[i]}" 2>&1)" || rc=$?
    made="$(made_in "$out")"
    kept="" held="$j"
    ! in_target "$i" || held=$((j + 1))
    [[ "$held" -eq 0 || "$held" -eq "$1" ]] ||
      kept=", and $TARGET now holds $(names "$held") without the rest of the batch it was tested in, so run the check on $TARGET before anything else"
    [[ -n "$made" ]] || unfinished "$i" "$out" "$kept"
    STATE[i]="landed ${TIPS[i]} as $made"
    verify_landing "$i" "$made" "$prev" "$(tree_of "${COMBINED[j + 1]}")"
    [[ "$rc" -eq 0 ]] || unfinished "$i" "$out" "$kept"
    prev="$made"
    printf 'Landed %s as %s\n' "${BRANCHES[i]}" "$made"
  done
}

# Finds the first branch of a failed batch whose addition fails, lands those before it and bounces it.
bisect() {
  local lo=0 hi="${#BATCH[@]}" mid log="$LAST_LOG"
  if [[ "$GREEN" != *" $(tree_of "$BASE") "* ]]; then
    test_step 0 || red_target
  fi
  while [[ $((hi - lo)) -gt 1 ]]; do
    mid=$(((lo + hi) / 2))
    if test_step "$mid"; then lo="$mid"; else hi="$mid" log="$LAST_LOG"; fi
  done
  bounce "${BATCH[hi - 1]}" "the check fails once it is added to $(names "$lo")" "$log"
  [[ "$lo" -eq 0 ]] || land_first "$lo"
}

# attempts <file>: for each time the check was tried, "<1 when it began> <exit status>", from the lines
# TRY and BEGIN below write there. A try that wrote no status was killed.
attempts() {
  awk '$1 == "try" { n++; began[n] = 0; rc[n] = 137; next } $1 == "began" { began[n] = 1; next } { rc[n] = $1 }
    END { for (i = 1; i <= n; i++) print began[i], rc[i] }' "$1"
}
TRY='echo try >> "$0"; "$@"; rc=$?; echo "$rc" >> "$0"; exit "$rc"' BEGIN='echo began >> "$0" && exec "$@"'

# land_direct <index>: lands a land branch. merge-reviewed.sh runs the check on the target, then on the
# branch's tip, and the marks the command leaves say how each run ended.
land_direct() {
  local i="$1" marks="$SCRATCH/marks-$1" out rc=0 made began code tried=0
  if [[ -n "$RUNNER" ]]; then
    bounce "$i" "it is a land branch, whose check merge-reviewed.sh runs on this machine, and this clone checks through its check runner; land it with merge-reviewed.sh once the owner agrees"
    return 0
  fi
  BASE="$(git -C "$REPO" rev-parse "refs/heads/$TARGET")"
  LAST_LOG="$(dirname "$LEDGER")/logs/land-queue-$(date -u +%Y%m%dT%H%M%SZ)-$$-land-$i.log"
  : > "$marks"
  "$MERGE" --expect-target "$BASE" "$REPO" "${BRANCHES[i]}" "${REVIEWS[i]}" -- sh -c "$TRY" "$marks" \
    "$HEAVY" run ${OPT_wait:+--wait "$OPT_wait"} -- sh -c "$BEGIN" "$marks" "${CHECK[@]}" > "$LAST_LOG" 2>&1 || rc=$?
  out="$(cat "$LAST_LOG")"
  made="$(made_in "$out")"
  [[ -z "$made" ]] || STATE[i]="landed ${TIPS[i]} as $made"
  while read -r began code; do
    tried=$((tried + 1))
    check_state "$began" "$code"
    if [[ "$tried" -eq 1 ]]; then
      answer "$TARGET alone" "$BASE" "$(git -C "$REPO" rev-parse "$BASE^{tree}")" || red_target
    elif ! answer "${BRANCHES[i]}" "${TIPS[i]}" "$(git -C "$REPO" rev-parse "${TIPS[i]}^{tree}")"; then
      bounce "$i" "${out##*merge-reviewed: }" "$LAST_LOG"
      return 0
    fi
  done < <(attempts "$marks")
  if [[ -z "$made" ]]; then
    [[ "$tried" -eq 0 && "$(git -C "$REPO" rev-parse "refs/heads/$TARGET")" == "$BASE" ]] ||
      unfinished "$i" "$out"
    bounce "$i" "${out##*merge-reviewed: }" "$LAST_LOG"
    return 0
  fi
  [[ "$made" == "${TIPS[i]}" ]] || stop "merge-reviewed.sh moved $TARGET to $made for ${BRANCHES[i]}, not to its reviewed tip ${TIPS[i]}"
  [[ "$rc" -eq 0 ]] || unfinished "$i" "$out"
  printf 'Landed %s as %s\n' "${BRANCHES[i]}" "$made"
}

# Keeps the branches with no result yet, and reads the records of each one that rests on a ruling
# again, since a landing may have spent its decision. One the target now holds counts as landed.
requeue() {
  local i left=()
  for i in "${QUEUE[@]}"; do
    [[ -z "${STATE[i]}" ]] || continue
    if ! lands "$i" && in_target "$i"; then
      contained "$i" "$(git -C "$REPO" rev-parse "refs/heads/$TARGET")"
    elif [[ -z "${WAIVED[i]}" ]] || admit_one "$i"; then
      left+=("$i")
    fi
  done
  QUEUE=(${left[@]+"${left[@]}"})
}

main() {
  local s
  parse "$@"
  em_default_signals_ready land-queue || exit 1
  trap cleanup EXIT
  check_signals
  load_clone
  admit
  while [[ "${#QUEUE[@]}" -gt 0 ]]; do
    if lands "${QUEUE[0]}"; then
      land_direct "${QUEUE[0]}"
    else
      fetch_all
      build
      if [[ "${#BATCH[@]}" -eq 0 ]]; then
        bounce "${QUEUE[0]}" "it conflicts with $TARGET at $BASE; merge $TARGET into it, resolve there, and get the new tip reviewed"
      elif test_step "${#BATCH[@]}"; then
        land_first "${#BATCH[@]}"
      else
        bisect
      fi
    fi
    requeue
  done
  summary
  for s in "${STATE[@]}"; do [[ "$s" == landed* ]] || exit 2; done
}

main "$@"
