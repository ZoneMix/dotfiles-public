#!/usr/bin/env bash
# shellcheck disable=SC2016 # single-quoted strings are jq programs
# Stand-in for yabai: answers the queries the agent window tools make from $MOCK_STATE/windows.json and
# displays.json, applies float and display moves to windows.json, and logs each window and signal command.
# The focused window is the one with "has-focus": true; $MOCK_MOUSE_DISPLAY (default 1) is under the mouse.
set -euo pipefail
W="$MOCK_STATE/windows.json"
D="$MOCK_STATE/displays.json"

update() {
  local tmp
  tmp=$(mktemp "$MOCK_STATE/w.XXXXXX")
  jq "$@" "$W" > "$tmp"
  mv "$tmp" "$W"
}

[ "${1:-}" = "-m" ] || exit 1
shift
case "$1 ${2:-}" in
  "query --windows")
    case "${3:-} ${4:-}" in
      "--window ") jq -e '.[] | select(."has-focus" == true)' "$W" ;;
      "--window recent") jq -e --argjson id "${MOCK_RECENT:-0}" '.[] | select(.id == $id)' "$W" ;;
      --window*) jq -e --argjson id "$4" '.[] | select(.id == $id)' "$W" ;;
      *) cat "$W" ;;
    esac ;;
  "query --displays")
    if [ "${3:-}" = "--display" ]; then
      jq -e --argjson i "${MOCK_MOUSE_DISPLAY:-1}" '.[] | select(.index == $i)' "$D"
    else
      cat "$D"
    fi ;;
  "query --spaces") jq -n --argjson d "$4" '[{index: ($d * 10), "is-visible": true}]' ;;
  signal\ *) printf 'signal %s\n' "${*:2}" >> "$MOCK_STATE/calls.log" ;;
  "window --focus")
    printf 'focus %s\n' "$3" >> "$MOCK_STATE/calls.log"
    update --argjson id "$3" 'map(."has-focus" = (.id == $id))' ;;
  window\ *)
    id=$2
    printf '%s %s\n' "$id" "${*:3}" >> "$MOCK_STATE/calls.log"
    case "$3" in
      --toggle) update --argjson id "$id" 'map(if .id == $id then ."is-floating" |= not else . end)' ;;
      --display)
        frame=$(jq -c --argjson i "$4" '.[] | select(.index == $i) | .frame' "$D")
        [ -n "$frame" ] || exit 1
        update --argjson id "$id" --argjson i "$4" --argjson f "$frame" \
          'map(if .id == $id then .display = $i | .frame = {x: ($f.x + 50), y: ($f.y + 50), w: 800, h: 600} else . end)' ;;
      *) ;;
    esac ;;
  *) exit 1 ;;
esac
