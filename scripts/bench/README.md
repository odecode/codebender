# scripts/bench — external benchmark tooling

Measurement tooling for the harness, **not part of it**. These scripts drive
`build/codebender` over the wire (a loopback SSE model) to measure peak RSS and
wall time; nothing here links into the harness binary.

`AGENTS.md` hard rule 1 keeps the harness in Briev and confines bash to
`scripts/`. This directory is a deliberate, recorded carve-out: the mock model
and the probe are Python because they are HTTP servers used only for
measurement, and no harness code depends on them. Results are recorded under
[`docs/`](../../docs/):

- [2026-12-11 cross-harness mocked tool-call benchmark](../../docs/2026-12-11-cross-harness-mocked-benchmark.md)
- [2026-12-11 post-campaign RSS re-measurement](../../docs/2026-12-11-post-campaign-rss.md)

| file | role |
|---|---|
| `live_probe.py` | loopback SSE server; N content deltas per reply; reports maxRSS per turn count |
| `mock_bench.py` | 3-protocol mock model (chat completions / Anthropic Messages / OpenAI Responses) for the mocked tool-call cycle |
| `xbench.sh` | cross-harness runner: N mocked tool calls against codebender / opencode / claude / codex; reports wall + peak RSS + call count + final state |
| `mockbench.sh` | codebender-only runner (thin wrapper over `mock_bench.py --harness codebender`) |

## Usage

```
scripts/build.sh
python3 scripts/bench/live_probe.py build/codebender --counts 3,8 --deltas 500 --delta-bytes 22000
scripts/bench/xbench.sh codebender 3 500
scripts/bench/xbench.sh opencode   3 500
scripts/bench/xbench.sh claude     3 500
scripts/bench/xbench.sh codex      3 500
```

`live_probe.py` runs the harness against a loopback server that streams
`--deltas` content events of `--delta-bytes` total per reply, for each turn
count in `--counts`, and prints `maxRSS` from GNU `time -v`.

`mock_bench.py` serves the read → edit → grep cycle in each harness's own
protocol and tool dialect (see the benchmark doc for the mapping). `xbench.sh`
starts one instance per run, waits for the port, runs the harness under
`/usr/bin/time -v`, and prints wall time, peak RSS, model-call count, exit code
and the final `data.txt` state (which must be `STATE=B`).

Harness binaries can be overridden with `OPENCODE_BIN`, `CLAUDE_BIN`,
`CODEX_BIN`; the working scratch dir follows `TMPDIR` (default `/tmp/opencode`).
OpenCode runs with `--standalone` (a private server) because the shared desktop
service caches the mock provider.
