#!/usr/bin/env bash
# trigger-eval.sh: build and optionally run the trigger eval for one skill's description.
# Usage: scripts/eval/trigger-eval.sh <skill> [--run]
# Without --run it checks the inputs, writes the cases and prints the command, spending nothing.
# Reads <skill>/evals/plan.md and <skill>/evals/trigger.jsonl. Writes cases to a temp copy of the
# committed plugin, raw results to <skill>/evals/results/ and lines to <skill>/evals/runs.jsonl.
set -euo pipefail
# shellcheck source=scripts/eval/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

MIN_EACH=10

check_prompts() {
  local file="$1" bad pos neg
  [[ -f "$file" ]] || die "${file#"$ROOT"/} is missing; write $MIN_EACH or more prompts with load true and $MIN_EACH or more near misses with load false"
  bad="$(jq -rc 'select((.id | type) != "string" or (.id | test("^[a-z0-9][a-z0-9-]*$") | not)
      or (.prompt | type) != "string" or (.prompt | length) == 0 or (.load | type) != "boolean")
    | tostring' "$file")" || die "${file#"$ROOT"/} is not one JSON object per line; fix the line jq names above"
  [[ -z "$bad" ]] || die "these lines need a kebab-case id, a non-empty prompt and a boolean load: $bad"
  bad="$(jq -r '.id' "$file" | sort | uniq -d)"
  [[ -z "$bad" ]] || die "ids repeat in ${file#"$ROOT"/}: $bad; each case needs its own id, since it names the case folder"
  pos="$(jq -s 'map(select(.load)) | length' "$file")"
  neg="$(jq -s 'map(select(.load | not)) | length' "$file")"
  [[ "$pos" -ge "$MIN_EACH" && "$neg" -ge "$MIN_EACH" ]] ||
    die "${file#"$ROOT"/} has $pos should-load and $neg near-miss prompts; write at least $MIN_EACH of each, or the rates mean nothing"
}

# Writes one case folder for JSON line $2 of skill $1 under $3.
write_case() {
  local skill="$1" line="$2" out="$3" id load dir bound
  id="$(jq -r '.id' <<< "$line")"
  load="$(jq -r '.load' <<< "$line")"
  dir="$out/$id"
  mkdir -p "$dir/graders"
  {
    printf -- '---\nname: %s\ntags: [trigger, %s]\nmax_turns: 2\n' "$id" "$([[ "$load" == true ]] && echo positive || echo negative)"
    printf 'allowed_tools: [Skill, Read]\n---\n\n'
    jq -r '.prompt' <<< "$line"
  } > "$dir/prompt.md"
  if [[ "$load" == true ]]; then bound='min: 1'; else bound=$'min: 0\nmax: 0'; fi
  {
    printf -- "---\ntype: tool_used\ntool: Skill\ninput_match: '\"skill\"\\\\s*:\\\\s*\"(?:[\\\\w-]+:)?%s\"'\n%s\n---\n\n" "$skill" "$bound"
    printf 'Passes when the Skill tool is %s with the %s skill.\n' "$([[ "$load" == true ]] && echo called || echo 'not called')" "$skill"
  } > "$dir/graders/skill.md"
}

main() {
  local skill="${1:-}" run="${2:-}" dir plan cases out args copy
  [[ -n "$skill" ]] || die "usage: scripts/eval/trigger-eval.sh <skill> [--run]"
  [[ -z "$run" || "$run" == --run ]] || die "unknown option '$run'; the only option is --run"
  dir="$(skill_dir "$skill")"
  plan="$dir/evals/plan.md"
  require_committed_plan "$dir"
  if [[ "$run" == --run ]]; then require_clean_plugin; fi
  check_prompts "$dir/evals/trigger.jsonl"
  args="$(common_run_args "$plan")"
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/skill-trigger.XXXXXX")"
  trap cleanup_work EXIT
  copy="$(export_plugin "$WORK")"
  cases="$copy/evals/$skill/trigger"
  while IFS= read -r line; do write_case "$skill" "$line" "$cases"; done < "$dir/evals/trigger.jsonl"
  out="$dir/evals/results/trigger-$(utc_stamp)"
  printf 'Wrote %s cases to a temp copy of the committed plugin\n' "$(find "$cases" -name prompt.md | wc -l | tr -d ' ')"
  set -- claude --settings "$(child_settings)" plugin eval "$copy" --eval-dir "evals/$skill/trigger" --output-dir "$out" --json "$out/result.json"
  while IFS= read -r a; do set -- "$@" "$a"; done <<< "$args"
  printf 'Run command:'
  printf ' %q' "$@"
  printf '\n'
  if [[ "$run" != --run ]]; then
    printf 'Nothing was spent. Add --run to run it.\n'
    return 0
  fi
  mkdir -p "$out"
  "$@"
  "$(dirname "${BASH_SOURCE[0]}")/score.sh" "$skill" trigger with "$out/result.json"
}

main "$@"
