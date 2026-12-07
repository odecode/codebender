#!/usr/bin/env bash
# eval.sh — the codebender evaluation harness (Phase 6; ROADMAP.md).
#
# Runs a small, deterministic task suite (eval/tasks/) against a coding-agent
# harness and prints a results table: success, model turns, tokens, wall time
# and peak RSS, per task.
#
# The suite is data under eval/: each task is a pristine tree, an expected
# tree, a prompt, and (for offline runs) canned model responses. A task passes
# when its working tree matches `expected/` byte for byte and every file in
# `pristine/` that `expected/` does not change is untouched. Extra files the
# harness creates (session logs, .git, provider metadata) are ignored.
#
# Two modes:
#   --scripted (default)  offline + deterministic: run build/codebender with
#                         each task's eval/tasks/<task>/scripted.jsonl, a JSONL
#                         of canned SSE model responses. No network.
#   --live                run the harness for real (codebender via
#                         codebender-live; opencode/codex as themselves).
#
# --selftest is the seeded regression check: it runs each task twice offline,
# once with the correct scripted.jsonl (must PASS) and once with the seeded
# scripted.wrong.jsonl (must FAIL). It proves the checker discriminates, so the
# suite catches regressions instead of always passing.
#
# Usage:
#   scripts/eval.sh [--scripted|--live] [--harness codebender|opencode|codex]
#                   [--model <id>] [--task <name>]... [--out <file>] [--selftest]
#
# Environment overrides: EVAL_MODEL, CODEBENDER_ROOT, CODEX_BIN, OPENCODE_BIN,
# TIME_BIN, TMPDIR.
#
# Bash under scripts/ is project plumbing (AGENTS.md hard rule 1); the suite
# data lives under eval/. See eval/README.md.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
tasks_dir="$root/eval/tasks"
bin="$root/build/codebender"
live_bin="${CODEBENDER_LIVE:-$HOME/.local/bin/codebender-live}"
codex_bin="${CODEX_BIN:-/usr/lib/chatgpt/resources/codex}"
opencode_bin="${OPENCODE_BIN:-$HOME/.config/ai.opencode.desktop/cli/2.2.5-x64/opencode-cli}"
time_bin="${TIME_BIN:-/usr/bin/time}"
tmpbase="${TMPDIR:-/tmp}/opencode"

harness="codebender"
mode="scripted"
model="${EVAL_MODEL:-anthropic/claude-sonnet-4.5}"
model_set=0
[[ -n "${EVAL_MODEL:-}" ]] && model_set=1
out_file=""
selftest=0
only_tasks=()

info() { printf '%s\n' "$*"; }
die()  { printf 'eval: error: %s\n' "$*" >&2; exit 2; }

usage() {
    sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --harness)  harness="${2:?--harness needs a value}"; shift 2 ;;
        --scripted) mode="scripted"; shift ;;
        --live)     mode="live"; shift ;;
        --model)    model="${2:?--model needs a value}"; model_set=1; shift 2 ;;
        --task)     only_tasks+=("${2:?--task needs a value}"); shift 2 ;;
        --out)      out_file="${2:?--out needs a value}"; shift 2 ;;
        --selftest) selftest=1; shift ;;
        -h|--help)  usage; exit 0 ;;
        *)          die "unknown option: $1 (try --help)" ;;
    esac
done

case "$harness" in codebender|opencode|codex) ;; *) die "unknown harness: $harness" ;; esac
[[ "$mode" == "scripted" || "$mode" == "live" ]] || die "unknown mode: $mode"
# codex chooses its own model; show its default unless the caller overrode it.
[[ "$harness" == "codex" && "$model_set" == 0 ]] && model="gpt-6-luna"
[[ -x "$time_bin" ]] || die "GNU time not found at $time_bin (set TIME_BIN)"
mkdir -p "$tmpbase"

all_tasks() {
    ( cd "$tasks_dir" && for d in */; do [[ -f "$d/prompt.txt" ]] && printf '%s\n' "${d%/}"; done )
}

# selected — the task names to run, in suite order, filtered by --task.
selected() {
    local t
    while IFS= read -r t; do
        if [[ ${#only_tasks[@]} -eq 0 ]]; then
            printf '%s\n' "$t"; continue
        fi
        local want
        for want in "${only_tasks[@]}"; do
            [[ "$want" == "$t" ]] && { printf '%s\n' "$t"; break; }
        done
    done < <(all_tasks)
}

# ── measurement helpers ───────────────────────────────────────────────────

# parse_time <time.txt> — set WALL (seconds) and RSS_KB from /usr/bin/time -v.
WALL=""; RSS_KB=""
parse_time() {
    WALL="$(grep -E 'Elapsed \(wall clock\)' "$1" 2>/dev/null | sed 's/.*): //' \
        | awk -F: '{ if (NF==3) printf "%.2f", $1*3600+$2*60+$3;
                     else if (NF==2) printf "%.2f", $1*60+$2; else printf "%.2f", $1 }')"
    RSS_KB="$(grep -E 'Maximum resident set size' "$1" 2>/dev/null | grep -oE '[0-9]+' | tail -1)"
    [[ -n "$WALL" ]] || WALL="n/a"
    [[ -n "$RSS_KB" ]] || RSS_KB=""
}

# rss_mb <kb> — kilobytes as a one-decimal MB string, or "n/a".
rss_mb() {
    [[ -n "${1:-}" ]] || { printf 'n/a'; return; }
    awk -v k="$1" 'BEGIN { printf "%.1f", k/1024 }'
}

# codebender_tokens <out.jsonl> — "in out" summed over turn_end events.
codebender_tokens() {
    local f="$1" tin tout
    tin="$(jq -R -r 'fromjson? | select(type=="object" and .type=="turn_end") | .tokens.in' "$f" 2>/dev/null | awk '{s+=$1} END{print s+0}')"
    tout="$(jq -R -r 'fromjson? | select(type=="object" and .type=="turn_end") | .tokens.out' "$f" 2>/dev/null | awk '{s+=$1} END{print s+0}')"
    printf '%s %s' "${tin:-0}" "${tout:-0}"
}

# codex_tokens <rundir> — best-effort total from codex's "tokens used" footer.
# Codex prints its transcript (including the footer) on stderr.
codex_tokens() {
    local n
    n="$(grep -h -A1 -iE 'tokens used' "$1/out" "$1/err" 2>/dev/null \
        | grep -oE '^[0-9][0-9,]*' | head -1 | tr -d ',')"
    printf '%s' "${n:-n/a}"
}

# turns_from_wire <wire.jsonl> — model calls = D3 wire records (one per call).
turns_from_wire() {
    if [[ -f "$1" ]]; then wc -l < "$1" | tr -d ' '; else printf 'n/a'; fi
}

# ── the checker ───────────────────────────────────────────────────────────
# check_task <task> <work> — 0 when the working tree matches `expected/` and
# every unchanged pristine file is byte-identical. Prints each difference.
check_task() {
    local task="$1" work="$2"
    local exp="$tasks_dir/$task/expected" pris="$tasks_dir/$task/pristine"
    local bad=0 rel
    while IFS= read -r rel; do
        if [[ ! -f "$work/$rel" ]]; then
            printf '  missing: %s\n' "$rel"; bad=1; continue
        fi
        cmp -s "$exp/$rel" "$work/$rel" || { printf '  mismatch: %s\n' "$rel"; bad=1; }
    done < <(cd "$exp" && find . -type f -printf '%P\n' | sort)
    while IFS= read -r rel; do
        [[ -e "$exp/$rel" ]] && continue
        cmp -s "$pris/$rel" "$work/$rel" || { printf '  unexpected change: %s\n' "$rel"; bad=1; }
    done < <(cd "$pris" && find . -type f -printf '%P\n' | sort)
    return "$bad"
}

# ── harness invocations (each runs in <work>, times to <rundir>/time.txt) ──

run_codebender() { # <task> <work> <rundir> <fixture|"">
    local task="$1" work="$2" rundir="$3" fixture="${4:-}"
    local sess="$rundir/session.jsonl" wire="$rundir/wire.jsonl"
    local prompt; prompt="$(cat "$tasks_dir/$task/prompt.txt")"
    local -a cmd
    if [[ -n "$fixture" ]]; then
        cmd=("$bin" run --prompt "$prompt" --json --session "$sess" --wire "$wire"
             --model "$model" --scripted "$fixture")
    else
        cmd=(env "CODEBENDER_ROOT=$root" "$live_bin" run --prompt "$prompt" --json
             --session "$sess" --wire "$wire" --model "$model")
    fi
    ( cd "$work" && "$time_bin" -v -o "$rundir/time.txt" -- "${cmd[@]}" </dev/null ) \
        >"$rundir/out" 2>"$rundir/err"
}

run_opencode() { # <task> <work> <rundir>
    local task="$1" work="$2" rundir="$3"
    local prompt; prompt="$(cat "$tasks_dir/$task/prompt.txt")"
    local m="$model"; [[ "$m" == */* ]] || m="openrouter/$m"
    [[ "$m" == openrouter/* ]] || m="openrouter/$m"
    ( cd "$work" && "$time_bin" -v -o "$rundir/time.txt" -- \
        "$opencode_bin" --standalone run --auto --model "$m" "$prompt" </dev/null ) \
        >"$rundir/out" 2>"$rundir/err"
}

run_codex() { # <task> <work> <rundir>
    local task="$1" work="$2" rundir="$3"
    local prompt; prompt="$(cat "$tasks_dir/$task/prompt.txt")"
    ( cd "$work" && "$time_bin" -v -o "$rundir/time.txt" -- \
        "$codex_bin" exec -s workspace-write --skip-git-repo-check -C "$work" "$prompt" </dev/null ) \
        >"$rundir/out" 2>"$rundir/err"
}

# ── one measured run ──────────────────────────────────────────────────────
# emit_row <task> <work> <rundir> <rc> — print one markdown table row.
emit_row() {
    local task="$1" work="$2" rundir="$3" rc="$4"
    parse_time "$rundir/time.txt"
    local ok="FAIL" turns="n/a" tok="n/a"
    if check_task "$task" "$work" >"$rundir/check.txt" 2>&1; then ok="PASS"; fi
    if [[ "$harness" == "codebender" ]]; then
        turns="$(turns_from_wire "$rundir/wire.jsonl")"
        local t; t="$(codebender_tokens "$rundir/out")"
        tok="${t% *}/${t#* }"
    elif [[ "$harness" == "codex" ]]; then
        tok="$(codex_tokens "$rundir")"
    fi
    printf '| %s | %s | %s | %s | %s | %s | %s | %s |\n' \
        "$task" "$harness" "$model" "$ok" "$turns" "$tok" "$WALL" "$(rss_mb "$RSS_KB")"
}

# ── the seeded-regression self-test (offline) ─────────────────────────────

selftest_run() {
    local tmp; tmp="$(mktemp -d "$tmpbase/eval-selftest.XXXXXX")"
    printf '%-18s %-8s %-8s %s\n' task good wrong verdict
    local fails=0 t work rundir good wrong verdict
    while IFS= read -r t; do
        good="FAIL"; wrong="PASS"
        work="$tmp/$t/work"; rundir="$tmp/$t/good"; mkdir -p "$rundir"
        rm -rf "$work"; mkdir -p "$work"; cp -a "$tasks_dir/$t/pristine/." "$work/"
        run_codebender "$t" "$work" "$rundir" "$tasks_dir/$t/scripted.jsonl" || true
        if check_task "$t" "$work" >/dev/null 2>&1; then good="PASS"; else good="FAIL"; fi
        work="$tmp/$t/work"; rundir="$tmp/$t/wrong"; mkdir -p "$rundir"
        rm -rf "$work"; mkdir -p "$work"; cp -a "$tasks_dir/$t/pristine/." "$work/"
        run_codebender "$t" "$work" "$rundir" "$tasks_dir/$t/scripted.wrong.jsonl" || true
        if check_task "$t" "$work" >/dev/null 2>&1; then wrong="PASS"; else wrong="FAIL"; fi
        verdict="ok"; [[ "$good" == "PASS" && "$wrong" == "FAIL" ]] || { verdict="BAD"; fails=1; }
        printf '%-18s %-8s %-8s %s\n' "$t" "$good" "$wrong" "$verdict"
    done < <(selected)
    rm -rf "$tmp"
    if (( fails )); then
        info "seeded regression: FAILED (a task did not distinguish correct from wrong)"
        return 1
    fi
    info "seeded regression: OK (every task PASSes on the correct script, FAILs on the seeded-wrong script)"
    return 0
}

# ── main ──────────────────────────────────────────────────────────────────

if (( selftest )); then
    [[ -x "$bin" ]] || die "no harness binary at $bin — run scripts/build.sh first"
    selftest_run
    exit $?
fi

if [[ "$harness" == "codebender" ]]; then
    [[ -x "$bin" ]] || die "no harness binary at $bin — run scripts/build.sh first"
    if [[ "$mode" == "live" ]]; then
        [[ -x "$live_bin" ]] || die "no codebender-live at $live_bin"
    fi
elif [[ "$harness" == "opencode" ]]; then
    [[ -x "$opencode_bin" ]] || die "no opencode-cli at $opencode_bin"
elif [[ "$harness" == "codex" ]]; then
    [[ -x "$codex_bin" ]] || die "no codex at $codex_bin"
fi

tmp="$(mktemp -d "$tmpbase/eval-run.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

pin="$(sed -n 's/^commit[[:space:]]*=[[:space:]]*"\(.*\)"/\1/p' "$root/toolchain.toml")"
now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf '# codebender eval — %s / %s / model %s\n' "$harness" "$mode" "$model"
printf '# date: %s\n' "$now"
printf '# pin: %s\n' "$pin"
printf '\n'
printf '| task | harness | model | success | turns | tokens (in/out) | wall (s) | peak RSS (MB) |\n'
printf '|---|---|---|---|---|---|---|---|\n'

table=""
suite_fail=0
while IFS= read -r t; do
    work="$tmp/$t/work"; rundir="$tmp/$t"; mkdir -p "$rundir"
    rm -rf "$work"; mkdir -p "$work"; cp -a "$tasks_dir/$t/pristine/." "$work/"
    rc=0
    case "$harness" in
        codebender)
            if [[ "$mode" == "scripted" ]]; then
                run_codebender "$t" "$work" "$rundir" "$tasks_dir/$t/scripted.jsonl" || rc=$?
            else
                run_codebender "$t" "$work" "$rundir" "" || rc=$?
            fi ;;
        opencode) run_opencode "$t" "$work" "$rundir" || rc=$? ;;
        codex)    run_codex    "$t" "$work" "$rundir" || rc=$? ;;
    esac
    row="$(emit_row "$t" "$work" "$rundir" "$rc")"
    printf '%s\n' "$row"
    table+="$row"$'\n'
    if [[ "$row" == *"| FAIL |"* ]]; then suite_fail=1; fi
done < <(selected)

if [[ -n "$out_file" ]]; then
    {
        printf '# codebender eval — %s / %s / model %s\n' "$harness" "$mode" "$model"
        printf '# date: %s\n' "$now"
        printf '# pin: %s\n' "$pin"
        printf '\n'
        printf '| task | harness | model | success | turns | tokens (in/out) | wall (s) | peak RSS (MB) |\n'
        printf '|---|---|---|---|---|---|---|---|\n'
        printf '%s' "$table"
    } >"$out_file"
    info "wrote $out_file"
fi

exit "$suite_fail"
