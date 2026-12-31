#!/usr/bin/env bash
# Tests for prose-lint and its wiring: the samples, the command line, the Claude Code hooks,
# the gh shim and the commit-msg hook. Usage: system/tests/prose-lint/run.sh
# A sample named good-* must pass silently, fail-<rule>[--note] must fail on that rule alone,
# and warn-<rule>[--note] must warn on that rule alone and still exit 0.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$(cd "$HERE/../../local-bin" && pwd)"
LINT="$BIN/prose-lint"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/prose-lint-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export PROSE_LINT_STATE="$TMP/hook-state"
PASS=0
FAILS=0

ok() { PASS=$((PASS + 1)); }
bad() {
  printf '  [FAIL] %s\n' "$*"
  FAILS=$((FAILS + 1))
}
expect() { if [[ "$1" == "$2" ]]; then ok; else bad "$3: expected '$2', got '$1'"; fi; }
contains() { if [[ "$1" == *"$2"* ]]; then ok; else bad "$3: expected output to contain '$2', got: $1"; fi; }
lacks() { if [[ "$1" != *"$2"* ]]; then ok; else bad "$3: expected output without '$2', got: $1"; fi; }

# The distinct rule ids in prose-lint output, space-separated.
rules_in() { printf '%s\n' "$1" | sed -nE 's/^.*:[0-9]+: ([a-z-]+): .*/\1/p' | sort -u | tr '\n' ' ' | sed 's/ $//'; }


# A good sample passes silently, and a fail or warn sample meets its name.
check_sample() {
  local f="$1" profile="$2" base kind rule out rc=0
  base="$(basename "$f")"
  base="${base%.*}"
  kind="${base%%-*}"
  rule="${base#*-}"
  rule="${rule%%--*}"
  if [[ "$profile" == commit ]]; then
    out="$("$LINT" --commit-msg "$f")" || rc=$?
  else
    out="$("$LINT" --profile "$profile" "$f")" || rc=$?
  fi
  case "$kind" in
    good)
      expect "$rc:$out" "0:" "$profile/$base passes silently"
      ;;
    fail)
      expect "$rc" 1 "$profile/$base exit code"
      expect "$(rules_in "$out")" "$rule" "$profile/$base fails on $rule alone"
      ;;
    warn)
      expect "$rc" 0 "$profile/$base exit code"
      expect "$(rules_in "$out")" "$rule" "$profile/$base warns on $rule alone"
      lacks "$(printf '%s\n' "$out" | grep -v ' \[warn\]$' || true)" ":" "$profile/$base only warns"
      ;;
    *) bad "$f: sample names start with good-, fail- or warn-" ;;
  esac
}

test_samples() {
  local dir f
    for dir in "$HERE"/samples/*/; do
      for f in "$dir"*; do check_sample "$f" "$(basename "$dir")"; done
    done
}

test_cli() {
  local out rc=0
  out="$("$LINT" --profile note --warn-only "$HERE/samples/note/fail-dash.md")" || rc=$?
  expect "$rc" 0 "--warn-only exits 0 on a failure"
  contains "$out" ": dash: " "--warn-only still reports"
  contains "$out" "a colon only before a list" "the dash fix offers a colon only before a list, since voice.md calls a colon that replaces a dash no rewrite"
  rc=0
  "$LINT" --profile note < "$HERE/samples/note/fail-semicolon.md" > /dev/null || rc=$?
  expect "$rc" 1 "stdin with --profile is linted"
  rc=0
  "$LINT" < "$HERE/samples/note/fail-semicolon.md" > /dev/null 2>&1 || rc=$?
  expect "$rc" 2 "stdin without a profile is a usage error"
  rc=0
  "$LINT" --profile nope - < /dev/null > /dev/null 2>&1 || rc=$?
  expect "$rc" 2 "an unknown profile is a usage error"
  out="$("$LINT" --profile note --lines 1-2 "$HERE/samples/note/fail-dash.md")"
  expect "$out" "" "--lines reports only problems on those lines"
}

# PW-4 gave the plugin punctuation check in scripts/lint/skills.sh the same dash fix as prose-lint's dash rule.
test_skills_lint_dash() {
  local repo="$TMP/skills-lint" out
  mkdir -p "$repo/plugins/p"
  printf '%s\n' "Ship it — today." > "$repo/plugins/p/a.md"
  # shellcheck disable=SC2016 # the inner shell expands these when it runs
  out="$(cd "$repo" && FILES=plugins/p/a.md SKILLS=plugins/zonemix-skills/skills bash -c '
    fail() { printf "%s\n" "$*"; }
    repo_files() { printf "%s\n" "$FILES" | grep -E "$1" || true; }
    source "$1"
    check_prose_punctuation' _ "$HERE/../../../scripts/lint/skills.sh")"
  contains "$out" "plugins/p/a.md:1 uses an em dash" "skills lint: a plugin file with an em dash fails"
  contains "$out" "a colon only before a list" "skills lint: the dash fix offers a colon only before a list, as prose-lint's does"
}

# The notes folder is not a plaintext surface, and a secret never goes in it.
test_vault_secret_message() {
  local p out
  for p in note log agents; do
    out="$("$LINT" --profile "$p" "$HERE/samples/$p/fail-secret.md")" || true
    contains "$out" "never goes in a note" "secret: the $p message says the value never goes in a note"
    contains "$out" "point at where the value lives, or write REDACTED" "secret: the $p message still names the fix"
    lacks "$out" "plaintext surface" "secret: the $p message does not call the vault a plaintext surface"
  done
}


# Runs the post-tool hook on a tool call; $1 is the tool_input JSON.
post_tool() {
  jq -n --argjson ti "$1" '{hook_event_name: "PostToolUse", tool_name: "Write", tool_input: $ti}' |
    PROSE_LINT_VAULT="$TMP/vault" PROSE_LINT_REPOS="$TMP/repos" "$LINT" hook claude-post-tool
}

test_post_tool_hook() {
  local note="$TMP/vault/Note.md" out good="The fleet ran all night." dashed="The build is ready — ship it."
  mkdir -p "$TMP/vault/_agents/reports" "$TMP/repos/r" "$TMP/elsewhere"
  printf '%s\n' "$good" > "$note"
  out="$(post_tool "$(jq -n --arg p "$note" --arg c "$good" '{file_path: $p, content: $c}')")"
  expect "$out" "" "post-tool: a clean Write gets no feedback"
  printf '%s\n' "$dashed" > "$note"
  out="$(post_tool "$(jq -n --arg p "$note" --arg c "$dashed" '{file_path: $p, content: $c}')")"
  expect "$(printf '%s' "$out" | jq -r .decision)" block "post-tool: a failing Write is sent back to the agent"
  contains "$(printf '%s' "$out" | jq -r .reason)" "$note:1: dash:" "post-tool: the feedback names the line and rule"
  printf '%s\n%s\n%s\n' "Old line — written by Robin." "" "$good" > "$note"
  out="$(post_tool "$(jq -n --arg p "$note" --arg n "$good" '{file_path: $p, old_string: "x", new_string: $n}')")"
  expect "$out" "" "post-tool: an Edit is judged on its new text only"
  printf '%s\n%s\n%s\n' "$good" "" "$dashed" > "$note"
  out="$(post_tool "$(jq -n --arg p "$note" --arg n "$dashed" '{file_path: $p, old_string: "x", new_string: $n}')")"
  contains "$(printf '%s' "$out" | jq -r .reason)" "$note:3: dash:" "post-tool: an Edit reports the line in the saved file"
  out="$(post_tool "$(jq -n --arg p "$TMP/repos/r/README.md" --arg c "The fleet ran through the whole night and filed 4 findings against the dev build while the reviewers slept and the team waited for our first written report." '{file_path: $p, content: $c}')")"
  contains "$(printf '%s' "$out" | jq -r .hookSpecificOutput.additionalContext)" "long-sentence" "post-tool: warnings go to the agent as context"
  expect "$(printf '%s' "$out" | jq -r '.decision // "none"')" none "post-tool: warnings do not block"
  out="$(post_tool "$(jq -n --arg p "$TMP/vault/a.txt" --arg c "$dashed" '{file_path: $p, content: $c}')")"
  expect "$out" "" "post-tool: non-markdown files are skipped"
  out="$(post_tool "$(jq -n --arg p "$TMP/elsewhere/a.md" --arg c "$dashed" '{file_path: $p, content: $c}')")"
  expect "$out" "" "post-tool: markdown outside the vault and repos is skipped"
  out="$(post_tool "$(jq -n --arg p "$TMP/vault/_agents/reports/r.md" --arg c "$dashed" '{file_path: $p, content: $c}')")"
  expect "$out" "" "post-tool: generated agent reports are skipped"
}

stop_hook() { printf '%s' "$1" | "$LINT" hook claude-stop; }
prompt_hook() { printf '%s' "$1" | "$LINT" hook claude-prompt; }
# The note the next prompt in session $1 hands the model, or "" when there is none.
next_prompt_note() {
  { prompt_hook "$(jq -n --arg s "$1" '{session_id: $s, prompt: "next"}')" | jq -r '.hookSpecificOutput.additionalContext // ""'; } 2> /dev/null || true
}
reply_in() { jq -n --arg s "$1" --arg t "$2" --argjson a "${3:-false}" '{session_id: $s, stop_hook_active: $a, last_assistant_message: $t}'; }

test_stop_hook() {
  local out transcript="$TMP/t.jsonl"
  out="$(stop_hook "$(jq -n '{stop_hook_active: true, last_assistant_message: "Notes are in ~/overnight/log.md."}')")"
  expect "$out" "" "stop: a correction with no session to count it is never checked again"
  out="$(stop_hook "$(reply_in s0 "Done. The shim is live.")")"
  expect "$out" "" "stop: a clean reply passes"
  expect "$(next_prompt_note s0)" "" "stop: a clean reply leaves nothing for the next prompt"
  jq -nc '{type: "user", message: {content: "hi"}}' > "$transcript"
  jq -nc '{type: "assistant", message: {content: [{type: "text", text: "All green 🎉"}]}}' >> "$transcript"
  stop_hook "$(jq -n --arg t "$transcript" '{session_id: "s-transcript", stop_hook_active: false, transcript_path: $t}')" > /dev/null
  contains "$(next_prompt_note s-transcript)" "emoji" "stop: falls back to the transcript for the reply"
  # Block until the reply is clean, up to 3 times, then let it through with a note.
  local bad="Notes are in ~/overnight/log.md." n
  out="$(stop_hook "$(reply_in s1 "$bad")")"
  expect "$(printf '%s' "$out" | jq -r .decision)" block "stop: a reply with a correct-in-place finding is blocked"
  contains "$out" "attempt 1 of 3" "stop: the first correction counts attempt 1 of 3"
  for n in 2 3; do
    out="$(stop_hook "$(reply_in s1 "$bad" true)")"
    contains "$out" "attempt $n of 3" "stop: a correction that still fails is blocked again ($n of 3)"
  done
  out="$(stop_hook "$(reply_in s1 "$bad" true)")"
  expect "$(printf '%s' "$out" | jq -r '.decision // "none"')" none "stop: after 3 corrections the reply goes through"
  contains "$(printf '%s' "$out" | jq -r .systemMessage)" "after 3" "stop: the reply that goes through carries a note"
  contains "$(next_prompt_note s1)" "relative-path" "stop: a finding still open after the cap reaches the next prompt"
  out="$(stop_hook "$(reply_in s1 "$bad")")"
  contains "$out" "attempt 1 of 3" "stop: the next reply starts its own count"
  out="$(stop_hook "$(reply_in s1 "Notes are in /Users/me/overnight/log.md." true)")"
  expect "$out" "" "stop: a clean correction passes"
  out="$(stop_hook "$(reply_in s1 "$bad" true)")"
  contains "$out" "attempt 1 of 3" "stop: a clean correction resets the count"
}

# No full resend. Style misses wait for the next prompt, and only the
# findings the reader needs fixed now block, asking for the corrected lines alone.
test_stop_hook_classes() {
  local out note reason missing
  missing="$(python3 -I -c 'import importlib.machinery as m, importlib.util as u, sys
loader = m.SourceFileLoader("prose_lint", sys.argv[1])
lint = u.module_from_spec(u.spec_from_loader("prose_lint", loader))
loader.exec_module(lint)
print(" ".join(sorted(set(lint.PROFILES["reply"]) - set(lint.REPLY_CLASS))))' "$LINT" 2>&1)" || true
  expect "$missing" "" "classes: every rule on the reply profile has a reply class"
  out="$(stop_hook "$(reply_in s-dash "Done — shipped.")")"
  expect "$out" "" "classes: a dash-only reply is not blocked and prints nothing"
  note="$(next_prompt_note s-dash)"
  contains "$note" "dash" "classes: the dash finding reaches the next prompt"
  contains "$note" "went through as written" "classes: the note says the reply was not sent again"
  contains "$note" "Done — shipped." "classes: the note quotes the line that broke the rule"
  expect "$(next_prompt_note s-dash)" "" "classes: the dash finding reaches the next prompt only once"
  out="$(stop_hook "$(reply_in s-path "Notes are in ~/overnight/log.md.")")"
  reason="$(printf '%s' "$out" | jq -r .reason)"
  expect "$(printf '%s' "$out" | jq -r .decision)" block "classes: a reply with a relative path is blocked"
  contains "$reason" "reply:1: relative-path:" "classes: the block names the relative-path line"
  contains "$reason" "only the corrected lines" "classes: the block asks for the corrected lines alone"
  lacks "$reason" "Send the reply again" "classes: the block never asks for the whole reply again"
  out="$(stop_hook "$(reply_in s-mixed "$(printf 'Done — shipped.\n\nNotes are in ~/overnight/log.md.')")")"
  reason="$(printf '%s' "$out" | jq -r .reason)"
  contains "$reason" "relative-path" "classes: a mixed reply blocks on its correct-in-place finding"
  lacks "$reason" "dash" "classes: a mixed reply's block leaves out the deferred finding"
  contains "$(next_prompt_note s-mixed)" "dash" "classes: a mixed reply's deferred finding reaches the next prompt"
  stop_hook "$(reply_in s-mine "Done — shipped.")" > /dev/null
  expect "$(next_prompt_note s-other)" "" "classes: a deferred finding never shows in another session"
  contains "$(next_prompt_note s-mine)" "dash" "classes: the session that wrote the finding still gets it"
  expect "$(prompt_hook '{"prompt": "hi"}')" "" "classes: a prompt with no session gets no note"
}


test_gh_shim() {
  local out rc=0 body="$TMP/body.md"
  mkdir -p "$TMP/shim" "$TMP/real"
  cp "$BIN/gh" "$BIN/prose-lint" "$BIN/outbox_shapes.py" "$TMP/shim/"
  printf '%s\n' '#!/usr/bin/env bash' 'printf "REAL %s\n" "$*"' 'if [[ "$*" == *"-F -"* || "$*" == *"--input -"* || "$*" == *"--input=-"* ]]; then cat; fi' > "$TMP/real/gh"
  chmod +x "$TMP/real/gh"
  local p="$TMP/shim:$TMP/real:$PATH"
  expect "$(PATH="$p" gh --version)" "REAL --version" "gh: --version passes through"
  expect "$(PATH="$p" gh api repos/o/r --jq '.name')" "REAL api repos/o/r --jq .name" "gh: api passes through"
  expect "$(PATH="$p" gh pr view 1)" "REAL pr view 1" "gh: pr view passes through"
  out="$(PATH="$p" gh pr create --title "Example App — token exposed" --body "The fix is in.")"
  expect "$out" "REAL pr create --title Example App — token exposed --body The fix is in." "gh: a clean body passes, and titles are left alone"
  out="$(PATH="$p" gh pr create --title x --body "The fix is in — ship it." 2>&1)" || rc=$?
  expect "$rc" 1 "gh: a failing body stops the write"
  contains "$out" "body:1: dash:" "gh: the stop names the line and rule"
  lacks "$out" "REAL" "gh: the real gh never ran"
  printf '%s\n' "The fix is in; ship it." > "$body"
  rc=0
  PATH="$p" gh issue comment 5 --body-file "$body" > /dev/null 2>&1 || rc=$?
  expect "$rc" 1 "gh: --body-file is linted"
  rc=0
  PATH="$p" gh pr edit 5 --body="Done — merged." > /dev/null 2>&1 || rc=$?
  expect "$rc" 1 "gh: --body= is linted"
  out="$(printf '%s\n' "The fix is in." | PATH="$p" gh issue create -t x -F -)"
  contains "$out" "The fix is in." "gh: a body on stdin is linted and still reaches the real gh"
  out="$(PATH="$p" PROSE_LINT=off gh pr create --body "Done — merged.")"
  contains "$out" "REAL pr create" "gh: PROSE_LINT=off skips the prose rules"
  local leak="The log is at /Users/robin/Documents/run/out.log for review."
  rc=0
  out="$(PATH="$p" gh pr comment 5 --body "$leak" 2>&1)" || rc=$?
  expect "$rc" 1 "gh: a personal path in a body stops the write"
  contains "$out" "personal-path:" "gh: the stop names the personal-path rule"
  rc=0
  out="$(PATH="$p" PROSE_LINT=off gh pr comment 5 --body "$leak" 2>&1)" || rc=$?
  expect "$rc" 1 "gh: PROSE_LINT=off still stops a personal path"
  rc=0
  out="$(PATH="$p" gh issue create --title "Role 123456789012 reads the bucket" --body "The fix is in." 2>&1)" || rc=$?
  expect "$rc" 1 "gh: an account id in a title stops the write"
  contains "$out" "title:1: identifier:" "gh: the stop names the title line"
  rc=0
  out="$(PATH="$p" gh api repos/o/r/issues/5/comments -f body="$leak" 2>&1)" || rc=$?
  expect "$rc" 1 "gh: a gh api comment body is checked too"
  lacks "$out" "REAL" "gh: the real gh never ran for the api write"
  out="$(PATH="$p" gh api repos/o/r/issues/5/comments -f body="The fix is in.")"
  contains "$out" "REAL api" "gh: a clean gh api body passes"
  rc=0
  out="$(PATH="$p" gh api repos/o/r/issues/5/comments -F body="$leak" 2>&1)" || rc=$?
  expect "$rc" 1 "gh: a gh api -F body= field is checked"
  printf '%s\n' "$leak" > "$body"
  rc=0
  out="$(PATH="$p" gh api repos/o/r/issues/5/comments -F body=@"$body" 2>&1)" || rc=$?
  expect "$rc" 1 "gh: a gh api -F body=@file is checked"
  contains "$out" "personal-path:" "gh: the -F body=@file stop names the rule"
  local json="$TMP/input.json"
  jq -n --arg b "$leak" '{body: $b}' > "$json"
  rc=0
  out="$(PATH="$p" gh api repos/o/r/issues/5/comments --input "$json" 2>&1)" || rc=$?
  expect "$rc" 1 "gh: the body of a gh api --input file is checked"
  contains "$out" "body:1: personal-path:" "gh: the --input stop names the body line and rule"
  lacks "$out" "REAL" "gh: the real gh never ran for the --input write"
  rc=0
  out="$(jq -n '{title: "Role 123456789012 reads the bucket", body: "The fix is in."}' |
    PATH="$p" gh api repos/o/r/issues --input - 2>&1)" || rc=$?
  expect "$rc" 1 "gh: the title of a gh api --input - body on stdin is checked"
  contains "$out" "title:1: identifier:" "gh: the stdin --input stop names the title line"
  out="$(jq -n '{body: "The fix is in."}' | PATH="$p" gh api repos/o/r/issues/5/comments --input=-)"
  contains "$out" '"body": "The fix is in."' "gh: a clean --input body on stdin still reaches the real gh"
  printf '\211PNG\r\n' > "$TMP/asset.png"
  out="$(PATH="$p" gh api repos/o/r/releases/1/assets --input "$TMP/asset.png")"
  contains "$out" "REAL api" "gh: an --input that is not a JSON object passes through"
}

test_commit_msg_hook() {
  local repo="$TMP/repo" out rc=0 lintbin="$TMP/lintbin"
  mkdir -p "$lintbin"
  cp "$LINT" "$lintbin/"
  git init -q "$repo"
  (cd "$repo" && git config core.hooksPath .githooks && PATH="$lintbin:$PATH" "$LINT" install-commit-msg > /dev/null)
  expect "$([[ -x "$repo/.githooks/commit-msg" ]] && echo yes)" yes "commit-msg: installs into core.hooksPath"
  (cd "$repo" && "$LINT" install-commit-msg > /dev/null 2>&1) || rc=$?
  expect "$rc" 1 "commit-msg: never overwrites an existing hook"
  out="$(cd "$repo" && PATH="$lintbin:$PATH" git -c user.name=t -c user.email=t@example.com \
    commit -q --allow-empty -m "docs: note the fix" -m "The fix is in; ship it." 2>&1)"
  contains "$out" "semicolon" "commit-msg: warns on the body"
  expect "$(git -C "$repo" rev-list --count HEAD)" 1 "commit-msg: the commit still lands"
  out="$(cd "$repo" && PATH="$lintbin:$PATH" git -c user.name=t -c user.email=t@example.com \
    commit -q --allow-empty -m "docs: note the fix — house style" -m "The fix is in." 2>&1)"
  expect "$out" "" "commit-msg: a clean body passes and the subject is left alone"
}


# A count is written in digits, and the finding names the digits to write.
test_number_word() {
  local out rc=0
  out="$("$LINT" --profile note "$HERE/samples/note/fail-number-word--one.md")" || true
  contains "$out" "'one': write 1, 'two': write 2" "number-word: the finding names the digit to write"
  out="$("$LINT" --profile note "$HERE/samples/note/fail-number-word--compound.md")" || true
  contains "$out" "'twenty-one': write 21" "number-word: a hyphenated compound number is one count"
  contains "$out" "'two hundred': write 200" "number-word: a number word with hundred is one count"
  out="$("$LINT" --profile note "$HERE/samples/note/fail-number-word--couple.md")" || true
  contains "$out" "'A couple of': write 2" "number-word: a couple of is a count of 2"
  contains "$out" "'a dozen': write 12" "number-word: a dozen is a count of 12"
  contains "$out" ":5: number-word: 'three': write 3" "number-word: a count after a quote that closed on its own line is checked"
  out="$("$LINT" --profile note "$HERE/samples/note/fail-number-word--one.md")" || true
  expect "$(printf '%s\n' "$out" | sed -nE 's/^[^:]+:([0-9]+): number-word: .*/\1/p' | tr '\n' ' ')" "1 3 5 7 9 " \
    "number-word: 'one' before a counted noun fails on every line that has one"
  contains "$out" "'one': write 1, 'one': write 1" "number-word: 'one' before an acronym noun, and before any noun on a line with other counts, is counted"
  rc=0
  out="$(printf '%s\n' "The SİX team answered." | "$LINT" --profile note 2>&1)" || rc=$?
  expect "$rc:$out" "0:" "number-word: a non-ASCII letter that folds to i is no number word and never crashes"
  out="$(stop_hook "$(reply_in s-numbers "Done. Three findings are fixed.")")"
  expect "$out" "" "number-word: a reply with a number word is not blocked"
  contains "$(next_prompt_note s-numbers)" "number-word" "number-word: the reply finding reaches the next prompt"
}

# A model can't count its own words, and the hook only sees a reply once it is sent. A session
# can miss the limit again and again. So a repeat names the check that measures a draft before it goes.
# The reply here is 232 words.
test_stop_hook_repeat_length() {
  local long note draft="$TMP/draft.md"
  long="$(python3 -I -c 'print("\n\n".join(" ".join(["The gate passed on the build host today."] * 2) for _ in range(14)) + "\n\nIt lands on main tomorrow morning at nine.")')"
  printf '%s\n' "$long" > "$draft"
  contains "$("$LINT" --profile reply < "$draft" 2>&1)" "this reply has 232 words" "repeat: the check the note names measures a draft before it is sent"
  expect "$(stop_hook "$(reply_in s-len "$long")")" "" "repeat: an over-length reply is still not blocked"
  note="$(next_prompt_note s-len)"
  contains "$note" "reply-length" "repeat: the first over-length reply gets the plain note"
  lacks "$note" "over the limit in this session" "repeat: the first over-length reply carries no repeat count"
  stop_hook "$(reply_in s-len "Done. The shim is live.")" > /dev/null
  stop_hook "$(reply_in s-len "$long")" > /dev/null
  note="$(next_prompt_note s-len)"
  contains "$note" "reply 2 over the limit in this session" "repeat: the second over-length reply is counted, with a clean one between"
  contains "$note" "prose-lint --profile reply <" "repeat: the note names the command that measures a draft"
  contains "$note" "Aim for 150 words" "repeat: the note gives a target under the limit"
  stop_hook "$(reply_in s-len "$long")" > /dev/null
  contains "$(next_prompt_note s-len)" "reply 3 over the limit in this session" "repeat: the count keeps rising"
  stop_hook "$(reply_in s-len2 "$long")" > /dev/null
  lacks "$(next_prompt_note s-len2)" "over the limit in this session" "repeat: another session keeps its own count"
  stop_hook "$(reply_in s-len3 "$long")" > /dev/null
  stop_hook "$(reply_in s-len3 "$long")" > /dev/null
  note="$(next_prompt_note s-len3)"
  contains "$note" "reply 2 over the limit in this session" "repeat: 2 over-length replies with no prompt between keep the newest count"
  expect "$(printf '%s\n' "$note" | grep -c -- '- reply-length')" 1 "repeat: the note holds the length finding once"
  stop_hook "$(reply_in s-act "$long" true)" > /dev/null
  expect "$({ compgen -G "$PROSE_LINT_STATE/over-s-act*" || true; } | wc -l | tr -d ' ')" 0 "repeat: a correction being rechecked is not counted as a new reply"
  expect "$(stop_hook "$(jq -n --arg t "$long" '{stop_hook_active: false, last_assistant_message: $t}')")" "" "repeat: a reply with no session prints nothing"
  expect "$({ compgen -G "$PROSE_LINT_STATE/over-.*" || true; } | wc -l | tr -d ' ')" 0 "repeat: a reply with no session is never counted"
  stop_hook "$(reply_in s-len4 "$long")" > /dev/null
  next_prompt_note s-len4 > /dev/null
  stop_hook "$(reply_in s-len4 "$(printf '%s\n\nNotes are in ~/overnight/log.md.' "$long")")" > /dev/null
  stop_hook "$(reply_in s-len4 "$(printf '%s\n\nNotes are in /Users/me/overnight/log.md.' "$long")" true)" > /dev/null
  note="$(next_prompt_note s-len4)"
  contains "$note" "reply 2 over the limit in this session" "repeat: a long correction keeps the count the blocked reply earned"
  expect "$(printf '%s\n' "$note" | grep -c -- '- reply-length')" 1 "repeat: a long correction still leaves the length finding once"
  mkdir -p "$PROSE_LINT_STATE"
  printf '%s' "-5" > "$PROSE_LINT_STATE/over-s-neg.count"
  stop_hook "$(reply_in s-neg "$long")" > /dev/null
  expect "$(cat "$PROSE_LINT_STATE/over-s-neg.count")" 1 "repeat: a negative count starts again at 1"
}

test_samples
test_number_word
test_cli
test_skills_lint_dash
test_vault_secret_message
test_post_tool_hook
test_stop_hook
test_stop_hook_classes
test_stop_hook_repeat_length
test_gh_shim
test_commit_msg_hook
for unit in test_cookie_values.py test_lint_cost.py; do
  if python3 -I "$HERE/$unit" > "$TMP/$unit.log" 2>&1; then ok; else bad "$unit: $(tail -3 "$TMP/$unit.log" | tr '\n' ' ')"; fi
done
printf 'prose-lint tests: %d passed, %d failed\n' "$PASS" "$FAILS"
[[ "$FAILS" -eq 0 ]]
