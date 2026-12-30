#!/usr/bin/env bash
# Real raw-mode TUI, isolated history and scripted model. No network.
set -euo pipefail
cd "$(dirname "$0")/.."
HOME=$(mktemp -d)
export HOME
trap 'rm -rf "$HOME"' EXIT
bin=./build/codebender
fixture=tests/fixtures/serve/text.jsonl
seq -f 'history-%02g' 1 12 | "$bin" serve-one --session scroll --scripted "$fixture" >/dev/null
# Wheel up, Page Up twice, overshoot, reverse one row, wheel down, page to tail.
(sleep 1; printf '\033[<64;1;2M\033[5~\033[5~\033[A\033OB\033[<65;2;3M\033[6~\033[6~\004') |
    timeout 15 script -qec "stty rows 6 cols 80; $bin tui --session scroll --scripted $fixture" /dev/null > "$HOME/frames"
frames=$(cat "$HOME/frames")
[[ $frames == $'\e[?1049h\e[?1006h\e[?1000h'* ]]
[[ $frames == *$'\e[0m\e[?1000l\e[?1006l\e[?1049l' ]]
# Nine frames, five CRLFs each. A sixth would scroll the status row.
[[ $(wc -l < "$HOME/frames") == 45 ]]
mapfile -t tops < <(sed -nE $'s/^.*\x1b\\[H\x1b\\[34m(\\[user\\] )?history-([0-9]+).*/\\2/p' "$HOME/frames")
[[ ${tops[*]} == '11 08 03 01 01 02 05 10 11' ]]
echo 'PASS: resumed history, wheel, pages, arrows, scroll bounds and terminal restoration'
