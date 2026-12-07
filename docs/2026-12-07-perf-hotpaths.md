# 2026-12-07 — perf: profiling and optimizing the JSON/SSE/string hot paths (#70)

Phase 6, the performance bullet (`ROADMAP.md`): *"profile JSON, socket reads,
string building."* This note is the profiling data and the targeted
optimizations it justifies. No behavior change: every golden transcript is
byte-identical (the correctness gate below).

## What was profiled

A **representative turn** is the `find-and-edit` eval task
(`eval/tasks/find-and-edit/`): a scripted multi-tool turn that drives
`grep` → `read` → `edit` → a final text reply — four model calls with a growing
transcript, through the same incremental assembler a live socket uses. Variants:

- **scripted multi-tool turn** — `codebender run --scripted <body> … --json`
  (offline, deterministic; the offline seam of `src/agent/model_source.bv`).
- **live turn** — the same four SSE bodies served over a loopback HTTP/SSE
  socket, exercising the live transport (`src/model/stream_live.bv`: recv,
  Content-Length framing, `sse_feed`, `asm_feed`).
- **streamed reply** — one answer split into 500 content deltas (~22 KB), the
  shape of a long model turn (a file write, an explanation).

Method: `valgrind --tool=callgrind` for CPU (deterministic instruction counts,
`Ir`) and `valgrind --tool=massif` for allocation, one turn each, interleaved
before/after on the same machine. `perf` is unavailable
(`perf_event_paranoid = 4`), so callgrind is the CPU instrument.

```bash
# scripted turn (before = binary built from origin/main, after = this change)
valgrind --tool=callgrind --callgrind-out-file=cg.multi \
  codebender run --scripted multi.jsonl --prompt "$(cat prompt.txt)" \
  --session s.jsonl --wire w.jsonl --json >/dev/null
callgrind_annotate --tree=caller --threshold=95 cg.multi

# allocation
valgrind --tool=massif --stacks=no --detailed-freq=1 --massif-out-file=ms.multi …
ms_print ms.multi

# live turn: the same bodies over a loopback SSE server (CODEBENDER_CONNECT_HOST,
# CODEBENDER_RELAY_PORT, CODEBENDER_PATH point the harness at 127.0.0.1)
```

## Hot paths identified

### Scripted multi-tool turn — before

Program total **4,050,040 Ir**. Top self-cost functions:

| function | Ir | % |
|---|---:|---:|
| `req_quote` (harness JSON string escaper, `src/agent/request.bv`) | 827,577 | 20.4 |
| `_int_malloc` (libc) | 627,095 | 15.5 |
| `append_str` (stdlib `StringBuilder` append) | 587,440 | 14.5 |
| `json_quote` (harness JSON string escaper, `src/agent/protocol.bv`) | 434,475 | 10.7 |
| `malloc` + `free` + `__libc_malloc2` | 620,706 | 15.3 |
| `briev_str_substr` (stdlib slice) | 118,791 | 2.9 |
| `briev_bits_to_str` (Data→String copy door) | 45,920 | 1.1 |

Callers of the two escapers (inclusive share of the total):

| caller | escaper | % |
|---|---|---:|
| `append_wire` (D3 wire sidecar, `src/agent/loop.bv`) | `req_quote` | 13.7 |
| `req_msg_obj` (request `messages` array) | `req_quote` | 6.5 |
| `message_line` (session JSONL, `src/agent/session.bv`) | `json_quote` | 10.9 |
| `event_to_json` (protocol events) | `json_quote` | 0.5 |

**The dominant hot path is JSON string escaping** — `req_quote` + `json_quote`
are **32% of all instructions**, and each call allocates an `Alloc#` escape
buffer, a second heap buffer through the Data→String door (`briev_bits_to_str`,
a `malloc` + `memcpy`), and then the caller copies the result into its builder.

### Streamed reply — before

Program total **57,386,496 Ir**. The dominant cost is **copying**:

| function | Ir | % |
|---|---:|---:|
| `memcpy` (libc) | 16,726,344 | 29.2 |
| `_int_malloc` | 11,231,625 | 19.6 |
| `malloc` + `free` + `__libc_malloc2` | 8,921,992 | 15.6 |
| `json_quote` | 2,418,996 | 4.2 |
| `sse_scan` | 2,335,197 | 4.1 |

Inclusive: `asm_feed` 20.7M (36.1%), `parse_str_chars` 18.0M (31.3%),
**`render_raw` 14.1M (24.6%)**, `emit_events` 14.7M (25.6%). The `render_raw`
cost is an **O(n²) accumulation**: `render_raw_at` built the whole event stream
with `acc + event_line(evs[i])`, copying the accumulated stream once per event.

## The optimizations

**1. JSON escapes written straight into the target builder**
(`json_quote_into`, `src/agent/protocol.bv`). The old escapers scanned the input
**three** times — a size pass, an emit pass, and `append_str`'s `CharCount#` —
and allocated an `Alloc#` String plus a `briev_bits_to_str` copy. The new one
reserves the worst case once (`6·n + 2`; the reservation is transient — the
builder is finished and freed by the caller) and scans the input **once**,
writing the escaped bytes directly into the builder. Routed the hot callers
through it: `append_wire`, session `message_line`, the request assemblers
(`req_msg_obj`/`req_call_obj`/`req_assistant_obj`/`tool_obj`), and
`event_to_json`.

**2. Linear event rendering** (`src/agent/render.bv`). `render_raw_at` and
`render_events_at` now accumulate into a `StringBuilder` instead of `acc + …`,
turning the O(n²) stream render into O(n).

The standalone `json_quote`/`req_quote` are retained for callers that need a
`String`.

## After — before/after numbers

Same workloads, same machine, interleaved; deterministic `Ir` from callgrind.

| workload | before (Ir) | after (Ir) | change |
|---|---:|---:|---:|
| scripted multi-tool turn | 4,050,040 | 3,779,091 | **−6.7%** |
| live turn (loopback SSE) | 4,008,051 | 3,737,491 | **−6.8%** |
| streamed reply (500 deltas) | 57,386,496 | 47,617,627 | **−17.0%** |

The escaper self-cost on the multi-tool turn (`req_quote` + `json_quote` =
1,262,052 Ir) is now `json_quote_into` = **1,155,542 Ir**. On the streamed reply,
`memcpy` fell **16,726,344 → 6,617,754 Ir (−60%)** and `render_raw`
**14,119,984 → 5,179,118 Ir (−63%)**.

Allocation (`massif`, multi-tool turn): peak heap **242,258 → 236,503 B**.

Wall time (streamed reply, 100 runs per round, interleaved):

| round | before (ms/turn) | after (ms/turn) |
|---|---:|---:|
| 1 | 31.5 | 25.1 |
| 2 | 30.3 | 22.8 |
| 3 | 30.4 | 24.0 |

≈ **−21%** on the streaming turn. (The small multi-tool turn is dominated by
process startup — the turn is ~4–5 ms — so its wall time is within noise; the
deterministic `Ir` counts are the primary metric there.)

## Correctness gate

- The before and after binaries produce **byte-identical stdout, wire log, and
  session** on all three scripted workloads (`multi`, `text`, `write`) and the
  live turn (`diff` on each).
- `scripts/test.sh -j` — full suite green (cited in the commit/PR).
- Golden transcripts unchanged (the `protocol`/`session`/`request`/`cli_run`/
  `cli_serve`/`serve`/`tui` goldens pin the bytes).

## What remains (identified, not done)

- The streamed reply is now dominated by the **stdlib JSON decoder**
  (`parse_str_chars`, 18.2M Ir, 38% — inside `asm_feed`'s `json_parse`). That is
  `std/json.bv`, upstream, out of scope for `src/` (rule 2).
- `asm_feed` still accumulates the reply text with `a.text + content`
  (`src/model/stream.bv`, ~2.7M Ir on the 500-delta stream). It is an O(n²)
  concatenation, but replacing it needs a `ChatAssembler` API change (the `text`
  field is read directly by `tests/tier1/stream.bv`); deferred.

## Observation: a pre-existing stack overflow on a large single body

While building the long-reply workload, a single **~202 KB** SSE body fed through
the *unmodified* `codebender-before` binary segfaults (`codebender run
--scripted`), while a ~56 KB body succeeds. It is **pre-existing** — it
reproduces on the binary built from `origin/main` before this ticket — so it is
**not** a #70 regression.

`gdb` shows a stack overflow: thousands of consecutive `sse_scan` frames
(`std/net/sse.bv`). Reduced to a pure-Briev repro: a direct self-tail-recursive
`defn` that **mutates an object parameter** is emitted with a recursive
self-`call` followed by `__briev_region_restore`, so LLVM cannot
tail-call-optimize it and the stack grows one frame per iteration. Removing the
state mutation (or the object parameter) lets the self-call be tail-optimized and
the program succeeds. The `--scripted` seam parses a whole body in one call
(`sse_parse`), unlike the live path, which feeds 64 KB `recv` chunks.

Filed upstream: **Randozart/briev-lang#226**. It is orthogonal to the #70
optimization (which touches only the escapers and the event renderer) and does
not block it.

## References

- Harness: `src/agent/protocol.bv` (`json_quote_into`), `src/agent/render.bv`,
  `src/agent/request.bv`, `src/agent/session.bv`, `src/agent/loop.bv`.
- Prior allocation work this builds on: `docs/2026-12-05-tui-leak-campaign.md`
  (the `builder_string`/`briev_bits_to_str` residual), `docs/2026-12-04-tui-memory-flat.md`.
- Upstream: Randozart/briev-lang#226.
