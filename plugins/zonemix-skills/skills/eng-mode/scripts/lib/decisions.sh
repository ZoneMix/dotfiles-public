#!/usr/bin/env bash
# decisions.sh: the readers of the owner's decisions, which gate rulings and grants.
# Usage: eng-mode-lib.sh sources it from its own folder, so source that file, never this one.
# It sets no shell options.
# The command that reads the owner's decision channel is local setup, never code: the JSON argv
# array in ENG_MODE_DECISIONS_CMD when that is set and not empty, else the 1 line of
# $HOME/.config/eng-mode/decisions-command, read at each call and never written. With neither,
# every reader fails, so no ruling or grant holds.

# em__decisions_cmd <decision-id>: prints the decision command's JSON argv array. Fails, naming
# both ways to set it up when neither is, or the variable or the file when the file is no regular
# file or its value is not 1 line of a non-empty array of non-empty strings with no control
# characters (code points 0 to 31 and 127 to 159), the first an absolute path.
em__decisions_cmd() {
  local file="${HOME:-}/.config/eng-mode/decisions-command" from value
  if [[ -n "${ENG_MODE_DECISIONS_CMD:-}" ]]; then
    from=ENG_MODE_DECISIONS_CMD value="$ENG_MODE_DECISIONS_CMD"
  elif [[ -n "${HOME:-}" && (-e "$file" || -L "$file") ]]; then
    from="$file"
    [[ -f "$file" ]] ||
      { em__err "$file is not a regular file, so decision $1 can't be read; replace it with a regular file, or a link to one, holding the decision command's JSON argv array as 1 line"; return 1; }
    value="$(cat -- "$file" 2> /dev/null && printf x)" ||
      { em__err "$file can't be read, so decision $1 can't be read; make it readable by this user"; return 1; }
    value="${value%x}"
    value="${value%$'\n'}"
    [[ -n "$value" ]] || { em__err "$file is empty, so decision $1 can't be read; write the decision command's JSON argv array to it as 1 line"; return 1; }
  else
    em__err "no decision channel is set up here, so decision $1 can't be read; set ENG_MODE_DECISIONS_CMD, or write $file, to 1 line: the JSON argv array of the command that reads the owner's decision channel, its first word an absolute path"
    return 1
  fi
  if [[ "$value" == *$'\n'* ]] || ! printf '%s' "$value" | jq -se 'length == 1 and (.[0] | type == "array"
    and length > 0 and all(.[]; type == "string" and length > 0 and (explode | all(. > 31 and (. < 127 or . > 159))))
    and (.[0] | startswith("/")))' > /dev/null 2>&1; then
    em__err "$from must hold 1 line, a JSON array of non-empty strings with no control characters (code points 0 to 31 and 127 to 159) whose first is an absolute path, such as '[\"/path/to/tool\",\"decisions\"]', so decision $1 can't be read"
    return 1
  fi
  printf '%s\n' "$value"
}

# Prints, as 1 JSON line, the newest entry the owner's decision channel holds for decision $1, or
# nothing when it holds none. It runs the decision command with log --grep=$1, whose entries come
# oldest first and can include other items, so only entries whose id is $1 count. Fails, naming the
# cause, when no command is set up, its value is malformed or jq can't split it, when it exits
# non-zero, or when it prints no JSON array.
em_decision_record() {
  local id="${1:-}" cmd out word argv=()
  [[ -n "$id" ]] || { em__err "usage: em_decision_record <decision-id>"; return 1; }
  cmd="$(em__decisions_cmd "$id")" || return 1
  while IFS= read -r -d '' word; do argv+=("$word"); done < <(printf '%s' "$cmd" | jq -j '.[] | (., "\u0000")')
  [[ ${#argv[@]} -gt 0 ]] ||
    { em__err "the decision command could not be split into words, so decision $id can't be read and nothing was run; check that jq runs here"; return 1; }
  out="$("${argv[@]}" log --grep="$id")" ||
    { em__err "the owner's decision channel exited $? on log --grep=$id, so decision $id can't be read; read its error above"; return 1; }
  printf '%s' "$out" | jq -nc --arg id "$id" 'input
    | if type == "array" then [.[] | objects | select(.id == $id)] | last | values else error("no array") end' 2> /dev/null ||
    { em__err "the owner's decision channel printed no JSON array for log --grep=$id, so decision $id can't be read"; return 1; }
}

# Succeeds when decision $1's newest entry is approved. Returns 1 when it is not, and 2, naming the
# cause, when the log can't be read.
em_decision_ok() {
  local rec
  rec="$(em_decision_record "${1:-}")" || return 2
  [[ -n "$rec" ]] && printf '%s' "$rec" | jq -e '.outcome == "approved"' > /dev/null 2>&1
}

# Prints the first decision ID on a "Ruling: <rule> <id>" line of the review file that is approved
# and not one of the newline-separated IDs in $3, such as those already spent. Returns 2 at the
# first decision the log can't be read for, so the caller can name that cause.
em_ruling_id() {
  local rule="${1:-}" review="${2:-}" skip=$'\n'"${3:-}"$'\n' id rc
  case "$rule" in
    size | land-size | rounds | report) ;;
    *) em__err "unknown ruling rule '$rule'; a ruling waives size, land-size, rounds or report"; return 1 ;;
  esac
  [[ -f "$review" ]] || { em__err "the review file $review does not exist"; return 1; }
  while IFS= read -r id; do
    [[ "$skip" != *$'\n'"$id"$'\n'* ]] || continue
    rc=0
    em_decision_ok "$id" || rc=$?
    [[ "$rc" -ne 0 ]] || { printf '%s\n' "$id"; return 0; }
    [[ "$rc" -ne 2 ]] || return 2
  done < <(awk -v r="$rule" '{ sub(/\r$/, "") } $1 == "Ruling:" && $2 == r && NF == 3 { print $3 }' "$review")
  return 1
}

em_ruling_ok() {
  em_ruling_id "$@" > /dev/null
}
