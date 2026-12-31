#!/usr/bin/env bash
# Tests for scripts/configure-claude-hooks.sh and system/claude-hooks.json: --check names a guard the
# settings miss, a merge wires it once and keeps project hooks, a rerun changes nothing, and every
# *-guard hook in system/local-bin is listed in the fragment. Usage: system/tests/claude-hooks/run.sh
# shellcheck disable=SC2016,SC2034 # check() evals each quoted test, so its variables expand then
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TOOL="$ROOT/scripts/configure-claude-hooks.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK/home" CLAUDE_SETTINGS="$WORK/settings.json"
PASS=0
FAILS=0
check() {
  if eval "$2"; then PASS=$((PASS + 1)); else printf '  [FAIL] %s\n' "$1"; FAILS=$((FAILS + 1)); fi
}

jq -n --arg h "$HOME" '{model: "opus", hooks: {
  PreToolUse: [{matcher: "Bash", hooks: [{type: "command", command: ($h + "/.local/bin/no-heredoc-guard"), timeout: 5}]},
               {matcher: "Read|Edit", hooks: [{type: "command", command: "bash /project/guard-files.sh", timeout: 15}]}],
  Stop: [{hooks: [{type: "command", command: ($h + "/.local/bin/prose-lint hook claude-stop"), timeout: 10}]}]}}' > "$CLAUDE_SETTINGS"

out="$("$TOOL" --check)" && rc=0 || rc=$?
check "--check fails when a guard is not wired" '[ "$rc" = 1 ]'
check "--check names the missing guard with its event and matcher" '[[ "$out" == *"PreToolUse [Bash]: $HOME/.local/bin/ardia-open-guard"* ]]'
check "--check does not list a wired entry" '[[ "$out" != *"no-heredoc-guard"* ]]'

"$TOOL" > /dev/null
check "the merge wires the missing guard into the Bash group" \
  'jq -e --arg c "$HOME/.local/bin/ardia-open-guard" "[.hooks.PreToolUse[] | select(.matcher == \"Bash\") | .hooks[].command] | index(\$c) != null" "$CLAUDE_SETTINGS" > /dev/null'
check "the merge keeps one Bash group" '[ "$(jq "[.hooks.PreToolUse[] | select(.matcher == \"Bash\")] | length" "$CLAUDE_SETTINGS")" = 1 ]'
check "the merge keeps a project hook it does not list" 'jq -e ".hooks.PreToolUse[] | select(.matcher == \"Read|Edit\")" "$CLAUDE_SETTINGS" > /dev/null'
check "the merge keeps other settings" '[ "$(jq -r .model "$CLAUDE_SETTINGS")" = opus ]'
check "the merge adds no duplicate of a wired entry" \
  '[ "$(jq "[.. | .command? // empty | select(endswith(\"no-heredoc-guard\"))] | length" "$CLAUDE_SETTINGS")" = 1 ]'
check "the merge keeps a backup" '[ -f "$CLAUDE_SETTINGS.bak" ]'
check "--check passes after the merge" '"$TOOL" --check > /dev/null'
cp "$CLAUDE_SETTINGS" "$WORK/after-first.json"
"$TOOL" > /dev/null
check "a rerun changes nothing" 'cmp -s "$CLAUDE_SETTINGS" "$WORK/after-first.json"'

# The Stop hook leaves a reply's style misses for the next prompt, so that prompt must be the one to hand them over.
check "the next prompt hands over the reply check's deferred findings" \
  'jq -e "[.UserPromptSubmit[].hooks[].command] | index(\"~/.local/bin/prose-lint hook claude-prompt\") != null" "$ROOT/system/claude-hooks.json" > /dev/null'

for guard in "$ROOT"/system/local-bin/*-guard; do
  name="$(basename "$guard")"
  head -3 "$guard" | grep -q "PreToolUse hook" || continue
  check "$name is listed in system/claude-hooks.json" 'jq -e --arg n "$name" "[.. | .command? // empty | select(endswith(\"/\" + \$n))] | length > 0" "$ROOT/system/claude-hooks.json" > /dev/null'
  # A session whose python3 is macOS's /usr/bin/python3 (3.9) must still run every Python guard.
  if [ -x /usr/bin/python3 ] && head -1 "$guard" | grep -q python3; then
    py39_err="$(printf '%s' '{"tool_name":"Bash","cwd":"/tmp","tool_input":{"command":"cd /tmp; git add x; cat .env"}}' |
      /usr/bin/python3 "$guard" 2>&1 > /dev/null || true)"
    check "$name runs under /usr/bin/python3 with no error" '[ -z "$py39_err" ]'
  fi
done

printf 'claude-hooks: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
