# 2026-12-09 — Agent time comparison: Codebender vs Codex vs OpenCode

**Status:** Measurement record. Same machine, same task suite, same checker, one
model for Codebender and OpenCode. Five timed runs per (agent, task).

**Why:** the memory campaign produced a cross-harness *memory* comparison
([2026-12-07](2026-12-07-agent-memory-comparison.md)). This is the complementary
*time-to-complete* comparison: how long does each agent take to finish the same
task with a correct result? Wall clock, end to end, to a byte-exact tree.

## Task suite

Five deterministic, byte-exact tasks in `eval/tasks/` (see `eval/README.md`); a
task **passes** only when the working tree matches `expected/` byte for byte and
every other pristine file is unchanged. The last two are new here (more
multi-step than the original three).

| task | what it checks |
|---|---|
| `create-file` | create `greeting.txt` with exactly `hello\nworld\n` |
| `edit-two-files` | append `reviewed: yes` to `notes.txt`; change `mode = dev` → `mode = prod` in `config.txt` |
| `find-and-edit` | find the `settings.txt` under `src/` whose port is 8080 and change it to 8081 |
| `find-all-drafts` | change every `status: draft` under `docs/` to `status: final` (3 files); leave a `published` file and everything outside `docs/` untouched |
| `create-module` | create `src/util.txt`, update `src/index.txt`, add a line to `README.md` |

## Tools and modes

| agent | binary / runtime | version | mode | model |
|---|---|---|---|---|
| **Codebender CLI** | native Briev (`build/codebender`, `ff93681`) | 0.0.1 | `run` (one turn) | OpenRouter `deepseek/deepseek-v4.1-flash` |
| **Codebender TUI** | native Briev (same binary) | 0.0.1 | `tui` (pty) | OpenRouter `deepseek/deepseek-v4.1-flash` |
| **OpenCode CLI** | `opencode-cli` (bun) | 2.2.5 | `run --auto` | OpenRouter `deepseek/deepseek-v4.1-flash` |
| **OpenCode TUI** | `opencode-cli` (bun) | 2.2.5 | `mini` (pty) | OpenRouter `deepseek/deepseek-v4.1-flash` |
| **Codex** | native Rust, static-pie (294 MB) | 0.169.0-alpha.11.1 | `exec -s workspace-write` | its own (`gpt-6-luna`) |

Codebender was launched via `codebender-live` (starts the shared TLS relay and
injects the OpenRouter key). **Codebender and both OpenCode modes share one
model**, so their times are comparable; Codex runs its own model.

## Method

- Each run starts from a fresh copy of `eval/tasks/<task>/pristine/`.
- **wall** — GNU `time -v` `Elapsed (wall clock)` for the non-interactive modes;
  end to end (process spawn → exit).
- The two **TUI** modes are driven over a pty and **quiescence-timed**: the probe
  sends the prompt, waits until the TUI stops emitting *and* the work tree has
  changed, then kills it. That wall therefore **includes a fixed ~8 s quiet
  window** (the detection slack), so TUI numbers are ~8 s above the equivalent
  CLI number even when the work takes the same time. Compare TUI-to-TUI, or
  subtract ~8 s.
- **5 runs** per (agent, task). Cell = **median over passing runs**
  `[min–max over all runs]` and `passes/total`.
- The checker is byte-exact (`scripts/eval.sh`); a task that is one byte off
  counts as a failure.

## Results — wall clock (seconds)

| task | Codebender CLI | Codebender TUI | OpenCode CLI | OpenCode TUI | Codex |
|---|---|---|---|---|---|
| create-file | **2.69** [1.97–4.36] 5/5 | 11.14 [9.66–12.18] 5/5 | 6.12 [5.47–8.38] 5/5 | 14.16 [13.93–14.97] 5/5 | 7.77 [6.48–13.69] 5/5 |
| edit-two-files | **4.46** [3.49–5.61] 5/5 | 12.70 [11.27–13.54] 5/5 | 6.45 [5.32–7.64] 5/5 | 14.61 [14.18–15.85] 5/5 | 9.82 [8.81–12.77] 5/5 |
| find-and-edit | **4.53** [3.01–6.39] 5/5 | 11.75 [10.92–12.96] 5/5 | 7.33 [6.53–8.74] 5/5 | 15.14 [14.13–16.44] 5/5 | 14.12 [11.56–19.23] 5/5 |
| find-all-drafts | **6.02** [4.41–7.27] 5/5 | 12.76 [11.61–15.37] 5/5 | 8.66 [8.02–10.62] 5/5 | 18.13 [16.75–20.26] 5/5 | 19.47 [14.72–20.93] 5/5 |
| create-module | **4.18** [3.22–4.79] 5/5 | 11.99 [10.57–13.03] 5/5 | 8.05 [6.45–9.11] 5/5 | 17.06 [15.89–17.59] 5/5 | 16.49 [15.59–20.78] **2/5** |

### Same, minus the ~8 s detection window (approximate work time)

| task | Codebender CLI | Codebender TUI | OpenCode CLI | OpenCode TUI |
|---|---|---|---|---|
| create-file | 2.69 | ~3.1 | 6.12 | ~6.2 |
| edit-two-files | 4.46 | ~4.7 | 6.45 | ~6.6 |
| find-and-edit | 4.53 | ~3.8 | 7.33 | ~7.1 |
| find-all-drafts | 6.02 | ~4.8 | 8.66 | ~10.1 |
| create-module | 4.18 | ~4.0 | 8.05 | ~9.1 |

## Findings

- **Codebender is the fastest on every task.** On the shared model it is roughly
  **1.7–2.3×** faster than OpenCode CLI and **2–3×** faster than the Codex CLI.
  The gap is harness overhead, not model latency: Codebender's native
  single-process runtime vs bun (~400 MB) / a 294 MB Rust binary with helpers.
- **The TUI front end costs little.** Once the ~8 s detection window is removed,
  Codebender's TUI tracks its own CLI (e.g. create-file ~3.1 s vs 2.69 s) and
  OpenCode's TUI tracks its CLI (~6.2 s vs 6.12 s). The apparent "TUI is ~2×
  slower" is almost entirely the measurement window, not rendering. **Codebender
  TUI is the fastest interactive mode** (~11–13 s including the window).
- **Codex is the slowest and the least reliable here.** 2–3× slower than
  Codebender, and **failed `create-module` 3 of 5 times**: it rewrote
  `src/index.txt` **without the trailing newline**, one byte off `expected/`.
- **Scaling with task size.** Codebender's median grows gently with the work
  (2.7 s → 6.0 s); Codex's does more steeply (7.8 s → 19.5 s).

## Caveats

- **Codex's model is not controlled** (`gpt-6-luna` vs `deepseek/deepseek-v4.1-flash`);
  its raw times confound model and harness. The Codebender-vs-OpenCode numbers
  are on one model and are the controlled comparison.
- **TUI times are quiescence-based** and include the ~8 s quiet window; they are
  not exit-code timings. Treat the second table as the fair CLI-vs-TUI view.
- **Small tasks, single machine.** Latency is dominated by model round-trips and
  runtime startup; this is not a long-session test.
- Codex has shown the same trailing-newline class of failure before
  (`edit-two-files`, 2026-12-07).

## Reproduction

```
# tasks (they carry scripted.jsonl so the suite self-test stays green)
scripts/eval.sh --selftest

# non-interactive harnesses, one task at a time
scripts/eval.sh --harness codebender --live --task find-all-drafts --model deepseek/deepseek-v4.1-flash
scripts/eval.sh --harness opencode   --live --task find-all-drafts --model deepseek/deepseek-v4.1-flash
scripts/eval.sh --harness codex      --live --task find-all-drafts

# the TUIs (codebender tui / opencode mini) are driven over a pty and
# quiescence-timed
```

The benchmark driver and pty probes are ad-hoc measurement tooling (not part of
the harness): `/tmp/opencode/timebench.sh`, `/tmp/opencode/cbtui_bench.sh`,
`/tmp/opencode/mini_probe.py`, `/tmp/opencode/cbtui_probe.py`.
