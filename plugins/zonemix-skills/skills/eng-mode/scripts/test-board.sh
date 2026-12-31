#!/usr/bin/env bash
# test-board.sh: contract test for board.sh: what each agent sees, who may hold an area, and that
# agents posting at once lose nothing.
# Usage: test-board.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # single-quoted strings are sh -c and jq programs
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
BOARD_SH="$SCRIPTS/board.sh"
B="$T/run/board.jsonl"
post() { "$BOARD_SH" post --board "$B" --as "$1" --kind "$2" "${@:3}"; }
see() { "$BOARD_SH" read --board "$B" --as "$1" "${@:2}"; }

expect ok "reading a board no one posted to says so" "nothing posted yet" see a
expect ok "a dead end is posted" "" post a dead-end --on parser "caching tokens saves nothing, 2.1 s against 2.1 s"
expect ok "a peer reads it, with who, what and where" "a dead-end [parser]: caching tokens saves nothing" see b
expect ok "a peer is not shown it twice" "nothing new" see b
expect ok "an agent is not shown its own post" "nothing new" see a
expect ok "everything can still be read back" "caching tokens" see b --all
expect ok "a question can name its reader" "" post b ask --to a "does the lexer own this flag?"
expect ok "the reader sees that it is for them" "b ask to a: does the lexer own this flag?" see a

expect ok "an area can be claimed" "" post a claim --on lexer "taking the lexer"
expect refused "a second agent can't claim a held area" "a already holds lexer" post b claim --on lexer "me too"
expect refused "another agent can't free it" "only it or lead may free it" post b "done" --on lexer "finished"
expect ok "status shows who holds what" "open claim: lexer by a" "$BOARD_SH" status --board "$B"
expect ok "the lead can free an area its holder left" "" post lead "done" --on lexer "a stopped"
expect ok "a freed area can be claimed again" "" post b claim --on lexer "taking over"

expect refused "a claim must name its area" "a claim needs --on" post a claim "something"
expect refused "an unknown kind is refused" "--kind must be" post a chat "hello"
expect refused "a long post is sent to a file" "put the detail in a file" post a found "$(printf 'x%.0s' $(seq 1 501))"
expect refused "a name that could leave the folder is refused" "may hold only letters" post ../../x found "hi"
new_repo "$T/repo"
expect refused "a board inside a repo is refused" "inside a git worktree" "$BOARD_SH" post --board "$T/repo/b.jsonl" --as a --kind found "hi"

expect ok "a post with control characters is accepted" "" post a warn "$(printf 'red \033[31m and\nnew line')"
same "a post can't write control characters to a reader's terminal" 0 \
  sh -c '"$1" read --board "$2" --as c | LC_ALL=C grep -c "$(printf "\033")" || true' sh "$BOARD_SH" "$B"

expect ok "a folder can be claimed" "" post a claim --on ./src/api/ "the api"
expect refused "the same folder spelled another way is still held" "a already holds src/api" post b claim --on src/api "mine"
expect refused "a file inside a held folder is held" "a already holds src/api" post b claim --on src/api/users.ts "mine"
expect refused "a folder around a held one is held" "a already holds src/api" post b claim --on src "mine"
expect ok "a folder whose name only starts the same is free" "" post b claim --on src/api-docs "the docs"
printf '%s\n' '"note: parser is slow"' 'not json' '[1]' >> "$B"
expect refused "a stray line does not free a held area" "a already holds src/api" post b claim --on src/api "mine"
expect ok "a stray line does not stop a reader" "a claim [src/api]: the api" see d
expect ok "a stray line does not stop status" "open claim: src/api by a" "$BOARD_SH" status --board "$B"

B="$T/run/again.jsonl"
post a found "first board"
expect ok "the first board is read" "first board" see b
rm "$B"
post a found "second board"
expect ok "a new board at the same path is read from its top" "second board" see b
chmod 000 "$B"
expect refused "a claim is refused when the board can't be read" "" post b claim --on lexer "mine"
chmod 600 "$B"
same "and no claim was written" 0 sh -c 'grep -c lexer "$1" || true' sh "$B"

B="$T/run/race.jsonl"
for i in $(seq 1 12); do post "p$i" found "result $i" & done
wait
same "12 agents posting at once lose nothing" 12 jq -s '[.[] | select(.kind == "found")] | length' "$B"
for i in $(seq 1 8); do post "p$i" claim --on engine "mine" > /dev/null 2>&1 & done
wait || true
same "of 8 agents claiming 1 area at once, 1 gets it" 1 jq -s '[.[] | select(.kind == "claim")] | length' "$B"

finish 35
