#!/usr/bin/env bash
# Prepare the release tags for the next clean report of an enrolled clone.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$here/lib/eng-mode-lib.sh"
# shellcheck source=SCRIPTDIR/lib/gate-repo.sh
. "$here/lib/gate-repo.sh"
if [[ $# != 4 || $1 != --repo || $2 != /* || $3 != --commit || ! $4 =~ ^[0-9a-f]{40}$ ]]; then
  echo "usage: report-tags.sh --repo ABSOLUTE_MAIN_WORKTREE --commit FULL_SHA" >&2
  exit 2
fi
repo="$(cd "$2" && pwd -P)"
store="$(em_gate_store "$repo")" || exit 1
target=$(em_config "$repo" .target) || exit 1
exec /usr/bin/python3 -IB "$here/lib/report_tags.py" prepare "$repo" "$store" "$4" "$target"
