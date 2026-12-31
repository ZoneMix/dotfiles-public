#!/usr/bin/env bash
# Build one local-emulation image from DIR, the build context. docker build has network access by default, so
# this refuses unless strip_internal_repos.py passed on DIR and nothing under DIR changed since, the same guard
# lab_run.sh --net build takes. The image is labelled e2e-lab=<label>, so lab_cleanup.sh removes it. Each
# --internal-host NAME maps NAME to 127.0.0.1, and --network host, an argument that mounts a host dependency
# cache such as ~/.m2, or a -f, --file or --build-context path outside DIR is refused.
# Usage: lab_build.sh <label> --src DIR [--internal-host NAME]... [-- <docker build options>]
set -euo pipefail
# shellcheck source=SCRIPTDIR/lab_guard.sh
. "$(dirname "${BASH_SOURCE[0]}")/lab_guard.sh"
LABEL=${1:?label}; shift
SRC=""; HOSTS=()
while [ $# -gt 0 ] && [ "$1" != "--" ]; do
  case "$1" in
    --src) SRC=$2; shift 2 ;;
    --internal-host) HOSTS+=(--add-host "$2:127.0.0.1"); shift 2 ;;
    *) echo "unknown option $1" >&2; exit 64 ;;
  esac
done
[ "${1:-}" = "--" ] && shift
require_build_guard "$SRC"
SRC_REAL=$(cd "$SRC" && pwd -P)

# Refuses a Dockerfile or build context outside --src, since the guard read only --src.
refuse_outside_src() {
  local real
  real=$(realpath "$2" 2>/dev/null) || real=""
  case "$real/" in
    "$SRC_REAL"/*) ;;
    *) lab_refuse "$1 $2 does not resolve under --src $SRC, so the build guard never read it; move it under --src." ;;
  esac
}

prev=""
for arg in "$@"; do
  case "$prev $arg" in
    "--network host" | *" --network=host")
      lab_refuse "--network host gives the build the host's network, past every lab boundary; drop it." ;;
  esac
  case "$prev" in
    --file) refuse_outside_src "$prev" "$arg" ;;
    --build-context) refuse_outside_src "$prev" "${arg#*=}" ;;
    --*) ;;
    -*f*) [ -n "${prev#*f}" ] || refuse_outside_src "$prev" "$arg" ;;
  esac
  case "$arg" in
    --file=*) refuse_outside_src --file "${arg#--file=}" ;;
    --build-context=*) ctx=${arg#--build-context=}; refuse_outside_src --build-context "${ctx#*=}" ;;
    --*) ;;
    -*f?*) refuse_outside_src "${arg%%f*}f" "${arg#*f}" ;;
  esac
  prev=$arg
done
refuse_host_cache "$@"
exec docker build --label "e2e-lab=$LABEL" ${HOSTS[@]+"${HOSTS[@]}"} "$@" "$SRC"
