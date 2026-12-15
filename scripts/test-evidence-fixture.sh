#!/bin/sh
# Fake brievc for the isolated smoke evidence test; never used by the harness.
set -eu
[ "$1" = test ] && [ "$2" = tests/tier1/smoke.bv ] || exit 2
echo run >> ../calls
case "$(cat ../mode)" in
    fail) exit 1 ;;
    timeout) sleep 5 ;;
    edit) touch changed ;;
    partial) exit 0 ;;
esac
printf 'PASS smoke\n1/1 passed\n'
