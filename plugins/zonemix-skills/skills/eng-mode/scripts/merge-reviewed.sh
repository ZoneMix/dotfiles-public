#!/usr/bin/env bash
# merge-reviewed.sh: merge a branch into the checked-out branch only after a passing review of
# its exact tip, a clean tree and a green check, and log one line with the undo command.
# Usage: merge-reviewed.sh [--check-only] [--expect-target <commit>] <repo> <branch> <review-file> [-- <check command...>]
# The review file's first VERDICT: line must read "VERDICT: PASS", and it must hold a line
# "Reviewed-tip: <full commit ID>" equal to the branch tip. The merge is made in a repository the
# gate owns (lib/gate-repo.sh): it fetches the target and the branch, with every object checked,
# merges them with git merge-tree, reading attributes from the target's tree, and commits the merge
# with git commit-tree. The check runs in a copy of the target and then in a copy of the merge
# commit, both checked out there, through perl with SIGINT and SIGQUIT at their default, and a check
# given with no perl on PATH is refused before anything else. Only once both pass does the target
# move: the clone fetches the merge commit and fast-forwards to it, and the target must then name
# it. A conflict, or a path both sides changed whose attributes name a merge driver git lacks,
# refuses. The merge commit's author and committer are checked against the same deny
# file git-identity-guard reads, and a missing or empty file refuses the merge.
# In a clone enrolled with enroll.sh, the config's target must be checked out, and the review file
# needs one-word "Ticket: <id>" and "Round: <n>" lines naming the ticket's newest opened round.
# Every review line the ledger holds for that round must be a PASS of the tip, the newest report
# at the tip must have passed, and the branch must add no more than size_cap lines. A
# "Ruling: <size|rounds|report> <decision-id>" line waives that one rule once the owner approved the decision, for one branch
# only, and the merge records the ruling in the ledger. Only merges this script makes record a
# ruling, so the one-branch limit counts only those, and a spent decision is skipped for a later
# approved one on the same rule. A grandfathered branch skips the ticket,
# size, round and report checks while it still holds its tip from enrolment and that tip has not
# landed on the target. Each merge appends a merged status line to the ledger.
# A land branch lands a reviewed branch that conflicts with the target. Its review file, the land
# record, names the land branch's tip L in Reviewed-tip: and holds 1 "Lands: <reviewed branch> <T>"
# line. The round and report checks run for the reviewed branch at T, with its launch's ticket and
# that ticket's newest round, so the land record's own Ticket: and Round: lines are not looked up.
# The ledger's newest land-review line for L, under any ticket, must be a pass under the ticket
# with 0 high and 0 medium. T's lines must fit the size cap, and the land's own, those of L in
# neither T nor the target, must fit in what T leaves; "Ruling: size" waives only T's and
# "Ruling: land-size" only the land's, each tried only for a part over the cap, never with 1
# decision. T must still be the reviewed branch's tip, not yet in the target, with no merged line
# for its launch, and the target must have moved since T. L must hold the target's tip and at least
# 1 merge of it, every other commit only L holds being ordinary. A grandfathered T skips its own
# checks and counts 0 lines, but the land's own lines count and the land review is still needed,
# under the land record's Ticket:. A landing needs a check command, which must pass on L; then the
# target fast-forwards to L, and the merged line goes to the reviewed branch's launch. Only an
# enrolled clone takes a Lands: line, and the reviewed branch itself lands without one.
# --check-only runs every refusal that needs no merge, then exits 0 or 1, changing nothing. In an
# enrolled clone it checks the records against the config's target, which need not be checked out,
# skips the tree and identity checks, since no commit is made, and takes no check command.
# --expect-target refuses, before anything moves, unless the target is at that full commit ID, so a
# caller that tested a tree built on it lands that tree or nothing.
# shellcheck disable=SC2016 # single-quoted strings passed to ledger_says are jq filters
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_PREFIX
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$HERE/lib/eng-mode-lib.sh"
# shellcheck source=SCRIPTDIR/lib/gate-repo.sh
. "$HERE/lib/gate-repo.sh"
# shellcheck source=SCRIPTDIR/lib/review-file.sh
. "$HERE/lib/review-file.sh"

DENY_FILE="${GIT_IDENTITY_DENY_FILE:-$HOME/.agents/identity-deny.local}"
LOG_NOTE="" LEDGER="" AGENT="coordinator" BRANCH="" BRANCH_TIP="" LANDS="" LAND="" LAND_TIP="" RULINGS=""
SCRATCH="" GATE_REPO="" BASE="" EXPECT="" MERGE="" AUTHOR="" COMMITTER=""
IDENT_RE='^(.*) <([^>]*)> ([0-9]+ [-+][0-9]{4})$'
trap 'rm -rf "$SCRATCH"' EXIT

die() {
  printf 'merge-reviewed: %s\n' "$*" >&2
  exit 1
}

# Runs command $2... inside the copy $1, so a check that names relative paths reads the copy, with
# EM_GATE_TIP and EM_GATE_BASE set to the reviewed tip and the target before the merge.
in_copy() {
  local copy="$1"
  shift
  (cd "$copy" && export EM_GATE_TIP="$BRANCH_TIP" EM_GATE_BASE="$BASE" && em_exec_default_signals "$@")
}

# Runs the check command, if any, in the copy of the target before the merge.
run_base_check() {
  [[ $# -gt 0 ]] || return 0
  printf 'Running the check on the target before the merge: %s\n' "$*"
  in_copy "$SCRATCH/base" "$@" || die "the check fails on the target branch before any merge, so the base is broken; fix the base first, since a merge on it proves nothing"
}

# Refuses when the identity the merge commit would carry is denied, or when it can't be checked,
# and keeps both identities in AUTHOR and COMMITTER for the commit. The message never repeats the
# identity, since the deny list is private.
check_identity() {
  local repo="$1" patterns role ident
  patterns=""
  [[ -r "$DENY_FILE" ]] && patterns="$(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$DENY_FILE" || true)"
  [[ -n "$patterns" ]] ||
    die "the git identity check failed closed: $DENY_FILE is missing, unreadable or lists no identity, so the merge commit's author and committer can't be checked. Restore that local file, then retry"
  for role in AUTHOR COMMITTER; do
    ident="$(git -C "$repo" var "GIT_${role}_IDENT" 2> /dev/null)" ||
      die "git can't resolve the merge commit's $role identity in $repo; set the repo's work identity, then retry"
    if printf '%s\n' "$ident" | grep -qiF -e "$patterns"; then
      die "the merge commit's $role identity is on the deny list in $DENY_FILE; use this repo's work identity for the merge, then retry"
    fi
    [[ "$ident" =~ $IDENT_RE ]] ||
      die "git printed a $role identity for $repo that is not 'name <email> time zone', so the merge commit can't carry it; set the repo's work identity, then retry"
    printf -v "$role" '%s' "$ident"
  done
}

# export_ident <AUTHOR|COMMITTER> <ident>: exports GIT_<role>_NAME, _EMAIL and _DATE from a
# "name <email> time zone" identity.
export_ident() {
  [[ "$2" =~ $IDENT_RE ]] || return 1
  export "GIT_$1_NAME=${BASH_REMATCH[1]}" "GIT_$1_EMAIL=${BASH_REMATCH[2]}" "GIT_$1_DATE=${BASH_REMATCH[3]}"
}

# commit_merge <tree> <tip> <message>: prints the merge commit of <tree> on BASE and <tip>, made in
# the gate's repository under the identities check_identity kept.
commit_merge() {
  (
    export_ident AUTHOR "$AUTHOR" && export_ident COMMITTER "$COMMITTER" &&
      em_gate_git "$GATE_REPO" commit-tree "$1" -p "$BASE" -p "$2" -m "$3"
  )
}

check_review() {
  local review="$1" tip="$2" verdict reviewed
  [[ -f "$review" ]] || die "$review does not exist; a merge needs a review of the branch tip"
  verdict="$(grep -m 1 '^VERDICT:' "$review" || true)"
  [[ "$verdict" == 'VERDICT: PASS' ]] ||
    die "$review's first verdict line is '${verdict:-missing}', not 'VERDICT: PASS'; send the findings back to the builder and re-review"
  reviewed="$(grep -m 1 '^Reviewed-tip:' "$review" | awk '{ print $2 }' || true)"
  [[ "$reviewed" == "$tip" ]] ||
    die "$review reviewed ${reviewed:-no tip}, but the branch tip is $tip; commits after the review are unreviewed, so review the new tip"
}

# check_land <repo> <land branch> <review-file> <tip> <target> <enrolled> <check-only> <check words>:
# refuses unless the reviewed branch the Lands: line names is at its commit, the land branch holds
# it, and each commit only the land branch holds is ordinary or merges in a target commit. It sets
# BRANCH and BRANCH_TIP to the reviewed branch and commit, which the ledger checks are for.
check_land() {
  local repo="$1" land="$2" review="$3" tip="$4" target="$5" of at extra now commits c others p merges=0
  [[ "$(awk '{ sub(/\r$/, "") } $1 == "Lands:" { n++ } END { print n + 0 }' "$review")" -le 1 ]] ||
    die "$review has more than 1 Lands: line, so which reviewed branch it lands is unclear; keep only the line for the branch $land holds"
  [[ "$6" -eq 1 ]] ||
    die "$review has a Lands: line, which needs the ledger, but $repo is not enrolled; enroll it with $HERE/enroll.sh, or land a branch that does not conflict"
  [[ "$7" -eq 1 || "$8" -gt 0 ]] || die "landing $land needs a check command after --, run on its tip before $target moves"
  read -r of at extra <<< "$LANDS"
  now="$(git -C "$repo" rev-parse --verify --quiet "refs/heads/$of^{commit}" || true)"
  [[ -n "$at" && -z "$extra" && "$now" == "$at" ]] ||
    die "$review's line 'Lands: $LANDS' must name a reviewed branch and its tip, but $of is at ${now:-no commit}; write 'Lands: <reviewed branch> <tip>' with the tip whose round and report passed"
  [[ "$of" != "$land" ]] ||
    die "$land is the reviewed branch its own Lands: line names, and a reviewed branch lands as a plain branch; drop the Lands: line from $review"
  git -C "$repo" merge-base --is-ancestor "$at" "$tip" ||
    die "$land at $tip does not contain $of's tip $at, so it is not a land branch of $of; cut it from $at, merge $target in, and review its tip"
  ! git -C "$repo" merge-base --is-ancestor "$at" "refs/heads/$target" ||
    die "$of's reviewed tip $at is already in $target, and a reviewed tip lands once; land later work as a new branch with its own round"
  commits="$(git -C "$repo" rev-list --parents "$tip" --not "$at" "refs/heads/$target")" ||
    die "git could not list the commits $land adds to $at, as its error above says"
  while read -r c _ others; do
    for p in $others; do
      git -C "$repo" merge-base --is-ancestor "$p" "refs/heads/$target" ||
        die "$land holds the merge $c, whose parent $p is not on $target's history; a land branch merges in only $target, so cut a new one from $at"
      merges=1
    done
  done <<< "$commits"
  [[ "$merges" -eq 1 ]] || die "$land holds no merge of $target after $at, so it resolves nothing; land $of itself"
  ! git -C "$repo" merge-base --is-ancestor "refs/heads/$target" "$at" ||
    die "$target has not moved since the reviewed tip $at, so $land needs an ordinary round and report, since its merge brings in nothing $at lacks; open a round for $tip, and land it with no Lands: line"
  BRANCH="$of" BRANCH_TIP="$at" LAND="$land" LAND_TIP="$tip"
}

enrolled() {
  local cfg
  cfg="$(em_config_path "$1")" || return 1
  [[ -f "$cfg" ]]
}

# one_word <review-file> <name> <form> <where the value comes from>: prints the value of the first
# "<name>:" line, which must be one word.
one_word() {
  local review="$1" name="$2" form="$3" from="$4" value
  value="$(awk -v k="$name:" '{ sub(/\r$/, "") } $1 == k { $1 = ""; sub(/^[[:space:]]+/, ""); print; exit }' "$review")"
  [[ -n "$value" ]] || die "$review has no '$name: $form' line; add it, with $from"
  [[ "$value" != *[[:space:]]* ]] ||
    die "$review's $name: line holds more than one word, '$value'; write it as '$name: $form'"
  printf '%s\n' "$value"
}

# Prints the jq filter $1's raw output over the ledger, refusing when the ledger can't be read.
ledger_says() {
  local filter="$1"
  shift
  em_ledger_query "$LEDGER" "$filter" -r "$@" ||
    die "can't read the ledger $LEDGER; read jq's error above, and fix the line it names"
}

# waive_or_die <rule> <review-file> <refusal>: passes only when an approved ruling for the
# rule is not already spent on another branch, and keeps it for the ledger once the merge lands.
waive_or_die() {
  local rule="$1" review="$2" id used spent rc=0
  spent="$(ledger_says '[.[] | select(.event == "ruling" and .branch != $b) | .decision] | unique | .[]' --arg b "$BRANCH")"
  id="$(em_ruling_id "$rule" "$review" "$spent")" || rc=$?
  [[ "$rc" -ne 2 ]] || die "the $rule check can't be waived, since the owner's decision channel can't be read; read the reason above"
  if [[ "$rc" -eq 0 ]]; then
    printf 'The %s check is waived by decision %s in %s\n' "$rule" "$id" "$review"
    RULINGS="$RULINGS$rule $id"$'\n'
    return 0
  fi
  if id="$(em_ruling_id "$rule" "$review")"; then
    used="$(ledger_says '[.[] | select(.event == "ruling" and .decision == $d and .branch != $b)] | first
      | "\(.rule) check for branch \(.branch)"' --arg d "$id" --arg b "$BRANCH")"
    die "decision $id already waived the $used, and a decision waives one branch only; ask the owner for a new decision for $BRANCH"
  fi
  die "$3. A line \"Ruling: $rule <decision-id>\" in $review waives this once the owner approved that decision$(malformed_rulings "$review" "$rule")"
}

check_target() {
  local repo="$1" target="$2" want
  want="$(em_config "$repo" .target)" || exit 1
  [[ "$target" == "$want" ]] ||
    die "$repo has $target checked out, but its eng-mode target is $want, and work lands only there; run git -C $repo switch $want, then retry"
}

# True while the branch still holds its grandfathered tip from enrolment and that tip has not landed.
grandfathered() {
  local repo="$1" branch="$2" tip="$3" target="$4" name base
  while IFS=$'\t' read -r name base; do
    [[ "$name" == "$branch" ]] || continue
    if ! git -C "$repo" merge-base --is-ancestor "$base" "$tip" 2> /dev/null; then
      printf 'merge-reviewed: %s was grandfathered at %s, but its tip no longer contains that commit, as after a rebase, so it takes the normal checks: a Ticket and Round with a tool-run review and report, or a Ruling: line\n' \
        "$branch" "$base" >&2
    elif git -C "$repo" merge-base --is-ancestor "$base" "refs/heads/$target" 2> /dev/null; then
      printf 'merge-reviewed: %s was grandfathered at %s, but that work has landed on %s, so the exemption ended and it takes the normal checks\n' \
        "$branch" "$base" "$target" >&2
    else
      return 0
    fi
    return 1
  done < <(em_config "$repo" '(.grandfathered // []) | if type == "array" then .[] | objects | "\(.branch)\t\(.tip)" else empty end')
  return 1
}

check_size() {
  local repo="$1" tip="$2" review="$3" added cap
  added="$(em_added_lines "$repo" "$tip")" || die "can't count the lines $tip adds; read the error above"
  cap="$(em_config "$repo" .size_cap)" || exit 1
  [[ "$added" -gt "$cap" ]] || return 0
  waive_or_die size "$review" "the branch adds $added lines, over this clone's size_cap of $cap; split it into branches under the cap"
}

# check_land_size <repo> <review-file> <grandfathered>: the reviewed tip's lines must fit the cap,
# counting 0 when it is grandfathered, and the land branch's own, those in neither that tip nor the
# target, must fit in what it leaves. "Ruling: size" waives only the first part and
# "Ruling: land-size" only the second, each tried only for a part over the cap, with its own decision.
check_land_size() {
  local repo="$1" review="$2" t=0 own cap dup
  dup="$(awk '{ sub(/\r$/, "") } $1 == "Ruling:" && ($2 == "size" || $2 == "land-size") {
    if (($3 in r) && r[$3] != $2) { print $3; exit } r[$3] = $2 }' "$review")"
  [[ -z "$dup" ]] ||
    die "$review names decision $dup on both a Ruling: size and a Ruling: land-size line, and a decision waives 1 part only; ask the owner for a decision of its own for $LAND's lines"
  [[ "$3" -eq 1 ]] || t="$(em_added_lines "$repo" "$BRANCH_TIP")" ||
    die "can't count the lines $BRANCH_TIP adds; read the error above"
  own="$(em_land_lines "$repo" "$BRANCH_TIP" "$LAND_TIP")" || die "can't count $LAND's own lines; read the error above"
  cap="$(em_config "$repo" .size_cap)" || exit 1
  if [[ "$t" -gt "$cap" ]]; then
    waive_or_die size "$review" "$BRANCH at $BRANCH_TIP adds $t lines, over this clone's size_cap of $cap"
    t=0
  fi
  [[ "$((t + own))" -gt "$cap" ]] || return 0
  waive_or_die land-size "$review" "$LAND adds $own of its own lines, which with the $t counted for $BRANCH_TIP make $((t + own)), over this clone's size_cap of $cap"
}

# check_land_review <repo> <ticket>: the ledger's newest land-review line for the land branch's tip,
# under any ticket, must be a pass under <ticket> with 0 high and 0 medium.
check_land_review() {
  local bad
  bad="$(ledger_says '[.[] | select(.event == "land-review" and .tip == $l)]
    | if (any(.[]; .ticket == $t) | not) then "none" else last
      | if .ticket == $t and .verdict == "PASS" and .counts.high == 0 and .counts.medium == 0 then ""
        else "by \(.reviewer) is \(.verdict) with \(.counts.high) high and \(.counts.medium) medium, under ticket \(.ticket)" end end' \
    --arg t "$2" --arg l "$LAND_TIP")"
  [[ -n "$bad" ]] || return 0
  [[ "$bad" != none ]] ||
    die "the ledger has no land-review line for ticket $2 at $LAND_TIP, so no tool recorded a review of $LAND; record it with $HERE/review-round.sh land --repo $(printf %q "$1") --ticket $(printf %q "$2") --tip $LAND_TIP --reviewer <name> --high <n> --medium <n> --low <n> --verdict PASS|FAIL"
  die "the ledger's newest land review of $LAND_TIP $bad, and a land branch lands only when the newest land review of its tip, under any ticket, is a PASS under ticket $2 with 0 high and 0 medium; fix $LAND and review its new tip, or record a later passing review of $LAND_TIP under $2"
}

# check_round <repo> <review-file> <ticket> <round> <tip>
check_round() {
  local repo="$1" review="$2" ticket="$3" round="$4" tip="$5" newest last why qrepo qticket
  qrepo="$(printf %q "$repo")" qticket="$(printf %q "$ticket")"
  newest="$(ledger_says '[.[] | select(.event == "review-open" and .ticket == $t)] | last
    | if . == null then "" else "\(.round) \(.tip)" end' --arg t "$ticket")"
  [[ -n "$newest" ]] ||
    die "the ledger has no review-open line for ticket $ticket, so no tool opened its review; record its boundary with $HERE/review-round.sh boundary --repo $qrepo --ticket $qticket --file <file>, run $HERE/review-round.sh open --repo $qrepo --ticket $qticket --tip $tip, then review that round"
  [[ "${newest%% *}" == "$round" ]] ||
    die "$review cites round $round of ticket $ticket, but the ticket's newest round is ${newest%% *}, opened at ${newest#* }; the newest round decides, so cite round ${newest%% *} once its review is recorded"
  last="$(ledger_says '[.[] | select(.event == "review" and .ticket == $t and (.round | tostring) == $r)]
    | if . == [] then "" else "\(map(select(.verdict != "PASS")) | first | .verdict // "PASS") \(last | .tip)" end' \
    --arg t "$ticket" --arg r "$round")"
  [[ "$last" != "PASS $tip" ]] || return 0
  if [[ -z "$last" ]]; then
    why="the ledger has no review line for ticket $ticket round $round; record it with $HERE/review-round.sh record --repo $qrepo --ticket $qticket --round $round --reviewer <name> --classes <a,b> --high <n> --medium <n> --low <n> --verdict PASS|FAIL --tip $tip"
  elif [[ "${last%% *}" != PASS ]]; then
    why="the ledger records ticket $ticket round $round as ${last%% *}, not PASS, and a round passes only when every review line of it passes; send the findings back to the builder and open the next round"
  else
    why="the ledger's review of ticket $ticket round $round is of ${last#* }, not the branch tip $tip; open a round for the new tip"
  fi
  waive_or_die rounds "$review" "$why"
}

# The newest report at the tip decides, so a pass that a later run at the same commit failed is refused.
check_report() {
  local repo="$1" review="$2" tip="$3" last rerun why
  last="$(ledger_says '[.[] | select(.event == "report" and .commit == $c)] | last
    | if . == null then "" else "\(.gate) \(.exit) \(.check_log)" end' --arg c "$tip")"
  [[ "$last" != "pass 0 "* ]] || return 0
  rerun="$HERE/wip-gate.sh report --repo $(printf %q "$repo") --agent <builder> --commit $tip"
  if [[ -z "$last" ]]; then
    why="the ledger has no passing report at $tip, so no tool run proved the branch tip; run $rerun"
  else
    why="the newest report at $tip failed with gate ${last%% *} and exit $(printf '%s' "$last" | awk '{ print $2 }'); read its log ${last#* * }, fix the branch, then run $rerun"
  fi
  waive_or_die report "$review" "$why"
}

# check_enrolled <repo> <branch> <review-file> <tip> <target>: reads the ledger before any merge.
check_enrolled() {
  local repo="$1" branch="$2" review="$3" tip="$4" target="$5" ticket round
  check_target "$repo" "$target"
  LEDGER="$(em_ledger "$repo")" || exit 1
  AGENT="$(ledger_says '[.[] | select(.event == "launch" and .branch == $b)] | last | .agent // "coordinator"' --arg b "$branch")"
  if grandfathered "$repo" "$branch" "$tip" "$target"; then
    LOG_NOTE=", grandfathered"
    printf '%s is grandfathered in this clone'"'"'s eng-mode config, so the ticket, size, review round and report checks are skipped\n' "$branch"
    if [[ -n "$LANDS" ]]; then
      ticket="$(one_word "$review" Ticket '<id>' 'the ID given to review-round.sh land --ticket for this land branch')"
      check_land_size "$repo" "$review" 1
      check_land_review "$repo" "$ticket"
    fi
    return 0
  fi
  if [[ -n "$LANDS" ]]; then
    ticket="$(ledger_says '[.[] | select(.event == "launch" and .branch == $b)] | last | .ticket // ""' --arg b "$branch")"
    [[ -n "$ticket" ]] ||
      die "the ledger has no launch of $branch, so the ticket whose round must pass at $tip is unknown; only a launched branch lands through a land branch"
    [[ "$(ledger_says 'to_entries | (map(select(.value.event == "launch" and .value.branch == $b)) | last | .key) as $k
      | any(.[]; .key > $k and .value.event == "status" and .value.status == "merged" and .value.agent == $a)' \
      --arg b "$branch" --arg a "$AGENT")" == false ]] ||
      die "the ledger already records $AGENT's launch of $branch as merged, and a reviewed tip lands once; land later work through a new launch and round"
    round="$(ledger_says '[.[] | select(.event == "review-open" and .ticket == $t)] | last | .round // ""' --arg t "$ticket")"
  else
    ticket="$(one_word "$review" Ticket '<id>' 'the ID given to review-round.sh open --ticket for this review')"
    round="$(one_word "$review" Round '<n>' 'the N of the round=N that review-round.sh open printed for this review')"
    [[ "$round" =~ ^[1-9][0-9]*$ ]] || die "$review's Round: line is '$round', not a round number; write it as 'Round: <n>'"
  fi
  if [[ -n "$LANDS" ]]; then check_land_size "$repo" "$review" 0; else check_size "$repo" "$tip" "$review"; fi
  check_round "$repo" "$review" "$ticket" "$round" "$tip"
  check_report "$repo" "$review" "$tip"
  [[ -z "$LANDS" ]] || check_land_review "$repo" "$ticket"
}

# gate_merge <repo> <into> <tip> <branch> <target> <check-only>: fetches the target and the branch
# into the gate's repository, the store beside the ledger in an enrolled clone, refuses a merge
# driver git lacks or a conflict, and sets BASE, and MERGE to the merge commit unless only checking.
gate_merge() {
  local repo="$1" into="$2" tip="$3" branch="$4" target="$5" store fetched got_target got_branch hit out rc=0
  BASE="$(git -C "$repo" rev-parse --verify --quiet "$into^{commit}")" || die "can't read $target in $repo"
  [[ -z "$EXPECT" || "$BASE" == "$EXPECT" ]] || die "$target is at $BASE, not at $EXPECT as expected, so nothing was merged"
  SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/merge-reviewed.XXXXXX")" || die "can't make a scratch folder"
  store="$SCRATCH/store.git"
  [[ -z "$LEDGER" ]] || store="$(em_gate_store "$repo")" || exit 1
  fetched="$(em_gate_fetch "$store" "$repo" "$target" "$branch")" ||
    die "nothing was merged, since the gate could not fetch $target and $branch as the reason above says"
  GATE_REPO="$(em_gate_repo "$SCRATCH" "$store")" || exit 1
  { read -r got_target && read -r got_branch; } <<< "$fetched"
  [[ "$got_target" == "$BASE" ]] || die "$target moved from $BASE to $got_target during the checks; retry"
  em_gate_git "$GATE_REPO" merge-base --is-ancestor "$tip" "$got_branch" ||
    die "$branch moved to $got_branch during the checks, which no longer holds the reviewed tip $tip; review the new tip"
  if [[ -n "$LANDS" ]]; then
    em_gate_git "$GATE_REPO" merge-base --is-ancestor "$BASE" "$tip" ||
      die "$target is at $BASE, which $branch at $tip does not hold; merge $target into $branch again, resolve there, and get the new tip reviewed"
    MERGE="$tip"
    [[ "$6" -eq 1 ]] || em_gate_git "$GATE_REPO" update-ref refs/gate/merge "$MERGE" ||
      die "git could not mark $tip in the gate's repository, as its error above says, so nothing was merged"
    return 0
  fi
  hit="$(em_merge_driver "$GATE_REPO" "$BASE" "$tip")" ||
    die "git could not read the merge attributes of $target, as its error above says, so nothing was merged"
  [[ -z "$hit" ]] ||
    die "$target's attributes name the merge driver ${hit##*: merge: } for ${hit%: merge: *}, which both $target and $branch changed, and the gate runs no merge driver but git's own; merge $target into $branch, resolve ${hit%: merge: *} there so this merge needs no driver, and get the result reviewed"
  out="$(em_gate_git "$GATE_REPO" --attr-source="$BASE" merge-tree --write-tree --no-messages "$BASE" "$tip")" || rc=$?
  [[ "$rc" -ne 1 ]] || die "$branch conflicts with $target; merge $target into the branch, resolve there, and get the result reviewed"
  [[ "$rc" -eq 0 ]] || die "git merge-tree could not compute the merge of $tip into $target, as its error above says"
  [[ "$6" -eq 0 ]] || return 0
  if ! MERGE="$(commit_merge "${out%%$'\n'*}" "$tip" "Merge branch '$branch' at reviewed tip $tip")" ||
    ! em_gate_git "$GATE_REPO" update-ref refs/gate/merge "$MERGE"; then
    die "git could not make the merge commit in the gate's repository, as its error above says, so nothing was merged"
  fi
}

# make_copies <repo> <check-only> [check command...]: with a check, checks out the target and,
# unless only checking, the merge commit, both before either check runs, so no gate command follows
# a check, with the filters the owner's list in <repo> allows.
make_copies() {
  local repo="$1" only="$2" filters
  shift 2
  [[ $# -gt 0 ]] || return 0
  filters="$(em_gate_filters "$repo")" || die "nothing was merged; fix what the reason above names, then retry"
  em_gate_copy "$GATE_REPO" "$BASE" "$SCRATCH/base" "$filters" || die "nothing was merged; fix what the reason above names, then retry"
  [[ "$only" -eq 1 ]] || em_gate_copy "$GATE_REPO" "$MERGE" "$SCRATCH/merge" "$filters" ||
    die "nothing was merged; fix what the reason above names on the branch, then retry"
}

# Refuses a clone with uncommitted changes to tracked files, since a move would mix them in. It runs
# git status, which can start programs the clone's config names, so it runs only after the checks.
clean_tree() {
  [[ -z "$(git -C "$1" status --porcelain --untracked-files=no)" ]] ||
    die "$1 has uncommitted changes; a merge on a dirty tree mixes them in, so commit or move them first"
}

# refused_move <repo> <target>: refuses a fast-forward git did not finish. While the target still
# names BASE, it first puts back the files git may have checked out before the refusal.
refused_move() {
  local why="git could not fast-forward $2 to the merge commit $MERGE, as its error above says, such as when $1's git config holds a hook that refuses it, so nothing was recorded"
  [[ "$(git -C "$1" rev-parse --verify --quiet "refs/heads/$2" || true)" == "$BASE" ]] ||
    die "$why, and $2 names $(git -C "$1" rev-parse --verify --quiet "refs/heads/$2" || printf nothing); set $2 by hand"
  git -C "$1" read-tree -u --reset "$BASE" ||
    die "$why; $2 still names $BASE, but git could not put its files back, so run git -C $1 reset --hard $BASE"
  die "$why; $2 still names $BASE, with its files as they were"
}

# move_target <repo> <target>: fetches the merge commit into the clone and fast-forwards the target
# to it, and refuses unless the target then names it. These are the first git commands in the
# clone that can run what its config names, and they come after the checks.
move_target() {
  local repo="$1" target="$2" now
  clean_tree "$repo"
  [[ "$(git -C "$repo" rev-parse HEAD)" == "$BASE" ]] || die "$target moved from $BASE during the checks, so nothing was merged; retry"
  git -C "$repo" fetch -q --no-tags --no-write-fetch-head "$GATE_REPO" refs/gate/merge ||
    die "git could not fetch the merge commit $MERGE into $repo, as its error above says, so $target was not moved and nothing was recorded"
  git -C "$repo" merge --ff-only -q "$MERGE" || refused_move "$repo" "$target"
  now="$(git -C "$repo" rev-parse --verify --quiet "refs/heads/$target" || true)"
  [[ "$now" == "$MERGE" ]] ||
    die "after the fast-forward $target names ${now:-nothing}, not the merge commit $MERGE, so something in $repo's git config moved it; nothing was recorded, so set $target by hand"
}

# merge_tip <repo> <branch> <review-file> <target> <tip> [check command...]: runs the check on the
# merge commit's copy, then moves the target and logs the merge.
merge_tip() {
  local repo="$1" branch="$2" review="$3" target="$4" tip="$5" log
  shift 5
  if [[ $# -gt 0 ]] && ! in_copy "$SCRATCH/merge" "$@"; then
    die "the check fails on the merge of $branch into $target, $MERGE, so $target was not moved and nothing was recorded; fix it on the branch"
  fi
  move_target "$repo" "$target"
  log="$(git -C "$repo" rev-parse --absolute-git-dir)/merge-reviewed.log"
  printf '%s merged %s %s into %s as %s, review %s%s; undo: git -C %s reset --keep %s\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$branch" "$tip" "$target" "$MERGE" "$review" "$LOG_NOTE" "$repo" "$BASE" >> "$log"
  printf 'Merged %s into %s as %s. Logged to %s\n' "$branch" "$target" "$MERGE" "$log"
}

# record_merge <branch> <tip> <reason>: appends the spent rulings and the merged status, printing a
# command for each line it could not append.
record_merge() {
  local branch="$1" tip="$2" reason="$3" lines="" rule id line left=""
  while IFS=' ' read -r rule id; do
    [[ -z "$rule" ]] || lines="$lines$(jq -nc --arg r "$rule" --arg d "$id" --arg b "$branch" --arg t "$tip" \
      '{event: "ruling", agent: "coordinator", rule: $r, decision: $d, branch: $b, tip: $t}')"$'\n'
  done < <(printf '%s' "$RULINGS")
  lines="$lines$(jq -nc --arg a "$AGENT" --arg r "$reason" \
    '{event: "status", agent: $a, status: "merged", reason: $r}')"$'\n'
  while IFS= read -r line; do
    if [[ -z "$left" ]] && em_ledger_append "$LEDGER" "$line"; then continue; fi
    left="$left; jq -nc --argjson l $(printf %q "$line") '{v: 1, time: (now | todate)} + \$l' >> $(printf %q "$LEDGER")"
  done < <(printf '%s' "$lines")
  [[ -z "$left" ]] ||
    die "merged $branch at $tip, but could not append to the ledger $LEDGER; once the error above is fixed, run${left#;}"
}

# Prints the checked-out branch a merge lands on, refusing a detached HEAD or that branch.
checkout_target() {
  local repo="$1" branch="$2" target
  target="$(git -C "$repo" branch --show-current)"
  [[ -n "$target" ]] || die "$repo has a detached HEAD; check out the branch to merge into"
  [[ "$branch" != "$target" ]] || die "$branch is the checked-out branch; merge it from its target branch"
  printf '%s\n' "$target"
}

# Prints the config's target for --check-only in an enrolled clone, which needs it as a local
# branch but checked out nowhere, since nothing merges there.
records_target() {
  local repo="$1" branch="$2" target
  target="$(em_config "$repo" .target)" || exit 1
  git -C "$repo" rev-parse --verify --quiet "refs/heads/$target^{commit}" > /dev/null ||
    die "this clone's eng-mode target $target is not a local branch in $repo; create or fetch it, then retry"
  [[ "$branch" != "$target" ]] || die "$branch is this clone's eng-mode target; pass the branch that would land on it"
  printf '%s\n' "$target"
}

main() {
  local check_only=0 repo branch review target into=HEAD tip is_enrolled=0
  if [[ "${1:-}" == --check-only ]]; then
    check_only=1
    shift
  fi
  if [[ "${1:-}" == --expect-target ]]; then
    [[ "${2:-}" =~ ^[0-9a-f]{40,64}$ ]] || die "--expect-target needs the full commit ID the target must be at, not '${2:-}'"
    EXPECT="$2"
    shift 2
  fi
  repo="${1:-}" branch="${2:-}" review="${3:-}"
  [[ -n "$repo" && -n "$branch" && -n "$review" ]] ||
    die "usage: merge-reviewed.sh [--check-only] [--expect-target <commit>] <repo> <branch> <review-file> [-- <check command...>]"
  shift 3
  if [[ $# -gt 0 ]]; then
    [[ "$1" == -- ]] || die "unexpected argument '$1'; put the check command after --"
    shift
    [[ $# -eq 0 ]] || em_default_signals_ready merge-reviewed || exit 1
  fi
  BRANCH="$branch"
  git -C "$repo" rev-parse --git-dir > /dev/null 2>&1 || die "$repo is not a git repository"
  ! enrolled "$repo" || is_enrolled=1
  if [[ "$check_only$is_enrolled" == 11 ]]; then
    [[ $# -eq 0 ]] ||
      die "--check-only in an enrolled clone checks the records and runs no command there; drop the command after --, and run it in the landing script"
    target="$(records_target "$repo" "$branch")"
    into="refs/heads/$target"
  else
    target="$(checkout_target "$repo" "$branch")"
  fi
  tip="$(git -C "$repo" rev-parse --verify --quiet "refs/heads/$branch^{commit}")" ||
    die "$branch is not a local branch in $repo"
  ! git -C "$repo" merge-base --is-ancestor "$tip" "$into" ||
    die "$branch at $tip is already merged into $target; nothing to do"
  check_review "$review" "$tip"
  BRANCH_TIP="$tip" LANDS="$(lands_of "$review")"
  [[ -z "$LANDS" ]] || check_land "$repo" "$branch" "$review" "$tip" "$target" "$is_enrolled" "$check_only" "$#"
  [[ "$into" != HEAD ]] || check_identity "$repo"
  [[ "$is_enrolled" -eq 0 ]] || check_enrolled "$repo" "$BRANCH" "$review" "$BRANCH_TIP" "$target"
  gate_merge "$repo" "$into" "$tip" "$branch" "$target" "$check_only"
  make_copies "$repo" "$check_only" "$@"
  run_base_check "$@"
  if [[ "$check_only" -eq 1 ]]; then
    [[ "$into" != HEAD ]] || clean_tree "$repo"
    printf '%s at %s may land on %s: every check that needs no merge passed\n' "$branch" "$tip" "$target"
    return 0
  fi
  merge_tip "$repo" "$branch" "$review" "$target" "$tip" "$@"
  [[ "$is_enrolled" -eq 0 ]] ||
    record_merge "$BRANCH" "$BRANCH_TIP" "merge-reviewed.sh $branch at $tip${LANDS:+, landing $BRANCH at $BRANCH_TIP}"
}

main "$@"
