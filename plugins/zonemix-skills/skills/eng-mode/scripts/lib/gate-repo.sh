#!/usr/bin/env bash
# gate-repo.sh: the repositories the gate works in, so that nothing a report or a merge runs before
# or during its check reads the git config of the builder's clone. An enrolled clone's store sits
# beside its ledger and only ever takes fetches, which check every object the clone sends. Each run
# makes its own repository in its scratch folder, borrowing the store's objects, and makes its merges
# there. Each copy a check runs in belongs to 1 more repository, made for that copy alone, so git
# config, hooks, refs and objects a check writes reach no other copy, no merge and no later run.
# Every command here runs with global and system config, hook files, attribute files, monitors,
# replace refs, automatic gc and lazy fetches off.
# Usage: . "<eng-mode>/scripts/lib/gate-repo.sh" after eng-mode-lib.sh, then call the em_* functions.
set -euo pipefail

# em_gate_git <gate repo> ARGS...: git on a gate repository only.
em_gate_git() {
  local repo="$1"
  shift
  (
    unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_CONFIG GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT \
      GIT_ATTR_SOURCE GIT_NAMESPACE GIT_REPLACE_REF_BASE GIT_PREFIX
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1 GIT_NO_REPLACE_OBJECTS=1 GIT_NO_LAZY_FETCH=1
    command git --git-dir="$repo" -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null \
      -c core.fsmonitor=false -c gc.auto=0 -c maintenance.auto=false "$@"
  )
}

# em_gate_store <clone>: prints the path of the enrolled clone's store, in gate/ beside its ledger.
em_gate_store() {
  local ledger common
  ledger="$(em_ledger "$1")" || return 1
  if ! common="$(em__git "$1" rev-parse --path-format=absolute --git-common-dir)" || ! common="$(cd "$common" && pwd -P)"; then
    em__err "can't find the git folder of $1"
    return 1
  fi
  printf '%s/gate/%s-%s.git\n' "$(dirname "$ledger")" "$(basename "$(dirname "$common")")" \
    "$(printf '%s' "$common" | cksum | awk '{ print $1 }')"
}

# em_gate_fetch <repo> <clone> <branch>...: fetches into <repo>, under its lock, with every object
# checked, the nth branch of <clone> as refs/clone/tip/<n>, so no branch name clashes with one fetched
# before, and the clone's remote-tracking branches, pruned, as refs/clone/remotes/. It prints the
# commit each branch now names, one per line, and makes <repo> first when it is missing.
em_gate_fetch() {
  local repo="$1" clone="$2" common i out="" rc=0 specs=('+refs/remotes/*:refs/clone/remotes/*')
  shift 2
  common="$(em__git "$clone" rev-parse --path-format=absolute --git-common-dir)" ||
    { em__err "can't find the git folder of $clone"; return 1; }
  for ((i = 1; i <= $#; i++)); do specs+=("+refs/heads/${!i}:refs/clone/tip/$i"); done
  mkdir -p "$(dirname "$repo")" || { em__err "can't make the folder of the gate's repository $repo"; return 1; }
  EM_LOCK_WAIT=600 em_lock "$repo" || return 1
  { [[ -d "$repo" ]] || em_gate_git "$repo" init -q --bare --template= "$repo" > /dev/null; } &&
    em_gate_git "$repo" -c fetch.fsckObjects=true -c transfer.fsckObjects=true fetch -q --no-tags --prune \
      --no-write-fetch-head --upload-pack='git upload-pack --strict' "$common" "${specs[@]}" || rc=1
  for ((i = 1; i <= $#; i++)); do
    [[ "$rc" -eq 0 ]] || break
    out="$out$(em_gate_git "$repo" rev-parse --verify --quiet "refs/clone/tip/$i^{commit}")"$'\n' || rc=1
  done
  em_unlock "$repo" || rc=1
  [[ "$rc" -eq 0 ]] ||
    { em__err "the gate could not fetch $* and the remote-tracking branches from $clone into $repo with every object checked, as git's error above says; when it names an object, the clone's copy of that object is damaged or is not what its name says, so find it with git -C $clone fsck and commit the work again from files you trust, and when it names a shallow clone, run git -C $clone fetch --unshallow"; return 1; }
  printf '%s' "$out"
}

# em__borrow <repo> <from> <refs>: makes the bare repository <repo>, borrowing the objects of <from>,
# with the branches <from> holds under <refs>/remotes/ as its only references.
em__borrow() {
  local repo="$1" from="$2" refs="$3" objects depth
  objects="$(cd "$from/objects" && pwd -P)" || { em__err "can't open the objects of $from"; return 1; }
  depth="$(printf '%s/remotes' "$refs" | awk -F/ '{ print NF }')"
  if ! { em_gate_git "$repo" init -q --bare --template= "$repo" > /dev/null &&
    printf '%s\n' "$objects" > "$repo/objects/info/alternates" &&
    em_gate_git "$from" for-each-ref --format="create refs/remotes/%(refname:lstrip=$depth) %(objectname)" "$refs/remotes/" |
    em_gate_git "$repo" update-ref --stdin; }; then
    em__err "can't make the gate's repository at $repo"
    return 1
  fi
}

# em_gate_repo <folder> <store>: makes this run's own repository at <folder>/gate.git, borrowing
# the objects of <store>, whose remote-tracking branches are its only references, and prints its path.
em_gate_repo() {
  em__borrow "$1/gate.git" "$2" refs/clone || return 1
  printf '%s\n' "$1/gate.git"
}

# em__attr_first <repo> <source> <attr> <allowed values regex>: reads the paths on stdin and prints
# the first "<path>: <attr>: <value>" line whose value, read from <source>'s tree, is not allowed.
em__attr_first() {
  em_gate_git "$1" check-attr --source="$2" --stdin "$3" | { grep -v -E ": $3: ($4)\$" || true; } | sed -n 1p
}

# em_gate_filters <clone>: prints, as compact JSON, the owner's list eng-mode-filters.json from the
# common git folder of <clone>, never a worktree or a commit: an object from a filter's name to the
# path prefixes it may sit on. With no file it prints {}. It refuses the whole list when the file is
# not 1 such object, or a prefix is empty, absolute, holds a .. part or does not end in /.
em_gate_filters() {
  local common file list=""
  common="$(em__git "$1" rev-parse --path-format=absolute --git-common-dir)" ||
    { em__err "can't find the git folder of $1"; return 1; }
  file="$common/eng-mode-filters.json"
  if [[ ! -e "$file" && ! -L "$file" ]]; then printf '{}\n'; return 0; fi
  [[ ! -f "$file" || ! -r "$file" ]] || list="$(jq -sc '
    def prefix: type == "string" and length > 0 and endswith("/") and (startswith("/") | not)
      and all(split("/")[]; . != "..") and (contains("\u0000") | not);
    select(length == 1 and (.[0] | type == "object" and all(to_entries[];
      (.key | length > 0 and (contains("\u0000") | not)) and (.value | type == "array" and all(.[]; prefix)))))
    | .[0]' "$file")" || list=""
  [[ -n "$list" ]] ||
    { em__err "the owner's list $file is not a readable file holding 1 JSON object from a filter's name to a list of path prefixes, each not empty, not absolute, with no .. part and ending in /, such as {\"git-crypt\": [\"protected/\"]}, so the gate allows no filter and copies nothing; fix or remove it"; return 1; }
  printf '%s\n' "$list"
}

# em_gate_copy <repo> <commit> <folder> <filters>: checks <commit> out, detached, at <folder>, as a
# worktree of a repository made for it at <folder>.git, and runs no filter. A path whose filter
# attribute, read from <commit>'s tree, has a value passes only when <filters>, as em_gate_filters
# prints them, give that filter a prefix of the path, compared as bytes, and its file stays as its
# filter left it in the repository, while line-ending, ident and encoding attributes apply to it as to
# every other path. Any other is refused by its path and filter. It prints how many files of each
# allowed filter the copy holds. The attributes go through the file <folder>.attrs, since bash 3.2
# can't wait on a process substitution for its status.
em_gate_copy() {
  local LC_ALL=C repo="$1" commit="$2" name prefix path value what i k keys=() counts=() names=() prefixes=() line="" attrs="$3.attrs"
  em_gate_git "$repo" ls-tree -r -z --name-only --full-tree "$commit" |
    em_gate_git "$repo" check-attr -z --source="$commit" --stdin filter > "$attrs" ||
    { em__err "git could not read the filter attributes of $commit, as its error above says"; return 1; }
  while IFS= read -r -d '' name; do keys+=("$name") counts+=(0); done < <(printf '%s' "$4" | jq -j 'keys_unsorted[] | (., "\u0000")')
  while IFS= read -r -d '' name && IFS= read -r -d '' prefix; do names+=("$name") prefixes+=("$prefix"); done < <(
    printf '%s' "$4" | jq -j 'to_entries[] | .key as $k | .value[] | ($k, "\u0000", ., "\u0000")')
  while IFS= read -r -d '' path && IFS= read -r -d '' _ && IFS= read -r -d '' value; do
    [[ "$value" != unspecified && "$value" != unset ]] || continue
    for i in "${!names[@]}"; do
      [[ "$value" != set && "$value" == "${names[i]}" && "$path" == "${prefixes[i]}"* ]] || continue
      for k in "${!keys[@]}"; do [[ "${keys[k]}" != "$value" ]] || counts[k]=$((counts[k] + 1)); done
      continue 2
    done
    what="name the filter $(printf %q "$value")"
    [[ "$value" != set ]] || what="set the filter attribute with no filter named"
    em__err "the attributes of $commit $what for $(printf %q "$path"), and the gate runs no filter, such as Git LFS, so its copy would hold the bytes git stores rather than the files a checkout makes; commit $(printf %q "$path") without that attribute, or have the clone's owner list a prefix of it for that filter in eng-mode-filters.json in the clone's common git folder"
    return 1
  done < "$attrs"
  rm -f "$attrs"
  em__borrow "$3.git" "$repo" refs || return 1
  em_gate_git "$3.git" worktree add -q --detach "$3" "$commit" ||
    { em__err "git could not check $commit out at $3 in the gate's repository, as its error above says"; return 1; }
  for i in "${!keys[@]}"; do
    [[ "${counts[i]}" -eq 0 ]] || line="${line:+$line and }${counts[i]} files of $(printf %q "${keys[i]}")"
  done
  [[ -z "$line" ]] || printf 'The copy of %s holds %s with no filter run, so each stays as its filter left it in the repository, while line-ending, ident and encoding attributes apply to it as to every other path.\n' "$commit" "$line"
}

# em_merge_driver <repo> <target> <tip>: prints "<path>: merge: <driver>" for the first path both
# sides changed since their merge base whose attributes in <target> name a driver git lacks.
em_merge_driver() {
  local base
  base="$(em_gate_git "$1" merge-base "$2" "$3")" || return 0
  comm -12 <(em_gate_git "$1" diff-tree -r --no-renames --name-only "$base" "$2" | sort) \
    <(em_gate_git "$1" diff-tree -r --no-renames --name-only "$base" "$3" | sort) |
    em__attr_first "$1" "$2" merge 'set|unset|unspecified|text|binary|union'
}
