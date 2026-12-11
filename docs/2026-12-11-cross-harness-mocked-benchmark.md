# 2026-12-11 — Cross-harness mocked tool-call benchmark (time + RSS)

**Status:** Measurement record. Same machine, same mocked workload, same
checker, three runs per harness. New Codebender build only; the other harnesses
are the same binaries as [2026-12-10](2026-12-10-mocked-toolcall-benchmark.md).

**Why:** the memory campaign (PRs #106–#111) and the `#232` compiler pin landed
since the last cross-harness run. This re-measures the harness comparison —
execution time **and** peak RSS — on the same mocked tool-call workload.

## Build under test

- **Codebender** `main` `691adfb` (this doc's commit), built with the **pinned
  compiler** `dc1279c9e` (`odecode/brief-lang`, branch
  `integration/codebender-briev-232`); `scripts/pin-check.sh` passes. Build
  **4m24s** (vs 32m50s on upstream `main` `fa78e51c1`).
- Harnesses: Claude Code **2.1.332**, OpenCode **2.2.5**, Codex
  **0.169.0-alpha.11.1** (unchanged from the 2026-12-10 record).

## Workload

A deterministic **read → edit → grep** cycle on `data.txt`, repeated for **500
tool calls**, then a final answer. The edit toggles `STATE=A` ↔ `STATE=B`, so a
correct run ends at `STATE=B` (167 edits). A local mock serves the script with
~zero latency over each harness's protocol, so wall time measures the harness's
own tool-call / loop overhead. Each harness's natural tools are used:

| step | Codebender | OpenCode | Claude Code | Codex |
|---|---|---|---|---|
| read | `read{path}` | `read{path}` | `Read{file_path}` | `exec_command{cmd: cat}` |
| edit | `edit{path,old_string,new_string}` | `patch{patchText}` | `Edit{file_path,old_string,new_string}` | `exec_command{cmd: sed -i}` |
| grep | `grep{pattern,root}` | `grep{pattern,path}` | `Grep{pattern,path}` | `exec_command{cmd: grep}` |

Redirects: **Codebender** via `CODEBENDER_CONNECT_HOST/RELAY_PORT/PATH/API_KEY`
and `run --prompt`; **Claude Code** via `--bare` + `ANTHROPIC_BASE_URL` + a dummy
key + `--dangerously-skip-permissions`; **OpenCode** via a project
`opencode.json` (`@ai-sdk/openai-compatible` provider) + `--standalone run
--auto`; **Codex** via `-c model_providers.mock.base_url=…/v1`
`-c model_providers.mock.wire_api=responses` + `exec`.

## Results — 500 tool calls, median of 3

| harness | wall s (median [min–max]) | **per-call ms** | **peak RSS** | completed |
|---|---:|---:|---:|:--:|
| **Codebender** | **1.15** [1.12–1.18] | **2.3** | **7.1 MB** | ✅ |
| Claude Code | 15.23 [15.15–17.95] | 30.5 | 334 MB | ✅ |
| OpenCode | 54.89 [47.37–55.01] | 109.8 | 453 MB | ✅ |
| Codex | 71.42 [67.49–75.71] | 142.8 | 209 MB | ✅ |

All four made **501 model requests** and finished at `STATE=B`.

### vs the 2026-12-10 record

| harness | wall (then → now) | peak RSS (then → now) |
|---|---|---:|
| **Codebender** | 3.31 → **1.15 s** | 349 → **7.1 MB** |
| Claude Code | 14.04 → 15.23 s | 338 → 334 MB |
| OpenCode | 33.83 → 54.89 s | 478 → 453 MB |
| Codex | 104.58 → 71.42 s | 177 → 209 MB |

## Findings

- **Codebender's per-call overhead is ~13× lower than Claude Code, ~48× lower
  than OpenCode, and ~62× lower than Codex.** The gap is the harness runtime:
  native single-process Briev vs a 402 MB native binary, OpenCode's bun runtime,
  and Codex's `bash`-per-step exec path.
- **Codebender's peak RSS is now 7.1 MB** — **30–64× lower** than the others.
  The campaign removed essentially all of the per-call growth: on this workload
  it fell **349 MB → 7.1 MB** (the same binary built from upstream `main`
  `fa78e51c1` measured ~283 MB; the pinned `dc1279c9e` build measures ~7 MB).
- The other harnesses are unchanged within noise (Claude, OpenCode); Codex ran
  faster than the prior record and OpenCode slower, both environmental (see
  caveats).

## Caveats

- **OpenCode ran with `--standalone`** (a private server per run). The shared
  desktop service cached the mock provider and intermittently answered "Model
  unavailable", making the default mode non-deterministic. Standalone is
  reproducible and its RSS includes the server, so its wall (~55 s) is higher
  than the 2026-12-10 shared-service figure (33.8 s).
- **Codex's time varies run to run** (67–76 s) — every "tool call" is a
  `bash -lc` exec through its sandbox.
- Model is mocked by construction: this measures harness overhead, not model
  latency or answer quality.

## Reproduction

Tooling lives in [`scripts/bench/`](../scripts/bench/README.md) (external
measurement tooling; not part of the harness — see that README).

```
scripts/build.sh
scripts/bench/xbench.sh codebender 3 500
scripts/bench/xbench.sh opencode   3 500
scripts/bench/xbench.sh claude     3 500
scripts/bench/xbench.sh codex      3 500
```
