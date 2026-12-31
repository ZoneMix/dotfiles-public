#!/usr/bin/env bash
# shellcheck disable=SC2016 # single-quoted strings are jq programs and python
# lesson.sh: keep the lessons this user's own work teaches, so a mistake made twice becomes a check.
# The store starts empty. It is 1 private file on this machine, outside every repo, and nothing uploads it.
# Usage:
#   lesson.sh add --topic T --rule "what to do" --why "what went wrong"   prints the lesson's ID
#   lesson.sh seen ID [--note "where it came back"]    counts a repeat
#   lesson.sh check ID --by "the test, lint, type or hook that now enforces it"
#   lesson.sh drop ID --why "why it no longer holds"
#   lesson.sh list [--topic T] [--all]   open lessons, or every one with --all
#   lesson.sh due                        lessons seen twice or more that no check enforces
#   lesson.sh path                       the store's path
# Adding a rule the store already holds counts as a repeat of it. ENG_MODE_LESSONS moves the store.
# Exit codes: 1 the store is broken or the ID is unknown, 3 refused, 64 usage.
set -euo pipefail
STORE="${ENG_MODE_LESSONS:-$HOME/.agents/eng-mode-lessons.jsonl}"
DUE_AT=2

die() {
  printf 'lesson.sh: %s\n' "$2" >&2
  exit "$1"
}

usage() {
  sed -n '5,14p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
  exit 64
}

command -v jq > /dev/null 2>&1 || die 1 "jq is not installed; brew install jq"

# Folds the event log into 1 object per lesson, oldest first.
lessons() {
  [[ -s "$STORE" ]] || { printf '[]\n'; return 0; }
  jq -s 'reduce .[] as $e ([];
    if $e.event == "add" then . + [$e + {seen: 1, state: "open", notes: []}]
    else map(if .id != $e.id then .
      elif $e.event == "seen" then .seen += 1 | .last = $e.at | .notes += [$e.note // empty]
      elif $e.event == "check" then .state = "checked" | .by = $e.by
      elif $e.event == "drop" then .state = "dropped" | .dropped = $e.why
      else . end) end)' "$STORE" 2> /dev/null ||
    die 1 "$STORE holds a line that is not JSON; fix or remove that line, since a lesson must not vanish silently"
}

# Refuses text that holds a credential shape, by the 1 list prose-lint keeps.
refuse_secret() {
  local lint shapes
  lint="$(command -v prose-lint || true)"
  shapes="${lint:+$(dirname "$(readlink -f "$lint" 2> /dev/null || printf '%s' "$lint")")}"
  if [[ -z "$shapes" || ! -f "$shapes/outbox_shapes.py" ]]; then
    printf 'lesson.sh: prose-lint is not installed, so this text was not scanned for secrets\n' >&2
    return 0
  fi
  printf '%s' "$1" | python3 -I -B -c 'import sys
sys.path.insert(0, sys.argv[1])
from outbox_shapes import find_secret
sys.exit(3 if find_secret(sys.stdin.read()) else 0)' "$shapes" ||
    die 3 "the text holds what looks like a credential, so nothing was saved; describe it without the value"
}

append() {
  mkdir -p "$(dirname "$STORE")"
  [[ -e "$STORE" ]] || (umask 077 && : > "$STORE")
  jq -nc "$@" >> "$STORE"
}

now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

known() {
  local rows
  rows="$(lessons)"
  jq -e --arg id "$1" 'any(.[]; .id == $id)' <<< "$rows" > /dev/null ||
    die 1 "no lesson $1 in $STORE; lesson.sh list --all shows the IDs"
}

tell_due() {
  lessons | jq -r --arg id "$1" --argjson n "$DUE_AT" '.[] | select(.id == $id)
    | if .state == "checked" then "\(.id) came back though \(.by) should stop it; fix that check"
      elif .seen >= $n then "\(.id) seen \(.seen) times; make it a check now (playbooks/learn.md, Correct)"
      else "\(.id) seen \(.seen) time" end'
}

[[ $# -gt 0 ]] || usage
verb="$1"
shift
id=""
case "$verb" in
  seen | check | drop)
    [[ $# -gt 0 && "$1" != --* ]] || usage
    id="$1"
    shift
    ;;
esac
topic="" rule="" why="" note="" by="" all=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --all) all=1; shift; continue ;;
    --topic | --rule | --why | --note | --by) [[ $# -ge 2 && -n "$2" ]] || usage ;;
    *) usage ;;
  esac
  case "$1" in
    --topic) topic="$2" ;;
    --rule) rule="$2" ;;
    --why) why="$2" ;;
    --note) note="$2" ;;
    --by) by="$2" ;;
  esac
  shift 2
done

case "$verb" in
  path) printf '%s\n' "$STORE" ;;
  add)
    [[ -n "$topic" && -n "$rule" && -n "$why" ]] || usage
    refuse_secret "$topic $rule $why"
    id="L-$(printf '%s' "$rule" | tr '[:upper:]' '[:lower:]' | tr -cs '[:alnum:]' ' ' | sed 's/ *$//' | shasum -a 256 | cut -c1-8)"
    rows="$(lessons)"
    if jq -e --arg id "$id" 'any(.[]; .id == $id)' <<< "$rows" > /dev/null; then
      append --arg at "$(now)" --arg id "$id" --arg note "$why" '{at: $at, event: "seen", id: $id, note: $note}'
      tell_due "$id"
    else
      append --arg at "$(now)" --arg id "$id" --arg topic "$topic" --arg rule "$rule" --arg why "$why" \
        '{at: $at, event: "add", id: $id, topic: $topic, rule: $rule, why: $why}'
      printf '%s\n' "$id"
    fi
    ;;
  seen)
    known "$id"
    refuse_secret "$note"
    append --arg at "$(now)" --arg id "$id" --arg note "$note" \
      '{at: $at, event: "seen", id: $id} + (if $note == "" then {} else {note: $note} end)'
    tell_due "$id"
    ;;
  check)
    [[ -n "$by" ]] || usage
    known "$id"
    refuse_secret "$by"
    append --arg at "$(now)" --arg id "$id" --arg by "$by" '{at: $at, event: "check", id: $id, by: $by}'
    printf '%s is enforced by %s\n' "$id" "$by"
    ;;
  drop)
    [[ -n "$why" ]] || usage
    known "$id"
    refuse_secret "$why"
    append --arg at "$(now)" --arg id "$id" --arg why "$why" '{at: $at, event: "drop", id: $id, why: $why}'
    printf '%s dropped\n' "$id"
    ;;
  list | due)
    rows="$(lessons)"
    printf '%s\n' "$rows" | jq -r --arg verb "$verb" --arg topic "$topic" --argjson all "$all" --argjson n "$DUE_AT" '
      map(select($topic == "" or .topic == $topic)
        | select(if $verb == "due" then .state == "open" and .seen >= $n else $all == 1 or .state == "open" end))
      | if length == 0 then (if $verb == "due" then "nothing due" else "no lessons yet" end)
        else .[] | "\(.id) [\(.topic)] \(.rule) (seen \(.seen)\(if .state == "open" then "" else ", " + .state end))" end'
    ;;
  *) usage ;;
esac
