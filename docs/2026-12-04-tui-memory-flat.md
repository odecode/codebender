# 2026-12-04 — TUI memory: bounding the per-turn transients (#66)

## What was measured

Scripted TUI probe (`~0.84 MB/turn` reported in the ticket):

```
timeout 250 python3 /tmp/opencode/mem_tui.py <out>/codebender 20 go
```

| build | idle | after 20 turns | per turn |
|---|---|---|---|
| `main` (pre-#66) | 2.3 MB | 18.9 MB | ~0.83 MB |
| this change | 2.3 MB | 4.3 MB | ~0.10 MB |

Repeated twice; idle and after-20 vary by <0.1 MB. Session state after the run
is intact (41 valid JSONL records: system + 20 user + 20 assistant). The
`tests/tier1/tui_long_run.bv` golden drives 40 scripted turns over a growing
transcript and pins the whole transcript byte-for-byte; it passes.

Valgrind "definitely lost" on a 3-turn scripted run went from 481 KB to
~265 KB (and the per-turn rate from ~160 KB to ~88 KB).

## Mechanism (allocation-side, not arena-side)

The leaks were transient String / `StringBuilder` storage on the model-call
escape barrier, which neither region reclamation nor the collection arena
reclaims:

1. `tui_wrap` built every display line with `cur = cur + s[i:i+1]` — one
   growing String plus a one-byte substring per input byte. Now one
   `s[start:end]` per display line (`tui.bv`), and `tui_window` materializes
   only the visible pane (`tui_wrap_slice`/`tui_window_from`) instead of the
   whole transcript.
2. `json_quote` (`protocol.bv`, `openai.bv`) and the request/wire builders
   (`request.bv`, `stream_live.bv`, `loop.bv`) ran through
   `std/json.json_encode_text`, which takes a `text[i:i+width]` substring per
   codepoint, and `std/string_builder.bv`, which has no destructor. The
   model-call path is an escape barrier, so none of it is region-reclaimed.
   `json_quote`/`req_quote` now write one sized `Alloc#` buffer directly;
   every builder used in the path frees its `Malloc#` buffer
   (`req_finish`/`prompt_finish`/`stream_finish`); `build_stream_request` and
   `append_wire` use a builder instead of growing `+` copies.
3. The system prompt and tool catalogue were rebuilt (and AGENTS.md re-read)
   every turn; `with_source` now reuses the config's assembled prompt.

The collection arena was evaluated and **dropped**: it only intercepts
`coll_alloc`, while the leaks above are String/runtime allocations the barrier
leaves untracked. Measured A/B on the pinned compiler: ~6350 KB after 20 turns
without the arena vs ~6210 KB with it — within noise, so the harness does not
use it (`tui_draw` no longer imports `std/coll_arena.bv`).

## What remains

The residual ~0.1 MB/turn is dominated by the **stdlib JSON parser**, which
still allocates a `StringBuilder` (never freed) plus a substring per string
token while parsing each model response; that is the compiler/stdlib
limitation recorded upstream as `Randozart/briev-lang#220`, not something the
harness can reclaim. The request body is also necessarily rebuilt each turn
for the D3 wire log. Further reduction needs the upstream parser fix (or a
stdlib builder destructor), not harness edits.

**Update (2026-12-05):** this paragraph is corrected by
[2026-12-05-tui-memory-residual.md](2026-12-05-tui-memory-residual.md). The
parser/reclamation residual is upstream
[Randozart/briev-lang#223](https://github.com/Randozart/briev-lang/issues/223)
(#220 is `coll_resize` collection backing), the residual is shared with the
non-tty `serve` path, and #65 lands the harness-side reductions (cached tool
catalogue, one-buffer request arrays, session config reuse) that take the TUI
from ~109–112 to ~87–89 KB/turn.

## Acceptance commands

```
# pinned compiler (toolchain.toml), no arena/mm​ap patch
scripts/build.sh /tmp/opencode/c67
timeout 250 python3 /tmp/opencode/mem_tui.py /tmp/opencode/c67/codebender 20 go
scripts/test.sh tests/tier1/tui.bv          # golden TUI bytes unchanged
scripts/test.sh tests/tier1/tui_long_run.bv # long-lived state across 40 turns
scripts/test.sh -j                          # full suite, green
```
