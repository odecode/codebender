#!/usr/bin/env bash
# toolchain-sync.sh — advance the downstream Briev integration branch.
#
# The harness pins a branch in our Briev fork (`codebender`) rather than
# upstream `main`: it is upstream `main` plus the PRs the harness needs
# (compiler fixes, stdlib gaps) that upstream has not merged yet. This script
# merges new upstream `main` into that branch, optionally merges more of our PR
# branches, rebuilds `brievc`, pushes the branch to the fork, and reports (or
# writes) the new pin. See docs/toolchain-branch.md.
#
# Usage:
#   scripts/toolchain-sync.sh                     # merge origin/main into the branch
#   scripts/toolchain-sync.sh --merge B1 B2       # also merge our PR branches
#   scripts/toolchain-sync.sh --no-build --no-push
#   scripts/toolchain-sync.sh --write-pin         # update toolchain.toml commit
#
# Environment:
#   BRIEV_ROOT     Briev checkout      (default ../briev-synced-main)
#   BRIEV_BRANCH   integration branch   (default codebender)
#   BRIEV_UPSTREAM upstream remote name (default origin)
#   BRIEV_FORK     fork remote name     (default fork)
#
# A merge conflict stops the script with the tree left mid-merge: resolve it in
# the checkout, commit, then re-run with --no-build.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
checkout="${BRIEV_ROOT:-$root/../briev-synced-main}"
branch="${BRIEV_BRANCH:-codebender}"
upstream="${BRIEV_UPSTREAM:-origin}"
fork="${BRIEV_FORK:-fork}"

build=1
push=1
write_pin=0
merges=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --merge)
            shift
            while [[ $# -gt 0 && "$1" != --* ]]; do merges+=("$1"); shift; done
            ;;
        --no-build)  build=0; shift ;;
        --no-push)   push=0; shift ;;
        --write-pin) write_pin=1; shift ;;
        *) echo "usage: toolchain-sync.sh [--merge B...] [--no-build] [--no-push] [--write-pin]" >&2; exit 2 ;;
    esac
done

[[ -e "$checkout/.git" ]] || { echo "error: no Briev checkout at $checkout" >&2; exit 2; }

current="$(git -C "$checkout" rev-parse --abbrev-ref HEAD)"
if [[ "$current" != "$branch" ]]; then
    echo "error: $checkout is on '$current', expected '$branch'" >&2
    echo "       git -C $checkout checkout $branch" >&2
    exit 2
fi

git -C "$checkout" fetch "$upstream" --prune

echo "== merging $upstream/main into $branch =="
if ! git -C "$checkout" merge --no-ff -m "Merge $upstream/main into $branch" "$upstream/main"; then
    echo "CONFLICT: resolve in $checkout, commit, then re-run with --no-build" >&2
    exit 1
fi

if (( ${#merges[@]} )); then
    for b in "${merges[@]}"; do
        echo "== merging $b =="
        if ! git -C "$checkout" merge --no-ff -m "Merge $b into $branch" "$b"; then
            echo "CONFLICT merging $b: resolve in $checkout, commit, then re-run with --no-build" >&2
            exit 1
        fi
    done
fi

head="$(git -C "$checkout" rev-parse HEAD)"
echo "== $branch head: $head =="

if [[ "$build" == 1 ]]; then
    ( cd "$checkout" && cargo build --release --bin brievc )
    echo "== brievc: $(cd "$checkout" && ./target/release/brievc --version) =="
fi

if [[ "$push" == 1 ]]; then
    if git -C "$checkout" remote get-url "$fork" >/dev/null 2>&1; then
        git -C "$checkout" push "$fork" "$branch"
    else
        echo "note: no '$fork' remote in $checkout; not pushing" >&2
    fi
fi

if [[ "$write_pin" == 1 ]]; then
    sed -i -E "s|^commit[[:space:]]*=.*|commit  = \"$head\"|" "$root/toolchain.toml"
    echo "== updated $root/toolchain.toml commit -> $head =="
else
    echo
    echo "Next: set [briev].commit in $root/toolchain.toml to:"
    echo "  $head"
    echo "(or re-run with --write-pin)"
fi
