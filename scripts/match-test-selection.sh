#!/usr/bin/env bash
#
# Fails when a name in a package test selection matches no test. `swift test` passes when a filter
# matches nothing, so a misspelled name would otherwise pass for a run of its tests.
#
# Usage: match-test-selection.sh name... -- list-command [argument ...]
#
# The list command prints every test as `swift test list` does, one `Target.Class/method` a line. A
# name is a regular expression that `swift test --filter` searches those lines with. Perl reads it,
# since its expressions are the closest at hand to the ones SwiftPM uses.

set -euo pipefail

names=()
while (($#)) && [[ "$1" != -- ]]; do
  names+=("$1")
  shift
done

if [[ ${#names[@]} -eq 0 || $# -lt 2 ]]; then
  echo "usage: $0 name... -- list-command [argument ...]" >&2
  exit 64
fi
shift

tests="$("$@")"

status=0
for name in "${names[@]}"; do
  if ! perl -CSDA -e '$name = shift; while (<STDIN>) { chomp; exit 0 if /$name/ } exit 1' -- "$name" <<<"$tests"; then
    echo "Error: no test matches '$name'" >&2
    status=1
  fi
done

exit "$status"
