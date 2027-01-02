#!/usr/bin/env bash
# Real PTY, deterministic overlap: neither bash tool can finish until released.
set -euo pipefail
cd "$(dirname "$0")/.."
HOME=$(mktemp -d)
export HOME
trap 'rm -rf "$HOME"' EXIT
frames=$HOME/frames
dir=$HOME/.codebender/sessions
cmd='if mkdir "$HOME/first" 2>/dev/null; then id=first; elif mkdir "$HOME/second" 2>/dev/null; then id=second; else id=third; mkdir "$HOME/third"; fi; echo $$ > "$HOME/$id/shell"; echo $PPID > "$HOME/$id/worker"; while [ -d "$HOME/$id" ] && [ ! -f "$HOME/$id/go" ]; do sleep .05; done; echo "$id"; printf "%020000d" 1'
jq -cn --arg cmd "$cmd" '
  {choices:[{index:0,delta:{tool_calls:[{index:0,id:"wait",type:"function",function:{name:"bash",arguments:({command:$cmd}|tojson)}}]}}]} |
  "data: \(tojson)\n\ndata: {\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"tool_calls\"}]}\n\ndata: [DONE]\n\n"' > "$HOME/model"
cat tests/fixtures/serve/text.jsonl >> "$HOME/model"
sed 's/Hello from serve./Followup received./' tests/fixtures/serve/text.jsonl >> "$HOME/model"
wait_for() {
    for _ in {1..120}; do
        if "$@"; then return; fi
        sleep .05
    done
    echo "Timed out: $*" >&2
    tail -c 1500 "$frames" >&2
    exit 1
}
seen() { grep -Fq "$1" "$frames"; }
play() {
    wait_for seen 'Ctrl-R  Sessions'
    printf 'Alpha\r'
    wait_for test -s "$HOME/first/worker"
    printf '/new\rBeta\r'
    wait_for test -s "$HOME/second/worker"
    printf 'draft\r\022'
    wait_for seen '[running] Alpha  (alpha)'
    wait_for seen '* [running] Beta  (chat-'
    # Switch to an active worker and back without ever resuming from disk.
    printf 'j\r\022'
    wait_for seen '* [running] Alpha  (alpha)'
    printf 'k\r\022'
    wait_for seen '* [running] Beta  (chat-'
    # The picker stays open and must update without another keypress.
    touch "$HOME/first/go"
    wait_for seen '[unread] Alpha  (alpha)'
    printf 'j\r'
    wait_for seen 'Hello from serve.'
    printf 'again\r'
    wait_for seen 'Followup received.'
    touch "$HOME/second/go"
    wait_for grep -Fq 'Hello from serve.' "$dir"/chat-*.jsonl
    printf '\022'
    wait_for seen '[unread] Beta  (chat-'
    wait_for seen '* Alpha  (alpha)'
    printf 'k\rX'
    wait_for seen ' | > draftX'
    printf '\022'
    wait_for seen '* Beta  (chat-'
    printf 'q\004'
}
play | timeout 30 script -qefc 'stty rows 20 cols 180; ./build/codebender tui --session alpha --scripted "$HOME/model"' /dev/null > "$frames"
[[ $(jq -r 'select(.role=="user")|.text' "$dir/alpha.jsonl") == $'Alpha\nagain' ]]
[[ $(jq -r 'select(.role=="user")|.text' "$dir"/chat-*.jsonl) == Beta ]]
grep -Fq ' | > draft' "$frames"
if seen 'Agent stopped before completing'; then exit 1; fi
# Quit during another blocked tool. Its parent worker must be reaped and
# the supervised shell must not continue running after terminal restoration.
frames=$HOME/quit-frames
(
    wait_for seen 'Ctrl-R  Sessions'
    printf 'Quit test\r'
    wait_for test -s "$HOME/third/worker"
    printf '\004'
) | timeout 15 script -qefc 'stty rows 20 cols 80; ./build/codebender tui --session quit --scripted "$HOME/model"' /dev/null > "$frames"
[[ ! -e /proc/$(cat "$HOME/third/worker") ]]
if [[ -f /proc/$(cat "$HOME/third/shell")/stat ]]; then
    grep -q ') Z ' "/proc/$(cat "$HOME/third/shell")/stat"
fi
echo 'PASS: concurrent tools, live badges, unread clearing, draft isolation and worker cleanup'
