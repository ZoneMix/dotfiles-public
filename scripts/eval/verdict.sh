#!/usr/bin/env bash
# verdict.sh: summarize one skill's latest eval batch and check it against the plan's bars.
# Usage: scripts/eval/verdict.sh <skill> trigger | <skill> behavior [--case NAME]
# Reads <skill>/evals/runs.jsonl and <skill>/evals/plan.md. Prints the numbers and a verdict line
# for a person to copy into verdict.md. Writes nothing. A batch is the newest line's commit and, for
# ablate.sh --against, the commit it was compared with, whose verdict is about the edit between them.
set -euo pipefail
# shellcheck source=scripts/eval/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# Per condition, the mean score of each replicate across cases, then their mean, low and high.
SUMMARY_JQ='
  group_by(.condition) | map({
    condition: .[0].condition,
    replicates: (group_by(.run) | map([.[].score] | add / length)),
    cases: (map(.case) | unique | length)
  } | .mean = (.replicates | add / length) | .low = (.replicates | min) | .high = (.replicates | max))'

trigger_verdict() {
  local dir="$1" batch="$2" min_load max_false
  min_load="$(require_field "$dir/evals/plan.md" min_load_rate '^0?[.][0-9]+$|^1$')"
  max_false="$(require_field "$dir/evals/plan.md" max_false_load_rate '^0?[.][0-9]+$|^0$')"
  jq -rn --argjson batch "$batch" --slurpfile prompts "$dir/evals/trigger.jsonl" \
    --argjson min "$min_load" --argjson max "$max_false" '
    ($prompts | map({(.id): .load}) | add) as $load
    | ($batch | map(select($load[.case] == true)) | map(.score)) as $pos
    | ($batch | map(select($load[.case] == false)) | map(.score)) as $neg
    | if ($pos | length) == 0 or ($neg | length) == 0 then error("batch lacks positive or negative cases") else . end
    | ($pos | add / length) as $rate | (1 - ($neg | add / length)) as $false
    | "load rate \($rate) (bar \($min)), false-load rate \($false) (bar \($max))",
      (if $rate >= $min and $false <= $max then "VERDICT: PASS" else "VERDICT: FAIL, rewrite the description and rerun" end)'
}

behavior_verdict() {
  local dir="$1" summary="$2" min_delta
  min_delta="$(require_field "$dir/evals/plan.md" min_delta '^0?[.][0-9]+$')"
  jq -rn --argjson s "$summary" --argjson min "$min_delta" '
    ($s | map({(.condition): .}) | add) as $c
    | if ($c.with == null or $c.without == null) then error("batch lacks a with or without condition") else . end
    | ($c.with.mean - $c.without.mean) as $delta
    | ([($c.with.high - $c.with.low), ($c.without.high - $c.without.low)] | max) as $spread
    | "delta \($delta), largest replicate spread \($spread), bar \($min)",
      (if $delta < $spread then "VERDICT: INCONCLUSIVE, the delta is inside the replicate spread"
       elif $delta >= $min then "VERDICT: KEEP"
       else "VERDICT: PRUNE, cut the rule down or remove it" end)'
}

# As behavior_verdict, for an edit compared with the version it replaces, which can also do harm.
edit_verdict() {
  local dir="$1" summary="$2" min_delta
  min_delta="$(require_field "$dir/evals/plan.md" min_delta '^0?[.][0-9]+$')"
  jq -rn --argjson s "$summary" --argjson min "$min_delta" '
    ($s | map({(.condition): .}) | add) as $c
    | if ($c.with == null or $c.without == null) then error("batch lacks a with or without condition") else . end
    | ($c.with.mean - $c.without.mean) as $delta
    | ([($c.with.high - $c.with.low), ($c.without.high - $c.without.low)] | max) as $spread
    | "delta \($delta), largest replicate spread \($spread), bar \($min)",
      (if ($delta | fabs) <= $spread then "VERDICT: INCONCLUSIVE, the delta is inside the replicate spread"
       elif $delta < 0 then "VERDICT: REVERT, the edit scores below the version it replaces"
       elif $delta >= $min then "VERDICT: KEEP the edit"
       else "VERDICT: BELOW THE BAR, the edit helps by less than min_delta" end)'
}

case_scores() {
  local plan="$1" name="$2" count
  count="$(require_field "$plan" replicates '^[3-9]$|^[1-9][0-9]+$')" || exit 1
  jq -ec --arg name "$name" --argjson n "$count" '
    map(select(.case == $name))
    | if length == 0 then error("missing case: \($name)")
      elif any(.[]; (.score | type) != "number" or .score < 0 or .score > 1)
        then error("invalid score for \($name)")
      elif length != 2 * $n or (map(.condition) | unique) != ["with", "without"] or
           any(group_by(.condition)[]; (map(.run) | sort) != [range(1; $n + 1)])
        then error("expected \($n) distinct replicates per condition for \($name)")
      else . end'
}

main() {
  local skill="${1:-}" kind="${2:-}" dir runs commit against batch summary focus=""
  if [[ $# -eq 4 && "$kind" == behavior && "$3" == --case && -n "$4" ]]; then
    focus="$4"
  elif [[ $# -ne 2 || ( "$kind" != trigger && "$kind" != behavior ) ]]; then
    die "usage: scripts/eval/verdict.sh <skill> trigger | <skill> behavior [--case NAME]"
  fi
  dir="$(skill_dir "$skill")"
  runs="$dir/evals/runs.jsonl"
  [[ -s "$runs" ]] || die "${runs#"$ROOT"/} is empty or missing; run the eval with --run first"
  commit="$(jq -rs --arg k "$kind" 'map(select(.kind == $k)) | last | .commit // empty' "$runs")"
  [[ -n "$commit" ]] || die "${runs#"$ROOT"/} has no $kind lines yet"
  against="$(jq -rs --arg k "$kind" 'map(select(.kind == $k)) | last | .against // ""' "$runs")"
  batch="$(jq -cs --arg k "$kind" --arg c "$commit" --arg a "$against" \
    'map(select(.kind == $k and .commit == $c and (.against // "") == $a))' "$runs")"
  if [[ -n "$focus" ]]; then
    batch="$(case_scores "$dir/evals/plan.md" "$focus" <<< "$batch")"
    printf 'Case: %s\n' "$focus"
  fi
  summary="$(jq -c "$SUMMARY_JQ" <<< "$batch")"
  printf 'Batch: %s eval at commit %s%s\n' "$kind" "$commit" "${against:+ against $against}"
  jq -r '.[] | "  \(.condition): mean \(.mean), low \(.low), high \(.high), \(.replicates | length) replicates over \(.cases) cases"' <<< "$summary"
  if [[ "$kind" == trigger ]]; then
    trigger_verdict "$dir" "$batch"
  elif [[ -n "$against" ]]; then
    edit_verdict "$dir" "$summary"
  else
    behavior_verdict "$dir" "$summary"
  fi
}

main "$@"
