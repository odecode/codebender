# 2026-12-05 — TUI memory: the residual after the harness-side reductions (#65)

Supersedes the "What remains" section of
[2026-12-04-tui-memory-flat.md](2026-12-04-tui-memory-flat.md): the residual is
**not** only the stdlib JSON parser (#220 is about `coll_resize` collection
backing), and it is not tty-specific.

## What was measured

Scripted TUI probe (`mem_tui.py`, pty, `VmRSS`; the child is capped at 1.5 GB),
one session back-to-back (main-40, this change-40, this change-20, main-20):

| build | idle | after 20 | after 40 | KB/turn |
|---|---:|---:|---:|---:|
| `main` `62902ac` | 2.55–2.56 MB | 4.73 MB | 7.03 MB | ~109–112 |
| this change | 2.56–2.59 MB | 4.32 MB | 6.12 MB | ~87–89 |

Repeats vary by <0.1 MB at idle and <0.2 MB after; the per-turn residual is
stable across runs.

Non-tty (stdin pipe, `Maximum resident set size`):

| command | build | N=20 | N=40 | KB/turn |
|---|---|---:|---:|---:|
| `tui --scripted` | `main` | 4,444 KB | 6,600 KB | ~108 |
| `serve --scripted` | `main` | 4,536 KB | 6,860 KB | ~116 |
| `serve --scripted` | this change | 3,964 KB | 5,644 KB | ~84 |

The non-tty figures re-confirm that the residual is in the **common turn
path**, not the tty render: `serve` (which only prints protocol events) grew
exactly as fast as the full-screen TUI.

Legitimate growth for these scripted `"ok"` turns is ~60–100 bytes/turn (two
session JSONL records, two transcript blocks, a message-list reallocation), so
the residual is a leak, not content.

## Mechanism (compiler region ownership, not the render)

At this pin, `src/backend/llvm/reclamation.rs` emits a reclamation region only
for callables the reclamation analysis proves closed (`__briev_region_enter` /
`leave`); everything else is emitted as a barrier
(`__briev_region_suspend` / `restore`, `__briev_region_current == null`) or
inherits the caller's (null) current. `__briev_region_adopt` then takes its
`inactive` skip branch: the block is a plain `malloc` with no record and is
never freed. Only allocations made *directly* inside a region callable (e.g.
`tui_draw`'s frame strings, `append_wire`) are adopted and released.

On the turn path the callables that allocate are all barriers:
`turn_begin`/`turn_next`/`stream_step`/`settle_step`, `message_line`,
`req_quote`, `append_str`/`builder_string`, `json_parse`/`asm_feed`. So the
per-turn request JSON (O(transcript)), the escaped D3 wire record, the session
line, and the parsed SSE chunks are never reclaimed. The process entry region
does not exist at all here: codebender has module-level allocating globals
(`registered_tools`), which disables it (the entry-eligibility rule requires
closed scalar global initializers).

The harness cannot own or free that storage at this pin:

* `free x;` rejects locals — the typechecker requires a state field
  (`is_mutable_location`); only `src/tools/...` obj fields could use it.
* `~<- x;` compiles to nothing for a `String` local (measured: same RSS as no
  free).
* a manual `Free#` on an `Alloc#`-backed `String` frees, then the
  compiler-inserted `__briev_region_free` frees it again
  (`free(): double free detected`).

Minimal harness-independent repro (module global + a dropped fresh `String` /
`json_parse` per iteration) is filed upstream as
[Randozart/briev-lang#223](https://github.com/Randozart/briev-lang/issues/223);
it survives PR #222: `json_parse` of a 45-byte chunk retains ~5.1 KB per parse
on both the pin (`e074852ca`) and the escape-partitioned-regions branch
(`c871b6f74`).

## Harness-side reductions (this change)

1. `TurnConfig.tools_json`: the request `tools` array is rendered once in
   `make_turn_config` and carried by `with_source`; `stream_step` uses the
   cached value instead of re-serializing the fixed catalogue on every model
   call (`loop.bv`). ~16 KB/turn in the TUI.
2. `request.bv` writes the `[`/`]` brackets **into** the builder instead of
   concatenating around the finished array, so the messages and tools arrays
   are copied once, not twice. Golden bytes unchanged.
3. `chat_lines`/`serve_lines` assemble the session config once and advance the
   scripted cursor with `with_source` per turn (the TUI pattern, #66), instead
   of re-reading AGENTS.md and re-rendering the prompt and catalogue every
   turn. ~32 KB/turn on `serve`.

Component probe (isolated workloads in one Briev binary, pinned; per-turn
`VmRSS` slope, baseline-subtracted):

| workload | before | after |
|---|---:|---:|
| `tools_to_openai_json` | ~16 KB | ~12.7 KB (cache is in the config; the probe calls the builder directly) |
| `messages_to_openai_json` | ~15 KB | ~13 KB |
| request build | ~35 KB | ~31 KB |
| request + D3 wire | ~49 KB | ~43 KB |
| `json_parse` + `sse_parse` + `asm_feed` | ~20.5 KB | ~21.4 KB (untouched) |
| render frame (plain/ANSI, 1 draw) | ~13 / ~24.6 KB | ~13.8 / ~24.5 KB (untouched) |

## What remains

After these reductions the TUI is ~85–89 KB/turn. The remainder is the
compiler-side allocation ownership above — dominated by the JSON/SSE parse
storage (~21 KB/turn for these small scripted bodies; a real response scales
with its size), then the O(transcript) request/wire/session rebuilds. There is
no harness-side lever left for it on this pin short of re-doing the stdlib
parser and the model transport in the harness, which rule 2 forbids. Upstream
issue: [Randozart/briev-lang#223](https://github.com/Randozart/briev-lang/issues/223)
(see also the open PR #222 thread).

## Acceptance commands

```
scripts/build.sh /tmp/opencode/c65
timeout 250 python3 -u /tmp/opencode/mem_tui.py /tmp/opencode/c65/codebender 20 go
timeout 250 python3 -u /tmp/opencode/mem_tui.py /tmp/opencode/c65/codebender 40 go
scripts/test.sh tests/tier1/tui.bv tests/tier1/tui_long_run.bv  # golden bytes
scripts/test.sh tests/tier1/request.bv tests/tier1/loop.bv tests/tier1/loop_step.bv
scripts/test.sh -j                                              # full suite
```
