#!/usr/bin/env bash
# Run one local-emulation container: labelled for cleanup, non-root, CPU and memory capped, no network by
# default. Pass --net internal to join a per-label internal-only Docker network (app + stand-ins, no route
# out), or --net build --src DIR for a public-registry build step, which refuses unless strip_internal_repos.py
# passed on DIR and nothing under DIR changed since. Each --internal-host NAME maps NAME to 127.0.0.1, and an
# argument that mounts a host dependency cache such as ~/.m2 is refused.
# Usage: lab_run.sh <label> <name> [--net none|internal|build] [--src DIR] [--port HOST:CTR]
#        [--internal-host NAME]... -- <image> [cmd...]
set -euo pipefail
# shellcheck source=SCRIPTDIR/lab_guard.sh
. "$(dirname "${BASH_SOURCE[0]}")/lab_guard.sh"
LABEL=${1:?label}; NAME=${2:?name}; shift 2
NET=none; SRC=""; PORTS=(); HOSTS=()
while [ $# -gt 0 ] && [ "$1" != "--" ]; do
  case "$1" in
    --net) NET=$2; shift 2 ;;
    --src) SRC=$2; shift 2 ;;
    --port) PORTS+=(-p "127.0.0.1:$2"); shift 2 ;;
    --internal-host) HOSTS+=(--add-host "$2:127.0.0.1"); shift 2 ;;
    *) echo "unknown option $1" >&2; exit 64 ;;
  esac
done
[ "${1:-}" = "--" ] && shift
[ $# -gt 0 ] || { echo "no image given" >&2; exit 64; }
refuse_host_cache "$@"

case "$NET" in
  none) NETARGS=(--network none) ;;
  internal)
    NETNAME="e2e-lab-$LABEL"
    docker network inspect "$NETNAME" >/dev/null 2>&1 || \
      docker network create --internal --label "e2e-lab=$LABEL" "$NETNAME" >/dev/null
    NETARGS=(--network "$NETNAME") ;;
  build) require_build_guard "$SRC"; NETARGS=() ;;
  *) echo "--net must be none, internal or build" >&2; exit 64 ;;
esac
exec docker run --rm --name "e2e-lab-$LABEL-$NAME" --label "e2e-lab=$LABEL" \
  --cpus "${LAB_CPUS:-4}" --memory "${LAB_MEM:-3g}" --cpu-shares 64 --pids-limit 512 \
  --security-opt no-new-privileges --cap-drop ALL \
  -u "$(id -u):$(id -g)" -e HOME=/tmp ${NETARGS[@]+"${NETARGS[@]}"} ${PORTS[@]+"${PORTS[@]}"} \
  ${HOSTS[@]+"${HOSTS[@]}"} "$@"
