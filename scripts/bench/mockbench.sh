#!/usr/bin/env bash
# mockbench.sh — run the mocked tool-call benchmark against codebender.
#
# Usage: scripts/bench/mockbench.sh [binary] [runs] [calls]
#   binary  path to the harness binary (default: <repo>/build/codebender)
#   runs    number of runs (default: 3)
#   calls   tool calls per run (default: 500)
set -uo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN="${1:-$root/build/codebender}"
RUNS="${2:-3}"
CALLS="${3:-500}"
BIN="$(readlink -f "$BIN")"
TMP="${TMPDIR:-/tmp}/opencode"
mkdir -p "$TMP"

for r in $(seq 1 "$RUNS"); do
  WORK="$TMP/mbwork_$r"
  rm -rf "$WORK"; mkdir -p "$WORK"
  printf 'STATE=A\n' > "$WORK/data.txt"
  PORT=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()')
  python3 "$root/scripts/bench/mock_bench.py" --port "$PORT" --calls "$CALLS" &
  MOCK=$!
  sleep 0.4
  export CODEBENDER_CONNECT_HOST=127.0.0.1
  export CODEBENDER_RELAY_PORT="$PORT"
  export CODEBENDER_PATH=/api/v1/chat/completions
  export CODEBENDER_API_KEY=dummy-mock-key
  ( cd "$WORK" && /usr/bin/time -v "$BIN" run --prompt "Maintain data.txt: read it, toggle STATE between A and B, and grep for STATE. Repeat." \
      >"$TMP/mb_$r.out" 2>"$TMP/mb_$r.time" )
  rc=$?
  kill "$MOCK" 2>/dev/null
  wait "$MOCK" 2>/dev/null
  wall=$(grep 'Elapsed (wall clock)' "$TMP/mb_$r.time" | awk '{print $NF}')
  rss=$(grep 'Maximum resident set size' "$TMP/mb_$r.time" | awk '{print $NF}')
  state=$(tr -d '\n' < "$WORK/data.txt")
  echo "run $r: rc=$rc wall=$wall peakRSS=${rss}KB state=$state"
done
