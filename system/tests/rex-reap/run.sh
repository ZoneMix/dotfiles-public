#!/usr/bin/env bash
# Tests for system/local-bin/rex-reap against a fake rex: what a sweep may close, what the record hook takes as
# an agent's own session, and when the stop hook holds a turn. Usage: system/tests/rex-reap/run.sh
# shellcheck disable=SC2016,SC2034 # check() evals each quoted test, so its variables expand then
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/../../local-bin/rex-reap"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export FAKE="$WORK/fake" REX_REAP_STATE="$WORK/state" REX_REAP_JOBS="$WORK/jobs" REX_REAP_BIN="$HERE/fake-rex"
unset CLAUDE_CODE_ENTRYPOINT GROK_HOOK_PROBE
mkdir -p "$FAKE" "$REX_REAP_JOBS"
PASS=0
FAILS=0
check() {
  if eval "$2"; then PASS=$((PASS + 1)); else printf '  [FAIL] %s\n' "$1"; FAILS=$((FAILS + 1)); fi
}

# session_id AGE_SECONDS SUFFIX: a version 7 UUID session id made that long ago.
session_id() {
  local hex
  hex="$(printf '%012x' "$((($(date +%s) - $1) * 1000))")"
  printf 'session:%s-%s-7000-8000-%012d' "${hex:0:8}" "${hex:8:4}" "$2"
}
# open ID LABEL TABS: the fake server now holds this session.
open() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$FAKE/sessions"; }
reset() { rm -rf "$FAKE/sessions" "$REX_REAP_STATE"; : > "$FAKE/sessions"; }
is_open() { grep -q "^$1" "$FAKE/sessions"; }
# post AGENT COMMAND REPLY: the PostToolUse input Claude Code sends.
post() { jq -n --arg a "$1" --arg c "$2" --arg r "$3" '{session_id: $a, tool_name: "Bash", tool_input: {command: $c}, tool_response: {stdout: $r}}' | "$TOOL" record; }
stop() { jq -n --arg a "$1" '{session_id: $a, hook_event_name: "Stop"}' | "$TOOL" stop; }

reset
done_job="$(session_id 300 1)" busy_job="$(session_id 300 2)" new_job="$(session_id 2 3)" mine="$(session_id 300 4)" renamed="$(session_id 300 5)"
open "$done_job" job-done 0
open "$busy_job" job-busy 1
open "$new_job" job-new 0
open "$mine" my-notes 0
open "$renamed" report-draft 0
printf '%s\n' "$renamed" > "$REX_REAP_JOBS/report-draft-1223.session_id"
"$TOOL" sweep
check "a sweep closes a finished job session" '! is_open "$done_job"'
check "a sweep closes a finished job whose agent renamed its session" '! is_open "$renamed"'
check "a sweep leaves a job that still has a tab" 'is_open "$busy_job"'
check "a sweep leaves a session made seconds ago" 'is_open "$new_job"'
check "a sweep leaves the user's own empty session" 'is_open "$mine"'
check "a sweep logs what it closed" 'grep -q "job-done" "$REX_REAP_STATE/closed.log"'

reset
made="$(session_id 5 11)" other="$(session_id 5 12)" old="$(session_id 5000 13)"
open "$made" build-check 1
open "$other" someone-else 1
open "$old" old-session 1
post a1 'rex ls; rex new build-check --json -- make' "$old build-check"
check "record takes the session the command named" 'grep -qxF "$made" "$REX_REAP_STATE/agents/a1"'
check "record leaves a session made by someone else" '! grep -qxF "$other" "$REX_REAP_STATE/agents/a1"'
check "record leaves an older session the output lists" '! grep -qxF "$old" "$REX_REAP_STATE/agents/a1"'
post a2 'rex new' "$other"
check "record takes an unlabelled session by its printed id" 'grep -qxF "$other" "$REX_REAP_STATE/agents/a2"'
post a3 'echo build-check rex renew' "$made"
check "record ignores a command that makes no session" '[ ! -e "$REX_REAP_STATE/agents/a3" ]'
jq -n --arg id "$made" '{sessionId: "g1", toolName: "run_terminal_command", toolInput: {command: "rex -S local new x"}, toolResult: {output: $id}}' | "$TOOL" record
check "record reads the field names Grok sends" 'grep -qxF "$made" "$REX_REAP_STATE/agents/g1"'

out="$(stop a1)"
check "stop holds the turn once for a session still running" 'jq -e --arg id "$made" ".decision == \"block\" and (.reason | contains(\$id))" <<< "$out" > /dev/null'
check "stop never names another agent's session" '[[ "$out" != *"$other"* ]]'
check "stop asks only once per session" '[ -z "$(stop a1)" ]'
check "stop lets an agent with no sessions finish" '[ -z "$(stop nobody)" ]'
check "stop never holds a headless Claude run" '[ -z "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli stop a2)" ]'
check "stop never holds a headless Grok run" '[ -z "$(GROK_HOOK_PROBE=/dev/null stop a2)" ]'
printf '%s\tsomeone-else\t0\n' "$other" > "$FAKE/sessions"
check "stop closes the agent's own finished session without asking" '[ -z "$(stop a2)" ] && ! is_open "$other"'

touch "$FAKE/down"
check "a Rex server that is down fails no hook" '[ -z "$(stop a1)" ] && post a1 "rex new x" "" && "$TOOL" sweep'
check "input that is not JSON fails no hook" 'printf "rex new nonsense" | "$TOOL" record 2> /dev/null && printf "{" | "$TOOL" stop 2> /dev/null'

echo "rex-reap: $PASS passed, $FAILS failed"
[ "$FAILS" -eq 0 ]
