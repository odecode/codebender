#!/usr/bin/env bash
# Real binary, isolated sessions, scripted model. No credentials or network.
set -euo pipefail
cd "$(dirname "$0")/.."
HOME=$(mktemp -d)
export HOME
trap 'rm -rf "$HOME"' EXIT
bin=./build/codebender
fixture=tests/fixtures/serve/text.jsonl
dir=$HOME/.codebender/sessions
[[ -z $($bin sessions) ]]
printf 'Hello\nworld' | "$bin" serve-one --session example --scripted "$fixture" >/dev/null
ln -s example.jsonl "$dir/link.jsonl"
touch "$dir/empty.jsonl"
printf 'not a transcript\n' > "$dir/example.jsonl.audit.jsonl"
[[ $($bin sessions) == '{"id":"example","title":"Hello world"}' ]]
if "$bin" sessions ../example || "$bin" sessions link; then exit 1; fi
# Ctrl-R, move down from New chat, select, then submit another turn.
(sleep 1; printf '\022j\rcontinue\r'; sleep 1; printf '\004') |
    timeout 15 script -qec "stty rows 24 cols 80; $bin tui --scripted $fixture" /dev/null > "$HOME/frames"
grep -Fq 'Hello world  (example)' "$HOME/frames"
"$bin" sessions example > "$HOME/history"
[[ $(wc -l < "$HOME/history") == 4 ]]
grep -Fxq '{"role":"user","text":"Hello\u000aworld"}' "$HOME/history"
grep -Fxq '{"role":"user","text":"continue"}' "$HOME/history"
echo 'PASS: multiline mobile prompt, catalog filtering, TUI resume and continuation'
