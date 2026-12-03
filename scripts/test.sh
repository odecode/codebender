#!/usr/bin/env bash
# test.sh — run the Briev test suite with the pinned toolchain.
#
# Usage: scripts/test.sh [-j [N]] [path...]
#
# With no arguments, every directory under tests/ that directly contains a
# *.bv test is run (brievc test does not recurse). A path may be a file or a
# directory.
#
#   -j [N]   run one `brievc test <file>` per file, N at a time
#            (default: nproc). Faster on a multi-core box. The default
#            (no -j) runs the compiler once per path, serially.
#
# `brievc test` has no --stdlib-path flag, so the stdlib root is supplied
# through BRIEV_STDLIB_PATH.
#
# Test economy (AGENTS.md): for the inner loop use `brievc check <file>`
# (~7 s) or a single-file test (~1 min); run the full suite once, before
# commit. Use -j for that full run.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

brievc="${BRIEVC:-$root/../briev-synced-main/target/release/brievc}"
stdlib="${BRIEV_STDLIB_PATH:-$root/../briev-synced-main/lib}"

if [[ ! -x "$brievc" ]]; then
    echo "error: brievc not found at $brievc" >&2
    exit 2
fi

export BRIEV_STDLIB_PATH="$stdlib"
export brievc

# ── args: -j [N] plus paths ──────────────────────────────────────────────
jobs=""
args=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        -j|--jobs)
            shift || true
            if [[ "${1:-}" =~ ^[0-9]+$ ]]; then jobs="$1"; shift
            else
                # Memory-bounded default: a brievc compile peaks around a few
                # hundred MB, but the heaviest tests (tui) are much larger and
                # the box is shared. Cap at min(nproc, 4).
                n="$(nproc 2>/dev/null || echo 4)"
                jobs=4
                [[ "$n" -lt 4 ]] && jobs="$n"
            fi
            ;;
        -j[0-9]*) jobs="${1#-j}"; shift ;;
        *) args+=("$1"); shift ;;
    esac
done

paths=("${args[@]}")
if [[ ${#paths[@]} -eq 0 ]]; then
    mapfile -t paths < <(find "$root/tests" -name '*.bv' -printf '%h\n' 2>/dev/null | sort -u)
fi
if [[ ${#paths[@]} -eq 0 ]]; then
    echo "error: no *.bv tests found under $root/tests" >&2
    exit 2
fi

# run_one — one compiler invocation over a path (file or directory).
run_one() {
    echo "== $1"
    "$brievc" test "$1" 2> >(grep -v "LLVM gold plugin: Linking two modules" >&2)
}

# ── serial (default): one compiler invocation per path ───────────────────
if [[ -z "$jobs" ]]; then
    status=0
    for p in "${paths[@]}"; do
        run_one "$p" || status=1
    done
    exit "$status"
fi

# ── parallel: expand dirs to files, one `brievc test <file>` per file ────
files=()
for p in "${paths[@]}"; do
    if [[ -d "$p" ]]; then
        while IFS= read -r f; do files+=("$f"); done < <(find "$p" -maxdepth 1 -name '*.bv' | sort)
    else
        files+=("$p")
    fi
done
if [[ ${#files[@]} -eq 0 ]]; then
    echo "error: no *.bv tests found under ${paths[*]}" >&2
    exit 2
fi

echo "running ${#files[@]} test file(s), ${jobs} at a time"

export -f run_one
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

printf '%s\0' "${files[@]}" | \
    xargs -0 -P "$jobs" -I {} bash -c 'run_one "$1" || printf "%s\n" "$1" >> "$2"' _ {} "$tmp/fail"

status=0
if [[ -s "$tmp/fail" ]]; then
    status=1
    echo
    echo "FAILED:"
    sort -u "$tmp/fail" | sed 's/^/  /'
fi
exit "$status"
