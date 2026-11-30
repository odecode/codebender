# Edit contract (D4)

The edit tool is the highest-leverage accuracy surface in the harness. This
document separates the two decisions that are usually conflated.

## Two decisions

1. **The contract (dialect)** — what the model is asked to *produce*.
2. **The matcher** — how we *apply* what it produced.

Getting these confused is why teams rewrite their edit tool twice.

## Dialects

| Dialect | Shape | Best for | Cost |
|---|---|---|---|
| `str_replace` | `{path, old_string, new_string, replace_all?}` | Most models; the field's convergence point (Claude, DeepSeek, Mistral Vibe) | Model must reproduce exact context |
| `apply_patch` | diff-like grammar (Codex) | GPT-family, which is trained on it | More tokens; wants a grammar-constrained variant |
| `write` | whole-file rewrite | New files; last-resort fallback | Token-heavy |
| line-number edits | `{start_line, end_line, new_text}` | — | **Never.** Models drift on line numbers. |

## Matcher cascade

For a `str_replace`, the matcher is an ordered pipeline of increasing tolerance.
Each stage is additive; a later stage is only reached if earlier ones fail.

| Stage | What it does | Default on? |
|---|---|---|
| 1. Exact | Find the unique occurrence; error if absent or non-unique | Always |
| 2. Canonicalize | Normalize line endings, trailing whitespace, Unicode; retry | Always |
| 3. Indentation-relative | Match ignoring a common leading-indent delta (Aider's RelativeIndenter) | Frontier: no |
| 4. Fuzzy | Block/Levenshtein similarity above a threshold (OpenCode ~0.65) | Frontier: no |
| 5. LLM edit-fixer | Ask a model to repair the failed old/new pair (Gemini CLI) | No |

**Byte-fidelity overlay.** Whatever stage matches, the edit is applied to the
*original bytes*; only the matched span changes. Untouched bytes are preserved
exactly.

## Fail-fast vs. cascade, by model tier

This is the caveat that matters most:

- **Frontier / cloud models: exact + fail-fast.** Do not fuzzy-guess. A silently
  wrong edit is worse than a clean failure, because a capable model retries well
  when told `old_string not found — nearest regions: …`. The error message should
  carry the nearest candidate regions so the retry is informed.
- **Weaker / local models: enable the cascade.** They cannot reproduce context
  faithfully, so tolerance buys more than it costs.

## Per-model selection

The per-model metadata table (see `docs/borrowed-concepts.md`, model layer)
carries two fields for the edit tool:

- `dialect`: `str_replace` (default) | `apply_patch` | `write`
- `edit_cascade`: `exact` (default for cloud) | `exact+canon` | `full`

A new model is one row, not a code change.

## What we build first

For cloud models (DeepSeek via OpenRouter) — the near-term target:

1. `str_replace` dialect, **exact match + canonicalization**, **fail-fast** with
   nearest-region hints in the error.
2. The matcher as an **ordered pipeline**, with stages 3–5 present as stubs, so
   adding them later is incremental.

Local models are out of scope for several months; the fuzzy stages wait.

## Anti-patterns

- Line-number-based edits.
- Silent fuzzy application for a capable model.
- Reconstructing the whole file to apply a small change (wastes tokens, loses
  bytes).
- A single hard-coded matcher with no per-model switch.
