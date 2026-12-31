#!/usr/bin/env bash
# new-project.sh: set up what every new project shares once the owner has granted it: the
# coordinator's folder, the clone's enrolment, and the project's brief, review and boundary
# templates, filled from templates/ beside this folder. It then prints the steps that differ by
# project, with where each is described, and stops.
# Usage: new-project.sh --repo <path> --project <name> --grant <decision-id> --gate '<argv json>'
#          --tests-run '<where tests run>' --email <address> --commit-style '<text>'
#          [--safety] [--target <branch>] [--coord <folder>]
# It goes on only when the owner's decision channel holds <decision-id> approved under <name>, read as
# review-round.sh open --ruling reads it. --gate is the done-check builders run, --email the
# identity builders commit as, and --commit-style the repo's commit convention. A value the briefs
# take must be 1 line, and a --gate item holds no backtick. --safety adds the
# SAFETY section, for a project whose work touches guards, networks or sandboxes. --target is
# required when the repo has more than 1 branch, local or remote, and the clone is not yet enrolled.
# --repo must be the top of a repo other than the one holding this skill. The coordinator's folder,
# by default $HOME/.claude/plans/<name in lower case>/coord, must sit outside every git repo, and
# neither it nor any folder or file it would write there may be a symlink. An enrolled clone is
# left as it is, and its config's target, ledger and size cap fill the templates. A file that
# exists is never overwritten, and a file with any {{...}} left after filling is not written.
# Each {{quote:<path>|<text>}} in a template becomes <text>; test-new-project.sh checks that each
# still reads in that file of the skill. Exits 0 when done or when nothing was left to change, and
# 1 on a refusal, naming its cause.
# shellcheck disable=SC2016 # single-quoted strings are jq filters and printf formats with backticks
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")/lib/eng-mode-lib.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL="$(dirname "$SCRIPTS")"
REPO="" PROJECT="" GRANT="" GATE="" TESTS_RUN="" EMAIL="" COMMIT_STYLE="" SAFETY=0
TARGET="" COORD="" VALS="" STAGE="" LEDGER="" SIZE_CAP="" CHECK="" TO_WRITE=() CHANGED=0
TEMPLATE_DESTS=(resume.md:RESUME.md followups.md:followups.md builder-brief.md:briefs/builder-template.md
  reviewer-brief.md:briefs/reviewer-template.md review.md:reviews/review-template.md
  boundary.md:reviews/boundary-template.md)

die() {
  [[ -z "$STAGE" ]] || rm -rf "$STAGE"
  em_die new-project "$*"
}

parse() {
  while [[ $# -gt 0 ]]; do
    [[ "$1" == --safety ]] && { SAFETY=1; shift; continue; }
    [[ $# -ge 2 && "$2" != --* ]] || die "$1 needs a value, not '${2:-}'; the options are in the header of new-project.sh"
    case "$1" in
      --repo) REPO="$2" ;;
      --project) PROJECT="$2" ;;
      --grant) GRANT="$2" ;;
      --gate) GATE="$2" ;;
      --tests-run) TESTS_RUN="$2" ;;
      --email) EMAIL="$2" ;;
      --commit-style) COMMIT_STYLE="$2" ;;
      --target) TARGET="$2" ;;
      --coord) COORD="$2" ;;
      *) die "unknown option '$1'; the options are in the header of new-project.sh" ;;
    esac
    shift 2
  done
}

need() {
  [[ -n "$2" ]] || die "$1 is required: $3"
}

# Refuses a newline or carriage return in a flag value the briefs are filled with, since it would
# add lines to them. --gate is checked item by item in check_flags.
one_line() {
  local pair name
  for pair in --repo:REPO --project:PROJECT --grant:GRANT --tests-run:TESTS_RUN \
    --email:EMAIL --commit-style:COMMIT_STYLE --target:TARGET --coord:COORD; do
    name="${pair#*:}"
    [[ "${!name}" != *[$'\n\r']* ]] ||
      die "${pair%%:*} must be 1 line, with no newline or carriage return, since the briefs are filled with it"
  done
}

check_flags() {
  need --repo "$REPO" "the top of the clone the project's agents build in"
  need --project "$PROJECT" "the project's name in the decisions inbox"
  need --grant "$GRANT" "the ID of the decision in which the owner approved starting this project"
  need --gate "$GATE" "the done-check builders run, as a JSON array such as '[\"scripts/check.sh\"]'; new-project.sh can't know it"
  need --tests-run "$TESTS_RUN" "where this project's tests run, such as 'on the remote gate hosts, never on the laptop'; new-project.sh can't know it"
  need --email "$EMAIL" "the address builders commit as; new-project.sh can't know it"
  need --commit-style "$COMMIT_STYLE" "the repo's commit convention, such as 'Conventional Commits'; new-project.sh can't know it"
  one_line
  printf '%s' "$GATE" | jq -e 'type == "array" and length > 0 and all(.[]; type == "string")' > /dev/null 2>&1 ||
    die "--gate must be a JSON array of strings, such as '[\"scripts/check.sh\"]', not '$GATE'"
  printf '%s' "$GATE" | jq -e 'all(.[]; test("[\n\r`]") | not)' > /dev/null ||
    die "--gate items must hold no newline, carriage return or backtick, since the briefs quote the gate in backticks on 1 line"
  [[ "$EMAIL" == ?*@?* ]] || die "--email must be an address, not '$EMAIL'"
}

# Refuses a --repo that is not the top of its repo, or that shares its git folder with this skill.
check_repo() {
  local here top mine
  here="$(cd "$REPO" 2> /dev/null && pwd -P)" || die "--repo $REPO is not a folder"
  top="$(git -C "$here" rev-parse --show-toplevel 2> /dev/null)" || die "--repo $REPO is not in a git repo; run git init there and commit once, or pass the top of the project's clone"
  top="$(cd "$top" && pwd -P)"
  [[ "$here" == "$top" ]] ||
    die "--repo $here is not the top of its repo, which is $top; pass the top of the project's own repo"
  REPO="$top"
  mine="$(git -C "$SKILL" rev-parse --path-format=absolute --git-common-dir 2> /dev/null || true)"
  [[ -z "$mine" || "$(cd "$mine" && pwd -P)" != "$(cd "$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)" && pwd -P)" ]] ||
    die "$REPO is the repo that holds this skill ($SKILL); new-project.sh sets up other projects only"
}

# Refuses a coordinator's folder inside a git repo, or with a symlink where it would write.
check_coord() {
  local slug near top p
  if [[ -z "$COORD" ]]; then
    slug="$(printf '%s' "$PROJECT" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-//; s/-$//')"
    [[ -n "$slug" ]] || die "--project '$PROJECT' has no letter or digit to name its folder; pass --coord <folder>"
    COORD="$HOME/.claude/plans/$slug/coord"
  fi
  [[ "$COORD" == /* ]] || COORD="$PWD/$COORD"
  [[ ! -L "$COORD" ]] || die "the coordinator's folder $COORD is a symlink; name a real folder"
  near="$COORD"
  while [[ ! -d "$near" ]]; do near="$(dirname "$near")"; done
  COORD="$(cd "$near" && pwd -P)${COORD#"$near"}"
  top="$(git -C "$near" rev-parse --show-toplevel 2> /dev/null || true)"
  [[ -z "$top" ]] ||
    die "the coordinator's folder $COORD is inside the git repo $top, where commits would carry it; put it outside every repo"
  for p in briefs reviews ledger.jsonl "${TEMPLATE_DESTS[@]#*:}"; do
    [[ ! -L "$COORD/$p" ]] ||
      die "$COORD/$p is a symlink, and new-project.sh never writes through or replaces one; remove it or pass another --coord"
  done
}

file_cmd() {
  printf 'decisions add --project "%s" --reason scope --title "Start %s with the eng-mode new-project setup?" --why "<why>" --pick "Yes" --source "<harness (session id)>"' "$PROJECT" "$PROJECT"
}

grant_holds() {
  local rec outcome project
  rec="$(em_decision_record "$GRANT")" || die "decision $GRANT can't be read, so no grant holds; read the reason above"
  [[ -n "$rec" ]] ||
    die "decision $GRANT is not in the owner's decision channel, so the owner has not granted $PROJECT. If they approved it, run decisions resolve --project \"$PROJECT\" first. Else file it with: $(file_cmd)"
  outcome="$(printf '%s' "$rec" | jq -r '.outcome // "unanswered"')"
  project="$(printf '%s' "$rec" | jq -r '.project // ""')"
  [[ "$outcome" == approved ]] ||
    die "decision $GRANT was $outcome, not approved, so it grants nothing; ask again with: $(file_cmd)"
  [[ "$(printf '%s' "$project" | tr '[:upper:]' '[:lower:]')" == "$(printf '%s' "$PROJECT" | tr '[:upper:]' '[:lower:]')" ]] ||
    die "decision $GRANT belongs to project '$project', not '$PROJECT', so it grants nothing here; file one for $PROJECT with: $(file_cmd)"
}

# Sets TARGET for a clone not yet enrolled: the 1 branch it has, else the one --target names.
pick_target() {
  local names n
  names="$({ git -C "$REPO" for-each-ref --format='%(refname:lstrip=2)' refs/heads
    git -C "$REPO" for-each-ref --format='%(refname:lstrip=3)' refs/remotes; } | awk '$0 != "HEAD"' | sort -u)"
  n="$(printf '%s' "$names" | awk 'END { print NR }')"
  [[ -n "$TARGET" || "$n" -ne 0 ]] || die "$REPO has no branch yet; commit once, then rerun"
  [[ -n "$TARGET" || "$n" -eq 1 ]] ||
    die "$REPO has $n branches ($(printf '%s' "$names" | paste -sd, - | sed 's/,/, /g')), so the target is unknown; pass --target <branch> with the branch agents land on"
  TARGET="${TARGET:-$names}"
}

enrol() {
  local cfg
  cfg="$(em_config_path "$REPO")" || exit 1
  if [[ -f "$cfg" ]]; then
    printf 'Kept the enrolment in %s.\n' "$cfg"
  else
    pick_target
    "$SCRIPTS/enroll.sh" "$REPO" --ledger "$COORD/ledger.jsonl" --target "$TARGET" ||
      die "enroll.sh refused $REPO; read its message above"
    CHANGED=1
  fi
  TARGET="$(em_config "$REPO" .target)" || exit 1
  LEDGER="$(em_ledger "$REPO")" || exit 1
  SIZE_CAP="$(em_config "$REPO" .size_cap)" || exit 1
  CHECK="$(em_config "$REPO" '.check // empty | join(" ")')" || exit 1
}

set_values() {
  VALS="$(jq -n --arg PROJECT "$PROJECT" --arg REPO "$REPO" --arg TARGET "$TARGET" --arg GRANT "$GRANT" \
    --arg GATE "$(printf '%s' "$GATE" | jq -r 'join(" ")')" --arg TESTS_RUN "$TESTS_RUN" \
    --arg EMAIL "$EMAIL" --arg COMMIT_STYLE "$COMMIT_STYLE" --arg SIZE_CAP "$SIZE_CAP" --arg COORD "$COORD" \
    --arg LEDGER "$LEDGER" --arg SCRIPTS "$SCRIPTS" '$ARGS.named')"
}

# Prints template $1 with each {{quote:<path>|<text>}} replaced by its text and each {{KEY}} by its
# value, in 1 pass, so a value is never filled in turn.
render() {
  jq -Rjs --argjson v "$VALS" 'gsub("\\{\\{quote:[^|}]+\\|(?<t>[^}]*)\\}\\}"; .t)
    | gsub("\\{\\{(?<k>[A-Z_]+)\\}\\}"; $v[.k] // "{{\(.k)}}")' "$1"
}

# add_block <KEY> <template>: renders the template and adds it to VALS as KEY.
add_block() {
  local text
  text="$(render "$SKILL/templates/$2")" || die "can't fill templates/$2"
  VALS="$(printf '%s' "$VALS" | jq --arg k "$1" --arg t "$text" '. + {($k): $t}')"
}

plan_files() {
  local pair
  for pair in "${TEMPLATE_DESTS[@]}"; do
    if [[ -e "$COORD/${pair#*:}" ]]; then
      printf 'Kept %s, which exists.\n' "$COORD/${pair#*:}"
    else
      TO_WRITE+=("$pair")
    fi
  done
}

# Fills every planned file into a stage folder, refuses if any {{...}} is left, then moves them in.
write_files() {
  local pair left
  [[ "${#TO_WRITE[@]}" -gt 0 ]] || return 0
  add_block RUNS runs.md
  add_block RULES rules.md
  VALS="$(printf '%s' "$VALS" | jq '. + {SAFETY: ""}')"
  [[ "$SAFETY" -eq 0 ]] || add_block SAFETY safety.md
  STAGE="$(mktemp -d "${TMPDIR:-/tmp}/new-project.XXXXXX")"
  for pair in "${TO_WRITE[@]}"; do
    mkdir -p "$STAGE/$(dirname "${pair#*:}")"
    render "$SKILL/templates/${pair%%:*}" > "$STAGE/${pair#*:}" || die "can't fill templates/${pair%%:*}"
  done
  left="$(cd "$STAGE" && grep -rnoE '\{\{[^}]*\}\}' . | sed 's#^\./##' || true)"
  [[ -z "$left" ]] || die "these placeholders were left unfilled, so no file was written: $(printf '%s' "$left" | paste -sd' ' -)"
  for pair in "${TO_WRITE[@]}"; do
    mkdir -p "$COORD/$(dirname "${pair#*:}")"
    mv "$STAGE/${pair#*:}" "$COORD/${pair#*:}"
    printf 'Wrote %s.\n' "$COORD/${pair#*:}"
  done
  rm -rf "$STAGE"
  STAGE=""
  CHANGED=1
  printf 'No placeholder left in the %s files written.\n' "${#TO_WRITE[@]}"
}

print_left() {
  printf '\nLeft for you, since each differs by project and nothing here scripts it:\n'
  printf -- '- Harness: the steps in %s/playbooks/new-repo.md, "Steps".\n' "$SKILL"
  printf -- '- First hour: the checks in %s/references/bootstrap.md, "The steps".\n' "$SKILL"
  printf -- '- Gate: build `%s` so it runs %s, as %s/references/integration.md says in "Size and gates".\n' \
    "$(printf '%s' "$GATE" | jq -r 'join(" ")')" "$TESTS_RUN" "$SKILL"
  [[ -n "$CHECK" ]] ||
    printf -- '- Stop check: the clone has no check, so on-stop.sh runs none; see %s/references/launches.md, "The stop check".\n' "$SKILL"
  printf -- '- Signing: who signs and when, in %s/worker.md, "Git and publishing".\n' "$SKILL"
}

main() {
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR
  parse "$@"
  check_flags
  check_repo
  check_coord
  grant_holds
  enrol
  mkdir -p "$COORD" || die "can't create the coordinator's folder $COORD"
  set_values
  plan_files
  write_files
  [[ "$CHANGED" -eq 1 ]] || printf 'Nothing changed: %s is enrolled and every file in %s exists.\n' "$REPO" "$COORD"
  print_left
}

main "$@"
