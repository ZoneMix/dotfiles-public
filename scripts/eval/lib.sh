#!/usr/bin/env bash
# lib.sh: shared helpers for the skill eval harness. Sourced by the scripts beside it.
# The method is in plugins/zonemix-skills/skills/eng-mode/references/evals.md.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PLUGIN_REL="plugins/zonemix-skills"
PLUGIN="$ROOT/$PLUGIN_REL"

die() {
  printf 'eval: %s\n' "$*" >&2
  exit 1
}

# Prints the skill folder for skill $1, or stops when it is not a skill.
skill_dir() {
  local dir="$PLUGIN/skills/$1"
  [[ "$1" =~ ^[a-z0-9][a-z0-9-]*$ && -f "$dir/SKILL.md" ]] ||
    die "'$1' is not a skill under $PLUGIN_REL/skills/; pass the skill's folder name"
  printf '%s\n' "$dir"
}

# Prints the value of frontmatter field $2 in file $1, without surrounding quotes.
plan_field() {
  awk -v key="$2" '
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    NR > 1 && index($0, key ":") == 1 {
      v = substr($0, length(key) + 2); sub(/^[ \t]+/, "", v); gsub(/^"|"$/, "", v); print v; exit
    }' "$1"
}

# Prints field $2 of plan $1, or stops when it is empty or fails the extended regex $3.
require_field() {
  local value
  value="$(plan_field "$1" "$2")"
  [[ -n "$value" && "$value" =~ $3 ]] ||
    die "$1 has no valid '$2:' line in its frontmatter (got '$value'); add it before the first run, since the harness takes run settings only from the pre-registered plan"
  printf '%s\n' "$value"
}

# Stops unless the plan in skill folder $1 exists, is tracked and has no uncommitted changes.
require_committed_plan() {
  local plan="$1/evals/plan.md" rel
  rel="${plan#"$ROOT"/}"
  [[ -f "$plan" ]] || die "$rel is missing; write and commit the plan, with its prune rule, before any run"
  git -C "$ROOT" ls-files --error-unmatch -- "$rel" > /dev/null 2>&1 ||
    die "$rel is not committed; commit it before the first run so the prune rule is fixed in advance"
  git -C "$ROOT" diff --quiet HEAD -- "$rel" ||
    die "$rel has uncommitted changes; commit them first, since results only count against a committed plan"
}

utc_stamp() {
  date -u +%Y%m%dT%H%M%SZ
}

# Prints the claude plugin eval arguments every paid run shares, one per line. Each field is read
# into its own variable, so a missing one stops the caller instead of printing an empty flag.
common_run_args() {
  local plan="$1" runs model judge cost
  runs="$(require_field "$plan" replicates '^[3-9][0-9]*$|^[1-9][0-9]+$')" || exit 1
  model="$(require_field "$plan" subject_model '^[A-Za-z0-9._:/-]+$')" || exit 1
  judge="$(require_field "$plan" judge_model '^[A-Za-z0-9._:/-]+$')" || exit 1
  cost="$(require_field "$plan" max_cost_usd '^[0-9]+([.][0-9]+)?$')" || exit 1
  printf '%s\n' --ablation none --no-publish --trust-plugin --threshold 0 --runs "$runs" \
    --model "$model" --judge-model "$judge" --max-cost-usd "$cost"
}

WORK=""
INSTALLED_ID="zonemix-skills@zonemix-dotfiles"

# Prints the --settings JSON for every child run. Env from ~/.claude/settings.json outranks the env
# a child inherits, so without this a caller on Bedrock through launcher flags sends its children
# to another provider. It also turns off the installed copy, so only the copy under test answers.
child_settings() {
  jq -nc --arg id "$INSTALLED_ID" '{
    env: ($ENV | with_entries(select(.key | IN("CLAUDE_CODE_USE_VERTEX",
      "AWS_PROFILE", "AWS_REGION")))),
    enabledPlugins: {($id): false}}'
}

cleanup_work() {
  if [[ -n "$WORK" && -d "$WORK" ]]; then rm -rf "$WORK"; fi
}

# Exports HEAD's plugin under $1 and prints the copy's path. The CLI refuses an eval dir inside a
# plugin's skills/, so each run copies its cases to evals/<skill>/<kind> in this copy instead.
export_plugin() {
  mkdir -p "$1"
  git -C "$ROOT" archive HEAD "$PLUGIN_REL" | tar -x -C "$1"
  printf '%s\n' "$1/$PLUGIN_REL"
}

# Stops when the plugin's files differ from HEAD, since results must name the commit they ran.
require_clean_plugin() {
  [[ -z "$(git -C "$ROOT" status --porcelain -- "$PLUGIN_REL")" ]] ||
    die "$PLUGIN_REL has uncommitted changes; commit or drop them first, since a run records HEAD's commit and would misdescribe what it tested"
}
