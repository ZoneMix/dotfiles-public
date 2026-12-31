#!/usr/bin/env bash
# score.sh: append one runs.jsonl line per replicate from a claude plugin eval result.
# Usage: scripts/eval/score.sh <skill> <trigger|behavior> <with|without> <result.json> [<against commit>]
# The last argument is the commit whose skill the without arm ran, and each line then records it.
# Fails without writing anything when the result lacks the keys this script reads.
set -euo pipefail
# shellcheck source=scripts/eval/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# Prints one object per case and replicate in result file $1. A grader scores by .score (0 to 1)
# or .passed. The cases and arms keys follow the runner's result schema as documented for CLI
# 2.1.351. The per-grader and cost keys are unverified until the first real run.
case_runs() {
  jq -c '
    def gscore: if (.score | type) == "number" then .score
      elif (.passed | type) == "boolean" then (if .passed then 1 else 0 end)
      else error("grader without score or passed") end;
    .cases[] as $c
    | ($c.arms.with // error("case without arms.with")) | to_entries[]
    | {case: ($c.name // error("case without name")), run: (.key + 1),
       graders: [.value.graders[] | {grader: (.name // .id // .type // "grader"), score: gscore}],
       cost_usd: (.value.cost_usd // .value.costUsd // null)}
    | .score = ([.graders[].score] | add / length)' "$1"
}

main() {
  local skill="${1:-}" kind="${2:-}" cond="${3:-}" result="${4:-}" against="${5:-}" dir plan lines
  [[ "$kind" == trigger || "$kind" == behavior ]] || die "usage: scripts/eval/score.sh <skill> <trigger|behavior> <with|without> <result.json>"
  [[ "$cond" == with || "$cond" == without ]] || die "condition must be with or without, not '$cond'"
  dir="$(skill_dir "$skill")"
  plan="$dir/evals/plan.md"
  [[ -f "$result" ]] || die "$result does not exist; the run wrote no result, so read its output above"
  if ! lines="$(case_runs "$result" 2>&1)"; then
    die "$result does not match the result shape scripts/eval/score.sh reads ($lines); open it, find the per-run grader scores, and update case_runs there. Nothing was recorded"
  fi
  [[ -n "$lines" ]] || die "$result holds no case runs; nothing was recorded"
  jq -c --arg date "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg kind "$kind" --arg cond "$cond" \
    --arg commit "$(git -C "$ROOT" rev-parse --short HEAD)" \
    --arg model "$(plan_field "$plan" subject_model)" --arg source "${result#"$ROOT"/}" --arg against "$against" \
    '{date: $date, kind: $kind, condition: $cond, commit: $commit, model: $model}
      + (if $against == "" then {} else {against: $against} end) + . + {source: $source}' \
    <<< "$lines" >> "$dir/evals/runs.jsonl"
  printf 'Recorded %s replicate line(s) in %s\n' "$(wc -l <<< "$lines" | tr -d ' ')" "${dir#"$ROOT"/}/evals/runs.jsonl"
}

main "$@"
