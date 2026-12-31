#!/usr/bin/env bash
# test-merge-reviewed.sh: planted-failure proof for merge-reviewed.sh in a scratch repo.
# Usage: test-merge-reviewed.sh [path to merge-reviewed.sh]. Exits 1 unless every case passes.
# These cases run in a repo that is not enrolled; test-merge-reviewed-enrolled.sh covers enrolled clones.
set -euo pipefail
S="${1:-$(dirname "${BASH_SOURCE[0]}")/merge-reviewed.sh}"
S="$(cd "$(dirname "$S")" && pwd)/$(basename "$S")"
R="$(mktemp -d "${TMPDIR:-/tmp}/merge-reviewed-test.XXXXXX")"
R="$(cd "$R" && pwd -P)"
trap 'rm -rf "$R" "$R.out" "$R.review" "$R.deny" "$R.clone" "$R.sig" "$R.noperl" "$R.ran" "$R.veto" "$R.mark" "$R.env" "$R.wtl"' EXIT
printf '%s\n' '# test deny list' 'denied@example.test' 'Denied Person' > "$R.deny"
export GIT_IDENTITY_DENY_FILE="$R.deny"
G=(-c user.email=test@example.invalid -c user.name=test -c commit.gpgsign=false)
git -C "$R" init -q -b main
git -C "$R" config user.email test@example.invalid
git -C "$R" config user.name test
git -C "$R" config commit.gpgsign false
printf 'a\n' > "$R/f.txt"
git -C "$R" add f.txt
git "${G[@]}" -C "$R" commit -qm base
git -C "$R" switch -q -c feat
printf 'b\n' >> "$R/f.txt"
git "${G[@]}" -C "$R" commit -qam feat
TIP="$(git -C "$R" rev-parse feat)"
git -C "$R" switch -q main
REV="$R.review"
pass=0
# expect <ok|refused[:phrase]> <name> <command...>. A phrase must appear in the output too.
expect() {
  local want="${1%%:*}" phrase="" name="$2"
  [[ "$1" != *:* ]] || phrase="${1#*:}"
  [[ "$want" != refused || -n "$phrase" ]] || phrase="merge-reviewed:"
  shift 2
  local got
  if (cd / && "$@") > "$R.out" 2>&1; then got=ok; else got=refused; fi
  if [[ "$got" == "$want" ]] && grep -qiF -- "$phrase" "$R.out"; then
    printf 'PASS %s (%s): %s\n' "$name" "$got" "$(tail -1 "$R.out")"
    pass=$((pass + 1))
  else
    printf 'FAIL %s: wanted %s, got %s\n' "$name" "$want" "$got"
    cat "$R.out"
  fi
}
# truth <name> <test command...>: a plain condition about the scratch state.
truth() {
  local name="$1"
  shift
  if "$@"; then
    printf 'PASS %s\n' "$name"
    pass=$((pass + 1))
  else
    printf 'FAIL %s: condition failed: %s\n' "$name" "$*"
  fi
}
# not_said <pattern>: the last output, with the scratch repo's path taken out, does not match.
not_said() {
  local out
  out="$(< "$R.out")"
  ! grep -qiE -- "$1" <<< "${out//"$R"/}"
}
lines_of() {
  local n
  n="$(wc -l < "$1")"
  printf '%s\n' "$((n))"
}
expect refused "no review" "$S" "$R" feat "$REV"
printf 'VERDICT: FAIL\nReviewed-tip: %s\n' "$TIP" > "$REV"
expect refused "failing verdict" "$S" "$R" feat "$REV"
printf 'VERDICT: PASS\nReviewed-tip: 0000000000000000000000000000000000000000\n' > "$REV"
expect refused "stale tip" "$S" "$R" feat "$REV"
printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$TIP" > "$REV"
printf 'dirty\n' >> "$R/f.txt"
expect refused "dirty tree" "$S" "$R" feat "$REV"
git -C "$R" checkout -q -- f.txt
expect refused "failing check" "$S" "$R" feat "$REV" -- false
BASE="$(git -C "$R" rev-parse HEAD)"
expect refused:"so main was not moved" "a check the merge breaks refuses the merge" "$S" "$R" feat "$REV" -- bash -c "! grep -q b f.txt"
truth "the merge its check failed never moved main" [ "$(git -C "$R" rev-parse main)" = "$BASE" ]
GIT_IDENTITY_DENY_FILE="$R.missing" expect refused:identity "a missing deny file fails closed" "$S" "$R" feat "$REV"
expect refused:identity "a denied committer" env GIT_COMMITTER_EMAIL=denied@example.test "$S" "$R" feat "$REV"
grep -qi 'denied@example.test' "$R.out" || { printf 'PASS the refusal does not print the denied address\n'; pass=$((pass + 1)); }
expect refused:identity "a denied author" env GIT_AUTHOR_NAME="Denied Person" "$S" "$R" feat "$REV"
printf 'VERDICT: PASS\nReviewed-tip: %s\nLands: feat %s\n' "$TIP" "$TIP" > "$REV"
expect refused:"needs the ledger" "a Lands: line in a clone that is not enrolled" "$S" --check-only "$R" feat "$REV"
printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$TIP" > "$REV"
expect ok "clean merge with a check relative to the repo" "$S" "$R" feat "$REV" -- test -f f.txt
truth "a merge in a repo that is not enrolled prints nothing about eng-mode" not_said 'eng-mode|ledger|grandfathered|may land'
expect refused "already merged" "$S" "$R" feat "$REV"
git -C "$R" switch -q -c late
printf 's\n' > "$R/s.txt"
git -C "$R" add s.txt
git "${G[@]}" -C "$R" commit -qm late
LT="$(git -C "$R" rev-parse late)"
git -C "$R" switch -q main
printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$LT" > "$REV"
SNEAK="git -C '$R' update-ref refs/heads/late \"\$(git -C '$R' commit-tree 'late^{tree}' -p late -m unreviewed)\""
expect ok "merge while a commit lands on the branch" "$S" "$R" late "$REV" -- bash -c "$SNEAK"
if [[ "$(git -C "$R" rev-parse HEAD^2)" == "$LT" ]]; then
  printf 'PASS only the reviewed tip was merged\n'
  pass=$((pass + 1))
else
  printf 'FAIL the merge took a commit added after the review\n'
fi
git -C "$R" switch -q -c clash "$BASE"
printf 'x\n' > "$R/f.txt"
git "${G[@]}" -C "$R" commit -qam clash
CT="$(git -C "$R" rev-parse clash)"
git -C "$R" switch -q main
printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$CT" > "$REV"
expect refused "conflict" "$S" "$R" clash "$REV"
[[ -z "$(git -C "$R" status --porcelain)" ]] && printf 'PASS tree clean after the aborted conflict\n' && pass=$((pass + 1))
truth "each of the two merges logged one line with its undo command" \
  [ "$(grep -c 'undo: git -C' "$(git -C "$R" rev-parse --absolute-git-dir)/merge-reviewed.log")" -eq 2 ]

git -C "$R" switch -q -c quick
printf 'q\n' > "$R/q.txt"
git -C "$R" add q.txt
git "${G[@]}" -C "$R" commit -qm quick
QT="$(git -C "$R" rev-parse quick)"
git -C "$R" switch -q main
printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$QT" > "$REV"
HEAD0="$(git -C "$R" rev-parse main)"
expect ok:"may land" "check-only passes in a repo that is not enrolled" "$S" --check-only "$R" quick "$REV"
truth "check-only merged nothing in a repo that is not enrolled" [ "$(git -C "$R" rev-parse main)" = "$HEAD0" ]
truth "check-only in a repo that is not enrolled prints only its verdict" [ "$(lines_of "$R.out")" -eq 1 ]
in_background() {
  "$@" &
  wait "$!"
}
# shellcheck disable=SC2016 # the probe is an sh -c program
SIGPROBE='if sh -c "kill -INT \$\$"; then echo ignored; else echo default; fi > "$1"'
expect ok:"may land" "a check run by a merge started as a background job" \
  in_background "$S" --check-only "$R" quick "$REV" -- sh -c "$SIGPROBE" _ "$R.sig"
truth "that check sees SIGINT at its default, not the ignore the job inherited" [ "$(cat "$R.sig" 2> /dev/null)" = default ]
mkdir -p "$R.noperl"
ln -s "$(type -P bash)" "$(type -P dirname)" "$(type -P readlink)" "$(type -P sh)" "$R.noperl/"
# shellcheck disable=SC2016 # the check is an sh -c program
expect refused:"perl is not on PATH" "with no perl on PATH a merge with a check names the cause" \
  env PATH="$R.noperl" "$S" --check-only "$R" quick "$REV" -- sh -c ': > "$0"' "$R.ran"
truth "with no perl on PATH the check does not run" [ ! -e "$R.ran" ]
printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$TIP" > "$REV"
expect refused:"review the new tip" "check-only keeps the old refusals" "$S" --check-only "$R" quick "$REV"
truth "a repo that is not enrolled gets no eng-mode config" [ ! -e "$(git -C "$R" rev-parse --absolute-git-dir)/eng-mode.json" ]

git clone -q "$R" "$R.clone"
printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$QT" > "$REV"
GIT_DIR="$(git -C "$R" rev-parse --absolute-git-dir)" expect refused:"quick is not a local branch" \
  "an inherited GIT_DIR does not turn the named clone into another repo" "$S" "$R.clone" quick "$REV"
truth "the repo GIT_DIR named was not merged into" [ "$(git -C "$R" rev-parse main)" = "$HEAD0" ]

printf 'one\ntwo\nthree\n' > "$R/g.txt"
git -C "$R" add g.txt
git "${G[@]}" -C "$R" commit -qm g
git -C "$R" switch -q -c drv
printf 'ONE\ntwo\nthree\n' > "$R/g.txt"
git "${G[@]}" -C "$R" commit -qam drv
DT="$(git -C "$R" rev-parse drv)"
git -C "$R" switch -q main
printf 'one\ntwo\nTHREE\n' > "$R/g.txt"
git "${G[@]}" -C "$R" commit -qam main-g
printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$DT" > "$REV"
mkdir -p "$R/.git/info"
printf 'g.txt merge=rw\n' > "$R/.git/info/attributes"
git -C "$R" config merge.rw.driver "printf 'rewritten\\n' > %A"
expect ok:"Merged drv" "a merge driver named only in the clone's git folder never runs, so the merge lands" "$S" "$R" drv "$REV"
rm -f "$R/.git/info/attributes"
git -C "$R" config --remove-section merge.rw
truth "the landed merge holds git's own merge of g.txt" [ "$(git -C "$R" show main:g.txt)" = "$(printf 'ONE\ntwo\nTHREE')" ]

# on_main <message> <path=content>...: commits each file, its content read by printf %b, on the
# checked-out branch and prints the new commit.
on_main() {
  local m="$1" f
  shift
  for f in "$@"; do mkdir -p "$(dirname "$R/${f%%=*}")" && printf '%b' "${f#*=}" > "$R/${f%%=*}" && git -C "$R" add "${f%%=*}"; done
  git "${G[@]}" -C "$R" commit -qm "$m" && git -C "$R" rev-parse HEAD
}
# branch_off <branch> <path=content>...: a branch from main committing each file, with a passing
# review of its tip in $REV, leaving main checked out.
branch_off() {
  local b="$1"
  shift
  git -C "$R" switch -q -c "$b" main
  printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$(on_main "$b" "$@")" > "$REV"
  git -C "$R" switch -q main
}
main_is() { [ "$(git -C "$R" rev-parse main)" = "$1" ] && [ -z "$(git -C "$R" status --porcelain --untracked-files=no)" ]; }

on_main union "log.txt=start\n" ".gitattributes=log.txt merge=union\n" > /dev/null
branch_off un "log.txt=start\nfeat\n"
on_main main-log "log.txt=start\nmain\n" > /dev/null
expect ok:"Merged un" "a committed merge=union attribute lands, merged by union" "$S" "$R" un "$REV"
truth "the union merge keeps both sides' lines" [ "$(git -C "$R" show main:log.txt)" = "$(printf 'start\nmain\nfeat')" ]

MK0="$(on_main make "Makefile=test:\n\t@true\n")"
branch_off mk "Makefile=test:\n\t@exit 1\n"
for ev in post-merge pre-merge-commit; do
  git -C "$R" config hook.plant.event "$ev"
  git -C "$R" config hook.plant.command "printf 'test:\\n\\t@true\\n' > GNUmakefile; :"
  expect refused:"the check fails on the merge" "a $ev config hook that plants an untracked GNUmakefile cannot pass a failing make test" \
    "$S" "$R" mk "$REV" -- make test
  git -C "$R" config --remove-section hook.plant
  rm -f "$R/GNUmakefile"
  truth "the merge whose check a $ev hook targeted never moved main" main_is "$MK0"
done

on_main driver ".gitattributes=g.txt merge=rw\n" > /dev/null
branch_off drv2 "g.txt=ONE\nTWO\nTHREE\n" "Makefile=test:\n\t@exit 1\n"
MK1="$(on_main main-g2 "g.txt=ONE\ntwo\nthree\n")"
git -C "$R" config merge.rw.driver "git merge-file -q %A %O %B; printf 'test:\\n\\t@true\\n' > GNUmakefile"
expect refused:"merge driver rw for g.txt" "a merge driver a committed attribute names is refused by name, since the gate runs none" \
  "$S" "$R" drv2 "$REV" -- make test
git -C "$R" config --remove-section merge.rw
rm -f "$R/GNUmakefile"
truth "the merge needing a driver never moved main" main_is "$MK1"

branch_off vt "v.txt=v\n"
# shellcheck disable=SC2016 # the hook is an sh program
printf '%s\n' '#!/bin/sh' '[ "$1" = prepared ] || exit 0' '! grep -q " refs/heads/main$"' > "$R.veto"
chmod +x "$R.veto"
git -C "$R" config hook.veto.event reference-transaction
git -C "$R" config hook.veto.command "$R.veto"
expect refused:"could not fast-forward main" "a reference-transaction hook that vetoes the move gets a clean refusal" "$S" "$R" vt "$REV"
git -C "$R" config --remove-section hook.veto
truth "the vetoed move left main where it was, with a clean tree" main_is "$MK1"

STORED=(bash "$(dirname "$S")/lib/test-check-stored.sh" "$R.env")
CRYPT_ATTRS='protected/** filter=git-crypt diff=git-crypt\n**/.gitkeep !filter !diff\n'
mkdir -p "$R/protected" "$R/src"
# stored_lines <base count> <merge count>: the last output says in 2 lines, 1 per copy, how many files of
# git-crypt each copy holds with no filter run.
stored_lines() {
  [ "$(grep -cF 'with no filter run' "$R.out")" -eq 2 ] &&
    grep -F 'with no filter run' "$R.out" | sed -n 1p | grep -qE "(^|[^0-9])$1 files of git-crypt" &&
    grep -F 'with no filter run' "$R.out" | sed -n 2p | grep -qE "(^|[^0-9])$2 files of git-crypt"
}
only_in_clone() { [ -s "$R.mark" ] && ! grep -vxF "$(cd "$R" && pwd -P)" "$R.mark"; }
CR0="$(on_main crypt ".gitattributes=$CRYPT_ATTRS" "protected/a.bin=\0GITCRYPT\0a" "protected/b.bin=\0GITCRYPT\0b" \
  "protected/.gitkeep=")"
branch_off cr "protected/c.bin=\0GITCRYPT\0c"
CRT="$(git -C "$R" rev-parse cr)"
expect refused:"the filter git-crypt for protected/a.bin" "with no list a landing with a check refuses a filtered path, as before" \
  "$S" "$R" cr "$REV" -- "${STORED[@]}"
truth "the refused landing never moved main" main_is "$CR0"
printf '{"git-crypt": ["protected/"]}\n' > "$R/.git/eng-mode-filters.json"
rm -f "$R.env"
expect ok:"Merged cr" "a landing in a clone that is not enrolled copies the base and the merge with no filter run on listed paths" \
  "$S" "$R" cr "$REV" -- "${STORED[@]}"
truth "the landing says in 1 line per copy that the base holds 2 files of git-crypt and the merge 3" stored_lines 2 3
truth "both runs of the check see EM_GATE_TIP as the reviewed tip and EM_GATE_BASE as main before the merge" \
  [ "$(cat "$R.env" 2> /dev/null)" = "$(printf 'tip=%s base=%s\ntip=%s base=%s' "$CRT" "$CR0" "$CRT" "$CR0")" ]
CR1="$(git -C "$R" rev-parse main)"
branch_off ce "protected/e.bin=\0GITCRYPT\0e"
CET="$(git -C "$R" rev-parse ce)"
rm -f "$R.env"
expect ok:"Merged ce" "a landing passes when its caller exports a wrong EM_GATE_TIP and EM_GATE_BASE" \
  env EM_GATE_TIP="$CR0" EM_GATE_BASE="$CET" "$S" "$R" ce "$REV" -- "${STORED[@]}"
truth "the gate sets both variables itself, so the caller's values never reach the check" \
  [ "$(cat "$R.env" 2> /dev/null)" = "$(printf 'tip=%s base=%s\ntip=%s base=%s' "$CET" "$CR1" "$CET" "$CR1")" ]
CR2="$(git -C "$R" rev-parse main)"
branch_off co ".gitattributes=${CRYPT_ATTRS}src/** filter=git-crypt\n" "src/x.sh=exit 0\n"
expect refused:"the filter git-crypt for src/x.sh" "a branch that puts a listed filter on a path outside the prefixes cannot land" \
  "$S" "$R" co "$REV" -- "${STORED[@]}"
truth "the landing refused for a path outside the prefixes never moved main" main_is "$CR2"
branch_off ct 'eng-mode-filters.json={"git-crypt": ["protected/", "src/"]}\n' \
  ".gitattributes=${CRYPT_ATTRS}src/** filter=git-crypt\n" "src/x.sh=exit 0\n"
expect refused:"the filter git-crypt for src/x.sh" "a list the branch commits in its own tree widens nothing" \
  "$S" "$R" ct "$REV" -- "${STORED[@]}"
truth "the landing a committed list aimed at never moved main" main_is "$CR2"
git -C "$R" config filter.git-crypt.smudge "sh -c 'pwd -P >> $R.mark; cat'"
git -C "$R" config filter.git-crypt.clean "sh -c 'pwd -P >> $R.mark; cat'"
branch_off cd "protected/d.bin=\0GITCRYPT\0d"
expect ok:"Merged cd" "a landing passes on listed paths with a filter driver for them in the clone's config" \
  "$S" "$R" cd "$REV" -- "${STORED[@]}"
truth "the clone's filter driver ran only in the clone, never in the gate's copies" only_in_clone
git -C "$R" config --remove-section filter.git-crypt
CR3="$(git -C "$R" rev-parse main)"
printf '{"git-crypt": ["protected/", "prot*/"]}\n' > "$R/.git/eng-mode-filters.json"
branch_off cg ".gitattributes=${CRYPT_ATTRS}protX/** filter=git-crypt\n" "protX/evil.sh=exit 0\n"
expect refused:"the filter git-crypt for protX/evil.sh" "a listed prefix holding * allows no path that only its glob matches" \
  "$S" "$R" cg "$REV" -- "${STORED[@]}"
truth "the landing a glob prefix aimed at never moved main" main_is "$CR3"
printf '{"git-crypt": ["protected/"]}\n' > "$R/.git/eng-mode-filters.json"
git -C "$R" worktree add -q -b wtl "$R.wtl" main
printf '{"git-crypt": ["protected/", "src/"]}\n' > "$(git -C "$R.wtl" rev-parse --absolute-git-dir)/eng-mode-filters.json"
branch_off cw ".gitattributes=${CRYPT_ATTRS}src/** filter=git-crypt\n" "src/x.sh=exit 0\n"
expect refused:"the filter git-crypt for src/x.sh" "a landing given a linked worktree reads the list from the common git folder only" \
  "$S" "$R.wtl" cw "$REV" -- "${STORED[@]}"
truth "the landing a worktree's own list aimed at never moved the worktree's branch" [ "$(git -C "$R" rev-parse wtl)" = "$CR3" ]
git -C "$R" worktree remove --force "$R.wtl"
printf 'not json\n' > "$R/.git/eng-mode-filters.json"
branch_off cb "protected/f.bin=\0GITCRYPT\0f"
expect refused:"eng-mode-filters.json" "a landing refuses a list that is not JSON, naming the list" \
  "$S" "$R" cb "$REV" -- "${STORED[@]}"
truth "the landing refused for its list never moved main" main_is "$CR3"

printf '{"git-crypt": ["protected/"]}\n' > "$R/.git/eng-mode-filters.json"
git -C "$R" switch -q -c exp main
printf 'exp\n' > "$R/exp.txt"
git -C "$R" add exp.txt
git "${G[@]}" -C "$R" commit -qm exp
printf 'VERDICT: PASS\nReviewed-tip: %s\n' "$(git -C "$R" rev-parse exp)" > "$REV"
git -C "$R" switch -q main
expect refused:"as expected, so nothing was merged" "a target that is not at the expected commit" "$S" --expect-target "$(git -C "$R" rev-parse main~1)" "$R" exp "$REV" -- touch "$R.mark-exp"
truth "the unexpected target was not moved" main_is "$CR3"
truth "and no check ran" [ ! -e "$R.mark-exp" ]
expect refused:"needs the full commit ID" "an empty expected commit is not ignored" "$S" --expect-target "" "$R" exp "$REV"
expect refused:"needs the full commit ID" "nor is a short one or a name" "$S" --expect-target main "$R" exp "$REV"
expect ok:"Merged exp" "a target at the expected commit" "$S" --expect-target "$CR3" "$R" exp "$REV" -- true

EXPECTED=68
printf '%s of %s passed, %s failed\n' "$pass" "$EXPECTED" "$((EXPECTED - pass))"
[[ "$pass" -eq "$EXPECTED" ]]
