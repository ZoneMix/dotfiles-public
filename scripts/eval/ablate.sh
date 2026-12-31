#!/usr/bin/env bash
# ablate.sh: run one skill's behavior eval with and without the rule, or the edit, under test.
# Usage: scripts/eval/ablate.sh <skill> [--against <rev>] [--run]
# Exports the committed plugin twice, applies <skill>/evals/ablation.patch to one copy, and runs
# <skill>/evals/behavior/ against both with claude plugin eval, ablation off. With --against the
# second copy holds the skill as it stood at <rev> instead, and no patch is read, so the runs
# compare a committed edit with the version it replaces. Both arms take HEAD's cases, and the rest
# of the plugin is HEAD's. The arms are blind: copy 1 has the rule or the edit and copy 2 does not,
# and no path or file a child can read says so.
# Without --run it checks the inputs and prints the commands, spending nothing.
set -euo pipefail
# shellcheck source=scripts/eval/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

MIN_CASES=5

check_inputs() {
  local dir="$1" against="$2" rel="${1#"$ROOT"/}" n subject judge
  n="$(git -C "$ROOT" ls-files -- "$rel/evals/behavior" | grep -c '/prompt\.md$' || true)"
  [[ "$n" -ge "$MIN_CASES" ]] ||
    die "$rel/evals/behavior/ has $n committed cases; commit at least $MIN_CASES tasks, each a folder with prompt.md and graders/, since the runs read the committed tree"
  [[ -n "$against" || -f "$dir/evals/ablation.patch" ]] ||
    die "$rel/evals/ablation.patch is missing; write a diff that deletes the rule under test and nothing else"
  git -C "$ROOT" diff --quiet HEAD -- "$rel/evals" ||
    die "$rel/evals/ has uncommitted changes; commit the cases and the patch first"
  subject="$(plan_field "$dir/evals/plan.md" subject_model)"
  judge="$(plan_field "$dir/evals/plan.md" judge_model)"
  [[ "$subject" != "$judge" ]] ||
    die "plan.md names $subject as both subject and judge; a model grading its own output inflates the score, so pick another judge"
}

# Prints the commit --against names, or stops when the skill can't be compared with it.
against_commit() {
  local rev="$1" skill="$2" rel="$PLUGIN_REL/skills/$2" sha
  sha="$(git -C "$ROOT" rev-parse --verify --quiet "$rev^{commit}")" || die "--against $rev is not a commit in this repo"
  git -C "$ROOT" cat-file -e "$sha:$rel/SKILL.md" 2> /dev/null ||
    die "$skill has no $rel/SKILL.md at $rev, so there is no earlier version to compare; name a commit that holds it"
  ! git -C "$ROOT" diff --quiet "$sha" HEAD -- "$rel" ":(exclude)$rel/evals" ||
    die "$skill reads the same at $rev and at HEAD, so both arms would be 1 skill; commit the edit first, or name an older commit"
  printf '%s\n' "$sha"
}

# Exports the committed plugin to $1. When $2 is without, it puts the skill of commit $5 in its place
# or, with no $5, applies the ablation patch. Both come from commits, never the working tree. The
# skill's own evals/ leaves both copies, since its plan and patch tell the arm what is under test.
export_copy() {
  local dest="$1" cond="$2" patch="$3" skill="$4" against="$5" copy
  copy="$(export_plugin "$dest")"
  mkdir -p "$copy/evals/$skill"
  cp -R "$copy/skills/$skill/evals/behavior" "$copy/evals/$skill/behavior"
  if [[ "$cond" == without && -n "$against" ]]; then
    rm -rf "${copy:?}/skills/$skill"
    git -C "$ROOT" archive "$against" "$PLUGIN_REL/skills/$skill" | tar -x -C "$dest"
  elif [[ "$cond" == without ]] && ! git -C "$dest" apply "$patch" 2> "$WORK/apply.err"; then
    die "${patch#"$ROOT"/} does not apply to HEAD ($(tr '\n' ' ' < "$WORK/apply.err")); regenerate it against the committed text of the rule. No arm ran"
  fi
  rm -rf "${copy:?}/skills/$skill/evals"
}

main() {
  local skill="${1:-}" run="" rev="" against="" dir args out cond arm
  [[ -n "$skill" ]] || die "usage: scripts/eval/ablate.sh <skill> [--against <rev>] [--run]"
  shift
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --run) run=--run && shift ;;
      --against)
        [[ -n "${2:-}" && "$2" != -* ]] || die "--against needs a commit"
        rev="$2"
        shift 2
        ;;
      *) die "unknown option '$1'; the options are --against <rev> and --run" ;;
    esac
  done
  dir="$(skill_dir "$skill")"
  require_committed_plan "$dir"
  if [[ -n "$rev" ]]; then against="$(against_commit "$rev" "$skill")" || exit 1; fi
  check_inputs "$dir" "$against"
  args="$(common_run_args "$dir/evals/plan.md")"
  out="$dir/evals/results/behavior-$(utc_stamp)"
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/skill-ablate.XXXXXX")"
  trap cleanup_work EXIT
  export_copy "$WORK/1" with "$dir/evals/ablation.patch" "$skill" "$against"
  export_copy "$WORK/2" without "$dir/evals/ablation.patch" "$skill" "$against"
  for cond in with without; do
    if [[ "$cond" == with ]]; then arm=1; else arm=2; fi
    set -- claude --settings "$(child_settings)" plugin eval "$WORK/$arm/$PLUGIN_REL" --eval-dir "evals/$skill/behavior" \
      --output-dir "$out/$arm" --json "$out/$arm/result.json"
    while IFS= read -r a; do set -- "$@" "$a"; done <<< "$args"
    printf 'Run command (%s):' "$cond"
    printf ' %q' "$@"
    printf '\n'
    if [[ "$run" == --run ]]; then
      mkdir -p "$out/$arm"
      "$@"
      "$(dirname "${BASH_SOURCE[0]}")/score.sh" "$skill" behavior "$cond" "$out/$arm/result.json" ${against:+"$against"}
    fi
  done
  if [[ "$run" != --run ]]; then
    if [[ -n "$against" ]]; then printf 'Both copies built, the second with %s as it stood at %s.' "$skill" "$against"; else printf 'Both copies built and the patch applies.'; fi
    printf ' Nothing was spent. Add --run to run it.\n'
  fi
}

main "$@"
