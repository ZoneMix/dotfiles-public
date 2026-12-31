#!/usr/bin/env bash
# cached-check.sh: runs a check again only when its declared inputs, its command or its tools changed
# since it last passed here. It is for a builder's own loop, never for a gate.
# Usage: cached-check.sh --input PATH... [--tool CMD...] [--cache DIR] -- <check command...>
# --input takes a file or a folder, and each may be given many times. The key is a hash of the
# command's words, the program its first word finds, the folder it runs in, the path, the owner's
# execute bit and the bytes of every input file, and each tool's path and version. --tool names a
# program whose --version output counts, or, with a space in it, the command that prints the
# version, such as 'go version'.
# Only a pass is kept, and only when the key is the same after the run as before it. An input that
# is missing, empty or unreadable, and a tool that prints no version, run the check and keep nothing.
# When EM_GATE_TIP is set, as every gate of these scripts sets it, the check always runs and the cache
# is neither read nor written, so a landing never rests on a remembered pass.
# It can't see what is not declared: other files, the environment, the network, the clock or a
# library outside the inputs. A pass older than 30 days no longer counts. It is then deleted, and
# nothing else in DIR is: only a file directly in it, named by 64 hex digits, that holds 1 time.
# DIR defaults to eng-mode/cached-check under XDG_STATE_HOME, or ~/.local/state.
# Exit: the check's own status, or 0 when a kept pass stands in for it.
set -euo pipefail

MAX_AGE_MINUTES=43200 # 30 days
INPUTS=() TOOLS=() CHECK=() CACHE="" WHY=""

die() {
  printf 'cached-check: %s\n' "$*" >&2
  exit 1
}

say() { printf 'cached-check: %s\n' "$*" >&2; }

sha() { if command -v shasum > /dev/null 2>&1; then shasum -a 256 "$@"; else sha256sum "$@"; fi; }

parse() {
  while [[ $# -gt 0 && "$1" != -- ]]; do
    [[ $# -ge 2 && -n "$2" && "$2" != -- ]] || die "$1 needs a value"
    case "$1" in
      --input) INPUTS+=("$2") ;;
      --tool) TOOLS+=("$2") ;;
      --cache) CACHE="$2" ;;
      *) die "unknown option $1; the options are --input PATH, --tool CMD and --cache DIR" ;;
    esac
    shift 2
  done
  [[ $# -ge 2 ]] || die "usage: cached-check.sh --input PATH... [--tool CMD...] [--cache DIR] -- <check command...>"
  shift
  CHECK=("$@")
  [[ "${#INPUTS[@]}" -gt 0 ]] || die "no --input was given, so a change could never be noticed; name every file and folder the check reads"
  CACHE="${CACHE:-${XDG_STATE_HOME:-$HOME/.local/state}/eng-mode/cached-check}"
}

# input_facts <path>: the files under it with their execute bits and hashes. It fails when any can't
# be read, a link to a folder included, since what lies behind it is not in the hash.
input_facts() {
  local list
  [[ -r "$1" ]] || return 1
  list="$(find -H "$1" \( -type f -o -type l \) -print | wc -l)" || return 1
  [[ "$list" -gt 0 ]] || return 1
  find -H "$1" \( -type f -o -type l \) -perm -100 -print0 | LC_ALL=C sort -z | tr '\0' '\n' || return 1
  find -H "$1" -type l -exec readlink {} + | LC_ALL=C sort || return 1
  find -H "$1" \( -type f -o -type l \) -print0 | LC_ALL=C sort -z | hash_all || return 1
}
hash_all() { if command -v shasum > /dev/null 2>&1; then xargs -0 shasum -a 256; else xargs -0 sha256sum; fi; }

tool_facts() {
  local at out
  at="$(command -v "${1%% *}")" || return 1
  if [[ "$1" == *' '* ]]; then out="$(sh -c "$1" 2>&1)" || return 1; else out="$("$1" --version 2>&1)" || return 1; fi
  [[ -n "$out" ]] || return 1
  printf '%s\n%s\n' "$at" "$out"
}

# Writes everything the key covers to file $1, or fails with WHY set.
facts() {
  local x at
  {
    printf 'cached-check 1\0%s\0' "$PWD"
    printf '%s\0' "${CHECK[@]}"
  } > "$1"
  at="$(command -v "${CHECK[0]}" || true)"
  if [[ -f "$at" ]] && ! sha "$at" >> "$1" 2> /dev/null; then WHY="can't read ${CHECK[0]}" && return 1; fi
  for x in "${INPUTS[@]}"; do
    printf 'input %s\0' "$x" >> "$1"
    input_facts "$x" >> "$1" 2> /dev/null || { WHY="the input $x is missing, empty or can't be read in full" && return 1; }
  done
  for x in ${TOOLS[@]+"${TOOLS[@]}"}; do
    printf 'tool %s\0' "$x" >> "$1"
    tool_facts "$x" >> "$1" 2> /dev/null || { WHY="the tool '$x' printed no version; pass the command that does, such as --tool 'go version'" && return 1; }
  done
}

# Prints the key, or fails with WHY set. It uses no subshell for facts, so WHY survives.
KEY=""
make_key() {
  facts "$WORK/facts" || return 1
  KEY="$(sha < "$WORK/facts" | cut -d ' ' -f 1)" || return 1
  [[ "$KEY" =~ ^[0-9a-f]{64}$ ]] || { WHY="the hash could not be made" && return 1; }
}

# True when a pass is kept under the key and is young enough to stand in for a run.
kept() { [[ -f "$CACHE/$KEY" && -z "$(find "$CACHE/$KEY" -mmin "+$MAX_AGE_MINUTES")" ]]; }

# Deletes the passes too old to count. Its own files hold 1 UTC time and a newline, 21 bytes.
drop_old() {
  local name
  name="$(printf '[0-9a-f]%.0s' $(seq 64))"
  find "$CACHE" -maxdepth 1 -type f -name "$name" -size 21c -mmin "+$MAX_AGE_MINUTES" -exec rm -f {} + || true
}

main() {
  local rc=0 before
  parse "$@"
  if [[ -n "${EM_GATE_TIP:-}" ]]; then
    say "a gate is running this check, so it runs for real"
    exec "${CHECK[@]}"
  fi
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/cached-check.XXXXXX")" || die "can't make a scratch folder"
  trap 'rm -rf "$WORK"' EXIT
  if ! make_key; then
    say "$WHY, so the check runs and its result is not kept"
    "${CHECK[@]}" || rc=$?
    exit "$rc"
  fi
  if kept; then
    say "not run again: it passed at $(cat "$CACHE/$KEY") with the same inputs, command and tools"
    exit 0
  fi
  before="$KEY"
  "${CHECK[@]}" || rc=$?
  [[ "$rc" -eq 0 ]] || exit "$rc"
  if ! make_key || [[ "$KEY" != "$before" ]]; then
    say "it passed, but an input changed while it ran, so the pass is not kept"
    exit 0
  fi
  if mkdir -p "$CACHE" && date -u +%Y-%m-%dT%H:%M:%SZ > "$WORK/pass" && mv "$WORK/pass" "$CACHE/$KEY"; then
    drop_old
  else
    say "it passed, but the pass could not be kept in $CACHE, so it will run again"
  fi
}

main "$@"
