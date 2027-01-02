#!/usr/bin/env bash
# planted-bugs.sh: proves a check can fail, by planting known bugs 1 at a time in a clean copy of a
# commit and running the check on each. A bug the check passes is a hole in it.
# Usage: planted-bugs.sh [--commit REV] [--max SECONDS] <repo> <patch folder> -- <check command...>
# Each *.patch or *.diff file in the folder holds 1 bug as a git diff against <repo>'s root. REV
# defaults to HEAD, and uncommitted work is not in the copy. The check runs from the copy's root,
# through heavy-slot.sh, with EM_GATE_TIP set to the commit. Each copy has a git repository of its own,
# so <repo> and its worktrees are never written, and git config a check sets reaches no later copy.
# 1. The check must pass on the clean copy, since a check that is already red kills nothing.
# 2. Each bug needs a sibling <patch>.expect with 1 literal diagnostic absent on the clean run.
#    A failure must show that diagnostic before --max seconds, by default 5 times the clean run plus 60.
# It fails when a bug survives, when the clean copy is red, when the folder holds no patch, when a
# patch no longer applies or changes nothing, and when a check gave no answer: it never ran, a signal
# killed it, or it exited 126 or 127, since a command that can't start did not notice the bug.
# Inside another heavy-slot.sh run the limit does not apply, since the outer run holds the slot and
# its limit. Choose a diagnostic specific to the defect, not the runner summary.
# Exit: 0 when every bug was killed, 1 otherwise. Logs stay in the folder it prints when it fails.
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_PREFIX
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$HERE/lib/eng-mode-lib.sh"
# shellcheck source=SCRIPTDIR/lib/gate-repo.sh
. "$HERE/lib/gate-repo.sh"
# shellcheck source=SCRIPTDIR/lib/gate-check.sh
. "$HERE/lib/gate-check.sh"

# shellcheck disable=SC2034 # gate-check.sh reads HEAVY, RUNNER, OPT_wait and OPT_max
HEAVY="$HERE/heavy-slot.sh" RUNNER="" OPT_wait="" OPT_max=""
REPO="" REV=HEAD PATCHES="" SCRATCH="" COMMIT="" GATE="" FILTERS="" KEEP="" CHECK=() FILES=() BAD=()

die() {
  printf 'planted-bugs: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  check_stop
  [[ -z "$SCRATCH" || -n "$KEEP" ]] || rm -rf "$SCRATCH"
}

parse() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --commit) REV="${2:-}" && shift 2 ;;
      --max)
        [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || die "--max must be a whole number of seconds above 0, not '${2:-}'"
        OPT_max="$2"
        shift 2
        ;;
      -*) die "unknown option $1; the options are --commit REV and --max SECONDS" ;;
      *) break ;;
    esac
  done
  [[ $# -ge 4 && "$3" == -- ]] ||
    die "usage: planted-bugs.sh [--commit REV] [--max SECONDS] <repo> <patch folder> -- <check command...>"
  REPO="$1" PATCHES="$2"
  shift 3
  CHECK=("$@")
}

load() {
  local f store
  COMMIT="$(git -C "$REPO" rev-parse --verify --quiet "$REV^{commit}")" || die "$REPO has no commit $REV"
  [[ -d "$PATCHES" ]] || die "$PATCHES is not a folder"
  PATCHES="$(cd "$PATCHES" && pwd)"
  for f in "$PATCHES"/*.patch "$PATCHES"/*.diff; do [[ ! -f "$f" ]] || FILES+=("$f"); done
  [[ "${#FILES[@]}" -gt 0 ]] || die "$PATCHES holds no .patch or .diff file, so nothing was proved; plant at least 1 bug the check must catch"
  FILTERS="$(em_gate_filters "$REPO")" || exit 1
  store="$(cd "$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)" && pwd)" || die "can't find the git folder of $REPO"
  SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/planted-bugs.XXXXXX")" || die "can't make a scratch folder"
  GATE="$(em_gate_repo "$SCRATCH" "$store")" || die "the gate's repository could not be made, as the reason above says"
}

# run_on <folder> [patch]: checks a fresh copy, with the bug in it when a patch is given. It returns
# 1, having said why, when the patch can't be planted.
run_on() {
  local dir="$1" patch="${2:-}"
  mkdir "$dir"
  em_gate_copy "$GATE" "$COMMIT" "$dir/wt" "$FILTERS" || die "the clean copy could not be made, as the reason above says"
  if [[ -n "$patch" ]]; then
    if ! GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null git -C "$dir/wt" apply "$patch" > "$dir/check.log" 2>&1; then
      blame "$patch" "no longer applies to $COMMIT: $(tr '\n' ' ' < "$dir/check.log")"
      return 1
    fi
    if [[ -z "$(git -C "$dir/wt" status --porcelain)" ]]; then
      blame "$patch" "changes nothing"
      return 1
    fi
  fi
  check_in "$dir" "$COMMIT" "" "${CHECK[@]}"
  rm -rf "$dir/wt" "$dir/wt.git"
}

blame() {
  BAD+=("${1##*/}")
  printf 'FAILED %s: %s\n' "${1##*/}" "$2"
}

# No answer: the check never ran, was killed, or its command could not start.
no_answer() { [[ "$CHECK_STATE" == unrun || "$CHECK_STATE" == killed || "$CHECK_RC" -ge 124 ]]; }

main() {
  local i patch began dir expected
  parse "$@"
  em_default_signals_ready planted-bugs || exit 1
  trap cleanup EXIT
  check_signals
  load
  began="$(date +%s)"
  run_on "$SCRATCH/clean"
  if [[ "$CHECK_STATE" != pass ]]; then
    KEEP=1
    die "the check does not pass on the clean copy of $COMMIT ($CHECK_STATE, exit $CHECK_RC), so a failure on a planted bug would prove nothing; fix that first. Log: $SCRATCH/clean/check.log"
  fi
  [[ -n "$OPT_max" ]] || OPT_max=$((($(date +%s) - began) * 5 + 60))
  for i in "${!FILES[@]}"; do
    patch="${FILES[i]}" dir="$SCRATCH/bug-$i"
    run_on "$dir" "$patch" || continue
    expected=""
    if [[ -f "$patch.expect" ]]; then expected="$(cat "$patch.expect")"; fi
    if no_answer; then
      blame "$patch" "gave no answer ($CHECK_STATE, exit $CHECK_RC); log: $dir/check.log"
    elif [[ "$CHECK_STATE" == pass ]]; then
      blame "$patch" "survived, since the check passes with it; add a test that fails on it. Log: $dir/check.log"
    elif [[ ! "$expected" =~ [^[:space:]] || "$expected" == *$'\n'* ]] || grep -Fq -- "$expected" "$SCRATCH/clean/check.log"; then
      blame "$patch" "put 1 failure diagnostic absent on the clean run in $patch.expect"
    elif ! grep -Fq -- "$expected" "$dir/check.log"; then
      blame "$patch" "expected failure not found; log: $dir/check.log"
    else
      printf 'Killed %s with exit %s\n' "${patch##*/}" "$CHECK_RC"
    fi
  done
  printf '%s of %s planted bugs killed\n' "$((${#FILES[@]} - ${#BAD[@]}))" "${#FILES[@]}"
  [[ "${#BAD[@]}" -eq 0 ]] || { KEEP=1 && exit 1; }
}

main "$@"
