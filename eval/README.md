# eval — the codebender task suite

Phase 6 acceptance (`ROADMAP.md`): *"a benchmark table we trust, and a task
suite that catches regressions."* Decision **D3** deferred the suite until a loop
existed; Phases 3–5 landed it. This directory is the suite; `scripts/eval.sh`
is the runner.

## Layout

```
eval/
  tasks/<name>/
    prompt.txt          the task prompt given to the harness
    pristine/           the starting tree (copied fresh per run)
    expected/           the tree a correct run must produce
    scripted.jsonl      canned SSE model responses (offline, correct)
    scripted.wrong.jsonl canned SSE responses for the seeded regression
  results/              committed runs (live benchmark + cross-harness)
```

The suite is **data**: pristine/expected trees, a prompt, and scripted SSE
bodies. All executable logic lives under `scripts/` (AGENTS.md hard rule 1:
bash only under `scripts/`).

## Pass/fail

A task passes when the run's working tree matches `expected/` **byte for byte**
for every file in `expected/`, and every file in `pristine/` that `expected/`
does not change is byte-identical. Extra files the harness creates (session
logs, `.git`, provider metadata) are ignored, so the check is fair across
harnesses that drop different scratch files.

## The tasks

| task | exercises | what it checks |
|---|---|---|
| `edit-two-files` | read + edit (the memory-comparison task) | append `reviewed: yes` to `notes.txt`; change `mode = dev` to `mode = prod` in `config.txt` |
| `create-file` | write | create `greeting.txt` with exactly `hello\nworld\n` |
| `find-and-edit` | grep/glob retrieval + edit | find the `settings.txt` whose port is 8080 and change it to 8081; change nothing else |

## Running

```
scripts/eval.sh                 # offline, deterministic (build/codebender + scripted.jsonl)
scripts/eval.sh --live          # live: build/codebender via codebender-live
scripts/eval.sh --selftest      # the seeded-regression check (offline)
scripts/eval.sh --harness opencode --live   # cross-harness comparison
scripts/eval.sh --harness codex   --live
scripts/eval.sh --live --out eval/results/<date>-codebender-live.md
```

`--scripted` (the default) needs no network: `build/codebender` replays the
canned SSE in `scripted.jsonl`, so success/turns/tokens are deterministic.
`--live` runs the real model through the relay (`codebender-live`).

## Metrics

- **success** — the diff-based check above.
- **turns** — model round-trips. For codebender this is the number of records
  in the D3 wire sidecar (`<session>.wire.jsonl`), one per model call.
- **tokens** — summed `in`/`out` from the `turn_end` protocol events (codebender);
  best-effort for other harnesses.
- **wall** — `Elapsed (wall clock)` from GNU `time -v`.
- **peak RSS** — `Maximum resident set size` from GNU `time -v` (ru_maxrss,
  which includes waited-for children), in MB.

## Seeded regression

`--selftest` runs every task twice offline — once with `scripted.jsonl` (must
PASS) and once with `scripted.wrong.jsonl`, whose canned edit produces a wrong
outcome (must FAIL). If a task passes on the wrong script, the checker is not
discriminating and the self-test fails. This is what makes the suite catch
regressions rather than always passing.

## The scripted SSE shape

Each `scripted.jsonl` line is a JSON string: one raw SSE response body, fed
through the same incremental assembler the live socket drives. A tool-call body
is four `data:` events plus `[DONE]`:

```
data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"read","arguments":""}}]}}]}

data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"path\":\"notes.txt\"}"}}]}}]}

data: {"choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}

data: {"choices":[],"usage":{"prompt_tokens":12,"completion_tokens":6}}

data: [DONE]
```

The bodies are consumed one per model call, in order. `tests/tier1/cli_run.bv`
builds the same framing in Briev and is the reference for the format.
