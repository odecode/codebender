# 2026-12-10 — Mocked-model tool-call benchmark

**Status:** Measurement record. Same machine, same mocked workload, same checker,
three runs per harness.

**Why:** the wall-clock comparison ([2026-12-09](2026-12-09-agent-time-comparison.md))
is confounded by model latency and by each harness using a different model. This
benchmark **removes the model**: a local mock serves the tool-call script with
~zero latency, so the wall time measures the harness's own tool-call / loop
overhead. It also adds two harnesses not measured here before — **Claude Code**
and **Codex**.

## Workload

A deterministic **read → edit → grep** cycle on `data.txt` in the working
directory, repeated for **N = 500 tool calls**, then a final "done". The mock
returns the k-th tool call of the cycle for the k-th model request; the harness
executes it and asks again. Each step is a real tool execution on a tiny file, so
the run is dominated by the harness's per-tool-call cost (dispatch, loop,
transcript handling) — not by I/O or the model.

`data.txt` starts `STATE=A`; the edit step toggles `STATE=A` ↔ `STATE=B`, so
after 500 steps (167 edits) the tree ends at `STATE=B` for every harness — a
cheap correctness check that the whole script ran.

## The mock

`mock_bench.py` — a local HTTP server that speaks **three protocols**, so one
mock drives every harness:

| protocol | endpoint | harness |
|---|---|---|
| Anthropic Messages | `POST /v1/messages` | Claude Code |
| OpenAI Responses | `POST /v1/responses` | Codex |
| OpenAI chat completions | `POST /v1/chat/completions` | Codebender, OpenCode |

Per harness it emits the cycle using that harness's natural tools:

| step | Codebender | OpenCode | Claude Code | Codex |
|---|---|---|---|---|
| read | `read{path}` | `read{path}` | `Read{file_path}` | `exec_command{cmd: cat}` |
| edit | `edit{path,old,new}` | `patch{patchText}` | `Edit{file_path,old,new}` | `exec_command{cmd: sed -i}` |
| grep | `grep{pattern,root}` | `grep{pattern,path}` | `Grep{pattern,path}` | `exec_command{cmd: grep}` |

## Redirecting each harness at the mock

- **Codebender** — `CODEBENDER_CONNECT_HOST` / `CODEBENDER_RELAY_PORT` /
  `CODEBENDER_PATH` / `CODEBENDER_API_KEY`; `run --prompt`.
- **Claude Code** — `--bare` (auth is strictly `ANTHROPIC_API_KEY`; OAuth and
  keychain are never read) + `ANTHROPIC_BASE_URL` + a dummy key +
  `--dangerously-skip-permissions`. **No binary patching** (it is a 402 MB native
  binary).
- **Codex** — a custom provider: `-c model_providers.mock.base_url=…/v1`
  `-c model_providers.mock.wire_api=responses` `-c model_provider=mock`; `exec`.
- **OpenCode** — a project `opencode.json` with an `@ai-sdk/openai-compatible`
  provider whose `options.baseURL` is the mock; `run --model mock/gpt-mock`.

## Results — 500 tool calls, median of 3 runs

| harness | wall (s) | min–max | **per tool call** | peak RSS | completed |
|---|---:|---:|---:|---:|:--:|
| **Codebender** | **3.31** | 3.24–3.39 | **6.6 ms** | 349 MB | ✅ |
| Claude Code | 14.04 | 13.90–15.72 | 28.1 ms | 338 MB | ✅ |
| OpenCode | 33.83 | 33.27–36.69 | 67.7 ms | 478 MB | ✅ |
| Codex | 104.58 | 102.70–107.03 | 209.2 ms | 177 MB | ✅ |

All four made 501 model requests and finished at `STATE=B`. Variance is small
(≤ ~10%).

## Findings

- **Codebender's per-tool-call overhead is ~4.2× lower than Claude Code, ~10×
  lower than OpenCode, and ~32× lower than Codex.** With model latency removed,
  the gap is purely the harness runtime: native single-process Briev vs Claude
  Code's 402 MB native binary, OpenCode's bun runtime (~480 MB), and Codex's
  294 MB binary with helper processes.
- **Codex's shell round-trip is the cost.** Every "tool call" is a
  `bash -lc` exec through Codex's unified-exec path, ~210 ms each — far above the
  file-tool harnesses.
- **Side-signal — the live leak shows up here.** Codebender's peak RSS reaches
  **349 MB** over 500 calls (it was ~20 MB at 100 calls), the same per-event
  transient leak tracked in #89/#96. Under a mocked model it is unambiguous: the
  growth is the harness, not the model or the wire.

## Why — what each harness does per tool call

The per-call gap is **not the language**; it is what each harness *does* per tool
call. `strace -f -c` over the same mocked read→edit→grep workflow (N=20), reading
the **call counts** (strace inflates syscall *time*, so compare counts and kind,
not the seconds column):

| harness | syscalls/call | execve | fork/clone* | futex | readlink | openat | read |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Codebender** | **46** | 1 | 0 | 0 | 0 | 3 | 54 |
| Claude Code | 1,145 | 2 | 30 | 8,377 | 1,056 | 1,520 | 503 |
| OpenCode | 3,682 | 8 | 95 | 46,903 | 88 | 1,171 | 1,024 |
| Codex | 8,975 | 416 | 410 | 28,153 | 16,682 | 5,749 | 22,257 |

`fork/clone*` = fork + vfork + clone + clone3. Counts are totals over the run.

- **Codebender** — tools are **in-process**; one process, **0 threads, 0
  subprocesses**. 46 syscalls/call is the HTTP round-trip plus the file work
  itself; `execve`=1 is the process, `fork/clone`=0.
- **Claude Code** — file tools in-process (`execve`=2), but **thread-bound**
  (8,377 `futex`) and **fs-discovery-bound**: 1,520 `openat` + 1,056 `readlink`
  of config / skills / plugin / project lookups every call.
- **OpenCode** — the **bun async runtime**: 46,903 `futex` + 57,926 `poll` just
  to keep the event loop and thread pool alive; the tool work is the minority.
- **Codex** — every tool call is a **`bash -lc` through a sandbox**: ~20 `execve`
  and ~20 spawns per call, plus 16,682 `readlink` of path canonicalization and
  22,257 `read` to load each shell/binary.

The costs **compound**: each harness pays a different subset of per-call
machinery — subprocess spawn, path resolution, thread pools, async loops,
filesystem re-discovery — and the subsets stack. Codebender pays the tool work
and almost nothing else: 46 syscalls where the others do 1,145–8,975.

## Caveats

- **The edit step differs by harness** (dedicated edit tool vs `patch` vs `sed`),
  so "per tool call" is not byte-identical work. Each does read + edit + grep.
- **Model is mocked by construction** — this measures harness overhead, not model
  latency or answer quality.
- **Not an accuracy benchmark**: the mock always returns the next correct step,
  so every harness passes; only time is compared.
- Claude Code warns it doesn't recognize the mock model id (assumes a 1M
  context); harmless for this workload.

## Reproduction

The mock and runner are ad-hoc measurement tooling (not part of the harness):
`/tmp/opencode/mock_bench.py` (the mock) and `/tmp/opencode/mockbench.sh` (the
runner). The redirection commands per harness are listed above.
