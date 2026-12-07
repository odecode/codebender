# 2026-12-07 — cross-harness benchmark (codebender vs opencode-cli vs codex)

**Status:** Measurement record. Same machine, same task suite, same checker, one
run per harness. Produced by `scripts/eval.sh --harness <h> --live`.

## Task suite

Three deterministic tasks from `eval/tasks/` (see `eval/README.md`):

| task | what it checks |
|---|---|
| `create-file` | create `greeting.txt` with exactly `hello\nworld\n` |
| `edit-two-files` | append `reviewed: yes` to `notes.txt`; change `mode = dev` to `mode = prod` in `config.txt` |
| `find-and-edit` | find the `settings.txt` whose port is 8080 under `src/` and change it to 8081 |

A task **passes** only when the working tree matches `eval/tasks/<task>/expected/`
byte for byte and every other pristine file is unchanged. Extra scratch files
(session logs, `.git`, provider metadata) are ignored.

## Method

- Each run starts from a fresh copy of `eval/tasks/<task>/pristine/`.
- **codebender** — `codebender-live run --prompt <p> --json --model anthropic/claude-sonnet-4.5`
  (the shared TLS relay and the OpenRouter key come from `codebender-live`).
- **opencode-cli** 2.2.5 — `--standalone run --auto --model openrouter/anthropic/claude-sonnet-4.5 <p>`.
- **codex** 0.169.0-alpha.11.1 — `exec -s workspace-write --skip-git-repo-check -C <dir> <p>` (model `gpt-6-luna`).
- **wall** and **peak RSS** — GNU `time -v`: `Elapsed (wall clock)` and
  `Maximum resident set size` (ru_maxrss, which includes waited-for children).
- **turns** — model round-trips. codebender reads the D3 wire sidecar
  (`<session>.wire.jsonl`, one record per model call). opencode/codex do not
  expose a per-run turn count in their default output → `n/a`.
- **tokens** — codebender sums the `turn_end` protocol events; codex's
  `tokens used` footer (a single total, not in/out); opencode's default output
  reports no usage → `n/a`.

## Results (one run each, 2026-12-07)

| task | codebender (wall s / peak RSS MB) | opencode-cli (wall / RSS) | codex (wall / RSS) |
|---|---|---|---|
| create-file | **PASS** 4.11 / 13.2 | PASS 8.30 / 332.1 | PASS 8.17 / 175.1 |
| edit-two-files | **PASS** 5.55 / 13.2 | PASS 10.07 / 331.5 | PASS 10.38 / 176.3 |
| find-and-edit | **PASS** 8.65 / 13.2 | PASS 14.16 / 331.8 | PASS 17.52 / 177.4 |

codebender tokens (in/out): create-file 3390/142, edit-two-files 5738/355,
find-and-edit 9856/506. Full per-harness tables:
[`2026-12-07-codebender-live.md`](2026-12-07-codebender-live.md),
[`2026-12-07-opencode-cli.md`](2026-12-07-opencode-cli.md),
[`2026-12-07-codex.md`](2026-12-07-codex.md).

## Findings

- **All three harnesses solved all three tasks** on this run.
- **Footprint:** codebender's whole process tree peaks at **~13 MB**, against
  **~176 MB** for codex and **~332 MB** for opencode-cli — the gap is runtime
  cost (native Briev vs a 294 MB Rust binary vs a bun runtime), consistent with
  the [2026-12-07 memory comparison](../../docs/2026-12-07-agent-memory-comparison.md).
- **Speed:** on these small tasks codebender is the fastest end to end, but the
  models differ for codex, so wall time is **not** a controlled comparison.

## Caveats

- **Models are not controlled:** codebender and opencode-cli ran
  `anthropic/claude-sonnet-4.5`; codex ran its own `gpt-6-luna`. Only the tasks
  and the checker are identical.
- **Single run each.** The external harnesses are non-deterministic. On an
  earlier codex run `edit-two-files` **FAILed**: codex appended a leading blank
  line before `reviewed: yes`, so `notes.txt` differed from `expected/` by one
  byte. A later run passed. This is exactly the kind of outcome the strict,
  byte-exact checker is meant to surface.
- codex's `tokens used` footer is a single session total (not in/out) and varied
  across runs; treat the token column as indicative.
- RSS is a peak over the whole process tree (ru_maxrss); opencode/codex spawn
  helper processes, so their peaks are dominated by runtime startup.

## Reproduction

```
scripts/eval.sh --live --out eval/results/<date>-codebender-live.md
scripts/eval.sh --harness opencode --live --out eval/results/<date>-opencode-cli.md
scripts/eval.sh --harness codex   --live --out eval/results/<date>-codex.md
```
