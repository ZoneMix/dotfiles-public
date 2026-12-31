#!/usr/bin/env bash
# review-round.sh: the only way to open a code-review round on a ticket, so a review loop stops at
# the clone's max_rounds, one fixed fix list and one verification pass, and the merge gate finds
# each round. max_rounds is 2 in a clone enroll.sh enrolled anew, and 3 where the config has no key.
# Usage: review-round.sh open --repo R --ticket T --tip SHA [--ruling <decision-id>]
#        review-round.sh record --repo R --ticket T --round N --reviewer X --classes 'a,b'
#          --high N --medium N --low N --verdict PASS|FAIL --tip SHA [--repro FILE]
#        review-round.sh land --repo R --ticket T --tip L --reviewer X --high N --medium N --low N
#          --verdict PASS|FAIL
#        review-round.sh boundary|fix-list --repo R --ticket T --file F
#        review-round.sh check --repo R --ticket T --class C --commit SHA
#        review-round.sh redesign --repo R --ticket T --class C --file F
# Every subcommand also takes --agent NAME (default coordinator) and appends one line to the
# enrolled repo's ledger. open prints "round=N mode=review" or "mode=verification". It refuses
# while the previous round has no review line, from round 1 while the ticket's newest recorded boundary file does not exist,
# after max_rounds rounds with no fix list after the last of them, once the fix list's one verification
# round has opened, while a checklist class found in two rounds has no check or redesign after its
# latest round and no fix list after that round opened, and when the last two rounds' highs did not shrink, the later above 0,
# and there is no fix list.
# --ruling, approved in the owner's decision channel and used once, opens one round past the last four.
# record adds one review line per reviewer to the ticket's newest round, and refuses a second line
# from the same reviewer. A round's highs are the largest among its lines, and merge-reviewed.sh
# passes a round only when every line passes. Where the config sets require_repro, as a new
# enrolment does, a review with a high is refused without --repro, a file with a "$ <command>" line
# that was run and at least 1 line of what it printed after it. Any --repro given is checked that
# way, kept as repros/<sha256>.txt beside the ledger, and named in the review line.
# land records a reviewer's review of a land branch's tip L, which merge-reviewed.sh needs to land
# it. It refuses unless the ticket's newest round passed at a tip L holds, or L holds an unlanded
# grandfathered tip, and refuses a second line from the same reviewer for L. It opens no round.
# A class is an ID from the "- <id>: <text>" lines under "## Checklist" in the ticket's newest
# boundary file, or other:<text>; check and redesign also take a class the ticket's reviews hold.
# fix-list is refused unless the max_rounds stop or the highs stop applies to the ticket now,
# and once the verification round has opened it is refused with that stop's message.
# boundary refuses a file with no checklist ID, or no "Callers that keep the answer: " or "Choices made after the critique: " line with a value, none included, that is not blank or a <placeholder>, or a path that holds a newline.
# shellcheck disable=SC2016 # single-quoted strings are jq filters
set -euo pipefail
RULES="$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")/lib"
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$RULES/eng-mode-lib.sh"
# shellcheck source=SCRIPTDIR/lib/review-round-repro.sh
. "$RULES/review-round-repro.sh"

CMD="" LEDGER="" LOCKED=0 STOPS="" CK_FILE="" CK_IDS=""
ROUND="" MODE="" UNRECORDED="" BOUND=""
OPT_repo="" OPT_ticket="" OPT_tip="" OPT_ruling="" OPT_agent="coordinator" OPT_round=""
OPT_reviewer="" OPT_classes="" OPT_high="" OPT_medium="" OPT_low="" OPT_verdict="" OPT_file=""
OPT_class="" OPT_commit="" OPT_repro="" REPRO="" REPRO_SHA=""

die() {
  em_die review-round "$*"
}

say() {
  printf 'review-round: %s\n' "$*" >&2
}

release() {
  if [[ "$LOCKED" -eq 1 ]]; then em_ledger_unlock "$LEDGER" || true; fi
}
trap release EXIT

lock() {
  em_ledger_lock "$LEDGER" || exit 1
  LOCKED=1
}

# parse "<option names>" ARGS...: sets OPT_<name> from each --name value pair.
parse() {
  local allowed=" $1 agent repo ticket " key
  shift
  while [[ $# -gt 0 ]]; do
    key="${1#--}"
    [[ "$1" == --* && "$allowed" == *" $key "* ]] ||
      die "$CMD takes no option '$1'; the header of review-round.sh lists its options"
    [[ $# -ge 2 ]] || die "$1 needs a value"
    printf -v "OPT_$key" '%s' "$2"
    shift 2
  done
}

# need NAME...: refuses when any of the options --NAME is missing or empty, then loads the ledger.
need() {
  local k v
  for k in agent repo ticket "$@"; do
    v="OPT_$k"
    [[ -n "${!v}" ]] || die "$CMD needs --$k; the header of review-round.sh lists its options"
  done
  LEDGER="$(em_ledger "$OPT_repo")" || exit 1
}

# whole NAME: refuses an --NAME that is not a whole number, and drops its leading zeros.
whole() {
  local v="OPT_$1"
  [[ "${!v}" =~ ^[0-9]+$ ]] || die "--$1 must be a whole number, not '${!v}'"
  printf -v "$v" '%s' "$((10#${!v}))"
}

commit_of() {
  git -C "$OPT_repo" rev-parse --verify --quiet "$1^{commit}" 2> /dev/null ||
    die "$1 is not a commit in $OPT_repo; pass a commit ID, such as the output of git -C $OPT_repo rev-parse <branch>"
}

abs_file() {
  [[ -f "$1" ]] || die "the file $1 does not exist; write it first, then pass its path"
  printf '%s/%s\n' "$(cd "$(dirname "$1")" && pwd -P)" "$(basename "$1")"
}

checklist_ids() {
  awk '{ sub(/\r$/, "") } /^##? / { on = ($0 ~ /^## Checklist[[:space:]]*$/); next }
    on && /^- [A-Za-z0-9_-]+: ./ { sub(/^- /, ""); sub(/:.*/, ""); print }' "$1"
}

append_line() {
  local line
  line="$(jq -nc --arg e "$1" --arg a "$OPT_agent" --arg t "$OPT_ticket" --argjson x "$2" \
    '{event: $e, agent: $a, ticket: $t} + $x')" || die "jq could not build the $1 line"
  em_ledger_append "$LEDGER" "$line" || exit 1
}

load_checklist() {
  CK_FILE="$(em_ledger_query "$LEDGER" \
    'map(select(.event == "boundary" and .ticket == $t)) | last | .file // empty' -r --arg t "$OPT_ticket")"
  [[ -z "$CK_FILE" || -f "$CK_FILE" ]] ||
    die "the boundary file $CK_FILE recorded for $OPT_ticket no longer exists; restore it, or record a new one with review-round.sh boundary --repo $OPT_repo --ticket $OPT_ticket --file <file>"
  CK_IDS=""
  [[ -z "$CK_FILE" ]] || CK_IDS="$(checklist_ids "$CK_FILE" | tr '\n' ' ')"
}

class_ok() {
  [[ "$1" != *$'\n'* ]] || die "a class can't hold a newline; separate classes with commas"
  case "$1" in
    other:?*) return 0 ;;
    other:) die "the class 'other:' has no text; write other:<text>, a short name for the premise that failed" ;;
  esac
  [[ "$1" != *[[:space:]]* ]] ||
    die "the class '$1' holds whitespace; a checklist ID is letters, digits, - and _, and free text goes in other:<text>"
  [[ -n "$CK_FILE" ]] ||
    die "no boundary is recorded for $OPT_ticket, so '$1' is not a checklist ID; use other:<text>, or record one with review-round.sh boundary --repo $OPT_repo --ticket $OPT_ticket --file <file>"
  [[ " $CK_IDS" == *" $1 "* ]] ||
    die "the class '$1' is neither an ID on the checklist in $CK_FILE (${CK_IDS% }) nor other:<text>; use one of those"
}

# class_array <a,b>: the comma-separated classes, trimmed and checked, as a JSON array.
class_array() {
  local c list=""
  load_checklist
  while IFS= read -r -d , c; do
    c="${c#"${c%%[![:space:]]*}"}"
    c="${c%"${c##*[![:space:]]}"}"
    [[ -n "$c" ]] || continue
    class_ok "$c"
    list="$list$c"$'\n'
  done < <(printf '%s,' "$1")
  printf '%s' "$list" | jq -Rsc 'split("\n") | map(select(. != ""))'
}

one_class() {
  local reviewed
  [[ "$OPT_class" != *,* ]] || die "--class takes one class, not the list '$OPT_class'"
  reviewed="$(em_ledger_query "$LEDGER" 'any(.[]; .event == "review" and .ticket == $t and any(.classes[]; . == $c))' \
    -r --arg t "$OPT_ticket" --arg c "$OPT_class")"
  [[ "$reviewed" == true ]] || class_array "$OPT_class" > /dev/null
}

# first_stops: the refusals no ruling passes, an unrecorded round and a missing boundary.
first_stops() {
  local r="--repo $OPT_repo --ticket $OPT_ticket"
  [[ -z "$UNRECORDED" ]] ||
    die "round $UNRECORDED of $OPT_ticket was opened and never recorded; record its result first with review-round.sh record $r --round $UNRECORDED --reviewer <name> --classes '<ids>' --high N --medium N --low N --verdict PASS|FAIL --tip <tip>"
  [[ -n "$BOUND" ]] ||
    die "round $ROUND of $OPT_ticket needs a review boundary first, and none is recorded; run review-round.sh boundary $r --file <file> on a file written from eng-mode's templates/boundary.md, which holds the checklist and the callers and choices lines boundary needs. No ruling waives this"
  [[ -f "$BOUND" ]] ||
    die "the boundary file $BOUND recorded for $OPT_ticket no longer exists, so round $ROUND can't open; restore it, or record a new one with review-round.sh boundary $r --file <file>. No ruling waives this"
}

# nth_round N and n_rounds N: a round count as the messages write it.
nth_round() {
  case "$1" in 1) printf 'the first' ;; 2) printf 'the second' ;; 3) printf 'the third' ;; *) printf 'round %s' "$1" ;; esac
}
n_rounds() {
  case "$1" in 1) printf 'one round' ;; 2) printf 'two rounds' ;; 3) printf 'three rounds' ;; *) printf '%s rounds' "$1" ;; esac
}

stop_message() {
  local r="--repo $OPT_repo --ticket $OPT_ticket" t="$OPT_ticket"
  case "$1" in
    stop2) printf '%s' "rounds $2 of $t are recorded with no fix list after $(nth_round "$3"); write the fixed fix list and run review-round.sh fix-list $r --file <file>, and the next round is its one verification pass" ;;
    stop3) printf '%s' "the fix list's one verification pass, round $2, has opened, so review of $t is over and new findings are follow-ups; landing $t needs that round's PASS or a rounds ruling from the owner, and a redesign continues under a new ticket, recorded here with review-round.sh redesign $r --class <class> --file <brief>" ;;
    stop4) printf '%s' "class $2 was found in rounds $3 of $t with no check, redesign or fix list after round $4; move it to a check and run review-round.sh check $r --class $2 --commit <sha>, or write a smaller redesign brief and run review-round.sh redesign $r --class $2 --file <brief>" ;;
    stop5) printf '%s' "rounds $2 and $4 of $t found highs that did not shrink ($3, then $5); write a fixed fix list and run review-round.sh fix-list $r --file <file>" ;;
  esac
}

# Prints the clone's max_rounds, refusing a config that holds anything but a whole number above 0.
round_cap() {
  local cap
  cap="$(em_config "$OPT_repo" .max_rounds)" || exit 1
  [[ "$cap" =~ ^[1-9][0-9]*$ ]] ||
    die "max_rounds in $(em_config_path "$OPT_repo") is '$cap', not a whole number above 0; set it with enroll.sh $OPT_repo --ledger $LEDGER --force --max-rounds N"
  printf '%s\n' "$cap"
}

state_rows() {
  local cap
  cap="$(round_cap)" || exit 1
  em_ledger_query "$LEDGER" 'include "review-round"; open_rows($t; $cap)' -r -L "$RULES" --arg t "$OPT_ticket" \
    --argjson cap "$cap" || die "jq could not read the ledger $LEDGER"
}

# read_state: sets ROUND, MODE, UNRECORDED and BOUND, warns on repeated other: classes, applies
# the first stops and collects the rest in STOPS.
read_state() {
  local state kind a b c d
  state="$(state_rows)"
  while IFS=$'\037' read -r kind a b c d; do
    case "$kind" in
      head)
        ROUND="$a" MODE="$b" UNRECORDED="$c" BOUND="$d"
        first_stops
        ;;
      warn) say "warning: $a was found in rounds $b of $OPT_ticket; if it is one premise, give it an ID on the boundary checklist" ;;
      stop*) STOPS="${STOPS}review-round: $(stop_message "$kind" "$a" "$b" "$c" "$d")"$'\n' ;;
    esac
  done < <(printf '%s\n' "$state")
}

ruling_holds() {
  local rec outcome used
  rec="$(em_decision_record "$OPT_ruling")" ||
    die "ruling $OPT_ruling can't be checked, so it does not hold; read the reason above"
  outcome="$(printf '%s' "$rec" | jq -r '.outcome // "unanswered"')"
  [[ "$outcome" == approved ]] ||
    die "ruling $OPT_ruling does not hold, since the owner's decision channel shows decision $OPT_ruling as ${outcome:-not there}, not approved; wait for the owner's answer, or ask with decisions add"
  used="$(em_ledger_query "$LEDGER" \
    'map(select(.event == "review-open" and .ruling == $id)) | first | values | "\(.ticket) round \(.round)"' \
    -r --arg id "$OPT_ruling")"
  [[ -z "$used" ]] || die "ruling $OPT_ruling already opened $used, and a ruling opens one round; ask the owner for a new one"
}

cmd_open() {
  local tip ruling=""
  parse "tip ruling" "$@"
  need tip
  tip="$(commit_of "$OPT_tip")"
  lock
  read_state
  if [[ -n "$STOPS" && -z "$OPT_ruling" ]]; then
    printf '%s' "$STOPS" >&2
    die "to open round $ROUND past these stops anyway, ask the owner and pass --ruling <decision-id> once it is approved"
  elif [[ -n "$STOPS" ]]; then
    ruling_holds
    ruling="$OPT_ruling"
    say "ruling $ruling opens round $ROUND past these stops:"
    printf '%s' "$STOPS" >&2
  elif [[ -n "$OPT_ruling" ]]; then
    say "no stop applies to round $ROUND, so ruling $OPT_ruling was not used"
  fi
  append_line review-open "$(jq -nc --argjson r "$ROUND" --arg m "$MODE" --arg tip "$tip" --arg ruling "$ruling" \
    '{round: $r, mode: $m, tip: $tip} + (if $ruling == "" then {} else {ruling: $ruling} end)')"
  printf 'round=%s mode=%s\n' "$ROUND" "$MODE"
}

counts_ok() {
  whole high
  whole medium
  whole low
  case "$OPT_verdict" in PASS | FAIL) ;; *) die "--verdict must be PASS or FAIL, not '$OPT_verdict'" ;; esac
  [[ "$OPT_verdict" == FAIL || "$OPT_high" -eq 0 ]] ||
    die "a PASS verdict can't carry $OPT_high high findings; record FAIL, or have the reviewer settle the highs"
}

cmd_record() {
  local tip classes opened recorded newest
  parse "round reviewer classes high medium low verdict tip repro" "$@"
  need round reviewer high medium low verdict tip
  whole round
  [[ "$OPT_round" -ge 1 ]] || die "--round must be 1 or more, not $OPT_round"
  counts_ok
  tip="$(commit_of "$OPT_tip")"
  classes="$(class_array "$OPT_classes")"
  [[ "$classes" != "[]" || $((OPT_high + OPT_medium + OPT_low)) -eq 0 ]] ||
    die "the round found $OPT_high high, $OPT_medium medium and $OPT_low low findings but --classes names none; name each finding's class, a checklist ID or other:<text>"
  check_repro
  lock
  IFS=$'\037' read -r opened recorded newest < <(em_ledger_query "$LEDGER" '
    map(select(.ticket == $t)) | (map(select(.event == "review-open")) | last | .round // "") as $newest
    | map(select(.round == $n))
    | [(map(select(.event == "review-open")) | first | .tip // ""),
       (map(select(.event == "review" and .reviewer == $x)) | length), $newest]
    | map(tostring) | join("\u001f")' -r --arg t "$OPT_ticket" --argjson n "$OPT_round" --arg x "$OPT_reviewer")
  [[ -n "$opened" ]] ||
    die "round $OPT_round of $OPT_ticket was never opened; open it with review-round.sh open --repo $OPT_repo --ticket $OPT_ticket --tip <tip>, which numbers it"
  [[ "$opened" == "$tip" ]] ||
    die "round $OPT_round of $OPT_ticket opened at $opened, but --tip is $tip; record the tip the round opened at, since that is the one reviewed"
  [[ "$recorded" -eq 0 ]] ||
    die "round $OPT_round of $OPT_ticket is already recorded by $OPT_reviewer, and a reviewer's result is final; open the next round, or record another reviewer's review under its own --reviewer"
  [[ "$newest" == "$OPT_round" ]] ||
    die "round $OPT_round of $OPT_ticket is no longer its newest round, since round $newest has opened; a review line goes on the newest round only"
  append_line review "$(jq -nc --argjson n "$OPT_round" --arg x "$OPT_reviewer" --argjson c "$classes" \
    --argjson h "$OPT_high" --argjson m "$OPT_medium" --argjson l "$OPT_low" --arg v "$OPT_verdict" --arg tip "$tip" \
    --argjson repro "$(repro_fields)" \
    '{round: $n, reviewer: $x, classes: $c, counts: {high: $h, medium: $m, low: $l}, verdict: $v, tip: $tip} + $repro')"
  printf 'recorded round %s of %s: %s\n' "$OPT_round" "$OPT_ticket" "$OPT_verdict"
}

# True when commit $1 holds a tip this clone's config grandfathers that has not landed on its target.
holds_grandfathered() {
  local target g
  target="$(em_config "$OPT_repo" .target)" || exit 1
  while IFS= read -r g; do
    if git -C "$OPT_repo" merge-base --is-ancestor "$g" "$1" 2> /dev/null &&
      ! git -C "$OPT_repo" merge-base --is-ancestor "$g" "refs/heads/$target" 2> /dev/null; then return 0; fi
  done < <(em_config "$OPT_repo" '(.grandfathered // []) | if type == "array" then .[] | objects | .tip // empty else empty end')
  return 1
}

cmd_land() {
  local tip at passed dup
  parse "tip reviewer high medium low verdict repro" "$@"
  need tip reviewer high medium low verdict
  counts_ok
  tip="$(commit_of "$OPT_tip")"
  check_repro
  lock
  IFS=$'\037' read -r at passed dup < <(em_ledger_query "$LEDGER" '
    map(select(.ticket == $t)) | (map(select(.event == "review-open")) | last) as $o
    | [($o.tip // ""), (map(select(.event == "review" and .round == $o.round)) | length > 0 and all(.verdict == "PASS")),
       any(.[]; .event == "land-review" and .tip == $l and .reviewer == $x)]
    | map(tostring) | join("\u001f")' -r --arg t "$OPT_ticket" --arg l "$tip" --arg x "$OPT_reviewer")
  if ! holds_grandfathered "$tip"; then
    [[ "$passed" == true ]] ||
      die "the newest round of $OPT_ticket has not passed, and a land review follows a round that passed at the reviewed tip, or a grandfathered tip; record that round's passing review first"
    git -C "$OPT_repo" merge-base --is-ancestor "$at" "$tip" ||
      die "$tip does not descend from $at, the tip $OPT_ticket's newest round passed at, so it is no land branch of it; pass the land branch's tip"
  fi
  [[ "$dup" == false ]] ||
    die "$OPT_reviewer already recorded a land review of $tip for $OPT_ticket, and a reviewer's result is final; review the land branch's new tip, or record another reviewer's review"
  append_line land-review "$(jq -nc --arg x "$OPT_reviewer" --argjson h "$OPT_high" --argjson m "$OPT_medium" \
    --argjson l "$OPT_low" --arg v "$OPT_verdict" --arg tip "$tip" --argjson repro "$(repro_fields)" \
    '{reviewer: $x, counts: {high: $h, medium: $m, low: $l}, verdict: $v, tip: $tip} + $repro')"
  printf 'recorded the land review of %s for %s: %s\n' "$tip" "$OPT_ticket" "$OPT_verdict"
}

cmd_boundary() {
  local file key
  parse "file" "$@"
  need file
  file="$(abs_file "$OPT_file")"
  [[ "$OPT_file$file" != *$'\n'* ]] || die "the path $(printf '%q' "$OPT_file") holds a newline, and open reads the recorded path back line by line; rename the file or its folder and pass the new path"
  [[ -n "$(checklist_ids "$file")" ]] ||
    die "$file has no '## Checklist' heading with '- <id>: <text>' lines under it; add the fixed threat checklist reviewers check each round"
  for key in 'Callers that keep the answer' 'Choices made after the critique'; do
    awk -v k="$key: " '{ sub(/\r$/, "") } index($0, k) == 1 { v = substr($0, length(k) + 1); gsub(/^[ \t]+|[ \t]+$/, "", v); if (v != "" && v !~ /^</) f = 1 } END { exit !f }' "$file" ||
      die "$file has no '$key: ' line with a value other than blank or the template's <...> placeholder; review misses what its boundary leaves unnamed, so list them as the boundary template asks, or write '$key: none'"
  done
  append_line boundary "$(jq -nc --arg f "$file" '{file: $f}')"
}

cmd_fix_list() {
  local file rows verified
  parse "file" "$@"
  need file
  file="$(abs_file "$OPT_file")"
  lock
  rows=$'\n'"$(state_rows)"
  verified="$(printf '%s\n' "$rows" | awk -F'\037' '$1 == "stop3" { print $2; exit }')"
  [[ -z "$verified" ]] || die "$(stop_message stop3 "$verified")"
  [[ "$rows" == *$'\n'stop2$'\037'* || "$rows" == *$'\n'stop5$'\037'* ]] ||
    die "no fix list is due for $OPT_ticket: a fix list comes after $(n_rounds "$(round_cap)"), or after two rounds whose highs did not shrink, and only once; open the next round instead"
  append_line fix-list "$(jq -nc --arg f "$file" '{file: $f}')"
}

cmd_check() {
  local commit
  parse "class commit" "$@"
  need class commit
  one_class
  commit="$(commit_of "$OPT_commit")"
  append_line check "$(jq -nc --arg c "$OPT_class" --arg s "$commit" '{class: $c, commit: $s}')"
}

cmd_redesign() {
  local file
  parse "class file" "$@"
  need class file
  one_class
  file="$(abs_file "$OPT_file")"
  append_line redesign "$(jq -nc --arg c "$OPT_class" --arg f "$file" '{class: $c, file: $f}')"
}

main() {
  CMD="${1:-}"
  case "$CMD" in
    open | record | land | boundary | fix-list | check | redesign) shift ;;
    *) die "unknown subcommand '$CMD'. Usage: review-round.sh open|record|land|boundary|fix-list|check|redesign --repo R --ticket T ...; the header of review-round.sh lists each one's options" ;;
  esac
  "cmd_${CMD//-/_}" "$@"
}

main "$@"
