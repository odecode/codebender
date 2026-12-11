#!/usr/bin/env bash
# xbench.sh — cross-harness mocked tool-call benchmark (execution time + peak RSS).
#
# Runs a harness against a local 3-protocol mock (scripts/bench/mock_bench.py)
# driving a read -> edit -> grep cycle on data.txt, N tool calls per run, and
# prints wall time, peak RSS, model-call count, exit code and final state.
#
# Usage: scripts/bench/xbench.sh <harness> [runs] [calls] [codebender-binary]
#   harness: codebender | opencode | claude | codex
#
# Env overrides: OPENCODE_BIN, CLAUDE_BIN, CODEX_BIN, TMPDIR.
set -uo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
H="${1:?usage: xbench.sh <harness> [runs] [calls] [codebender-binary]}"
RUNS="${2:-3}"
CALLS="${3:-500}"
BIN="${4:-$root/build/codebender}"
BIN="$(readlink -f "$BIN")"
TMP="${TMPDIR:-/tmp}/opencode"
mkdir -p "$TMP"
MOCK="$root/scripts/bench/mock_bench.py"
OC="${OPENCODE_BIN:-$HOME/.config/ai.opencode.desktop/cli/2.2.5-x64/opencode-cli}"
CLAUDE="${CLAUDE_BIN:-$HOME/.local/bin/claude}"
CODEX="${CODEX_BIN:-/usr/lib/chatgpt/resources/codex}"
PROMPT="Maintain data.txt: read it, toggle STATE between A and B, and grep for STATE. Repeat until done."

for r in $(seq 1 "$RUNS"); do
  WORK="$TMP/xb_${H}_$r"
  rm -rf "$WORK"; mkdir -p "$WORK"
  printf 'STATE=A\n' > "$WORK/data.txt"
  PORT=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()')
  CNT="$TMP/xb_${H}_$r.count"; rm -f "$CNT"
  python3 "$MOCK" --port "$PORT" --harness "$H" --calls "$CALLS" --count-file "$CNT" &
  MOCK_PID=$!
  for _ in $(seq 1 60); do
    python3 -c "import socket,sys;s=socket.socket();s.settimeout(0.1);sys.exit(0 if s.connect_ex(('127.0.0.1',$PORT))==0 else 1)" && break
    sleep 0.1
  done
  case "$H" in
    codebender)
      ( cd "$WORK" && env CODEBENDER_CONNECT_HOST=127.0.0.1 CODEBENDER_RELAY_PORT="$PORT" \
          CODEBENDER_PATH=/api/v1/chat/completions CODEBENDER_API_KEY=dummy \
          /usr/bin/time -v "$BIN" run --prompt "$PROMPT" ) \
          >"$TMP/xb_${H}_$r.out" 2>"$TMP/xb_${H}_$r.time"
      ;;
    opencode)
      cat > "$WORK/opencode.json" <<EOF
{ "\$schema": "https://opencode.ai/config.json",
  "provider": { "mock": { "npm": "@ai-sdk/openai-compatible", "name": "mock",
    "options": { "baseURL": "http://127.0.0.1:$PORT/v1", "apiKey": "dummy" },
    "models": { "gpt-mock": { "name": "gpt-mock" } } } } }
EOF
      ( cd "$WORK" && /usr/bin/time -v "$OC" --standalone run --auto --model mock/gpt-mock "$PROMPT" ) \
          >"$TMP/xb_${H}_$r.out" 2>"$TMP/xb_${H}_$r.time"
      ;;
    claude)
      ( cd "$WORK" && env ANTHROPIC_BASE_URL="http://127.0.0.1:$PORT" ANTHROPIC_API_KEY=dummy \
          /usr/bin/time -v "$CLAUDE" --bare --dangerously-skip-permissions \
          --model claude-sonnet-4-5 -p "$PROMPT" ) \
          >"$TMP/xb_${H}_$r.out" 2>"$TMP/xb_${H}_$r.time"
      ;;
    codex)
      ( cd "$WORK" && /usr/bin/time -v "$CODEX" exec \
          -c model_providers.mock.base_url="http://127.0.0.1:$PORT/v1" \
          -c model_providers.mock.wire_api=responses \
          -c model_provider=mock -c model_providers.mock.name=mock \
          -m gpt-mock --dangerously-bypass-approvals-and-sandbox "$PROMPT" ) \
          >"$TMP/xb_${H}_$r.out" 2>"$TMP/xb_${H}_$r.time"
      ;;
    *) echo "unknown harness $H" >&2; exit 2 ;;
  esac
  rc=$?
  kill "$MOCK_PID" 2>/dev/null; wait "$MOCK_PID" 2>/dev/null
  wall=$(grep 'Elapsed (wall clock)' "$TMP/xb_${H}_$r.time" 2>/dev/null | awk '{print $NF}')
  rss=$(grep 'Maximum resident set size' "$TMP/xb_${H}_$r.time" 2>/dev/null | awk '{print $NF}')
  state=$(tr -d '\n' < "$WORK/data.txt")
  calls=$(cat "$CNT" 2>/dev/null || echo '?')
  echo "$H	$r	wall=${wall:-?}	rssKB=${rss:-?}	calls=${calls}	rc=$rc	state=$state"
done
