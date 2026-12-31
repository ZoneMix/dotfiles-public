#!/usr/bin/env bash
# test-lesson.sh: contract test for lesson.sh, against a store in a scratch folder.
# shellcheck disable=SC2016 # single-quoted strings are sh -c programs
# Usage: test-lesson.sh. Exits 1 unless every case passes.
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
L="$SCRIPTS/lesson.sh"
export ENG_MODE_LESSONS="$T/store/lessons.jsonl"

expect ok "a new store is empty" "no lessons yet" "$L" list
same "reading a new store creates nothing" no sh -c '[ -e "$ENG_MODE_LESSONS" ] && echo yes || echo no'

ID="$("$L" add --topic tests --rule "Wait on the event, never on a sleep" --why "a fixed sleep made the suite flaky" 2> /dev/null)"
expect ok "a lesson seen once is open" "$ID [tests] Wait on the event, never on a sleep (seen 1)" "$L" list
same "the store is private to the user" 600 sh -c 'stat -f %Lp "$1" 2> /dev/null || stat -c %a "$1"' sh "$ENG_MODE_LESSONS"
expect ok "a lesson seen once is not due" "nothing due" "$L" due

expect ok "the same rule in other case and punctuation counts as a repeat" "$ID seen 2 times; make it a check now" \
  "$L" add --topic tests --rule "wait on the event; never on a sleep." --why "it came back"
expect ok "a lesson seen twice with no check is due" "$ID [tests]" "$L" due
same "a repeat adds no second lesson" 1 sh -c '"$1" list --all | wc -l | tr -d " "' sh "$L"

expect ok "a check retires the lesson from the open list" "enforced by lint rule no-sleep" "$L" check "$ID" --by "lint rule no-sleep"
expect ok "an enforced lesson is no longer due" "nothing due" "$L" due
expect ok "an enforced lesson leaves the open list" "no lessons yet" "$L" list
expect ok "an enforced lesson stays on record" "(seen 2, checked)" "$L" list --all
expect ok "a mistake that gets past its check points at the check" "though lint rule no-sleep should stop it" "$L" seen "$ID"

OTHER="$("$L" add --topic git --rule "Name the checkout with -C" --why "a cd changed the wrong repo" 2> /dev/null)"
expect ok "a topic narrows the list" "$OTHER [git]" "$L" list --topic git
expect ok "a lesson that no longer holds can be dropped" "$OTHER dropped" "$L" drop "$OTHER" --why "the tool changed"

expect refused "an unknown ID is named" "no lesson L-none" "$L" seen L-none
expect_code 64 "a lesson needs its reason" "lesson.sh add" "$L" add --topic git --rule "x"

# A copy of the real shape list stands beside a stub prose-lint, which lesson.sh only uses to find it.
SHAPES="$SCRIPTS/../../../../../system/local-bin/outbox_shapes.py"
mkdir -p "$T/bin"
cp "$SHAPES" "$T/bin/"
printf '#!/bin/sh\n' > "$T/bin/prose-lint"
chmod +x "$T/bin/prose-lint"
TOKEN="ghp_$(printf 'aB3dE6%.0s' 1 2 3 4 5 6)"
PATH="$T/bin:$PATH" expect_code 3 "a credential is refused" "looks like a credential" "$L" add --topic auth --rule "Send $TOKEN" --why x
same "a refused lesson leaves nothing in the store" 0 sh -c 'grep -c ghp_ "$ENG_MODE_LESSONS" || true'

printf 'not json\n' >> "$ENG_MODE_LESSONS"
expect refused "a broken store fails loudly instead of reading as empty" "not JSON" "$L" list
PATH="$T/bin:$PATH" expect refused "a broken store takes no new lesson" "not JSON" "$L" add --topic git --rule "y" --why "z"

finish 21
