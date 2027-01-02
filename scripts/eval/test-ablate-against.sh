#!/usr/bin/env bash
# test-ablate-against.sh: contract test for ablate.sh --against, score.sh and verdict.sh, run against
# a scratch clone whose skill gets 1 committed edit. A stub claude on PATH stands in for the paid
# run: it copies the plugin it was pointed at, so a case can read what each arm held, and writes a
# fixed result. Nothing is spent.
# Usage: scripts/eval/test-ablate-against.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # single-quoted text here is the source of the stub claude
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ablate-against-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
C="$WORK/clone"
SKILL="plugins/zonemix-skills/skills/eng-mode"
RUNS="$C/$SKILL/evals/runs.jsonl"
G=(-c user.email=test@localhost -c user.name=test -c commit.gpgsign=false)
PASS=0
FAILS=0

mkdir -p "$WORK/bin" "$WORK/arms"
printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' \
  "n=\$((\$(ls '$WORK/arms' | wc -l) + 1))" 'plugin="$5"' "cp -R \"\$plugin\" '$WORK/arms/'\$n" \
  "printf '%s\\n' \"\$*\" > '$WORK/arms/'\$n/argv" \
  'while [[ "$1" != --json ]]; do shift; done' \
  "score=\"\$(sed -n \"\${n}p\" '$WORK/scores')\"" \
  'jq -n --argjson s "$score" "{cases: [{name: \"t1\", arms: {with: [range(3) | {graders: [{name: \"g\", score: \$s}]}]}}]}" > "$2"' \
  > "$WORK/bin/claude"
chmod +x "$WORK/bin/claude"
export PATH="$WORK/bin:$PATH"
[[ "$(command -v claude)" == "$WORK/bin/claude" ]] || exit 1

ok_case() { PASS=$((PASS + 1)); }
bad_case() {
  printf '  [FAIL] %s:\n' "$1"
  sed 's/^/    /' "$WORK/out"
  FAILS=$((FAILS + 1))
}
expect() {
  local want="$1" name="$2" phrase="$3" got
  shift 3
  if "$@" > "$WORK/out" 2>&1; then got=ok; else got=refused; fi
  if [[ "$got" == "$want" ]] && grep -qF -- "$phrase" "$WORK/out"; then ok_case; else bad_case "$name (wanted $want with '$phrase', got $got)"; fi
}
truth() {
  local name="$1"
  shift
  if "$@"; then ok_case; else bad_case "$name"; fi
}
arms() { find "$WORK/arms" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' '; }
ablate() { "$C/scripts/eval/ablate.sh" eng-mode "$@"; }
commit() { git "${G[@]}" -C "$C" commit -qm "$1" -- "$SKILL"; }

git clone -q "$ROOT" "$C"
git -C "$C" checkout -q "$(git -C "$ROOT" rev-parse HEAD)"
cp "$ROOT"/scripts/eval/*.sh "$C/scripts/eval/"
for i in 1 2 3 4 5; do
  mkdir -p "$C/$SKILL/evals/behavior/t$i/graders"
  printf -- '---\nmax_turns: 5\n---\n\nTask %s\n' "$i" > "$C/$SKILL/evals/behavior/t$i/prompt.md"
  printf -- '---\ntype: llm\n---\n\nok\n' > "$C/$SKILL/evals/behavior/t$i/graders/rubric.md"
done
git -C "$C" add -- "$SKILL"
commit "behavior cases"
OLD="$(git -C "$C" rev-parse HEAD)"

expect refused "a revision whose skill is the same is refused" "reads the same at HEAD and at HEAD" ablate --against HEAD
printf '\nAn edited rule.\n' >> "$C/$SKILL/SKILL.md"
expect refused "an uncommitted edit is not compared" "commit the edit first" ablate --against HEAD
printf 'A new reference.\n' > "$C/$SKILL/references/new-page.md"
git -C "$C" add -- "$SKILL"
commit "edit the skill"
expect refused "a revision that does not exist is refused" "is not a commit" ablate --against no-such-rev
expect refused "a revision from before the skill is refused" "has no $SKILL/SKILL.md at" \
  ablate --against "$(git -C "$C" rev-list --max-parents=0 HEAD | tail -1)"
expect refused "--against with no revision is refused" "--against needs a commit" ablate --against --run
expect ok "a dry run needs no patch and names the control" "the second with eng-mode as it stood at $OLD" ablate --against HEAD~1
expect ok "a dry run says nothing was spent" "Nothing was spent" ablate --against HEAD~1
truth "a dry run starts no paid run" [ "$(arms)" = 0 ]
truth "a dry run records nothing" [ ! -e "$RUNS" ]
expect refused "without --against the patch is still needed" "ablation.patch is missing" ablate

printf '0.9\n0.5\n' > "$WORK/scores"
expect ok "a run scores both arms" "Recorded 3 replicate line(s)" ablate --against "$OLD" --run
truth "it ran 2 arms" [ "$(arms)" = 2 ]
truth "the first arm has the edit" grep -q 'An edited rule' "$WORK/arms/1/skills/eng-mode/SKILL.md"
git -C "$C" show "$OLD:$SKILL/SKILL.md" > "$WORK/old-skill"
truth "the second arm has the old text" cmp -s "$WORK/old-skill" "$WORK/arms/2/skills/eng-mode/SKILL.md"
truth "a file the edit added is not in the second arm" [ ! -e "$WORK/arms/2/skills/eng-mode/references/new-page.md" ]
diff -rq "$WORK/arms/1" "$WORK/arms/2" | grep -v 'argv' > "$WORK/differ" || true
truth "nothing else in the plugin differs" [ "$(grep -vc 'skills/eng-mode' "$WORK/differ" || true)" = 0 ]
truth "both arms run the same cases" diff -r "$WORK/arms/1/evals/eng-mode" "$WORK/arms/2/evals/eng-mode"
for n in 1 2; do
  truth "arm $n does not hold the plan or the patch" [ ! -e "$WORK/arms/$n/skills/eng-mode/evals" ]
done
truth "the arms' commands differ only in the number" [ "$(sed 's|/2/|/N/|g; s|/2 |/N |g' "$WORK/arms/2/argv")" = "$(sed 's|/1/|/N/|g; s|/1 |/N |g' "$WORK/arms/1/argv")" ]
truth "each line records the control commit" [ "$(jq -r .against "$RUNS" | sort -u)" = "$OLD" ]

expect ok "an edit over the bar is kept" "VERDICT: KEEP the edit" "$C/scripts/eval/verdict.sh" eng-mode behavior
truth "the verdict names both commits" grep -q "against $OLD" "$WORK/out"
focus=("$C/scripts/eval/verdict.sh" eng-mode behavior --case t2)
jq -c '., (.case = "t2" | .score = 0)' "$RUNS" > "$WORK/batch"
cp "$WORK/batch" "$RUNS"
expect ok "improvement elsewhere cannot rescue the unchanged case" "VERDICT: INCONCLUSIVE" "${focus[@]}"
expect ok "the verdict identifies the requested case" "Case: t2" "${focus[@]}"
jq -c 'if .case == "t2" then .score = (if .condition == "with" then 1 else 0 end) else . end' "$WORK/batch" > "$RUNS"
expect ok "a focused gain over the bar is kept" "VERDICT: KEEP the edit" "${focus[@]}"
jq -c 'select(.case != "t2" or .condition != "without" or .run != 2)' "$WORK/batch" > "$RUNS"
expect refused "a missing control replicate invalidates the comparison" "expected 3 distinct replicates" "${focus[@]}"
jq -c 'if .case == "t2" and .run == 2 then .run = 1 else . end' "$WORK/batch" > "$RUNS"
expect refused "a repeated run cannot replace a missing one" "expected 3 distinct replicates" "${focus[@]}"
jq -c 'if .case == "t2" then .score = true else . end' "$WORK/batch" > "$RUNS"
expect refused "invalid case score" "invalid score" "${focus[@]}"
cp "$WORK/batch" "$RUNS"
expect refused "unknown case" "missing case" "$C/scripts/eval/verdict.sh" eng-mode behavior --case missing
expect refused "a typo cannot silently select every case" "usage:" "$C/scripts/eval/verdict.sh" eng-mode behavior --cases t2
rm -rf "$WORK/arms"/* "$RUNS"
printf '0.4\n0.8\n' > "$WORK/scores"
ablate --against "$OLD" --run > /dev/null 2>&1
expect ok "an edit that does harm is to be reverted" "VERDICT: REVERT" "$C/scripts/eval/verdict.sh" eng-mode behavior
rm -rf "$WORK/arms"/* "$RUNS"
printf '0.8\n0.8\n' > "$WORK/scores"
ablate --against "$OLD" --run > /dev/null 2>&1
expect ok "an edit that changes nothing is inconclusive" "VERDICT: INCONCLUSIVE" "$C/scripts/eval/verdict.sh" eng-mode behavior

# A line from another comparison at the same commit is no part of the newest batch.
jq -c 'select(.condition == "with") | .score = 0 | .against = "other"' "$RUNS" > "$WORK/other"
cat "$RUNS" >> "$WORK/other"
cp "$WORK/other" "$RUNS"
expect ok "another comparison at the same commit is left out" "with: mean 0.8" "$C/scripts/eval/verdict.sh" eng-mode behavior

printf 'ablate --against: %d passed, %d failed\n' "$PASS" "$FAILS"
[[ "$FAILS" -eq 0 && "$PASS" -eq 34 ]]
