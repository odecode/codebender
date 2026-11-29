#!/usr/bin/env bash
# build.sh — compile codebender with the pinned Briev toolchain.
#
# Usage: scripts/build.sh [out-dir] [extra brievc args...]
#
# Environment overrides:
#   BRIEVC             path to the brievc binary
#   BRIEV_STDLIB_PATH  stdlib root (parent of std/); exported to brievc
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

brievc="${BRIEVC:-$root/../briev-synced-main/target/release/brievc}"
stdlib="${BRIEV_STDLIB_PATH:-$root/../briev-synced-main/lib}"

if [[ ! -x "$brievc" ]]; then
    echo "error: brievc not found at $brievc" >&2
    echo "       build it: (cd $root/../briev-synced-main && cargo build --release)" >&2
    exit 2
fi
if [[ ! -d "$stdlib/std" ]]; then
    echo "error: no Briev stdlib at $stdlib/std" >&2
    exit 2
fi

out="${1:-$root/build}"
shift || true

export BRIEV_STDLIB_PATH="$stdlib"
mkdir -p "$out"

# Keep the compiler's informational chatter, drop the link-triple warning.
"$brievc" build "$root/src/codebender.bv" --stdlib-path "$stdlib" --out "$out" "$@" \
    2> >(grep -v "LLVM gold plugin: Linking two modules" >&2)

echo "built: $out/codebender"
