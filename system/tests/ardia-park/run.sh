#!/usr/bin/env bash
# Tests for ardia-park and ardia-tab against stand-in yabai and ardia commands.
# Usage: system/tests/ardia-park/run.sh   (ARDIA_BIN=DIR runs another copy of the scripts, e.g. an older one)
set -euo pipefail
export AGENT_DISPLAY_UUID=00000000-0000-4000-8000-000000000001

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${ARDIA_BIN:-$(cd "$HERE/../../local-bin" && pwd)}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/fake"
cp "$HERE/fake-yabai" "$WORK/fake/yabai"
cp "$HERE/fake-ardia" "$WORK/fake/ardia"
export PATH="$WORK/fake:$BIN:$PATH"
export FAKE_STATE ARDIA_PROFILES_MAP="$WORK/map.json" ARDIA_PROFILE_STATE="$WORK/profile-state"
echo '{"alpha": {"id": "p-alpha", "name": "Alpha agents"}}' > "$ARDIA_PROFILES_MAP"
BASE_ID=$((990000000 + $$ % 10000 * 10))
PASS=0
FAILS=0

fresh() {
  FAKE_STATE="$WORK/state.$1"
  mkdir -p "$FAKE_STATE/w"
  : > "$FAKE_STATE/calls"
}

add_window() {
  jq -cn --argjson id "$1" --argjson d "$2" --argjson x "$3" --argjson y "$4" '{id: $id, app: "Ardia", display: $d,
    space: $d, "is-floating": false, frame: {x: $x, y: $y, w: 1200, h: 900}}' > "$FAKE_STATE/w/$1"
}

field() { jq -r ".\"$2\"" "$FAKE_STATE/w/$1"; }
toggles() { grep -c "^toggle $1\$" "$FAKE_STATE/calls" || true; }

check() {
  local why=$1 expect=$2 got=$3
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
}

fresh race
wid=$BASE_ID
add_window "$wid" 1 200 200
FAKE_READ_DELAY=0.3 "$BIN/ardia-park" "$wid" > "$WORK/race.1" 2>&1 &
first=$!
FAKE_READ_DELAY=0.3 "$BIN/ardia-park" "$wid" > "$WORK/race.2" 2>&1 &
second=$!
wait "$first" || true
wait "$second" || true
check "two parks of one window at once leave it floating" true "$(field "$wid" is-floating)"
check "two parks of one window at once toggle it once" 1 "$(toggles "$wid")"
check "two parks of one window at once land it on the agent display" 3 "$(field "$wid" display)"
check "no lock is left behind" no "$([ -e "/tmp/ardia-park.$wid.lock" ] && echo yes || echo no)"

fresh already
wid=$((BASE_ID + 1))
add_window "$wid" 1 200 200
jq '."is-floating" = true' "$FAKE_STATE/w/$wid" > "$WORK/w" && mv "$WORK/w" "$FAKE_STATE/w/$wid"
"$BIN/ardia-park" "$wid" > /dev/null 2>&1 || true
check "parking a floating window never toggles it" 0 "$(toggles "$wid")"

fresh adopt
users=$((BASE_ID + 2))
agents=$((BASE_ID + 3))
add_window "$users" 2 2570 -375
add_window "$agents" 3 4500 239
"$BIN/ardia-park" adopt > "$WORK/adopt" 2>&1 || true
check "adopt floats a tiled Ardia window on the agent display" true "$(field "$agents" is-floating)"
check "adopt leaves a tiled Ardia window on another display alone" 0 "$(toggles "$users")"
check "adopt never moves a window off another display" 2 "$(field "$users" display)"

fresh tab
export FAKE_OTHER_ID=$((BASE_ID + 4)) FAKE_MINE_ID=$((BASE_ID + 5))
"$BIN/ardia-tab" p-test about:blank > "$WORK/tab" 2>&1 || cat "$WORK/tab" >&2
check "ardia-tab floats the window it created" true "$(field "$FAKE_MINE_ID" is-floating)"
check "ardia-tab parks the window it created on the agent display" 3 "$(field "$FAKE_MINE_ID" display)"
check "ardia-tab leaves another agent's new window alone" 0 "$(toggles "$FAKE_OTHER_ID")"

creates() { grep -c '^ardia windows.create' "$FAKE_STATE/calls" || true; }
SHARED_PROFILES='[{"id": "default", "name": "Main", "default": true, "sharesDataWith": ["p-alpha"]},
  {"id": "p-alpha", "name": "Alpha agents", "sharesDataWith": ["default"]},
  {"id": "p-test", "name": "test", "sharesDataWith": []}]'

fresh_with_window() {
  fresh "$1"
  echo "$SHARED_PROFILES" > "$FAKE_STATE/profiles.json"
  mkdir -p "$FAKE_STATE/geometry"
  echo '[{"id": "w-agents", "profile": "p-alpha", "kind": "normal"}]' > "$FAKE_STATE/ardia-windows.json"
  echo '{"display": "00000000-0000-4000-8000-000000000001", "frame": [4500, 0, 2500, 1400]}' \
    > "$FAKE_STATE/geometry/w-agents"
}

fresh tab-race
FAKE_CREATE_DELAY=1 "$BIN/ardia-tab" p-test about:blank#one > "$WORK/race-tab.1" 2>&1 &
first=$!
sleep 0.2
"$BIN/ardia-tab" p-test about:blank#two > "$WORK/race-tab.2" 2>&1 &
second=$!
wait "$first" || true
wait "$second" || true
check "two lanes opening one profile at once make one window" 1 "$(creates)"
check "no ardia-tab lock is left behind" no "$([ -e /tmp/ardia-tab.p-test.lock ] && echo yes || echo no)"

fresh tab-down
FAKE_WINDOWS_FAIL=1 "$BIN/ardia-tab" p-test about:blank > "$WORK/down" 2>&1 && rc=0 || rc=$?
check "a failed window list makes no new window" 0 "$(creates)"
check "a failed window list fails the open" yes "$([ "$rc" -ne 0 ] && echo yes || echo no)"

fresh_with_window tab-reuse
"$BIN/ardia-tab" p-alpha https://example.com/a > /dev/null 2>&1 || true
check "an open for a profile with an agent window makes no window" 0 "$(creates)"
check "an open for a profile with an agent window adds a tab to it" 1 "$(grep -c '"window":"w-agents"' "$FAKE_STATE/calls" || true)"

fresh_with_window tab-project
rm "$FAKE_STATE/ardia-windows.json"
"$BIN/ardia-tab" alpha https://example.com/a > "$WORK/project" 2>&1 || true
check "ardia-tab takes a project name and opens its profile" 1 "$(grep -c '^ardia windows.create -p profile=p-alpha ' "$FAKE_STATE/calls" || true)"

fresh_with_window tab-default
rm "$FAKE_STATE/ardia-windows.json"
"$BIN/ardia-tab" default https://example.com/a > /dev/null 2>&1 || true
check "ardia-tab refuses the owner's own profile (past raw windows.create -p profile=default)" 0 "$(creates)"

fresh_with_window tab-side
ARDIA_TAB_NEW_WINDOW=side-by-side "$BIN/ardia-tab" p-alpha https://example.com/a > /dev/null 2>&1 || true
check "ARDIA_TAB_NEW_WINDOW=side-by-side opens a second window" 1 "$(creates)"

fresh_with_window tab-other
ARDIA_TAB_NEW_WINDOW=1 "$BIN/ardia-tab" p-alpha https://example.com/a > /dev/null 2>&1 && rc=0 || rc=$?
check "ARDIA_TAB_NEW_WINDOW takes only side-by-side" 64 "$rc"
check "a wrong ARDIA_TAB_NEW_WINDOW makes no window" 0 "$(creates)"

new_tab() {
  fresh "$1"
  shift
  "$BIN/ardia-tab" p-test "$@" > "$WORK/out" 2> "$WORK/err" && rc=0 || rc=$?
}

new_tab tab-id about:blank#one about:blank#two
check "a new window still prints the window line first" 1 "$(head -1 "$WORK/out" | grep -c '^window w-mine (new, ')"
check "a new window prints its first URL's tab before the rest's (D2: callers read the first tab line)" \
  "tab tab-first,tab tab-new" "$(tail -n +2 "$WORK/out" | paste -sd , -)"

FAKE_NEW_TABS='[{"id": 7, "active": false}, {"id": 8, "active": true}]' new_tab tab-active about:blank
check "a new window prints its active tab, not its first" "tab 8" "$(tail -n +2 "$WORK/out")"
FAKE_NEW_TABS='[{"id": 7}, {"id": 8}]' new_tab tab-unmarked about:blank
check "a new window with no active tab prints its first" "tab 7" "$(tail -n +2 "$WORK/out")"

FAKE_NEW_TABS='[]' new_tab tab-none about:blank
check "a new window Ardia lists with no tab still succeeds" 0 "$rc"
check "a new window with no tab prints only the window line" 1 "$(wc -l < "$WORK/out" | tr -d ' ')"
check "a new window with no tab says so on stderr" 1 "$(grep -c 'listed no tab' "$WORK/err" || true)"

for list in fail not-json; do
  FAKE_LIST_AFTER_CREATE=$list new_tab "tab-list-$list" about:blank
  check "a new window whose tab list is $list still succeeds" 0 "$rc"
  check "a new window whose tab list is $list prints only the window line" 1 "$(wc -l < "$WORK/out" | tr -d ' ')"
  check "a new window whose tab list is $list says so on stderr" 1 "$(grep -c 'listed no tab' "$WORK/err" || true)"
done

FAKE_WINDOW_ID=42 new_tab tab-numeric about:blank#one about:blank#two
check "a numeric window id gets its window line" 1 "$(head -1 "$WORK/out" | grep -c '^window 42 (new, ')"
check "a numeric window id gets its tab from the window list" "tab tab-first,tab tab-new" "$(tail -n +2 "$WORK/out" | paste -sd , -)"
check "a numeric window id opens the rest in that window" 1 "$(grep -c '"window":"42"' "$FAKE_STATE/calls" || true)"

fresh tab-first-reader
{ FAKE_APPLY_DELAY=0.5 "$BIN/ardia-tab" p-test about:blank#one about:blank#two 2> "$WORK/err" |
  awk '/^tab /{print $2; exit}' > "$WORK/first"; } && rc=0 || rc=$?
check "a caller that stops after the first tab line under pipefail still ends 0 (LOW 4)" 0 "$rc"
check "a caller that stops after the first tab line gets the new window's tab" tab-first "$(cat "$WORK/first")"
check "a caller that stops after the first tab line still opens the first URL" 1 "$(grep -c 'url=about:blank#one' "$FAKE_STATE/calls" || true)"
check "a caller that stops after the first tab line still opens the rest" 1 "$(grep -c 'about:blank#two' "$FAKE_STATE/calls" || true)"

fresh_with_window tab-reuse-out
"$BIN/ardia-tab" p-alpha https://example.com/a > "$WORK/out" 2> /dev/null || true
check "a reused window prints what it printed before D2" "window w-agents (reused),tab tab-new" "$(paste -sd , - < "$WORK/out")"

printf 'ardia-park: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
