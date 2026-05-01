#!/bin/sh
# Run the tasm0 golden tests. Exit 0 on match, 1 on diff.
set -eu
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
TASM0="$ROOT/toolchain/tasm0/tasm0.sh"
TESTS="$ROOT/toolchain/tasm0/tests"

fail=0
for src in "$TESTS"/*.s; do
    base="${src%.s}"
    expected="$base.hex.expected"
    if [ ! -f "$expected" ]; then
        echo "  SKIP   $(basename "$src") (no expected)"
        continue
    fi
    actual="$("$TASM0" "$src")"
    wanted="$(cat "$expected")"
    if [ "$actual" = "$wanted" ]; then
        echo "  OK     $(basename "$src")"
    else
        echo "  FAIL   $(basename "$src")"
        echo "    expected: $wanted"
        echo "    actual:   $actual"
        fail=1
    fi
done
exit "$fail"
