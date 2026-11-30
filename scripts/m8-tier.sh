#!/usr/bin/env bash
set -euo pipefail

# Selects the M8 runtime tier for a pull request: prints "full" or "none".
#
#   m8-tier.sh <base-sha> <head-sha>
#
# The CI job passes the pull request base and the checked-out pull request
# revision (the merge result), because the merge result is the tree that is
# actually built and tested; its diff against the base is exactly the pull
# request's change. `pull_request.head.sha` is frequently not present in the
# checkout, and using it would fail closed on every pull request.
#
# The diff is taken here, not by the caller, so that a failure to produce it
# cannot be mistaken for a documentation-only change. The classifier fails
# closed: any of the following selects the full tier and says why on stderr.
#
#   * a base or head revision that is not in the checkout (an un-fetched or
#     force-pushed head is enough);
#   * a `git diff` error of any kind;
#   * an empty or missing path list;
#   * m8-paths.sh failing.
#
# Fail-closed is the whole point of the file. The first version of this gate
# piped `git diff` directly into m8-paths.sh under `set -eu` with no pipefail:
# the diff failed, the reader succeeded on empty input, the pipeline exited 0,
# and a pull request that changed .github/, scripts/ and tests/ selected
# tier "none" and skipped its QEMU smoke (run 38252078739). A gate that cannot
# see the diff must run the tier, not skip it.

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
# The repository whose history is diffed; separate from the script location so
# host tests can point it at a fixture repository.
repo=${QS_REPO_ROOT:-$(CDPATH= cd -- "$script_dir/.." && pwd)}

select_full() {
  echo "m8-tier: $*; selecting the full tier" >&2
  echo full
  exit 0
}

[ "$#" -eq 2 ] || select_full 'expected <base-sha> <head-sha>'
base=$1
head=$2
[ -n "$base" ] && [ -n "$head" ] || select_full 'base and head revisions are required'

changed=$(mktemp)
trap 'rm -f "$changed"' EXIT

if ! git -C "$repo" diff --name-only -z --diff-filter=ACDMRTUXB \
    "$base...$head" >"$changed" 2>/dev/null; then
  select_full "cannot diff $base...$head"
fi

if [ ! -s "$changed" ]; then
  select_full "empty changed-path list for $base...$head"
fi

"$script_dir/m8-paths.sh" <"$changed" || select_full 'path classification failed'
