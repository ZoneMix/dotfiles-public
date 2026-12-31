#!/usr/bin/env bash
# Remove only local-emulation containers, networks and images labelled e2e-lab=<label>, the label lab_run.sh and
# lab_build.sh set. Never touches other containers or images.
# Usage: lab_cleanup.sh <label>        (one finding's own label, for example its finding id)
#        lab_cleanup.sh --all-labels   (every e2e-lab object; only when no other lab agent is running)
# The label is required, since a default of every e2e-lab label would delete parallel agents' labs mid-run.
set -uo pipefail
case "${1:-}" in
  "") echo "lab_cleanup: give the finding's label (e.g. its finding id); --all-labels removes every lab" >&2; exit 64 ;;
  all) echo "lab_cleanup: 'all' is no longer accepted; pass your own label, or --all-labels if no other lab runs" >&2; exit 64 ;;
  --all-labels) F=(--filter label=e2e-lab) ;;
  *) F=(--filter "label=e2e-lab=$1") ;;
esac
ids=$(docker ps -aq "${F[@]}")
# shellcheck disable=SC2086 # $ids is a newline list of container ids that must split
# -v also removes the anonymous volumes that database and broker images declare; without it they stay
# behind, unlabelled and impossible to attribute.
[ -n "$ids" ] && docker rm -f -v $ids >/dev/null
# The label filter is the guard. A name check would skip a labelled network that an agent named its own way.
for n in $(docker network ls -q "${F[@]}"); do
  docker network rm "$n" >/dev/null
done
imgs=$(docker images -q "${F[@]}" | sort -u)
# shellcheck disable=SC2086 # $imgs is a newline list of image ids that must split
[ -n "$imgs" ] && docker rmi -f $imgs >/dev/null
left=$(docker ps -a "${F[@]}" --format '{{.Names}}')
left_imgs=$(docker images -q "${F[@]}")
[ -z "$left$left_imgs" ] && echo "no e2e-lab containers or images left for $1" ||
  echo "still present: $left $left_imgs"
