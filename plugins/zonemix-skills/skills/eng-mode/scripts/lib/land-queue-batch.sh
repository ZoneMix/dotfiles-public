#!/usr/bin/env bash
# land-queue-batch.sh: decides which queued branches land-queue.sh tests together, and merges them in
# the gate's own repository, so the exact tree that would land can be checked first.
# Usage: sourced by land-queue.sh after gate-repo.sh. It reads that script's REPO, TARGET, STORE,
# SCRATCH, BRANCHES, TIPS, WAIVED and QUEUE, sets BASE, GATE, BATCH and COMBINED, and calls its stop.
# shellcheck disable=SC2034,SC2154 # the values above are land-queue.sh's
set -euo pipefail
MAX_BATCH=3

# Fetches the target and the queued branches, and stops when one is not where this run read it.
fetch_all() {
  local i got names=("$TARGET") want=()
  BASE="$(git -C "$REPO" rev-parse --verify --quiet "refs/heads/$TARGET^{commit}")" || stop "can't read $TARGET"
  want=("$BASE")
  for i in "${QUEUE[@]}"; do names+=("${BRANCHES[i]}") want+=("${TIPS[i]}"); done
  got="$(em_gate_fetch "$STORE" "$REPO" "${names[@]}")" || stop "the gate could not fetch the branches, as the reason above says"
  [[ "$got" == "$(printf '%s\n' "${want[@]}")" ]] ||
    stop "$TARGET or a queued branch moved since this run read it, so what was reviewed is not what would land; run the queue again"
  mkdir "$SCRATCH/base-$BASE" 2> /dev/null || true
  GATE="$SCRATCH/base-$BASE/gate.git"
  rm -rf "$GATE"
  GATE="$(em_gate_repo "$SCRATCH/base-$BASE" "$STORE")" || stop "the gate's repository could not be made"
}

# combine <commit> <index>: prints the merge of branch <index> onto <commit>, or fails when git's own
# merge can't make it, just as merge-reviewed.sh would refuse it.
combine() {
  local out
  [[ -z "$(em_merge_driver "$GATE" "$1" "${TIPS[$2]}")" ]] || return 1
  out="$(em_gate_git "$GATE" --attr-source="$1" merge-tree --write-tree --no-messages "$1" "${TIPS[$2]}")" || return 1
  em_gate_git "$GATE" -c user.name=land-queue -c user.email=land-queue@localhost commit-tree "${out%%$'\n'*}" \
    -p "$1" -p "${TIPS[$2]}" -m "Try ${BRANCHES[$2]}"
}

# True when landing branch <index> would change a path core_paths matches, or when the branch itself
# changes one. The 2 differ when the target has since renamed a file the branch edits. A rename counts
# on both sides, and a branch that git can't merge alone counts as core, since what it would change
# is unknown.
core() {
  local p alone hit specs=()
  while IFS= read -r p; do specs+=("$p"); done < <(em_config "$REPO" '.core_paths[]')
  [[ "${#specs[@]}" -gt 0 ]] || return 1
  alone="$(combine "$BASE" "$1")" || return 0
  hit="$(em_gate_git "$GATE" diff --no-ext-diff --no-renames --name-only "$BASE" "$alone" -- "${specs[@]}" &&
    em_gate_git "$GATE" diff --no-ext-diff --no-renames --name-only "$BASE...${TIPS[$1]}" -- "${specs[@]}")" ||
    stop "git can't list the paths ${BRANCHES[$1]} changes, as its error above says, so whether it touches a core path is unknown"
  [[ -n "$hit" ]]
}

# clashes <index> <decisions>: true when a ruling that waives a check of branch <index> is among those
# the batch already uses, since 1 decision waives 1 branch only.
clashes() {
  local d
  for d in ${WAIVED[$1]}; do [[ "$2" != *" $d "* ]] || return 0; done
  return 1
}

# Sets BATCH to the next branches and COMBINED to the target followed by each step of their merge.
build() {
  local i next used=" "
  BATCH=() COMBINED=("$BASE")
  for i in "${QUEUE[@]}"; do
    [[ "${#BATCH[@]}" -lt "$MAX_BATCH" ]] || break
    if core "$i"; then
      [[ "${#BATCH[@]}" -eq 0 ]] || break
      if next="$(combine "$BASE" "$i")"; then BATCH=("$i") COMBINED+=("$next"); else BATCH=(); fi
      break
    fi
    ! clashes "$i" "$used" || continue
    if ! next="$(combine "${COMBINED[${#BATCH[@]}]}" "$i")"; then
      [[ "${#BATCH[@]}" -eq 0 ]] || continue
      break
    fi
    BATCH+=("$i") COMBINED+=("$next") used="$used${WAIVED[i]}"
  done
}

tree_of() { em_gate_git "$GATE" rev-parse --verify "$1^{tree}"; }

# names <count>: the first <count> branches of the batch, joined by commas.
names() {
  local i out=""
  for ((i = 0; i < $1; i++)); do out="$out${out:+, }${BRANCHES[${BATCH[i]}]}"; done
  printf '%s\n' "${out:-$TARGET alone}"
}
