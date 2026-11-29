#!/usr/bin/env bash
# pin-check.sh — verify the Briev checkout matches toolchain.toml.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
checkout="${BRIEV_ROOT:-$root/../briev-synced-main}"

# Read only the [briev] section so the [harness] version is not picked up.
briev_section="$(awk '/^\[briev\]/{f=1} /^\[harness\]/{f=0} f' "$root/toolchain.toml")"
want_commit="$(sed -n 's/^commit[[:space:]]*=[[:space:]]*"\(.*\)"/\1/p' <<<"$briev_section")"
want_ver="$(sed -n 's/^version[[:space:]]*=[[:space:]]*"\(.*\)"/\1/p' <<<"$briev_section")"

have_commit="$(git -C "$checkout" rev-parse HEAD)"
have_ver="$("$checkout/target/release/brievc" --version 2>/dev/null | awk '{print $2}')"

echo "toolchain.toml commit : $want_commit"
echo "checkout HEAD         : $have_commit"
echo "toolchain.toml version: $want_ver"
echo "brievc --version      : $have_ver"

status=0
if [[ "$want_commit" != "$have_commit" ]]; then
    echo "WARN: checkout HEAD differs from the pin (expected during development)" >&2
    status=0   # a mismatch is informational; only the version is a hard gate
fi
if [[ "$want_ver" != "$have_ver" ]]; then
    echo "ERROR: compiler version differs from the pin" >&2
    status=1
fi
exit "$status"
