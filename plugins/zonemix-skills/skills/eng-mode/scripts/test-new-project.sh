#!/usr/bin/env bash
# test-new-project.sh: contract test for new-project.sh and its templates, against scratch repos and
# scratch coordinator folders, all under one temp folder that lib/test-cases.sh removes, with
# ENG_MODE_DECISIONS_CMD naming lib/fake-decisions, which serves a scratch decisions log. It also fails when a quoted rule in a template no longer reads in the
# page it quotes, so the person who edits that page hears it, not the next new project.
# Usage: test-new-project.sh [path to new-project.sh, with lib/ beside it and templates/ beside its
# folder]. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # single-quoted strings are sh -c programs and jq filters
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"

NP="${1:-$SCRIPTS/new-project.sh}"
SK="$(cd "$(dirname "$NP")/.." && pwd)"
mkdir "$T/empty-home"
ENG_MODE_DECISIONS_CMD="$(jq -cn --arg f "$SCRIPTS/lib/fake-decisions" '[$f]')"
export ENG_MODE_DECISIONS_CMD FAKE_DECISIONS_LOG="$T/decisions-log.json"
printf '%s\n' '[{"id":"g-yes","project":"Demo","outcome":"approved","resolved":"2026-12-22T12:29:25Z"},
  {"id":"g-no","project":"Demo","outcome":"declined"}, {"id":"g-other","project":"Other","outcome":"approved"}]' \
  > "$FAKE_DECISIONS_LOG"
GATEJ='["scripts/check.sh","-q"]'

# quotes_hold: every {{quote:<path>|<text>}} in the templates reads in its page, compared with line
# breaks, leading spaces and comment marks taken out. Prints each miss with its rule and page.
quotes_hold() {
  local tpl path text src miss=0
  for tpl in "$SK"/templates/*.md; do
    while IFS=$'\t' read -r path text; do
      src="$(sed -e 's/^[[:space:]]*//' -e 's/^#[[:space:]]*//' "$SK/$path" 2> /dev/null | tr '\n' ' ' | tr -s ' ')" || src=""
      [[ "$src" == *"$text"* ]] && continue
      printf '%s quotes "%s", which %s no longer says\n' "templates/${tpl##*/}" "$text" "$SK/$path"
      miss=1
    done < <(jq -Rr '[scan("\\{\\{quote:([^|}]+)\\|([^}]*)\\}\\}")] | .[] | @tsv' "$tpl")
  done
  return "$miss"
}

# np <repo> <coord> [options]: new-project.sh for project Demo with the flags every run needs; later
# options win.
np() {
  local repo="$1" coord="$2"
  shift 2
  "$NP" --repo "$repo" --project Demo --gate "$GATEJ" --tests-run 'on the gate hosts' \
    --email t@example.invalid --commit-style 'Conventional Commits' --coord "$coord" "$@"
}
cfg() { printf '%s/.git/eng-mode.json\n' "$1"; }
sums() { find "$@" -type f -exec shasum {} + 2> /dev/null | sort; }

expect ok "every quoted rule still reads in the page it quotes" "" quotes_hold

R="$T/repo"
C="$T/coord"
new_repo "$R"
expect refused "a grant not in the log is refused, naming the command that files it" \
  'decisions add --project "Demo"' np "$R" "$C" --grant g-none
expect refused "a declined grant is refused, naming its outcome" "was declined, not approved" np "$R" "$C" --grant g-no
expect refused "a grant from another project is refused, naming that project" "belongs to project 'Other'" \
  np "$R" "$C" --grant g-other
expect refused "a missing --grant is refused" "--grant is required" np "$R" "$C"
expect refused "with the command unset no grant holds, and the refusal names both ways to set it" \
  "set ENG_MODE_DECISIONS_CMD, or write $T/empty-home/.config/eng-mode/decisions-command" \
  env -u ENG_MODE_DECISIONS_CMD HOME="$T/empty-home" "$NP" --repo "$R" --project Demo --gate "$GATEJ" \
  --tests-run 'on the gate hosts' --email t@example.invalid --commit-style 'Conventional Commits' --coord "$C" --grant g-yes
FAKE_DECISIONS_EXIT=3 expect refused "with the decision channel failing no grant holds, and the refusal names its status" \
  "exited 3" np "$R" "$C" --grant g-yes
for flag in gate tests-run email commit-style; do
  expect refused "a missing --$flag is refused" "--$flag is required" np "$R" "$C" --grant g-yes "--$flag" ''
done
expect refused "an --email with no @ is refused, naming it" "--email must be an address, not 'nobody'" \
  np "$R" "$C" --grant g-yes --email nobody
expect refused "a --gate that is an object, not an array, is refused" "--gate must be a JSON array of strings" \
  np "$R" "$C" --grant g-yes --gate '{"a":"scripts/check.sh"}'
for flag in repo project grant tests-run email commit-style target coord; do
  expect refused "a newline in --$flag is refused, naming it" "--$flag must be 1 line" \
    np "$R" "$C" --grant g-yes "--$flag" "a"$'\n'"- b"
done
expect refused "a carriage return in a value is refused, naming its flag" "--commit-style must be 1 line" \
  np "$R" "$C" --grant g-yes --commit-style "a"$'\r'"b"
expect refused "a newline in a --gate item is refused" "--gate items must hold no newline" \
  np "$R" "$C" --grant g-yes --gate '["scripts/check.sh\n- b"]'
expect refused "a backtick in a --gate item is refused" "--gate items must hold no newline, carriage return or backtick" \
  np "$R" "$C" --grant g-yes --gate '["scripts/check.sh`x`"]'
mkdir -p "$T/plain"
expect refused "a folder outside every repo is refused, naming the next step" \
  "$T/plain is not in a git repo; run git init there and commit once" np "$T/plain" "$C" --grant g-yes
truth "a refusal writes no folder and enrols nothing" test ! -e "$C" -a ! -e "$(cfg "$R")"

mkdir -p "$R/sub"
expect refused "a folder inside a repo is refused, naming it and the repo's top" "$R/sub is not the top of its repo, which is $R" \
  np "$R/sub" "$C" --grant g-yes
mkdir -p "$T/hold"
cp -R "$SK" "$T/hold/skill"
gitc -C "$T/hold" init -q -b main
commit_all "$T/hold" skill > /dev/null
expect refused "the repo that holds the skill is refused" "is the repo that holds this skill" \
  "$T/hold/skill/scripts/new-project.sh" --repo "$T/hold" --project Demo --grant g-yes --gate "$GATEJ" \
  --tests-run x --email t@example.invalid --commit-style x --coord "$T/ch"
new_repo "$T/other"
expect refused "a coordinator's folder inside a git repo is refused, naming the repo" \
  "is inside the git repo $T/other" np "$R" "$T/other/plans/coord" --grant g-yes
mkdir -p "$T/cl/briefs-elsewhere" "$T/cs"
ln -s "$T/cl/briefs-elsewhere" "$T/cs/briefs"
expect refused "a symlinked briefs folder is refused, naming it" "$T/cs/briefs is a symlink" np "$R" "$T/cs" --grant g-yes
mkdir -p "$T/cd"
ln -s "$T/nowhere" "$T/cd/RESUME.md"
expect refused "a dangling symlink at a file it would write is refused, naming it" "$T/cd/RESUME.md is a symlink" \
  np "$R" "$T/cd" --grant g-yes
ln -s "$T/cl" "$T/clink"
expect refused "a coordinator's folder that is a symlink is refused" "$T/clink is a symlink" np "$R" "$T/clink" --grant g-yes
mkdir -p "$T/cg"
ln -s "$T/ledger-elsewhere.jsonl" "$T/cg/ledger.jsonl"
expect refused "a symlinked ledger is refused, naming it" "$T/cg/ledger.jsonl is a symlink" np "$R" "$T/cg" --grant g-yes
truth "the refused places get nothing written and the repo is not enrolled" sh -c '[ -z "$(ls -A "$1/cl/briefs-elsewhere")" ] &&
  [ ! -e "$1/nowhere" ] && [ -L "$1/cd/RESUME.md" ] && [ ! -e "$1/ledger-elsewhere.jsonl" ] && [ ! -e "$1/cg/RESUME.md" ] && [ ! -e "$1/other/plans" ] && [ ! -e "$1/hold/.git/eng-mode.json" ] &&
  [ ! -e "$2" ]' sh "$T" "$(cfg "$R")"

expect ok "a full run with the grant approved succeeds" "No placeholder left in the 6 files written." \
  np "$R" "$C" --grant g-yes
cp "$T/out" "$T/full"
truth "it writes the resume, follow-ups, both briefs, the review file and the boundary file" test \
  -f "$C/RESUME.md" -a -f "$C/followups.md" -a -f "$C/briefs/builder-template.md" -a \
  -f "$C/briefs/reviewer-template.md" -a -f "$C/reviews/review-template.md" -a -f "$C/reviews/boundary-template.md"
same "it enrols the clone with the coordinator's ledger" "main $C/ledger.jsonl" \
  jq -r '"\(.target) \(.ledger)"' "$(cfg "$R")"
truth "no placeholder is left in any file it wrote" sh -c '! grep -rqF "{{" "$1"' sh "$C"
truth "the builder brief carries the rules filled for this project" sh -c 'f="$1/briefs/builder-template.md"
  grep -qF "\`scripts/check.sh -q\`" "$f" && grep -qF "Where tests run: on the gate hosts." "$f" &&
  grep -qF "Never wait on the CPU load" "$f" && grep -qF "it must print \`t@example.invalid\`" "$f" &&
  grep -qF "Here that is Conventional Commits." "$f" && grep -qF "The limit here is 400 added lines" "$f" &&
  grep -qF "$2/heavy-slot.sh run --" "$f" && grep -qF "## Read" "$f" &&
  grep -qF "it adds commits on top unless the coordinator or the owner asks for a rebase." "$f" &&
  grep -qF "It never amends or rebases pushed history unless the owner asks." "$f" &&
  grep -qF "test-only seams" "$f" && grep -qF -- "--label project=<project>" "$f" && grep -qF "For this slice:" "$f" &&
  ! grep -qF "## SAFETY" "$f"' sh "$C" "$(dirname "$NP")"
truth "the reviewer brief carries what a cold reviewer needs and no builder rule" sh -c 'f="$1/briefs/reviewer-template.md"
  grep -qF "Read only:" "$f" && grep -qF "writable scratch copy" "$f" && grep -qF "## Checklist" "$f" &&
  grep -qF "A high is a failure" "$f" && grep -qF "Severity follows the harm, never who triggers it." "$f" &&
  grep -qF "VERDICT: PASS" "$f" && grep -qF "Where tests run: on the gate hosts." "$f" &&
  grep -qF "Never wait on the CPU load" "$f" && ! grep -qF "## Rules" "$f" && ! grep -qF "Under 200 words" "$f"' sh "$C"
truth "it prints each step left, with where it is described" sh -c 'grep -qF "playbooks/new-repo.md" "$1" &&
  grep -qF "references/bootstrap.md" "$1" && grep -qF "Gate: build" "$1" && grep -qF "Signing:" "$1"' sh "$T/full"

sums "$C" "$(cfg "$R")" > "$T/before"
expect ok "a second run says nothing changed" "Nothing changed" np "$R" "$C" --grant g-yes
sums "$C" "$(cfg "$R")" > "$T/after"
same "a second run changes no file" "" diff "$T/before" "$T/after"

R2="$T/repo2"
new_repo "$R2"
git -C "$R2" branch feat
git -C "$R2" branch zeta
expect refused "a repo with several branches and no --target is refused, listing them" "has 3 branches (feat, main, zeta)" \
  np "$R2" "$T/c2" --grant g-yes
expect ok "--target names the target in a repo with several branches" "" np "$R2" "$T/c2" --grant g-yes --target main
same "the enrolment lands on the target named, not the first or last branch" "main" jq -r .target "$(cfg "$R2")"

R3="$T/repo3"
new_repo "$R3"
mkdir -p "$T/c3"
printf 'mine\n' > "$T/c3/RESUME.md"
expect ok "a run beside an existing file keeps it" "Kept $T/c3/RESUME.md, which exists." \
  np "$R3" "$T/c3" --grant g-yes --safety
same "the existing file keeps its content" "mine" cat "$T/c3/RESUME.md"
truth "--safety adds the SAFETY section, with the no-probe rule, to the builder brief" sh -c 'grep -qF "## SAFETY" "$1" &&
  grep -qF "sends any packet to a non-loopback address to prove a block" "$1" &&
  grep -qF "Nothing goes to a loopback port the agent does not hold, and there are no name lookups." "$1"' \
  sh "$T/c3/briefs/builder-template.md"

R4="$T/repo4"
new_repo "$R4"
expect refused "a value that leaves a placeholder is refused, naming it" "{{HOSTS}}" \
  np "$R4" "$T/c4" --grant g-yes --tests-run 'on the {{HOSTS}} pool'
truth "no file is written when a placeholder is left" test ! -e "$T/c4/RESUME.md"

R5="$T/repo5"
new_repo "$R5"
"$ENROLL" "$R5" --ledger "$T/l5/ledger.jsonl" --size-cap 250 > /dev/null
sums "$(cfg "$R5")" > "$T/before5"
expect ok "an enrolled clone is kept as it is" "Kept the enrolment" np "$R5" "$T/c5" --grant g-yes
sums "$(cfg "$R5")" > "$T/after5"
same "the enrolled clone's config is unchanged" "" diff "$T/before5" "$T/after5"
truth "the templates take the enrolled config's ledger and size cap" sh -c 'grep -qF "$1" "$2/RESUME.md" &&
  grep -qF "The limit here is 250 added lines" "$2/briefs/builder-template.md"' sh "$T/l5/ledger.jsonl" "$T/c5"

R6="$T/repo6"
new_repo "$R6"
expect ok "the coordinator's folder defaults to the project's plans folder" "" env HOME="$T/home" \
  "$NP" --repo "$R6" --project Demo --grant g-yes --gate "$GATEJ" --tests-run x \
  --email t@example.invalid --commit-style x
truth "the default folder is named for the project in lower case" test -f "$T/home/.claude/plans/demo/coord/RESUME.md"

finish 56
