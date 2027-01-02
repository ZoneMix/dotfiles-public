#!/usr/bin/env bash
# Exercise report-only release baselines with a local origin and a separate builder clone.
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
# shellcheck disable=SC2016
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"

REPO="$T/repo"
ORIGIN="$T/published"
LEDGER="$T/records/ledger.jsonl"
mkdir "$T/bin"
printf "%s\n" "#!/bin/sh" '[ "$1 $2 $3" = "-o lstart= -p" ] && kill -0 "$4" || exit 1' 'echo "fixture $4"' > "$T/bin/ps"
printf "%s\n" "#!/bin/sh" 'shift 3; touch "$EM_CHECK_STARTED" || exit 1' \
  '"$@" || exit 1' 'case ${CHANGE:-} in' \
  '  drop) git tag -d wire/v2.0.0 ;;' \
  '  move) git checkout -q --detach HEAD^ ;;' \
  '  replace) git replace HEAD HEAD^ ;;' \
  '  damage) oid=$(git rev-parse refs/tags/lib/v1.0.0); obj=$(git rev-parse --git-common-dir)/objects; rm "$obj/$(echo "$oid" | cut -c1-2)/$(echo "$oid" | cut -c3-)" ;;' \
  'esac' > "$T/runner"
chmod +x "$T/bin/ps" "$T/runner"
export PATH="$T/bin:$PATH" GIT_ALLOW_PROTOCOL=file
new_repo "$ORIGIN"
gitc -C "$ORIGIN" -c tag.gpgsign=false tag -a lib/v1.0.0 -m release
gitc -C "$ORIGIN" -c tag.gpgsign=false tag -a wire/v2.0.0 -m contract
git -C "$ORIGIN" clone -q --no-local --no-tags --template= "$ORIGIN" "$REPO"
"$ENROLL" "$REPO" --ledger "$LEDGER" --check-runner "$(jq -nc --arg path "$T/runner" '[$path]')" > /dev/null
check='["sh","-ec","test -z \"$(git remote)\"; test \"$(git tag -l | wc -l)\" -eq 2; git rev-parse --verify refs/tags/lib/v1.0.0; git rev-parse --verify refs/tags/wire/v2.0.0"]'
launch tags change "$check" > /dev/null
WT="$T/repo-wt-feat-tags"
touch "$WT/change"
tip=$(commit_all "$WT" "test: change")
gitc -C "$WT" -c tag.gpgsign=false tag -a lib/v1.0.0 -m local
gitc -C "$WT" -c tag.gpgsign=false tag -a lib/v9.0.0 -m local
run_report() { report --agent tags --commit "$tip"; }
other="$T/other"
new_repo "$other"
gitc -C "$other" -c tag.gpgsign=false tag -a wire/v2.0.0 -m release
"$ENROLL" "$other" --ledger "$LEDGER" --check-runner "$(jq -nc --arg path "$T/runner" '[$path]')" > /dev/null
launch ordinary change '["sh","-ec","test -z \"$(git tag -l)\" && test -z \"$(git remote)\""]' --repo "$other" > /dev/null
touch "$T/other-wt-feat-ordinary/change"
other_tip=$(commit_all "$T/other-wt-feat-ordinary" "test: change")

store=$(bash -c '. "$1/lib/eng-mode-lib.sh"; . "$1/lib/gate-repo.sh"; em_gate_store "$2"' _ "$SCRIPTS" "$REPO")
mkdir -p "$(dirname "$store")"
policy="$store.release-tags.json"
snapshot="$store.release-snapshot.json"
prepare() { "$SCRIPTS/report-tags.sh" --repo "$REPO" --commit "${1:-$tip}"; }
jq -n --arg repo "$REPO" --arg source "$WT" '{repo:$repo,source:$source,modules:["lib"]}' > "$policy"
expect refused "linked worktree cannot be its own origin" "release snapshot source" prepare
jq -n --arg repo "$REPO" --arg source "$ORIGIN" '{repo:$repo,source:$source,modules:["lib","wire"]}' > "$policy"
expect refused "an opted-in report requires a prepared baseline" "release snapshot" run_report
expect ok "sharing a ledger does not opt in a second clone or copy its local tags" PASS \
  "$GATE" report --repo "$other" --agent ordinary --commit "$other_tip"
expect ok "snapshot comes from the published repository" "2 release tags" prepare
ln -s "$TMPDIR" "$T/temp-link"
TMPDIR="$T/temp-link/" expect ok "both release families reach a report under a linked temp root with a trailing slash" PASS run_report
log=$(jq -r 'select(.event == "report") | .check_log' "$LEDGER" | tail -1)
for ref in lib/v1.0.0 wire/v2.0.0; do
  truth "$ref uses the published tag object" grep -Fxq "$(git -C "$ORIGIN" rev-parse "refs/tags/$ref")" "$log"
done
same "no tags leak from the report into the builder" "lib/v1.0.0
lib/v9.0.0" git -C "$WT" tag -l
expect refused "a snapshot is single use" "release snapshot" run_report
expect ok "prepare a different commit" "2 release tags" prepare "$(git -C "$REPO" rev-parse HEAD)"
expect refused "a release snapshot cannot move to another commit" "release snapshot" run_report
prepare
state="$store.release-state.json"
jq '.created = 1' "$state" > "$T/expired"
cp "$T/expired" "$state"
expect refused "an expired snapshot never runs a check" "release snapshot" run_report
for mode in drop move replace damage; do
  prepare
  CHANGE=$mode expect refused "a check cannot $mode report evidence and still pass" "release snapshot" run_report
done
expect ok "prepare another check" "2 release tags" prepare
cp "$snapshot" "$T/old"
gitc -C "$ORIGIN" -c tag.gpgsign=false tag -a lib/v1.1.0 -m release
expect ok "preparation includes a new release" "3 release tags" prepare
cp "$T/old" "$snapshot"
expect refused "a superseded list cannot be replayed" "release snapshot" run_report
gitc -C "$ORIGIN" -c tag.gpgsign=false tag -fa lib/v1.0.0 -m replacement > /dev/null
expect refused "moving a published release refuses preparation" "changed" prepare
same "only checks that actually ran count as reports" 5 count_lines "$LEDGER" report tags
expect ok "an oversized snapshot cannot replace a usable file" "size refusal" /usr/bin/python3 -IB -c '
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from report_tags import load, save
path = Path(sys.argv[2])
save(path, {"value": "kept"})
try:
    save(path, {"value": "x" * (8 * 1024 * 1024)})
except ValueError as error:
    if "8 MiB" in str(error) and load(path) == {"value": "kept"}:
        print("size refusal")
        sys.exit(0)
sys.exit(1)
' "$SCRIPTS/lib" "$T/data"
finish 22
