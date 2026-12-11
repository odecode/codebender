# scripts/bench — external benchmark tooling

Measurement tooling for the harness, **not part of it**. These scripts drive
`build/codebender` over the wire (a loopback SSE model) to measure peak RSS and
wall time; nothing here links into the harness binary.

`AGENTS.md` hard rule 1 keeps the harness in Briev and confines bash to
`scripts/`. This directory is a deliberate, recorded carve-out: the mock model
and the probe are Python because they are HTTP servers used only for
measurement, and no harness code depends on them. Results are recorded in
[`docs/2026-12-11-post-campaign-rss.md`](../../docs/2026-12-11-post-campaign-rss.md).

| file | role |
|---|---|
| `live_probe.py` | loopback SSE server; N content deltas per reply; reports maxRSS per turn count |
| `mock_bench.py` | mock model serving the OpenAI chat-completions SSE tool-call cycle |
| `mockbench.sh` | runner: N mocked tool calls; reports wall + peak RSS + final state |

## Usage

```
scripts/build.sh
python3 scripts/bench/live_probe.py build/codebender --counts 3,8 --deltas 500 --delta-bytes 22000
scripts/bench/mockbench.sh build/codebender 3 500
```

`live_probe.py` runs the harness against a loopback server that streams
`--deltas` content events of `--delta-bytes` total per reply, for each turn
count in `--counts`, and prints `maxRSS` from GNU `time -v`.

`mockbench.sh` runs the mocked read → edit → grep cycle for `--calls` tool calls
per run and prints wall time, peak RSS, and the final `data.txt` state (which
must be `STATE=B`).
