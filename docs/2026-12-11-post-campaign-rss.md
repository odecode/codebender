# 2026-12-11 — Post-campaign RSS re-measurement

**Status:** Measurement record. New build only — no baselines were rebuilt.

**Build under test:** `codebender` at `main` `34c69cc` (the memory-campaign
merge, PR #105), compiled with upstream Briev `main` `fa78e51c1` (`brievc
1.0.0`).

**Why:** after the [memory campaign](2026-12-11-memory-campaign.md), re-measure
the two benchmark workloads we track — the mocked 500-tool-call loop and the
live 500-delta stream — to see the RSS the campaign left behind.

## Build

- `scripts/build.sh` with `BRIEVC=…/briev-synced-main/target/release/brievc`
  (upstream `main`, `fa78e51c1`) and the matching stdlib.
- Exit 0; **wall 32m50s**. The earlier pin (`6e9da549d`) built the harness in
  ~15 min; the newer compiler's added analysis (W3' call-retention proof)
  roughly doubles the harness compile time.

## 1. Mocked tool-call benchmark — 500 calls

Deterministic **read → edit → grep** cycle on `data.txt` (the edit toggles
`STATE=A` ↔ `STATE=B`), 500 tool calls then a final answer, served by a local
mock model over OpenAI chat-completions SSE (~zero latency). Same workload as
[2026-12-10](2026-12-10-mocked-toolcall-benchmark.md).

| run | wall (s) | peak RSS (KB) | final state |
|---|---:|---:|:--:|
| 1 | 2.38 | 283,700 | STATE=B ✅ |
| 2 | 2.40 | 284,108 | STATE=B ✅ |
| 3 | 2.41 | 283,524 | STATE=B ✅ |

Median peak RSS **≈ 284 MB**, median wall **2.40 s**; all three runs correct.

## 2. Live stream probe — 500 deltas/reply

Loopback chunked SSE, 500 content deltas per reply, 22,000 bytes of content per
reply; three and eight sequential turns (`tui` subcommand).

| turns | maxRSS (KB) |
|---|---:|
| 3 | 17,072 |
| 8 | 36,300 |
| **slope** | **~3,846 KB/turn** |

## Comparison (prior numbers, not rebuilt)

| measure | prior | new | change |
|---|---:|---:|---:|
| mocked 500 calls, peak RSS | 349 MB | 284 MB | −19% |
| mocked 500 calls, wall | 3.31 s | 2.40 s | −27% |
| live leak, 500 deltas/reply | ~10,626 KB/turn | ~3,846 KB/turn | −64% |

The live figure is the per-event transient (#96): the content scanner removes
the full JSON tree for each ordinary content delta, which is the bulk of that
leak. The mocked-run residual (~284 MB over 500 calls) is the session-history /
turn-event accumulation the campaign flagged as the remaining place to measure.

## Reproduction

Tooling lives in [`scripts/bench/`](../scripts/bench/README.md) (external
measurement tooling; not part of the harness — see that README).

```
scripts/build.sh
python3 scripts/bench/live_probe.py build/codebender --counts 3,8 --deltas 500 --delta-bytes 22000
scripts/bench/mockbench.sh build/codebender 3 500
```
