#!/usr/bin/env bash
# shellcheck disable=SC2016 # check() evals each quoted test, so its variables expand then
# Tests for skill-watch, the hook that tells a running session a skill it loaded changed on disk.
# Each case drives the real script with the hook JSON Claude Code, Codex or Pi sends, against a
# throwaway HOME, plugin records and skill folders. Usage: system/tests/skill-watch/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$(cd "$HERE/../../local-bin" && pwd)/skill-watch"
WORK="$(mktemp -d)"
trap 'chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT
WORK="$(cd -P "$WORK" && pwd -P)"
export HOME="$WORK/home" XDG_STATE_HOME="$WORK/state"
unset CLAUDE_CONFIG_DIR
MARKET="$WORK/market"
LIVE="$MARKET/demo-plugin/skills/probe"
CACHE="$WORK/cache/demo-plugin/0.1.0/skills/probe"
OTHER="$WORK/repo/skills/other"
mkdir -p "$LIVE/references" "$CACHE" "$OTHER" "$HOME/.claude/plugins" "$HOME/.agents/skills"
printf -- '---\nname: probe\n---\nv1\n' > "$LIVE/SKILL.md"
printf 'ref a\n' > "$LIVE/references/a.md"
cp "$LIVE/SKILL.md" "$CACHE/SKILL.md"
printf -- '---\nname: other\n---\nv1\n' > "$OTHER/SKILL.md"
ln -s "$OTHER" "$HOME/.agents/skills/other"
jq -n --arg cache "$WORK/cache/demo-plugin/0.1.0" '{version: 2, plugins: {"demo-plugin@demo-market":
  [{scope: "user", installPath: $cache, version: "0.1.0", entryDeclarations: {relativeSource: "./demo-plugin"}}]}}' \
  > "$HOME/.claude/plugins/installed_plugins.json"
jq -n --arg m "$MARKET" '{"demo-market": {source: {source: "directory", path: $m}, installLocation: $m}}' \
  > "$HOME/.claude/plugins/known_marketplaces.json"

pass=0
fail=0
check() {
  if eval "$2"; then pass=$((pass + 1)); echo "PASS $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi
}
# hook <mode> <json>: runs skill-watch; stdout lands in $WORK/out, the exit code in $WORK/rc.
hook() {
  local rc=0
  printf '%s' "$2" | "$TOOL" "$1" > "$WORK/out" 2> "$WORK/err" || rc=$?
  echo "$rc" > "$WORK/rc"
}
load_skill() { hook record "{\"session_id\":\"$1\",\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Skill\",\"tool_input\":{\"skill\":\"$2\"},\"tool_response\":{\"success\":true},\"cwd\":\"/tmp\"}"; }
read_file() { hook record "{\"session_id\":\"$1\",\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"$2\"},\"cwd\":\"/tmp\"}"; }
prompt() { hook check "{\"session_id\":\"$1\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"hi\",\"cwd\":\"/tmp\"}"; }
context() { jq -r '.hookSpecificOutput.additionalContext' "$WORK/out"; }
quiet() { [ "$(cat "$WORK/rc")" = 0 ] && [ ! -s "$WORK/out" ]; }
# A rewrite one second on keeps the size but moves the mtime, as an editor saving a fix does.
touch_later() { touch -t "$(date -v+1S +%Y%m%d%H%M.%S)" "$1"; }

prompt s1
check "a session that loaded no skill hears nothing" 'quiet'

load_skill s1 demo-plugin:probe
check "loading a skill by name prints nothing" 'quiet'
prompt s1
check "an unchanged skill gives no notice" 'quiet'

printf -- '---\nname: probe\n---\nv2 with a new rule\n' > "$LIVE/SKILL.md"
prompt s1
check "an edit to the live plugin folder gives a UserPromptSubmit notice" \
  '[ "$(jq -r .hookSpecificOutput.hookEventName "$WORK/out")" = UserPromptSubmit ]'
check "the notice names the skill and the edited file by absolute path" \
  'context | grep -q "probe" && context | grep -qF "$LIVE/SKILL.md"'
check "the notice leaves out the file that did not change" '! context | grep -q "references/a.md"'
prompt s1
check "the notice is given once per change" 'quiet'

printf 'ref b\n' > "$LIVE/references/b.md"
rm "$LIVE/references/a.md"
prompt s1
check "an added file is named as added" 'context | grep -qF "added $LIVE/references/b.md"'
check "a removed file is named as removed" 'context | grep -q "removed references/a.md"'

read_file s2 "$HOME/.agents/skills/other/SKILL.md"
check "reading a skill file through a link prints nothing" 'quiet'
touch_later "$OTHER/SKILL.md"
prompt s2
check "a skill registered by a file read is watched at its real folder" 'context | grep -qF "$OTHER/SKILL.md"'
check "another session hears nothing about a skill it never loaded" 'prompt s1; quiet'

printf 'v3\n' > "$OTHER/SKILL.md"
read_file s2 "$OTHER/SKILL.md"
prompt s2
check "a file read again at its real path after its change gives no notice" 'quiet'

hook record '{"session_id":"cx1","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"sed -n 1,200p '"$LIVE"'/references/b.md"},"cwd":"/tmp"}'
printf 'ref b v2\n' > "$LIVE/references/b.md"
prompt cx1
check "a shell command that reads a skill file registers its skill" 'context | grep -qF "changed $LIVE/references/b.md"'

hook record '{"session_id":"s4","agent_id":"sub1","hook_event_name":"PostToolUse","tool_name":"Skill","tool_input":{"skill":"demo-plugin:probe"},"cwd":"/tmp"}'
printf 'v4\n' > "$LIVE/SKILL.md"
prompt s4
check "a subagent's skill load is not reported to the main session" 'quiet'

hook check 'not json {'
check "bad JSON on stdin exits 0 and prints nothing" 'quiet'
hook record '{"session_id":"../escape","tool_name":"Skill","tool_input":{"skill":"demo-plugin:probe"}}'
check "a session id that is not a plain token is ignored" 'quiet && [ ! -e "$WORK/state/escape" ]'

load_skill s5 demo-plugin:probe
printf 'v5\n' > "$LIVE/SKILL.md"
chmod -R a-w "$XDG_STATE_HOME"
prompt s5
check "an unwritable state folder still exits 0" '[ "$(cat "$WORK/rc")" = 0 ]'
chmod -R u+w "$XDG_STATE_HOME"

load_skill s7 demo-plugin:probe
printf 'v7\n' > "$LIVE/SKILL.md"
touch "$XDG_STATE_HOME/skill-watch/off"
prompt s7
check "the off file silences every session" 'quiet'
rm "$XDG_STATE_HOME/skill-watch/off"
prompt s7
check "removing the off file brings the notice back" 'context | grep -qF "$LIVE/SKILL.md"'

mkdir -p "$XDG_STATE_HOME/skill-watch/old-session"
touch -t 202001010000 "$XDG_STATE_HOME/skill-watch/old-session"
load_skill s6 demo-plugin:probe
check "a session folder idle for over a week is pruned when a new session records" \
  '[ ! -e "$XDG_STATE_HOME/skill-watch/old-session" ]'

printf 'skill-watch: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
