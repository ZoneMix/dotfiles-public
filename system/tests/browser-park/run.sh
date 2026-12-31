#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034 # expect() evals its single-quoted checks, which read rc later
# Tests for ardia-park, agent-open-url, agent-display and agent-focus-guard against a
# mocked yabai and lsappinfo.
# Usage: system/tests/browser-park/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$(cd "$HERE/../../local-bin" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export AGENT_DISPLAY_UUID=00000000-0000-4000-8000-000000000001

mkdir -p "$WORK/bin"
ln -s "$HERE/mock-yabai.sh" "$WORK/bin/yabai"
ln -s "$HERE/mock-opener.sh" "$WORK/bin/open"
ln -s "$HERE/mock-lsappinfo.sh" "$WORK/bin/lsappinfo"
ln -s "$(command -v jq)" "$WORK/bin/jq"
export PATH="$WORK/bin:/usr/bin:/bin"
export MOCK_STATE="$WORK/state"
export AGENT_FOCUS_GUARD_STATE="$WORK/guard"
unset MOCK_EXPIRES MOCK_MOUSE_DISPLAY MOCK_FRONT_PIDS MOCK_NEW_WINDOW MOCK_APP MOCK_RC MOCK_HOLD

PASS=0
FAILS=0

# Resets the mock to one main display, the agent display unless $1 is "no-agent", and the given
# pre-existing windows as "id:app" pairs.
reset_state() {
  local agent=$1 spec id app
  shift
  rm -rf "$MOCK_STATE"
  mkdir -p "$MOCK_STATE"
  : > "$MOCK_STATE/calls.log"
  jq -n --arg u "$AGENT_DISPLAY_UUID" --arg s "$agent" '[{index: 1, uuid: "MAIN", frame: {x: 0, y: 0, w: 3840, h: 2160}}]
    + (if $s == "no-agent" then [] else [{index: 2, uuid: $u, frame: {x: 3840, y: 0, w: 2560, h: 1440}}] end)' \
    > "$MOCK_STATE/displays.json"
  echo '[]' > "$MOCK_STATE/windows.json"
  for spec in "$@"; do
    id=${spec%%:*} app=${spec#*:}
    jq --argjson id "$id" --arg app "$app" \
      '. + [{id: $id, app: $app, display: 1, "is-floating": false, frame: {x: 100, y: 100, w: 1200, h: 800}}]' \
      "$MOCK_STATE/windows.json" > "$MOCK_STATE/w.tmp"
    mv "$MOCK_STATE/w.tmp" "$MOCK_STATE/windows.json"
  done
}

window_is() {
  jq -e --argjson id "$1" --argjson d "$2" --argjson f "$3" \
    '.[] | select(.id == $id) | .display == $d and ."is-floating" == $f' "$MOCK_STATE/windows.json" > /dev/null
}

untouched() {
  window_is "$1" 1 false && ! grep -q "^$1 " "$MOCK_STATE/calls.log"
}

expect() {
  local why=$1 test=$2
  if eval "$test"; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s\n' "$why"
    sed 's/^/         /' "$MOCK_STATE/calls.log" "$WORK/stderr" 2>/dev/null || true
    FAILS=$((FAILS + 1))
  fi
}


reset_state agent 10:Ardia
"$BIN/ardia-park" snapshot "$MOCK_STATE/snap"
MOCK_NEW_WINDOW=30 MOCK_APP="Ardia" MOCK_HOLD=0 "$WORK/bin/open" x < /dev/null
MOCK_NEW_WINDOW=31 MOCK_APP="Google Chrome" MOCK_HOLD=0 "$WORK/bin/open" x < /dev/null
"$BIN/ardia-park" park "$MOCK_STATE/snap" > /dev/null 2> "$WORK/stderr"
expect "ardia-park park with no --app still parks only new Ardia windows" \
  'window_is 30 2 true && untouched 31 && untouched 10'

reset_state agent 10:Firefox
rc=0
MOCK_NEW_WINDOW=40 MOCK_APP=Firefox MOCK_HOLD=0 "$BIN/agent-open-url" -a Firefox https://example.test \
  > /dev/null 2> "$WORK/stderr" || rc=$?
expect "agent-open-url opens other browsers in the background (open -g)" '[ "$(cat "$MOCK_STATE/args")" = "-g -a Firefox https://example.test" ]'
expect "agent-open-url parks the window it opened and nothing else" '[ "$rc" -eq 0 ] && window_is 40 2 true && untouched 10'

reset_state agent
expect "agent-display gives Chrome a frame inside the agent display" \
  '[ "$("$BIN/agent-display" chrome-args)" = "--window-position=3940,100 --window-size=1600,1100" ]'
expect "agent-display exits 2 when the agent display is not connected" \
  'reset_state no-agent; rc=0; "$BIN/agent-display" frame 2> /dev/null || rc=$?; [ "$rc" -eq 2 ]'

# Focus guard: Robin works in window 514 (pid of sleep A); the agent's window 600 (pid of sleep B) takes focus.
sleep 30 & robin=$!
sleep 30 & agent=$!
guard_case() {
  reset_state agent
  jq --argjson b "$robin" --argjson a "$agent" '. + [{id: 514, app: "Rex", pid: $b, display: 1, "has-focus": true},
    {id: 600, app: "Google Chrome", pid: $a, display: 2, "has-focus": false}]' "$MOCK_STATE/windows.json" > "$MOCK_STATE/w.tmp"
  mv "$MOCK_STATE/w.tmp" "$MOCK_STATE/windows.json"
  label=$("$BIN/agent-focus-guard" start --app "Google Chrome" --pid "$agent")
  jq 'map(."has-focus" = (.id == 600))' "$MOCK_STATE/windows.json" > "$MOCK_STATE/w.tmp"
  mv "$MOCK_STATE/w.tmp" "$MOCK_STATE/windows.json"
  MOCK_FRONT_PIDS="$agent $robin" YABAI_PROCESS_ID=$agent "$BIN/agent-focus-guard" on-front "$label"
}
MOCK_MOUSE_DISPLAY=1 guard_case
expect "agent-focus-guard gives focus straight back to Robin's window" 'grep -qx "focus 514" "$MOCK_STATE/calls.log"'
"$BIN/agent-focus-guard" stop "$label" 2> "$WORK/stderr"
expect "agent-focus-guard stop removes both signals and reports what it gave back" \
  '[ "$(grep -c "^signal --remove $label" "$MOCK_STATE/calls.log")" -eq 2 ] && grep -q "gave it back to" "$WORK/stderr"'
export MOCK_MOUSE_DISPLAY=2
guard_case
unset MOCK_MOUSE_DISPLAY
expect "agent-focus-guard leaves a focus change made with the mouse on the agent display" '! grep -q "^focus " "$MOCK_STATE/calls.log"'
"$BIN/agent-focus-guard" stop "$label" 2> /dev/null
MOCK_FRONT_PIDS="$robin" YABAI_PROCESS_ID=$agent "$BIN/agent-focus-guard" on-front "$label"
expect "a guard signal whose guard is gone removes itself" 'grep -q "^signal --remove $label" "$MOCK_STATE/calls.log"'
kill "$robin" "$agent" 2> /dev/null || true

printf 'browser-park: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
