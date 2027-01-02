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
# library outside the inputs. Only marked passes in DIR/cached-check-v2 are read or expired after
# 30 days. Old unmarked files in DIR are left alone, so the first run after upgrading is real.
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
  CACHE="${CACHE:-${XDG_STATE_HOME:-$HOME/.local/state}/eng-mode/cached-check}/cached-check-v2"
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

record() { printf "cached-check-v2 %s %s\n" "$1" "$2"; }

read_pass() {
  local file="$1" key="${1##*/}" line stamp
  [[ ! -L "$CACHE" && ! -L "$file" && -f "$file" && "$key" =~ ^[0-9a-f]{64}$ ]] || return 1
  IFS= read -r -n 128 line < "$file" || return 1
  stamp="${line##* }"
  [[ "$stamp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || return 1
  record "$key" "$stamp" | cmp -s - "$file" || return 1
  printf "%s\n" "$stamp"
}

kept() {
  local fresh
  [[ ! -L "$CACHE" && ! -L "$CACHE/$KEY" && -f "$CACHE/$KEY" ]] || return 1
  fresh="$(find "$CACHE/$KEY" -type f ! -mmin "+$MAX_AGE_MINUTES" -print)" || return 1
  [[ -n "$fresh" ]] && read_pass "$CACHE/$KEY"
}

drop_old() {
  local file
  while IFS= read -r -d "" file; do
    read_pass "$file" > /dev/null || continue
    rm -f "$file" || true
  done < <(find "$CACHE" -maxdepth 1 -type f -mmin "+$MAX_AGE_MINUTES" -print0)
}

store_pass() {
  local stamp tmp
  [[ ! -L "$CACHE" ]] && mkdir -p "$CACHE" || return 1
  drop_old
  [[ ! -e "$CACHE/$KEY" && ! -L "$CACHE/$KEY" ]] || return 1
  stamp="$(date -u +%Y-%m-%dT%H:%M:%SZ)" || return 1
  tmp="$(mktemp "$CACHE/.pass.XXXXXX")" || return 1
  if record "$KEY" "$stamp" > "$tmp" && mv -n "$tmp" "$CACHE/$KEY" && [[ ! -e "$tmp" ]]; then
    return 0
  fi
  rm -f "$tmp"
  return 1
}

main() {
  local rc=0 before stamp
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
  if stamp="$(kept)"; then
    say "not run again: it passed at $stamp with the same inputs, command and tools"
    exit 0
  fi
  before="$KEY"
  "${CHECK[@]}" || rc=$?
  [[ "$rc" -eq 0 ]] || exit "$rc"
  if ! make_key || [[ "$KEY" != "$before" ]]; then
    say "it passed, but an input changed while it ran, so the pass is not kept"
    exit 0
  fi
  if ! store_pass; then
    say "it passed, but the pass could not be kept in $CACHE, so it will run again"
  fi
}

main "$@"
