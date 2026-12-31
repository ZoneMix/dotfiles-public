#!/usr/bin/env bash
# Stand-in for open(1): records its arguments and stdin, adds window
# $MOCK_NEW_WINDOW of app $MOCK_APP on the main display when set, waits, then exits $MOCK_RC.
set -euo pipefail
printf '%s\n' "$*" > "$MOCK_STATE/args"
if [ -t 0 ]; then : > "$MOCK_STATE/stdin"; else cat > "$MOCK_STATE/stdin"; fi
if [ -n "${MOCK_NEW_WINDOW:-}" ]; then
  tmp=$(mktemp "$MOCK_STATE/w.XXXXXX")
  jq --argjson id "$MOCK_NEW_WINDOW" --arg app "${MOCK_APP:-Google Chrome}" \
    '. + [{id: $id, app: $app, display: 1, "is-floating": false, frame: {x: 100, y: 100, w: 1200, h: 800}}]' \
    "$MOCK_STATE/windows.json" > "$tmp"
  mv "$tmp" "$MOCK_STATE/windows.json"
fi
sleep "${MOCK_HOLD:-2}"
exit "${MOCK_RC:-0}"
