#!/usr/bin/env bash
set -eu

# Maps changed repository paths to the M8 runtime tier for a pull request, so
# documentation-only changes stay fast. Reads a NUL- or newline-separated path
# list on stdin and prints "full" or "none".
#
# Only documentation paths can be proven irrelevant to the built image, so
# everything else takes the full M8 acceptance run: kernel/, trusted/,
# platform/, patches/, third_party/, user/, the runtime build and test scripts,
# Makefile and the workflow itself. There is deliberately no reduced runtime
# tier, because a partial smoke would be indistinguishable from M8 acceptance.
#
# This script classifies a path list; it does not obtain one. An empty list is
# therefore not evidence of a documentation-only change -- it is what a failed
# or truncated diff looks like -- so it selects the full tier. m8-tier.sh owns
# the diff and the same fail-closed rule.
root=${QS_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}

doc_re='^([^/]*\.md$|docs/|LICENSE$)'
seen=0

while IFS= read -r -d '' path || [ -n "$path" ]; do
  [ -n "$path" ] || continue
  seen=$((seen + 1))
  case "$path" in
    */) continue ;;
  esac
  if ! printf '%s\n' "$path" | grep -Eq "$doc_re"; then
    echo full
    exit 0
  fi
done

if [ "$seen" -eq 0 ]; then
  echo full
  exit 0
fi

echo none
