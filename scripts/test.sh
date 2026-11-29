#!/usr/bin/env bash
# test.sh — run the Briev test suite with the pinned toolchain.
#
# Usage: scripts/test.sh [path...]
#
# With no arguments, every directory under tests/ that directly contains a
# *.bv test is run (brievc test does not recurse).
#
# `brievc test` has no --stdlib-path flag, so the stdlib root is supplied
# through BRIEV_STDLIB_PATH.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

brievc="${BRIEVC:-$root/../briev-synced-main/target/release/brievc}"
stdlib="${BRIEV_STDLIB_PATH:-$root/../briev-synced-main/lib}"

if [[ ! -x "$brievc" ]]; then
    echo "error: brievc not found at $brievc" >&2
    exit 2
fi

export BRIEV_STDLIB_PATH="$stdlib"

paths=("$@")
if [[ ${#paths[@]} -eq 0 ]]; then
    mapfile -t paths < <(find "$root/tests" -name '*.bv' -printf '%h\n' 2>/dev/null | sort -u)
fi
if [[ ${#paths[@]} -eq 0 ]]; then
    echo "error: no *.bv tests found under $root/tests" >&2
    exit 2
fi

status=0
for p in "${paths[@]}"; do
    echo "== $p"
    if ! "$brievc" test "$p" 2> >(grep -v "LLVM gold plugin: Linking two modules" >&2); then
        status=1
    fi
done
exit "$status"
