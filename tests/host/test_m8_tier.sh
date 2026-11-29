#!/usr/bin/env bash
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

fixture=$tmp/repo
git init -q "$fixture"
git -C "$fixture" config user.name 'M8 Tier Fixture'
git -C "$fixture" config user.email 'm8-tier@example.invalid'
mkdir -p "$fixture/docs" "$fixture/kernel/src" "$fixture/some"

commit() {
  path=$1
  body=$2
  mkdir -p "$fixture/$(dirname -- "$path")"
  printf '%s\n' "$body" >"$fixture/$path"
  git -C "$fixture" add -- "$path"
  git -C "$fixture" commit -q -m "$path"
  git -C "$fixture" rev-parse HEAD
}

base=$(commit README.md 'fixture base')
docs=$(commit docs/build-debug.md 'documentation only')
kernel=$(commit kernel/src/main.c 'runtime change')
unclassified=$(commit some/other.txt 'unclassified path')

tier() {
  QS_REPO_ROOT=$fixture "$root/scripts/m8-tier.sh" "$@"
}

expect_tier() {
  expected=$1
  shift
  actual=$(tier "$@") || fail "[$*] should exit 0, got $?"
  [ "$actual" = "$expected" ] || \
    fail "[$*] should select tier $expected, got $actual"
}

# The classifier's main path: documentation-only stays fast, runtime and
# unrecognised changes take the full acceptance tier.
expect_tier none "$base" "$docs"
expect_tier full "$base" "$kernel"
expect_tier full "$base" "$unclassified"

# Fail closed. Each of these is a case where the diff cannot be trusted, and
# the old pipeline turned exactly this into "none" and skipped the QEMU smoke.
expect_tier full "$base" '0000000000000000000000000000000000000000'
expect_tier full "$base" "$base"
expect_tier full
expect_tier full "$base"
expect_tier full "$base" ''
expect_tier full '' "$kernel"

# A fallback must say why on stderr, so a skipped-tier log is never silent.
if QS_REPO_ROOT=$fixture "$root/scripts/m8-tier.sh" "$base" "$base" \
    >"$tmp/out" 2>"$tmp/err"; then
  [ "$(cat "$tmp/out")" = full ] || fail 'fail-closed tier must print full'
  grep -Fq 'selecting the full tier' "$tmp/err" || \
    fail 'fail-closed tier must explain itself on stderr'
else
  fail 'fail-closed tier must exit 0 with a full tier'
fi

# Without QS_REPO_ROOT the script diffs its own repository, so the empty-diff
# case above is exercised against real history too.
actual=$("$root/scripts/m8-tier.sh" HEAD HEAD)
[ "$actual" = full ] || fail "real repository empty diff should select full, got $actual"

echo 'PASS: M8 fail-closed tier selection'
