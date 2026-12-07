# 2026-12-07 — Agent memory comparison: Codebender vs Codex vs OpenCode

**Status:** Measurement record. Same-machine, same-task comparison of resident
memory (whole process tree) across coding agents. One run each.

**Why:** the codebender TUI memory campaign (#65) measures *Codebender's own*
per-turn growth. This is the complementary external comparison: how much memory
does the whole Codebender system use versus other agent harnesses doing the same
task? All numbers are on this machine's frozen environment.

## Task (identical for every tool)

Given a pristine two-file repo:

```
notes.txt   # Project notes / - owner: otto / - status: draft / - next: review the config
config.txt  # service config / mode = dev / retries = 3 / timeout_ms = 1500
```

prompt:

> Read notes.txt and config.txt in the current directory. Then: 1) append the
> line "reviewed: yes" to notes.txt, and 2) change the value of "mode" in
> config.txt from "dev" to "prod". Use your file tools. Do not do anything else.

**Every tool completed the task correctly** (verified by diffing both files).

## Tools and modes

| tool | binary / runtime | version | mode used | model |
|---|---|---|---|---|
| Codebender | native Briev (`build/codebender`, Dec 4 build) | 0.0.1 | `run` (one turn) | OpenRouter `anthropic/claude-sonnet-4.5` |
| Codex | native Rust, static-pie (294 MB) | 0.169.0-alpha.11.1 | `exec -s workspace-write` | `gpt-6-luna` |
| OpenCode CLI | `opencode-cli` (bun) | 2.2.5 | `--standalone run --auto` | OpenRouter `anthropic/claude-sonnet-4.5` |
| OpenCode TUI | `opencode-cli` (bun) | 2.2.5 | `--standalone mini` (pty) | OpenRouter `anthropic/claude-sonnet-4.5` |

Codebender was launched via `codebender-live`, which starts the shared TLS relay
(`stunnel4`) and injects the OpenRouter key from the OpenCode app DB.

## Method

- Whole **process tree** RSS (root process + all descendants, summed from
  `/proc/<pid>/statm`), sampled every 250 ms.
- `tools/`-free, ad-hoc: `/tmp/opencode/memwatch.py <label> -- <cmd...>` for
  one-shot CLIs; `/tmp/opencode/mini_probe.py <exe> <model> <prompt>` for the
  `mini` TUI (pty + quiesce detection).
- Each run started from a fresh copy of the pristine repo.

## Results — RSS of the entire process tree

| app | runtime | startup | during work | **peak** | after task | procs | wall |
|---|---|---:|---:|---:|---:|---:|---:|
| **Codebender** | native Briev | 2.7 MB | 4.5–5.1 MB | **9.2 MB** | exits | 1 | 4.4 s |
| **Codebender + relay** | + C (stunnel) | +14.5 MB | — | **~24 MB total** | relay persists | +1 | — |
| **Codex** | native Rust | 179 MB | 214 MB | **215.6 MB** | exits | ≤7 | 8.1 s |
| **OpenCode CLI** (`run`) | bun | ~375 MB | ~375 MB | **429.5 MB** | exits | 2 | 9.5 s |
| **OpenCode TUI** (`mini`) | bun | 249→418 MB | ~410 MB | **436.8 MB** | **~399 MB resident** | 2 | persistent |

### Stage timelines (representative samples)

```
Codebender   t=1.1s  2.7MB  t=2.2s  4.5MB  t=3.3s  5.1MB  t=4.4s  9.2MB(peak)  → exit
Codex        t=1.1s 179MB  t=3.2s 214MB  t=5.4s 216MB(peak)  t=7.6s 174MB (helpers gone)
OpenCode CLI t=1.1s 411MB  steady 360–385MB  peak 429.5MB  → exit
OpenCode TUI t=1.1s 249MB → 418MB  steady ~410MB  idle ~399MB (resident)
```

## Findings

- **Codebender's entire system (~24 MB, relay included) is ~9× lighter than
  Codex and ~18× lighter than OpenCode.** Its peak (9.2 MB) is ~23× / ~47×
  smaller.
- The gap is **runtime cost, not agent logic**: native Briev vs a 294 MB native
  Rust binary vs a bun/Node runtime. Codebender also runs as **1 process** vs
  Codex's up to 7 (sandbox/MCP helpers) and OpenCode's 2.
- For the TUI mode the extra cost is **residency, not peak**: `mini` holds
  ~400 MB while idle after the task, where Codebender exits and releases.

## Caveats

- **Models differ** (Codex `gpt-6-luna`; OpenCode/Codebender
  `anthropic/claude-sonnet-4.5`) — not controlled.
- **"Turns" differ**: Codex ran 2 shell execs, OpenCode 3 model turns,
  Codebender 1 turn with 3 tool calls. This is a single small task, not a
  long-session test.
- **Codebender's relay** (`stunnel4`, ~14.5 MB) is a shared, persistent helper
  process, counted separately from the 1-process agent tree.
- **Codebender binary** is `build/codebender` dated 2025-12-04 — *before* the
  2026-12-07 per-site allocation-partitioning pin. For a one-turn run the
  per-turn-leak fix is immaterial to these numbers.
- **One run each**; RSS sampled at 250 ms. Absolute values drift slightly across
  sessions.

## Claude Code (not run)

Claude Code (v2.1.332, Node) is installed but **not logged in** (`Not logged in
· Please run /login`) and requires a paid subscription, so it was skipped. Its
process reached **~229 MB at startup** before the auth wall — a startup-only
figure, not a full run. If run, it would be expected to land between Codex and
OpenCode (Node runtime), but that is unverified.

## Reproduction

```
# fixtures
P=/tmp/opencode/memcmp/pristine   # notes.txt + config.txt, git-init'd

# one-shot tools
python3 /tmp/opencode/memwatch.py codex -- \
    /usr/lib/chatgpt/resources/codex exec -s workspace-write -C <dir> "<prompt>"
python3 /tmp/opencode/memwatch.py opencode -- \
    ~/.config/ai.opencode.desktop/cli/2.2.5-x64/opencode-cli --standalone run --auto \
    --model openrouter/anthropic/claude-sonnet-4.5 "<prompt>"
python3 /tmp/opencode/memwatch.py codebender -- \
    ~/.local/bin/codebender-live run --prompt "<prompt>"

# TUI
python3 /tmp/opencode/mini_probe.py \
    ~/.config/ai.opencode.desktop/cli/2.2.5-x64/opencode-cli \
    openrouter/anthropic/claude-sonnet-4.5 "<prompt>" 45
```
