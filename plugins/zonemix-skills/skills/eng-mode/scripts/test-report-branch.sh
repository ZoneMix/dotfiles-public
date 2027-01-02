#!/usr/bin/env bash
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
# shellcheck disable=SC2016
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
export GIT_ALLOW_PROTOCOL=file
for mode in detached attached; do
  ORIGIN=$T/$mode-origin
  REPO=$T/$mode-repo
  LEDGER=$T/$mode-records/ledger.jsonl
  new_repo "$ORIGIN"
  steps=lint-commits
  if [[ $mode == attached ]]; then steps="lint-branch $steps"; fi
  printf "FAST_STEPS := %s\nfast:\n\t@bash check.sh \$(FAST_STEPS)\n" "$steps" > "$ORIGIN/Makefile"
  printf "%s\n" "#!/bin/bash" "set -eu" "mode=$mode" \
    'branch=$(git branch --show-current)' \
    'if [ "$mode" = detached ]; then' \
    '  test -z "$branch"' \
    '  test -z "$(git for-each-ref refs/heads/feat/)"' \
    'else' \
    '  test "$branch" = "feat/$mode"' \
    '  test "$(git rev-parse "refs/heads/$branch")" = "$EM_GATE_TIP"' \
    'fi' \
    'out=$(git rev-parse --absolute-git-dir)/gate-fast.log' \
    'echo "gate: $EM_GATE_TIP with a clean tree" | tee "$out"' \
    'for step in "$@"; do' \
    '  echo "=== $step (exit 0, 1s)" >> "$out"' \
    '  if [ "$step" = lint-branch ]; then note="lint-branch: ok"; else note="lint-commits: 1 commits beyond main pass"; fi' \
    '  echo "$note" >> "$out"' \
    '  echo "gate: $step passed 1s  $note"' \
    'done' \
    'echo "gate: passed in 2s at $EM_GATE_TIP with a clean tree (full output in gate-fast.log in the git directory)" | tee -a "$out"' \
    > "$ORIGIN/check.sh"
  commit_all "$ORIGIN" "test: $mode report" >/dev/null
  gitc -C "$ORIGIN" -c tag.gpgsign=false tag -a lib/v1.0.0 -m release
  git -C "$ORIGIN" clone -q --no-local --no-tags --template= "$ORIGIN" "$REPO"
  "$ENROLL" "$REPO" --ledger "$LEDGER" >/dev/null
  store=$(bash -c '. "$1/lib/eng-mode-lib.sh"; . "$1/lib/gate-repo.sh"; em_gate_store "$2"' _ "$SCRIPTS" "$REPO")
  mkdir -p "$(dirname "$store")"
  jq -n --arg repo "$REPO" --arg source "$ORIGIN" \
    '{repo:$repo,source:$source,modules:["lib"],report_gate:"make-v1"}' > "$store.release-tags.json"
  launch "$mode" change '["make","fast"]' >/dev/null
  wt=$REPO-wt-feat-$mode
  touch "$wt/change"
  tip=$(commit_all "$wt" "test: edit")
  "$SCRIPTS/report-tags.sh" --repo "$REPO" --commit "$tip" >/dev/null
  expect ok "the default runner keeps the $mode plan" PASS report --agent "$mode" --commit "$tip"
  same "the $mode copy leaves the source branch alone" "$tip" git -C "$REPO" rev-parse "refs/heads/feat/$mode"
done
finish 4
