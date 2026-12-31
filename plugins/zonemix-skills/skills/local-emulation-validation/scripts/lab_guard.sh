#!/usr/bin/env bash
# The checks lab_run.sh and lab_build.sh share before docker starts. Sourced, never run. Each refusal exits 65
# and names its rule, so the caller starts no docker.
set -euo pipefail

LAB_RULE="local-emulation-validation/SKILL.md step 3: 'Run the build guard before any build that has network access.'"
HOST_CACHES=".m2 .npm .gradle .ivy2 .yarn .pnpm-store .cache/pip .cache/yarn .cargo .nuget go/pkg"

lab_refuse() {
  echo "${0##*/}: refusing. $*" >&2
  exit 65
}

# Prints each folder whose contents a reboot or the OS may wipe, links resolved.
temp_roots() {
  local t
  for t in /tmp /var/tmp "${TMPDIR:-}"; do
    [ -n "$t" ] && [ -d "$t" ] && (cd "$t" && pwd -P)
  done
}

# Refuses a build source that is missing, sits under a temp folder, lacks the guard's marker, or changed since.
require_build_guard() {
  local src="$1" real root marker changed
  [ -n "$src" ] || lab_refuse "$LAB_RULE Pass --src DIR, the source tree this build reads."
  real=$(cd "$src" 2>/dev/null && pwd -P) || lab_refuse "--src $src is not a folder."
  while IFS= read -r root; do
    case "$real/" in
      "$root"/*) lab_refuse "--src $src is under the temp folder $root, which a reboot wipes with the evidence;" \
        "copy the repo under a durable work root such as \$HOME/e2e-lab/<label>/ (SKILL.md step 2)." ;;
    esac
  done < <(temp_roots)
  marker="$src/.lab-guard-ok"
  [ -f "$marker" ] || lab_refuse "$LAB_RULE $src has no .lab-guard-ok. Run python3 -I scripts/strip_internal_repos.py" \
    "$src --internal-re '<client domains>' until it exits 0."
  changed=$(find "$src" -type f -newer "$marker" -print -quit)
  [ -z "$changed" ] || lab_refuse "$LAB_RULE $changed changed after the guard ran. Run strip_internal_repos.py on $src again."
}

# Refuses any argument that names a dependency cache in the host's home, which would let the lab read or write it.
refuse_host_cache() {
  local arg cache
  for arg in "$@"; do
    for cache in $HOST_CACHES; do
      # shellcheck disable=SC2088 # a literal ~ is what a typed path holds before the shell expands it
      case "$arg" in
        *"$HOME/$cache" | *"$HOME/$cache"[/:,]* | *"~/$cache" | *"~/$cache"[/:,]*)
          lab_refuse "$arg mounts the host's $cache cache. A lab needs a fresh dependency cache, so let" \
            "the lab fill its own." ;;
      esac
    done
  done
}
