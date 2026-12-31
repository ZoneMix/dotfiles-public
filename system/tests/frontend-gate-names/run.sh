#!/usr/bin/env bash
# shellcheck disable=SC2016 # the cases and expected lines hold a literal $E and $F, as the skill's markdown does
# Tests for check_frontend_gate_names in scripts/lint/skills.sh against a made-up frontend-craft registry and
# scripts folder and a made-up eng-mode scripts folder, so a change to the real skills cannot break it. Each case
# writes frontend-craft's audit reference and expects the lint's exact lines, or none. The cases are the second cold
# review's step 2 tries (2026-12-29) and the rulings that answered them.
# Usage: system/tests/frontend-gate-names/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
SKILLS="skills"
FC="$SKILLS/frontend-craft"
EM="$SKILLS/eng-mode"
MD="$FC/references/audit.md"
mkdir -p "$FC/scripts" "$FC/references" "$EM/scripts"
printf '%s\n' '{"form":"vendored","from":"frontend-craft"}' '{"id":"colour.not-alone"}' '{"id":"colour.status-word"}' \
  '{"id":"a11y.contrast"}' '{"id":"motion.idle"}' '{"id":"process.agent-cli"}' '{"id":"layout.fold"}' \
  '{"id":"spacing.scale"}' '{"id":"text.no-person"}' > "$FC/rules.jsonl"
touch "$FC/scripts/ui-lint.mjs" "$FC/scripts/check-ui.js" "$EM/scripts/heavy-slot.sh" "$EM/scripts/helper.mjs"
FIXTURES="$(find "$SKILLS" -type f | sort)"

fail() { printf '  [FAIL] %s\n' "$*"; }
repo_files() { printf '%s\n' "$FILES" | grep -E "$1" || true; }
# shellcheck source=scripts/lint/skills.sh
source "$ROOT/scripts/lint/skills.sh"

WAY=", or if it is not a rule id, put it in a fenced block or write it another way"
want_span() {
  fail "$MD:$1 names $2, a part of a code span that starts with the rule family ${2%%.*} and a dot, so it is read as a rule id, but rules.jsonl has no such id; use an id from $FC/rules.jsonl, or follow its rename$WAY"
}
want_rules() { fail "$MD:$1 names $2 after --rules, but rules.jsonl has no such id; use an id from $FC/rules.jsonl, or follow its rename"; }
want_misspelt() { fail "$MD:$1 names $2, which is read as the rule id $3 with its family misspelt; write $3${4:-}"; }
want_script() {
  fail "$MD:$1 names $2, not a frontend-craft script; name a file under $FC/scripts/, or follow its rename, or if it is the audited project's own, write it without its scripts/ folder"
}
want_eng() { fail "$MD:$1 names \$E/$2, not an eng-mode script; name a file under $EM/scripts/, or follow its rename"; }

pass=0
bad=0
# check <name> <expected lines> <markdown line>...: writes the markdown as the only audit file and
# compares the lint's whole output with the expected lines.
check() {
  local name="$1" want="$2"
  shift 2
  printf '%s\n' "$@" > "$MD"
  FILES="$FIXTURES"$'\n'"$MD"
  compare "$name" "$want"
}

# compare <name> <expected lines>: runs the lint over $FILES and compares its whole output.
compare() {
  local name="$1" want="$2" got
  got="$(check_frontend_gate_names)"
  if [[ "$got" == "$want" ]]; then
    pass=$((pass + 1)); echo "PASS $name"
  else
    bad=$((bad + 1)); echo "FAIL $name"; printf 'want:\n%s\ngot:\n%s\n' "${want:-(nothing)}" "${got:-(nothing)}"
  fi
}

check "a wrong id fails in a sentence, a table cell, with a trailing dot and with a capital" \
  "$(want_span 1 colour.fake; want_span 2 colour.fake; want_span 3 colour.fake.; want_span 4 colour.Fake)" \
  'Run `colour.fake` first.' '| `colour.fake` | cell |' 'See `colour.fake.` here.' 'Then `colour.Fake` too.'
check "real ids pass in code spans and after --rules" "" \
  'Quote `colour.not-alone` and `a11y.contrast`.' 'Pass `--rules colour.not-alone,a11y.contrast`.' \
  '```bash' 'audit --rules colour.not-alone,a11y.contrast' '```'
check "a family the registry lacks passes, and a misspelt family fails" "$(want_misspelt 2 color.not-alone colour.not-alone "$WAY")" \
  'Not ours: `widget.fake`.' 'Misspelt: `color.not-alone`.'
check "a script frontend-craft lacks fails, and one it holds passes" \
  "$(want_script 1 scripts/nope.mjs; want_script 2 scripts/nope.js; want_script 3 scripts/check-ui.mjs)" \
  'Run `scripts/nope.mjs`.' 'Run `$F/scripts/nope.js`.' 'Run `scripts/check-ui.mjs`.' 'Run `$F/scripts/ui-lint.mjs`.'
check "each form of a fenced --rules argument is judged, in a backtick or a tilde fence" \
  "$(want_rules 2 colour.fake1; want_rules 3 colour.fake2; want_rules 4 colour.fake3; want_rules 5 colour.fake4
    want_rules 6 colour.fake5; want_rules 7 colour.fake6; want_rules 10 colour.fake7)" \
  '```bash' 'audit --rules colour.fake1' 'audit --rules=colour.fake2' 'audit --rules "colour.fake3"' \
  "audit --rules 'colour.not-alone,colour.fake4'" 'audit --rules colour.not-alone,colour.fake5' 'audit [--rules colour.fake6]' \
  '```' '~~~sh' 'audit --rules colour.fake7' '~~~'
check "an id behind =, in quotes, in brackets or before a colon in a code span is judged" \
  "$(want_span 1 colour.fake1; want_span 2 colour.fake2; want_span 3 colour.fake3; want_span 4 colour.fake4)" \
  '`--rules=colour.fake1`' '`--rules "colour.fake2"`' '`(colour.fake3)`' '`colour.fake4:`'
check "a tilde line inside a backtick fence does not end it" "$(want_rules 3 colour.fake1)" \
  '```bash' '~~~' 'audit --rules colour.fake1' '```' 'audit --rules colour.fake2'
check "a line of 3 backticks inside a fence of 4 does not end it" "$(want_rules 3 colour.fake1)" \
  '````bash' '```' 'audit --rules colour.fake1' '````' 'audit --rules colour.fake2'
check "a line of 3 backticks followed by text inside a fence of 3 does not end it" "$(want_rules 3 colour.fake1)" \
  '```bash' '``` not a close' 'audit --rules colour.fake1' '```' 'audit --rules colour.fake2'
check "dotted names with no rule family pass" "" \
  'Names: `example.com`, `v4.1`, `4.1.2`, `tailwind.config.mjs` and `api.text.dev`.'
check "a code span that starts with a rule family fails with the convention and its way out" \
  "$(want_span 1 motion.dev; want_span 1 motion.div; want_span 1 process.env.NODE_ENV
    want_span 2 layout.vue; want_span 2 spacing.scss; want_span 2 text.txt)" \
  'Code: `motion.dev`, `motion.div`, `process.env.NODE_ENV`' 'and `layout.vue`, `spacing.scss`, `text.txt`.'
check "an eng-mode script and a script in a URL are not judged against frontend-craft" "" \
  'Run `$E/scripts/helper.mjs`.' 'See [build](https://github.com/acme/app/blob/main/scripts/build.js).'
check "a non-id word in a fenced block passes, as the message's way out says" "" \
  '```js' 'const box = motion.div' '```'
check "a misspelt family after a fenced --rules fails" "$(want_misspelt 2 color.status-word colour.status-word)" \
  '```bash' 'audit --rules color.status-word' '```'
check "a real id behind = or in brackets before a colon in a code span passes" "" \
  'Pass `--rules=colour.not-alone`.' 'Cite `(a11y.contrast):`.'
check "a script under \$E is judged against eng-mode's scripts folder" \
  "$(want_eng 2 scripts/heavy-slots.sh; want_eng 2 scripts/ui-lint.mjs)" \
  '```bash' 'bash "$E/scripts/heavy-slots.sh" run -- node "$E/scripts/ui-lint.mjs"' 'bash "$E/scripts/heavy-slot.sh" run' '```'

FILES="$FIXTURES"
compare "a missing audit file fails, rather than passing with nothing checked" \
  "$(fail "$MD is missing, so the audit commands and Contract rows cannot be checked; restore it, or point this check at the file that holds the audit method now")"

echo "frontend-gate-names: $pass passed, $bad failed"
[[ $bad -eq 0 ]]
