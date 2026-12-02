# 2026-12-02 — Compaction (#31): thresholds, data seam, and verification

Ticket #31: `src/agent/compaction.bv` — the D8 compaction policy
([docs/compaction.md](compaction.md)): the threshold trigger, the verbatim recent
tail, incremental summary merge, and the reactive `SHRINK_STEPS` re-aim. Pure
policy: no I/O, no timestamps, no host paths.

## Constants (verbatim from docs/compaction.md; not tuned here)

| Name | Value | Use |
| --- | --- | --- |
| `RESERVE_SHARE_PCT` | `15` | `reserve = max(window·15/100, RESERVE_MIN)` |
| `RESERVE_MIN` | `16000` | reserve floor |
| `COMPACT_KEEP_DEFAULT` | `15000` | default verbatim-tail budget |
| `UNKNOWN_WINDOW` | `200000` | fallback window (`window_for`) |
| `SHRINK_STEP_COUNT` / `shrink_steps()` | `4` / `[85,70,50,35]` | reactive re-aim percents |
| `SUMMARY_OUTPUT_FLOOR` | `32000` | summarizer output budget (`summary_output_floor`) |
| `TRANSCRIPT_CLIP` | `2000` | bytes kept from each clip end |
| `LEVEL_WHOLE..LEVEL_OMIT` | `0..4` | `TRANSCRIPT_LEVELS` cascade |

Threshold: `threshold_tokens(w) = w − reserve(w)`; the trigger is strict
(`prompt > threshold`). At the reserve floor (`w == 16000`) the trigger is `0`,
so any non-empty prompt fires — a direct consequence of the constant, pinned in
the golden.

## The injected summarizer: data, not a callback

Briev's **function-typed parameters are broken** upstream
(<https://github.com/Randozart/briev-lang/issues/202>): `defn f(g: (T) -> U, …)`
type-checks but the backend treats the passed defn as `0` (no-op or segfault);
`check` passes while codegen fails. So the model call is *not* injected as a
callback. The seam is pure data:

```
plan_compaction(...)  -> CompactionPlan  { needed, prefix, summarize, tail, prompt, keep_tokens }
                        the caller runs one summarizer call with `prompt`
summary: String         the caller's model call returns this
apply_compaction(plan, summary) -> List<Message>
compact(ms, window, keep, prev_summary, summary) -> List<Message>   # plan + apply
```

The unit test supplies a scripted summary string, so it is fully offline. The
model call lives in the caller (the turn loop, #32).

## Token measurement

No tokenizer exists, so the trigger uses a deterministic estimator over the
serialized transcript: `estimate_tokens(s) = ceil(s::Length / 4)`
(`COMPACT_BYTES_PER_TOKEN = 4`). It is a pure function of the bytes, so the
golden is reproducible. A caller that holds the model's reported `usage_in` can
use the explicit-count predicate `should_compact(prompt_tokens, window)`
instead.

## Behavior

- **Trigger.** `plan_compaction` compacts when `transcript_tokens(ms)` exceeds
  the window's trigger; otherwise it returns a no-op plan whose tail is the whole
  transcript, and `apply_compaction` returns it unchanged.
- **Tail.** `comp_keep_start` is the largest suffix within `keep` estimated
  tokens (greedy from the end; at least the newest message is always kept).
  Leading system messages are split off as `prefix` and are never summarized
  (the system prompt must survive). `comp_align_start` pulls the boundary back
  over an issuing assistant message when the tail would otherwise begin with a
  tool result, so the kept tail never leads with an orphan tool result.
- **Merge.** `summary_prompt` embeds `prev_summary` and instructs the summarizer
  to merge it with the new transcript rather than restart (incremental, D8).
- **Apply.** `prefix ++ [summary message] ++ tail`; the summary is a user
  message marked `[compaction summary]`.
- **Reactive shrink.** `shrink_keep(rejected, step) = rejected · share[step]/100`
  walks `[85,70,50,35]%` in order; `shrink_plan` re-plans (forced — the window
  threshold is not consulted). `shrink_exhausted(step)` signals the end of the
  walk.

## Language / prover gotcha found while implementing

The `Int.max` / `Int.min` forms are **contract-only** intrinsics in the pin: they
work inside `[...]` but a `.max()` method call in an expression is rejected
("type 'Int' has no member 'max'"). The module uses a local `comp_imax`.

At a **call site**, the prover does not discharge a locally computed additive
bound: `message_tokens(a) + message_tokens(b) >= 0` could not be proven, so a
test could not pass the sum as `keep`. This is the shape of upstream
<https://github.com/Randozart/briev-lang/issues/200> (additive bounds). Not a
blocker: the module exposes `range_tokens(ms, from)`, whose accumulator
postcondition carries the bound, and the test sizes keep budgets with it. No
compiler behavior is shimmed.

## Verification

```
$ scripts/pin-check.sh                          # toolchain 957f3cd06, brievc 1.0.0
$ scripts/build.sh                              # built: build/codebender
$ scripts/test.sh tests/tier1/compaction.bv     # PASS compaction, 1/1 passed
$ scripts/test.sh                               # 31/31 tests passed; 18/18 files passed
```

`tests/tier1/compaction.bv` (+ `.golden`) pins: the reserve/threshold values for
200k/128k/100k and the reserve floor; the strict trigger boundary
(170001-true / 170000-false); a below-threshold transcript returned byte-for-byte
unchanged; an above-threshold compaction that keeps the newest two messages
verbatim and carries the prior summary into the summarizer prompt; the exact
compacted JSONL (`prefix ++ [summary] ++ tail`); the tool-result tail alignment;
the `SHRINK_STEPS` shares and targets in order plus the re-aim plans; and the
`TRANSCRIPT_LEVELS` cascade (clip / drop / user-only / omit). Deterministic:
fixed messages and windows, no timings.
