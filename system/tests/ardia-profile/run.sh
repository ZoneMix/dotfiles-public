#!/usr/bin/env bash
# Tests for ardia-profile against the stand-in ardia. Usage: system/tests/ardia-profile/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$(cd "$HERE/../../local-bin" && pwd)/ardia-profile"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/fake"
cp "$HERE/../ardia-park/fake-ardia" "$WORK/fake/ardia"
export PATH="$WORK/fake:$PATH" FAKE_STATE="$WORK/state"
export ARDIA_PROFILES_MAP="$WORK/map.json" ARDIA_PROFILE_STATE="$WORK/profile-state"
PASS=0
FAILS=0

check() {
  local why=$1 expect=$2 got=$3
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
}

fresh() {
  rm -rf "$FAKE_STATE" "$ARDIA_PROFILE_STATE"
  mkdir -p "$FAKE_STATE"
  : > "$FAKE_STATE/calls"
  echo '{"alpha": {"id": "p-alpha", "name": "Alpha agents"}}' > "$ARDIA_PROFILES_MAP"
  echo '[{"id": "default", "name": "Main", "default": true, "sharesDataWith": ["p-alpha"]},
    {"id": "p-alpha", "name": "Alpha agents", "sharesDataWith": ["default"]},
    {"id": "p-lone", "name": "isolated-alpha-guest-1216", "sharesDataWith": []},
    {"id": "p-stray", "name": "Stray agents", "sharesDataWith": ["default"]}]' > "$FAKE_STATE/profiles.json"
}

creates() { grep -c '^ardia profiles.create' "$FAKE_STATE/calls" || true; }

fresh
check "a project name gives its profile" p-alpha "$("$TOOL" alpha)"
check "a project's display name gives its profile" p-alpha "$("$TOOL" "Alpha")"
"$TOOL" beta > /dev/null 2> "$WORK/err" && rc=0 || rc=$?
check "an unknown project is refused" 3 "$rc"
check "the refusal names --create" yes "$(grep -q -- '--create' "$WORK/err" && echo yes || echo no)"

fresh
"$TOOL" alpha --create > /dev/null 2> "$WORK/err" && rc=0 || rc=$?
check "a second shared profile for a project is refused (a new profile per lane)" 3 "$rc"
check "the refused create makes no profile" 0 "$(creates)"
check "the refusal names the profile to use" yes "$(grep -q p-alpha "$WORK/err" && echo yes || echo no)"

fresh
id=$("$TOOL" beta --create 2> /dev/null)
check "a new project gets one shared profile" 1 "$(creates)"
check "the new profile shares the default profile's data" 1 "$(grep -c 'shareDataWith=default' "$FAKE_STATE/calls")"
check "the new project's profile is found next time" "$id" "$("$TOOL" beta)"
"$TOOL" beta --create > /dev/null 2>&1 && rc=0 || rc=$?
check "a second create for the new project is refused" 3 "$rc"
check "the second create makes no profile" 1 "$(creates)"

fresh
"$TOOL" stray --create > /dev/null 2>&1 && rc=0 || rc=$?
check "a create is refused when a profile of that name already exists" 3 "$rc"
check "that refused create makes no profile" 0 "$(creates)"

fresh
"$TOOL" alpha --isolated > /dev/null 2>&1 && rc=0 || rc=$?
check "an isolated profile needs a reason" 64 "$rc"
"$TOOL" alpha --isolated --reason "   " > /dev/null 2>&1 && rc=0 || rc=$?
check "a blank reason is no reason" 64 "$rc"
check "no profile is made without a reason" 0 "$(creates)"

fresh
id=$("$TOOL" alpha --isolated --reason "guest test identity sign-in" --name isolated-alpha-guest-1217 2> /dev/null)
check "an isolated profile is made" 1 "$(creates)"
check "the isolated profile shares nothing" 0 "$(grep -c shareDataWith "$FAKE_STATE/calls" || true)"
check "the isolated profile is logged with its reason" "guest test identity sign-in" \
  "$(jq -r --arg id "$id" 'select(.id == $id) | .reason' "$ARDIA_PROFILE_STATE/isolated.jsonl")"
again=$("$TOOL" alpha --isolated --reason "same identity again" --name isolated-alpha-guest-1217 2> /dev/null)
check "an isolated profile of the same name is reused" "$id" "$again"
check "the reuse makes no profile" 1 "$(creates)"
"$TOOL" alpha --isolated --reason "x" --name "Stray agents" > /dev/null 2>&1 && rc=0 || rc=$?
check "an isolated name that shares Robin's data is refused" 3 "$rc"

fresh
"$TOOL" check p-alpha > /dev/null 2>&1 && rc=0 || rc=$?
check "check passes a project profile" 0 "$rc"
"$TOOL" check p-lone > /dev/null 2>&1 && rc=0 || rc=$?
check "check passes a profile that shares nothing" 0 "$rc"
"$TOOL" check default > /dev/null 2>&1 && rc=0 || rc=$?
check "check refuses Robin's own profile" 3 "$rc"
"$TOOL" check p-stray > /dev/null 2>&1 && rc=0 || rc=$?
check "check refuses a shared profile no project owns" 3 "$rc"
"$TOOL" check p-gone > /dev/null 2>&1 && rc=0 || rc=$?
check "check refuses a profile Ardia does not have" 3 "$rc"

printf 'ardia-profile: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
