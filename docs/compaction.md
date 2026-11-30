# Compaction (D8) — borrowed from OpenCode

**Decision:** use OpenCode's thresholds verbatim at first. Do not invent our own.

Source: `harness-src/opencode/packages/core/src/session/compaction.ts`
(constants near line 128–165; default settings at line 263) and
`packages/schema/src/config/compaction.ts`.

## The numbers

| Constant | Value | Meaning |
|---|---|---|
| `RESERVE_SHARE` | `0.15` | Share of the window kept free before auto-compaction. |
| `RESERVE_MIN` | `16_000` | The reserve is at least this many tokens. |
| Trigger | `window − max(0.15·window, 16k)` | Compact when the prompt exceeds this. On a 128k window that is ~109k; on 200k, ~170k. |
| `keep` (default) | `15_000` tokens | The verbatim recent tail, kept beside the summary. |
| `UNKNOWN_WINDOW` | `200_000` | Assumed window when the model's is unknown. |
| `SHRINK_STEPS` | `[0.85, 0.7, 0.5, 0.35]` | On a "too long" rejection, re-aim at this share of the rejected size, in order. |
| `SUMMARY_OUTPUT_FLOOR` | `32_000` | A summary gets at least this much output room. |
| `TRANSCRIPT_CLIP` | `2_000` chars | Kept from each end of a clipped tool input/output or user message. |
| `TRANSCRIPT_LEVELS` | whole → clip tool outputs → drop outputs + clip inputs → user-only → omit | How a summary transcript is shortened, in order. |
| `PRECOMPUTE_RATIO` / `_MIN_TOKENS` | `0.85` / `64_000` | Background summary start point (off by default). |
| `PRECOMPUTE_MAX_FAILURES` | `2` | Failed background summaries before backing off. |

## Behavior

1. **Trigger** when the prompt crosses the threshold above.
2. **Summarize** everything before a `keepID`, and keep the newest `keep` (15k)
   tokens verbatim beside the summary.
3. **Merge incrementally** — pass the previous summary back rather than
   re-summarizing from scratch (preserves early decisions).
4. **Reactively** — the same routine fires on a mid-turn "too long" error,
   shrinking toward the `SHRINK_STEPS` targets.

## What we adopt now vs later

- **Now:** the threshold trigger, the 15k verbatim tail, incremental merge, and
  reactive overflow shrink.
- **Later:** background/precomputed summaries, and provider-native compaction
  endpoints (e.g. `/responses/compact`). Off by default in OpenCode; keep them
  off in ours too.

## Note

The window size is per-model and lives in the per-model metadata table. Until we
know it for a model, use `UNKNOWN_WINDOW` (200k) rather than guessing low.
