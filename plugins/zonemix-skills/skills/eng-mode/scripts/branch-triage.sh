#!/usr/bin/env bash
# branch-triage.sh: list an enrolled clone's local branches that are not merged into its target,
# to decide which to land, rebase or delete. It only reads, and wip-gate.sh triage runs it.
# Usage: branch-triage.sh --repo R
# Prints one tab-separated line per branch, with no header: branch, commits ahead of the target,
# last commit time in UTC, author email, and applied (git cherry finds every commit in the
# target) or unmerged.
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")/lib/eng-mode-lib.sh"
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_PREFIX
REPO="" TARGET=""

die() {
  em_die branch-triage "$*"
}

triage_line() {
  local ref="refs/heads/$1" ahead when email cherry state=applied
  ahead="$(git -C "$REPO" rev-list --count "refs/heads/$TARGET..$ref")"
  when="$(TZ=UTC git -C "$REPO" log -1 --format=%cd --date=format-local:%Y-%m-%dT%H:%M:%SZ "$ref")"
  email="$(git -C "$REPO" log -1 --format=%ae "$ref")"
  cherry="$(git -C "$REPO" cherry "refs/heads/$TARGET" "$ref")"
  case $'\n'"$cherry" in *$'\n+'*) state=unmerged ;; esac
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$ahead" "$when" "$email" "$state"
}

main() {
  local ref
  [[ $# -eq 2 && "$1" == --repo ]] || die "usage: branch-triage.sh --repo R"
  REPO="$2"
  TARGET="$(em_config "$REPO" '.target // empty')" || exit 1
  [[ -n "$TARGET" ]] || die "$REPO's eng-mode config names no target; rewrite it with enroll.sh $REPO --ledger <file> --force"
  git -C "$REPO" rev-parse --verify --quiet "refs/heads/$TARGET^{commit}" > /dev/null ||
    die "the target branch $TARGET does not exist in $REPO; restore it, or re-enrol with enroll.sh $REPO --ledger <file> --target <branch> --force"
  git -C "$REPO" for-each-ref --format='%(refname)' --no-merged="refs/heads/$TARGET" refs/heads/ |
    while IFS= read -r ref; do triage_line "${ref#refs/heads/}"; done
}

main "$@"
