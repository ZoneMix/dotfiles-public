#!/usr/bin/env bash
# enroll.sh: enrol a clone in eng-mode by writing its config, <git common dir>/eng-mode.json, which
# all its worktrees share and git never tracks.
# Usage: enroll.sh <repo> --ledger <file> [--target <branch>] [--check '<argv json>'] [--size-cap N]
#          [--size-exclude '<pathspec json array>'] [--max-builders N] [--max-open N]
#          [--max-rounds N] [--require-repro on|off] [--core-paths '<pathspec json array>']
#          [--check-runner '<argv json>' | --no-check-runner] [--grandfather-open] [--force]
# The ledger must sit outside every git worktree, and, links resolved, outside /tmp, /private/tmp and
# TMPDIR, which a reboot empties. Its folder is created. The target defaults to
# the branch checked out in the clone's main worktree. Keys left out take the library's defaults.
# --max-rounds is how many review rounds a ticket gets before its fix list, and --require-repro on
# makes review-round.sh record refuse a high with no --repro. A new enrolment writes 2 and on.
# --force without them keeps the old config's values, and an old config with no key stays at 3 and
# off, so review in flight keeps its rules. --core-paths lists the paths whose branches
# land-queue.sh lands alone, as git pathspecs read from the repo's root, and --force without it keeps
# the old list. One with a leading / is refused, and one that matches no tracked file is warned about.
# An old config that can't be read takes a new enrolment's limits, and the run says what is lost.
# --check-runner files the command wip-gate.sh report runs
# each done-check through, instead of heavy-slot.sh, in check-runners.json beside the ledger, never
# in the config, as references/ledger.md says; --no-check-runner removes it, and neither leaves it
# as it is. Every run ends by printing it and where it is. --grandfather-open
# lists every local branch not yet merged into the target, with its tip, as grandfathered, so
# merge-reviewed.sh skips its ticket, size, round and report checks while the branch still holds
# that tip and it has not landed. --force replaces an existing config, keeping its grandfathered
# list unless --grandfather-open rebuilds it.
set -euo pipefail
LIB="$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")/lib"
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$LIB/eng-mode-lib.sh"
# shellcheck source=SCRIPTDIR/lib/check-runner.sh
. "$LIB/check-runner.sh"

REPO="" LEDGER="" TARGET="" CHECK="" SIZE_CAP="" SIZE_EXCLUDE="" MAX_BUILDERS="" MAX_OPEN=""
MAX_ROUNDS="" REPRO="" CORE_PATHS=""
RUNNER="" RUNNER_GIVEN=0 NO_RUNNER=0 FORCE=0 GRANDFATHER=0 GRANDFATHERED=""

die() {
  em_die enroll "$*"
}

parse() {
  [[ $# -gt 0 && "$1" != --* ]] || die "usage: enroll.sh <repo> --ledger <file> [options]; see the header of enroll.sh"
  REPO="$1"
  shift
  while [[ $# -gt 0 ]]; do
    [[ "$1" == --force ]] && { FORCE=1; shift; continue; }
    [[ "$1" == --grandfather-open ]] && { GRANDFATHER=1; shift; continue; }
    [[ "$1" == --no-check-runner ]] && { NO_RUNNER=1; shift; continue; }
    [[ $# -ge 2 && "$2" != --* ]] || die "$1 needs a value, not '${2:-}'"
    case "$1" in
      --ledger) LEDGER="$2" ;;
      --target) TARGET="$2" ;;
      --check) CHECK="$2" ;;
      --size-cap) SIZE_CAP="$2" ;;
      --size-exclude) SIZE_EXCLUDE="$2" ;;
      --max-builders) MAX_BUILDERS="$2" ;;
      --max-open) MAX_OPEN="$2" ;;
      --max-rounds) MAX_ROUNDS="$2" ;;
      --require-repro) REPRO="$2" ;;
      --core-paths) CORE_PATHS="$2" ;;
      --decisions-log) die "--decisions-log is gone, since rulings are read from the owner's decision channel; drop it" ;;
      --check-runner) RUNNER="$2" RUNNER_GIVEN=1 ;;
      *) die "unknown option '$1'; the options are listed in the header of enroll.sh" ;;
    esac
    shift 2
  done
  [[ -n "$LEDGER" ]] || die "--ledger <file> is required; name a ledger file outside every repo, such as <project>/coord/ledger.jsonl"
}

check_count() {
  [[ -z "$2" || "$2" =~ ^[1-9][0-9]*$ ]] || die "$1 must be a whole number above 0, not '$2'"
}

check_strings() {
  [[ -z "$2" ]] && return 0
  printf '%s' "$2" | jq -e --argjson min "$3" 'type == "array" and length >= $min and all(.[]; type == "string")' \
    > /dev/null 2>&1 || die "$1 must be a JSON array of strings, such as '[\"scripts/check.sh\"]', not '$2'"
}

# Prints the branch checked out in the clone's main worktree, the first one git lists, so a run
# from a builder's linked worktree never makes its branch the shared target.
main_branch() {
  git -C "$REPO" worktree list --porcelain |
    awk 'NF == 0 { done = 1 } !done && $1 == "branch" { sub(/^refs\/heads\//, "", $2); print $2 }'
}

check_values() {
  check_strings --check "$CHECK" 1
  check_strings --size-exclude "$SIZE_EXCLUDE" 0
  check_count --size-cap "$SIZE_CAP"
  check_count --max-builders "$MAX_BUILDERS"
  check_count --max-open "$MAX_OPEN"
  check_count --max-rounds "$MAX_ROUNDS"
  check_strings --core-paths "$CORE_PATHS" 0
  case "$REPRO" in '' | on | off) ;; *) die "--require-repro is on or off, not '$REPRO'" ;; esac
  TARGET="${TARGET:-$(main_branch)}"
  [[ -n "$TARGET" ]] ||
    die "the main worktree of $REPO has no branch checked out, so the target is unknown; pass --target <branch>"
  git -C "$REPO" rev-parse --verify --quiet "refs/heads/$TARGET^{commit}" > /dev/null ||
    die "$TARGET is not a local branch in $REPO; pass --target with the branch agents merge into"
}

# Refuses both runner flags, a check runner given that is not valid or has a word in a worktree, and,
# with neither flag, an old config $1 that still holds check_runner, which would be dropped unseen.
check_runner_args() {
  [[ "$RUNNER_GIVEN" -eq 0 || "$NO_RUNNER" -eq 0 ]] || die "pass --check-runner or --no-check-runner, not both"
  if [[ "$RUNNER_GIVEN" -eq 1 ]]; then em_runner_valid "$REPO" "$RUNNER" --check-runner || exit 1; fi
  [[ "$RUNNER_GIVEN" -eq 1 || "$NO_RUNNER" -eq 1 || ! -e "$1" ]] || ! jq -e 'has("check_runner")' "$1" > /dev/null 2>&1 ||
    die "$1 still holds check_runner, which moved to check-runners.json beside the ledger, since any builder can write the config; pass --check-runner '<argv json>' to move it there, or --no-check-runner to drop it"
}

# Files or removes the check runner beside the ledger, as the flags say, then prints where it is.
file_runner() {
  local file now
  if [[ "$RUNNER_GIVEN" -eq 1 || "$NO_RUNNER" -eq 1 ]]; then em_runner_set "$REPO" "$RUNNER" || exit 1; fi
  file="$(em_runner_file "$REPO")" || exit 1
  now="$(em_runner_of "$REPO")" || exit 1
  if [[ -n "$now" ]]; then
    printf 'The check runner of this clone is %s, in %s, and each new launch fixes it for its reports.\n' "$now" "$file"
  else
    printf '%s names no check runner for this clone, so new launches report through heavy-slot.sh on this machine.\n' "$file"
  fi
}

# Refuses a ledger inside any git worktree or the temp folder, then creates its folder and sets LEDGER absolute.
place_ledger() {
  local dir near top
  [[ "$LEDGER" == /* ]] || LEDGER="$PWD/$LEDGER"
  [[ ! -d "$LEDGER" ]] || die "the ledger $LEDGER is a folder; name a file"
  dir="$(dirname "$LEDGER")"
  near="$dir"
  while [[ ! -d "$near" ]]; do near="$(dirname "$near")"; done
  top="$(git -C "$near" rev-parse --show-toplevel 2> /dev/null || true)"
  [[ -z "$top" ]] ||
    die "the ledger $LEDGER is inside the git worktree $top, where commits would carry it; put it in a records folder outside every repo"
  em_durable "$LEDGER" "the ledger $LEDGER" \
    "a durable records folder outside every repo, such as <project>/coord/ledger.jsonl" || exit 1
  mkdir -p "$dir" || die "can't create the ledger folder $dir"
  LEDGER="$(cd "$dir" && pwd -P)/$(basename "$LEDGER")"
}

# Sets GRANDFATHERED to a JSON array of {branch, tip} for the local branches not merged into the target.
list_open_branches() {
  local refs
  refs="$(git -C "$REPO" for-each-ref --no-merged "refs/heads/$TARGET" --format='%(refname) %(objectname)' refs/heads/)" ||
    die "git can't list the branches not merged into $TARGET in $REPO; read its error above"
  GRANDFATHERED="$(printf '%s' "$refs" | jq -Rnc \
    '[inputs | select(. != "") | split(" ") | {branch: (.[0] | ltrimstr("refs/heads/")), tip: .[1]}]')" ||
    die "jq could not build the grandfathered list"
}

# Prints how many grandfathered entries the existing config $1 holds, or nothing when it has none.
old_entries() {
  [[ -e "$1" ]] || return 0
  jq -r 'if (.grandfathered | type) == "array" then .grandfathered | length else empty end' "$1" 2> /dev/null || true
}

# Fills the review and core keys the flags left out: from the old config $1 when there is one, where
# a missing key stays missing, and else with what a new enrolment gets.
fill_review_keys() {
  local old o_rounds="" o_repro="" o_core=""
  if [[ ! -e "$1" ]]; then
    MAX_ROUNDS="${MAX_ROUNDS:-2}" REPRO="${REPRO:-on}"
    return 0
  fi
  if ! jq -e 'type == "object"' "$1" > /dev/null 2>&1; then
    MAX_ROUNDS="${MAX_ROUNDS:-2}" REPRO="${REPRO:-on}"
    printf 'enroll: warning: the old config %s could not be read, so its core paths, its grandfathered branches and any option not given now are lost; pass them again\n' "$1" >&2
    return 0
  fi
  old="$(jq -r '[(.max_rounds // ""), (if has("require_repro") then (if .require_repro then "on" else "off" end) else "" end),
    (if has("core_paths") then (.core_paths | tojson) else "" end)] | map(tostring) | join("\u001f")' "$1" 2> /dev/null)" || old=""
  IFS=$'\037' read -r o_rounds o_repro o_core <<< "$old"
  MAX_ROUNDS="${MAX_ROUNDS:-$o_rounds}" REPRO="${REPRO:-$o_repro}" CORE_PATHS="${CORE_PATHS:-$o_core}"
}

# Refuses a core path git can't read from the repo's root, and warns about one that matches no tracked
# file, since a branch on the path that was meant would then land in a batch.
check_core_paths() {
  local top p found
  [[ -n "$CORE_PATHS" ]] || return 0
  top="$(git -C "$REPO" rev-parse --show-toplevel)" || die "can't find the root of $REPO, which core paths are read from"
  while IFS= read -r p; do
    [[ "$p" != /* ]] || die "--core-paths holds '$p', but a core path is read from the repo's root, so drop its leading /"
    found="$(git -C "$top" ls-files -- "$p")" || die "git can't read the core path '$p', as its error above says"
    [[ -n "$found" ]] || printf 'enroll: warning: the core path %s matches no tracked file, so check its spelling\n' "$p" >&2
  done < <(printf '%s' "$CORE_PATHS" | jq -r '.[]')
}

write_config() {
  local cfg="$1" tmp="$1.tmp.$$"
  if ! jq -n --arg ledger "$LEDGER" --arg target "$TARGET" --arg check "$CHECK" --arg cap "$SIZE_CAP" \
    --arg exclude "$SIZE_EXCLUDE" --arg builders "$MAX_BUILDERS" --arg open "$MAX_OPEN" \
    --arg rounds "$MAX_ROUNDS" --arg repro "$REPRO" --arg core "$CORE_PATHS" --arg grand "$GRANDFATHERED" '
    def opt(key; value; f): if value == "" then {} else {(key): (value | f)} end;
    {v: 1, ledger: $ledger, target: $target}
    + opt("check"; $check; fromjson) + opt("size_cap"; $cap; tonumber)
    + opt("size_exclude"; $exclude; fromjson) + opt("max_builders"; $builders; tonumber)
    + opt("max_open"; $open; tonumber) + opt("max_rounds"; $rounds; tonumber)
    + opt("require_repro"; $repro; . == "on") + opt("core_paths"; $core; fromjson)
    + opt("grandfathered"; $grand; fromjson)' > "$tmp"; then
    rm -f "$tmp"
    die "jq could not build the config; read its error above"
  fi
  mv "$tmp" "$cfg" || die "can't write $cfg"
}

main() {
  local cfg old
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR
  parse "$@"
  cfg="$(em_config_path "$REPO")" || exit 1
  [[ ! -e "$cfg" || "$FORCE" -eq 1 ]] || die "$cfg already exists; pass --force to replace it"
  check_values
  check_runner_args "$cfg"
  place_ledger
  old="$(old_entries "$cfg")"
  if [[ "$GRANDFATHER" -eq 1 ]]; then
    list_open_branches
  elif [[ -n "$old" ]]; then
    GRANDFATHERED="$(jq -c .grandfathered "$cfg")" || die "jq could not read the grandfathered list in $cfg"
  fi
  fill_review_keys "$cfg"
  check_core_paths
  write_config "$cfg"
  printf 'Enrolled %s with target %s: wrote %s\n' "$REPO" "$TARGET" "$cfg"
  if [[ "$GRANDFATHER" -eq 1 ]]; then
    printf 'Grandfathered the local branches not merged into %s (%s)%s, so merge-reviewed.sh skips their ticket, size, round and report checks until that work lands.\n' \
      "$TARGET" "$(printf '%s' "$GRANDFATHERED" | jq length)" "${old:+, replacing $old earlier entries}"
  elif [[ -n "$old" ]]; then
    printf 'Kept the %s grandfathered entries from the old config; pass --grandfather-open to rebuild them.\n' "$old"
  fi
  file_runner
  printf 'Review stops after %s rounds, then 1 fix list and 1 verification pass, and a high %s.\n' "${MAX_ROUNDS:-3}" \
    "$([[ "$REPRO" == on ]] && printf 'needs a --repro file' || printf 'needs no --repro file')"
}

main "$@"
