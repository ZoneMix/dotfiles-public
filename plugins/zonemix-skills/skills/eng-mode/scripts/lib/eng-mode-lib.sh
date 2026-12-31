#!/usr/bin/env bash
# eng-mode-lib.sh: shared helpers for the eng-mode scripts: git with hooks off, config, locks,
# ledger, size, rulings, and starting a command with SIGINT and SIGQUIT at their default.
# Usage: . "<eng-mode>/scripts/lib/eng-mode-lib.sh", then call the em_* functions. It sets no shell
# options. Each function prints to stdout and returns non-zero on failure with the reason on stderr.
# EM_LOCK_WAIT (whole seconds, default 30) bounds the wait for a lock held by a live process.
# A lock is named by its physical absolute path, so two spellings of one path share one lock.
# A holder is its PID and ps start time. On Linux ps works that time out from the wall clock, so
# a clock step can make a live holder look gone and its lock or slot free: an accepted limit.
# Readers order the ledger by line position, never by time, since a caller's own time is kept.
# Rulings and grants are read through lib/decisions.sh, so they hold only where a decision channel is set up.

em_die() {
  printf '%s: %s\n' "${1:-eng-mode}" "${*:2}" >&2
  exit 1
}

em__err() {
  printf 'eng-mode: %s\n' "$*" >&2
  return 1
}

# em_default_signals_ready <who>: fails, saying so as <who>, when perl, which
# em_exec_default_signals needs, is not on PATH.
em_default_signals_ready() {
  command -v perl > /dev/null 2>&1 && return 0
  printf '%s: perl is not on PATH, and it starts the command with SIGINT and SIGQUIT at their default instead of the ignore a background job inherits, so the command did not run; install perl or put it on PATH\n' "${1:-eng-mode}" >&2
  return 1
}

# em_exec_default_signals CMD...: replaces this process with CMD, which keeps its PID, with SIGINT
# and SIGQUIT at their default, since bash 3.2 can't reset a signal ignored when it started. It
# exits 127 when CMD is not found and 126 when it can't run, as a shell does.
em_exec_default_signals() {
  em_default_signals_ready || exit 1
  # shellcheck disable=SC2016 # perl expands its own variables
  exec perl -e '$SIG{INT} = $SIG{QUIT} = "DEFAULT"; exec { $ARGV[0] } @ARGV;
    warn "eng-mode: cannot run $ARGV[0]: $!\n"; exit($!{ENOENT} ? 127 : 126)' -- "$@"
}

em_now() {
  date -u +%Y-%m-%dT%H:%M:%SZ
}

# Every git call in a script that sources this file runs with hook files off, to stop accidents.
# Config hooks, filters and monitors still run, so the gate's copies and merges are made in the
# repositories of lib/gate-repo.sh, never in a clone.
# Commands the scripts start, such as a done-check, get plain git, since a function is not exported.
git() {
  command git -c core.hooksPath=/dev/null "$@"
}

# git -C repo $1 with the rest as arguments, deaf to a GIT_DIR a hook or a caller inherited.
em__git() {
  (
    unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR
    git -C "$@"
  )
}

em_config_path() {
  local repo="${1:-}" common
  [[ -n "$repo" ]] || { em__err "em_config_path needs a repo path"; return 1; }
  common="$(em__git "$repo" rev-parse --git-common-dir 2> /dev/null)" ||
    { em__err "$repo is not a git repository; pass a clone or one of its worktrees"; return 1; }
  common="$(cd "$repo" && cd "$common" && pwd -P)" ||
    { em__err "can't open $repo's git folder $common"; return 1; }
  printf '%s/eng-mode.json\n' "$common"
}

em_config() {
  local repo="${1:-}" filter="${2:-}" path
  [[ -n "$filter" ]] || { em__err "usage: em_config <repo> <jq filter>"; return 1; }
  path="$(em_config_path "$repo")" || return 1
  [[ -f "$path" ]] ||
    { em__err "$repo is not enrolled, since $path does not exist; run enroll.sh $repo --ledger <file> first"; return 1; }
  jq -e . "$path" > /dev/null 2>&1 ||
    { em__err "$path is not valid JSON; fix it, or rewrite it with enroll.sh $repo --ledger <file> --force"; return 1; }
  jq -e 'type == "object" and .v == 1' "$path" > /dev/null 2>&1 ||
    { em__err "$path is not a version 1 eng-mode config; rewrite it with enroll.sh $repo --ledger <file> --force"; return 1; }
  jq -r '{size_cap: 400, size_exclude: ["**/*.lock"], max_builders: 3, max_open: 10, max_rounds: 3,
    require_repro: false, core_paths: []} + . | ('"$filter"')' "$path"
}

em__target_base() {
  local target
  target="$(em_config "$1" .target)" || return 1
  em__git "$1" merge-base "refs/heads/$target" "$2" 2> /dev/null ||
    { em__err "$2 shares no history with $target, so its added lines are unknown"; return 1; }
}

# em__size_diff <repo> <from> <to> <diff options...>: git diff from $2 to $3, leaving out size_exclude paths.
em__size_diff() {
  local repo="$1" from="$2" to="$3" p specs=()
  shift 3
  while IFS= read -r p; do
    specs+=(":(top,glob,exclude)$p")
  done < <(em_config "$repo" '.size_exclude[]')
  em__git "$repo" diff --no-ext-diff --no-textconv --no-color -M "$@" "$from" "$to" -- ':(top)' \
    ${specs[@]+"${specs[@]}"} || { em__err "git diff failed from $from to $to in $repo"; return 1; }
}

# Lines added from the merge base with the target to $2, leaving out size_exclude paths, with
# binary files, pure renames and deletions counting zero.
em_added_lines() {
  local repo="${1:-}" commit="${2:-}" base stats
  [[ -n "$commit" ]] || { em__err "usage: em_added_lines <repo> <commit>"; return 1; }
  base="$(em__target_base "$repo" "$commit")" || return 1
  stats="$(em__size_diff "$repo" "$base" "$commit" --numstat)" || return 1
  printf '%s\n' "$stats" | awk -F'\t' '$1 ~ /^[0-9]+$/ { n += $1 } END { print n + 0 }'
}

# em_land_lines <repo> <from> <to>: the lines of $3 in neither $2 nor the target's history $3 holds,
# found as the lines of $3 that both the diff from the merge base and the diff from $2 add, with
# em_added_lines's exclusions.
em_land_lines() {
  local repo="$1" base rows
  base="$(em__target_base "$repo" "$3")" || return 1
  rows="$(em__size_diff "$repo" "$base" "$3" -U0 && em__size_diff "$repo" "$2" "$3" -U0)" || return 1
  printf '%s\n' "$rows" | awk '/^diff --git / { h = 1; next } h && /^\+\+\+ / { f = substr($0, 5); next }
    /^@@ / { h = 0; split($3, p, ","); n = (2 in p) ? p[2] : 1; for (i = substr(p[1], 2); n-- > 0; i++) print f "\t" i }' |
    LC_ALL=C sort | uniq -d | awk 'END { print NR }'
}

# em__physical <absolute path>: the path with up to 40 links resolved and each . and .. folded, through a tail not made yet too.
em__physical() {
  local rest="$1/" cur="" c hops=0
  while c="${rest%%/*}" rest="${rest#*/}"; [[ -n "$c$rest" ]]; do
    if [[ "$c" == .. ]]; then cur="${cur%/*}"
    elif [[ -L "$cur/$c" ]] && ((hops++ < 40)); then
      rest="$(readlink "$cur/$c")/$rest" && [[ "$rest" != /* ]] || cur=""
    elif [[ -n "${c#.}" ]]; then cur="$cur/$c"; fi
  done
  printf '%s\n' "${cur:-/}"
}

# em_durable <absolute path> <what it is> <where it belongs>: fails, naming the temp folder, when em__physical puts the path
# under /tmp, /private/tmp or TMPDIR, which a reboot empties under resume and cleanup. A TMPDIR of / or holding HOME is skipped.
em_durable() {
  local root real path
  path="$(em__physical "$1")"
  for root in /tmp /private/tmp "${TMPDIR:-}"; do
    if [[ -z "$root" ]] || ! real="$(cd "$root" 2> /dev/null && pwd -P)"; then continue; fi
    [[ "$root" != "${TMPDIR:-}" || "$(cd "${HOME:-/}" 2> /dev/null && pwd -P)/" != "${real%/}"/* ]] || continue
    [[ "$path/" != "${real%/}"/* ]] ||
      { em__err "$2 resolves to $path, under the temp folder $root, which a reboot empties; put it in $3"; return 1; }
  done
}

em_ledger() {
  local ledger
  ledger="$(em_config "${1:-}" '.ledger // empty')" || return 1
  [[ -n "$ledger" ]] ||
    { em__err "${1:-}'s eng-mode config names no ledger; rewrite it with enroll.sh ${1:-} --ledger <file> --force"; return 1; }
  printf '%s\n' "$ledger"
}

# True while process $1 exists. ps is asked only when kill -0 is refused, as for another user's process.
em__exists() {
  kill -0 "$1" 2> /dev/null && return 0
  [[ -n "$(ps -o pid= -p "$1" 2> /dev/null || true)" ]]
}

em_pid_started() {
  local started
  case "${1:-}" in '' | *[!0-9]*) return 0 ;; esac
  em__exists "$1" || return 0
  started="$(LC_ALL=C TZ=UTC ps -o lstart= -p "$1" 2> /dev/null | sed -e 's/^ *//' -e 's/ *$//' || true)"
  [[ -n "$started" ]] || { em__err "process $1 exists, but ps can't print its start time"; return 1; }
  printf '%s\n' "$started"
}

# Prints <pid>@<start time>, the marker a lock holder keeps in the lock folder. Returns 1 when the
# process is gone and 2 when it exists but its start time can't be read.
em__token() {
  local started
  started="$(em_pid_started "$1")" || return 2
  [[ -n "$started" ]] || return 1
  printf '%s@%s\n' "$1" "$(printf '%s' "$started" | tr -s ' ' '_')"
}

# True when marker $1's process still runs, or exists and can't be told apart from it.
em__marker_live() {
  local pid="${1%%@*}" now="" rc=0
  case "$pid" in '' | *[!0-9]*) return 1 ;; esac
  now="$(em__token "$pid" 2> /dev/null)" || rc=$?
  [[ "$rc" -ne 2 ]] || return 0
  [[ "$rc" -eq 0 && "$now" == "$1" ]]
}

# Sets EM__TOKEN for the calling process. It must run in that process, not in a $(...) subshell,
# since sh's parent is whichever process forked it, and bash 3.2 has no BASHPID.
em__whoami() {
  local me
  # shellcheck disable=SC2016 # $PPID is for sh to expand
  me="$(exec sh -c 'echo "$PPID"')"
  EM__TOKEN="$(em__token "$me")" || { em__err "ps can't read the start time of process $me"; return 1; }
}

# Prints path $1 with its folder made absolute and physical, so every spelling of one path names
# one lock. A folder that can't be opened leaves $1 as given.
em__lock_path() {
  local dir
  dir="$(CDPATH='' cd -- "$(dirname -- "$1")" 2> /dev/null && pwd -P)" || { printf '%s\n' "$1"; return 0; }
  printf '%s/%s\n' "${dir%/}" "$(basename -- "$1")"
}

# Prints the marker of $1's lock when this shell, or a shell it was forked from, holds it. em_lock
# adds each marker's path as a line of EM_LOCKS_HELD, which subshells and pipelines inherit.
em__held_marker() {
  local entry path
  [[ -n "$1" ]] || return 1
  path="$(em__lock_path "$1")"
  while IFS= read -r entry; do
    if [[ "$entry" == "$path.lock/"* && -e "$entry" ]]; then
      printf '%s\n' "$entry"
      return 0
    fi
  done < <(printf '%s\n' "${EM_LOCKS_HELD:-}")
  return 1
}

em__holding() {
  em__held_marker "$1" > /dev/null
}

em__sole() {
  [[ "$(ls -A "$1" 2> /dev/null)" == "$2" ]]
}

# One attempt at lock folder $1 for marker $2: 0 taken, 1 busy, 2 folder empty. One dead marker is
# renamed to ours, which succeeds for one taker only. Several dead markers are all removed.
em__lock_try() {
  local dir="$1" token="$2" held m
  if mkdir "$dir" 2> /dev/null; then
    : > "$dir/$token" 2> /dev/null || return 1
  else
    held="$(ls -A "$dir" 2> /dev/null)" || return 1
    [[ -n "$held" ]] || return 2
    while IFS= read -r m; do
      ! em__marker_live "$m" || return 1
    done < <(printf '%s\n' "$held")
    if [[ "$held" == *$'\n'* ]]; then
      while IFS= read -r m; do rm -f "$dir/$m"; done < <(printf '%s\n' "$held")
      rmdir "$dir" 2> /dev/null || true
      return 1
    fi
    mv "$dir/$held" "$dir/$token" 2> /dev/null || return 1
  fi
  em__sole "$dir" "$token" && return 0
  rm -f "$dir/$token"
  return 1
}

em__lock_timeout() {
  local held pids
  held="$(ls -A "$1" 2> /dev/null || true)"
  pids="$(printf '%s\n' "$held" | sed -n 's/@.*//p' | tr '\n' ' ')"
  if [[ -n "${pids// /}" ]]; then
    em__err "the lock $1 is still held by process ${pids% } after $2 s; let it finish or stop it, then retry"
  else
    em__err "the lock $1 has no marker after $2 s, so its taker died before writing one; it is cleared once it has been empty for 2 s, so retry"
  fi
}

em_lock() {
  local path="${1:-}" dir wait="${EM_LOCK_WAIT:-30}" deadline empty="" rc delay=0.05
  [[ -n "$path" ]] || { em__err "usage: em_lock <path>"; return 1; }
  dir="$path.lock"
  [[ -d "$(dirname "$path")" ]] ||
    { em__err "the folder $(dirname "$path") for the lock $dir does not exist; create it first"; return 1; }
  path="$(em__lock_path "$path")"
  dir="$path.lock"
  ! em__holding "$path" ||
    { em__err "this shell already holds the lock $dir; work inside it, then unlock once"; return 1; }
  case "$wait" in '' | *[!0-9]*) wait=30 ;; esac
  em__whoami || return 1
  deadline=$((SECONDS + wait))
  while :; do
    rc=0
    em__lock_try "$dir" "$EM__TOKEN" || rc=$?
    if [[ "$rc" -eq 0 ]]; then
      EM_LOCKS_HELD="${EM_LOCKS_HELD:+$EM_LOCKS_HELD$'\n'}$dir/$EM__TOKEN"
      return 0
    fi
    if [[ "$rc" -eq 2 ]]; then empty="${empty:-$SECONDS}"; else empty=""; fi
    if [[ -n "$empty" && $((SECONDS - empty)) -ge 2 ]]; then
      rmdir "$dir" 2> /dev/null || true
      empty=""
    fi
    if [[ "$SECONDS" -ge "$deadline" ]]; then
      em__lock_timeout "$dir" "$wait"
      return 1
    fi
    sleep "$delay"
    case "$delay" in 0.05) delay=0.1 ;; 0.1) delay=0.2 ;; 0.2) delay=0.4 ;; 0.4) delay=0.8 ;; *) delay=1 ;; esac
  done
}

em_unlock() {
  local path="${1:-}" marker
  [[ -z "$path" ]] || path="$(em__lock_path "$path")"
  marker="$(em__held_marker "$path")" ||
    { em__err "this shell does not hold the lock $path.lock; take it with em_lock first"; return 1; }
  rm -f "$marker" || { em__err "can't remove the lock marker $marker"; return 1; }
  rmdir "$path.lock" 2> /dev/null || true
  EM_LOCKS_HELD="$(printf '%s\n' "$EM_LOCKS_HELD" | grep -vxF -- "$marker" || true)"
}

em_ledger_lock() {
  em_lock "$@"
}

em_ledger_unlock() {
  em_unlock "$@"
}

# Appends object $2 to ledger $1 under its lock: stamped now unless it has a time, v forced to 1,
# after closing a last line a killed write left without its newline.
em__write_line() {
  local stamped
  stamped="$(printf '%s' "$2" | jq -c --arg t "$(em_now)" '{v: 1, time: $t} + . + {v: 1}')" ||
    { em__err "jq could not stamp the ledger line"; return 1; }
  if [[ -s "$1" && -n "$(tail -c 1 "$1")" ]]; then
    printf '\n' >> "$1" || { em__err "can't append to $1"; return 1; }
  fi
  printf '%s\n' "$stamped" >> "$1" || { em__err "can't append to $1"; return 1; }
}

em_ledger_append() {
  local ledger="${1:-}" input="${2:-}" line held=0 rc=0
  line="$(printf '%s' "$input" | jq -cs '
    select(length == 1) | .[0] | select(type == "object")
    | select((.event | type) == "string" and .event != "" and (.agent | type) == "string" and .agent != "")
    ' 2> /dev/null)" || line=""
  [[ -n "$line" ]] ||
    { em__err "a ledger line must be one JSON object with a string event and agent; got: ${input:0:160}"; return 1; }
  if em__holding "$ledger"; then held=1; else em_ledger_lock "$ledger" || return 1; fi
  em__write_line "$ledger" "$line" || rc=1
  [[ "$held" -eq 1 ]] || em_ledger_unlock "$ledger" || rc=1
  return "$rc"
}

em_ledger_query() {
  local ledger="${1:-}" filter="${2:-}"
  [[ -n "$ledger" && -n "$filter" ]] || { em__err "usage: em_ledger_query <ledger> <jq filter> [jq args...]"; return 1; }
  shift 2
  if [[ -s "$ledger" ]]; then
    jq -s "$@" "$filter" "$ledger"
  else
    jq -s "$@" "$filter" < /dev/null
  fi
}

# decisions.sh is found beside this file with links resolved, and with no command when this file
# is no link, since on-stop.sh sources it with an empty PATH to report a missing jq.
em__here="${BASH_SOURCE[0]}"
[[ ! -L "$em__here" ]] || em__here="$(readlink -f "$em__here" 2> /dev/null || printf '%s' "$em__here")"
case "$em__here" in */*) em__here="${em__here%/*}" ;; *) em__here=. ;; esac
# shellcheck source=SCRIPTDIR/decisions.sh
. "$em__here/decisions.sh"
unset em__here
