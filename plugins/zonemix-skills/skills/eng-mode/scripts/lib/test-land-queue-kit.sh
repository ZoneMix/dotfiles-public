#!/usr/bin/env bash
# test-land-queue-kit.sh: the scratch clones, branches and check that the land-queue.sh tests share.
# Usage: . "<eng-mode>/scripts/lib/test-land-queue-kit.sh" after test-cases.sh, whose helpers it uses.
# shellcheck disable=SC2016,SC2034,SC2154 # sourced: the test reads what this sets, and sh expands its own words
set -euo pipefail
Q="$SCRIPTS/land-queue.sh"
printf '%s\n' '# test deny list' 'denied@example.test' > "$T/deny"
export GIT_IDENTITY_DENY_FILE="$T/deny"

# The check: red when bad.txt exists, or when both halves of a pair that only fail together do. A
# hook file named by HOOK runs first, once, so a case can move a ref while the check is running.
CHECK="$T/check.sh"
printf '%s\n' '#!/bin/sh' "ls | sort | tr '\\n' ' ' >> \"$T/runs\"; echo >> \"$T/runs\"" \
  "if [ -x \"$T/hook\" ]; then mv \"$T/hook\" \"$T/hook.done\"; \"$T/hook.done\"; fi" \
  "if [ -e die.txt ]; then kill -KILL \$\$; fi" \
  "if [ -e bad.txt ] || { [ -e half1.txt ] && [ -e half2.txt ]; }; then echo planted-failure; exit 1; fi" > "$CHECK"
chmod +x "$CHECK"

ledger() {
  # shellcheck source=SCRIPTDIR/eng-mode-lib.sh
  (. "$SCRIPTS/lib/eng-mode-lib.sh" && em_ledger_append "$LEDGER" "$1")
}

# clone <name> [enroll options]: a fresh enrolled clone in REPO, with LEDGER, and no check run yet.
clone() {
  REPO="$T/$1" LEDGER="$T/records-$1/ledger.jsonl"
  new_repo "$REPO"
  git -C "$REPO" config user.email t@example.invalid
  git -C "$REPO" config user.name t
  "$ENROLL" "$REPO" --ledger "$LEDGER" "${@:2}" > /dev/null
  : > "$T/runs"
}

# branch <name> <file> [text]: a branch off main that writes one file, with every record a landing
# needs and its review file at $T/rev-<name>.
branch() {
  local tip
  git -C "$REPO" switch -q -c "$1" main
  mkdir -p "$(dirname "$REPO/$2")"
  printf '%s\n' "${3:-$1}" > "$REPO/$2"
  tip="$(commit_all "$REPO" "$1")"
  git -C "$REPO" switch -q main
  records "$1" "$tip"
}
records() {
  ledger "$(jq -nc --arg b "$1" '{event: "launch", agent: "b-\($b)", role: "builder", ticket: $b, branch: $b}')"
  ledger "$(jq -nc --arg t "$1" --arg tip "$2" '{event: "review-open", agent: "coordinator", ticket: $t, round: 1, mode: "review", tip: $tip}')"
  ledger "$(jq -nc --arg t "$1" --arg tip "$2" '{event: "review", agent: "coordinator", ticket: $t, round: 1, reviewer: "cold",
    classes: [], counts: {high: 0, medium: 0, low: 0}, verdict: "PASS", tip: $tip}')"
  ledger "$(jq -nc --arg t "$1" --arg c "$2" '{event: "report", agent: "b-\($t)", ticket: $t, branch: $t, commit: $c,
    gate: "pass", exit: 0, check_log: "/logs/x", log_sha256: "0", added_lines: 1}')"
  printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $2" "Ticket: $1" 'Round: 1' > "$T/rev-$1"
}

# queue <branch>...: runs the queue on the branches with their review files.
queue() {
  local b args=()
  for b in "$@"; do args+=("$b" "$T/rev-$b"); done
  "$Q" "$REPO" "${args[@]}" -- "$CHECK"
}
main_at() { git -C "$REPO" rev-parse main; }
holds() { git -C "$REPO" merge-base --is-ancestor "$1" main; }
lacks_branch() { ! holds "$1"; }
runs() { wc -l < "$T/runs" | tr -d ' '; }
no_lock() { [[ ! -e "$REPO/.git/land-queue.lock" ]]; }

# expect_status <code> <name> <pid>: waits for a child of this shell and checks its exit status.
expect_status() {
  local got=0
  wait "$3" 2> /dev/null || got=$?
  same "$2" "$1" printf '%s\n' "$got"
}
