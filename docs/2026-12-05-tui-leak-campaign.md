# 2026-12-05 — TUI per-turn memory-leak campaign (#65)

*(Updated 2026-12-06: stream 9, aggregate-return escape partitioning.)*

A ledger of every fix and improvement made while chasing the full-screen TUI's
per-turn RSS growth (issue #65), in order, with the measured effect of each.
The TUI (`codebender tui`) is a long-lived process, so any per-turn leak trends
to OOM over a session.

All TUI numbers are the **same-machine scripted probe** (`mem_tui.py`, pty,
`VmRSS`, child capped at `RLIMIT_AS` 1.5 GB, 40 turns unless noted) on the
frozen `many_text_*.jsonl` fixture, interleaved within a session. Absolute RSS
drifts ~0.3 MB across sessions, so compare within a run, not across days.

## Headline

| stage | per-turn | 40-turn RSS | status |
|---|---:|---:|---|
| as filed (#65) | **~2.7 MB** | — | — |
| + harness allocation fix (#67) | ~112 KB | ~7.0 MB | merged |
| + harness request cache (#68) | ~88 KB | ~6.1 MB | merged |
| + compiler escape-partitioned regions (#221/#222) | ~54 KB | ~4.8 MB | on `codebender` |
| + compiler iteration regions (#223) | ~54 KB | ~4.8 MB | on `codebender` (no TUI change) |
| + iterative JSON parser (stdlib) | ~50 KB | ~4.7 MB | on `codebender` |
| + aggregate-return escape partitioning (#223 residual) | **~43 KB** | ~4.3 MB | on `codebender` |
| + per-site allocation partitioning (#223 residual) | **~36.4 KB** | ~4.06 MB | on `codebender` |

**Combined: ~2.7 MB/turn → ~36.4 KB/turn (~98.7% reduction).** The residual
~36.4 KB/turn is not fixed by anything above (see *Remaining*).

## What the leak actually was

Not transcript growth: the scripted `"ok"` turns add ~60–100 bytes of transcript
each, yet RSS grew ~1000× that. It was **transient allocation that no owner
reclaims**: on the turn path every allocating callable was compiled as a
reclamation *barrier*, so its `String`/`StringBuilder`/parse storage was plain
`malloc` with no region owner and no free. It was also **not tty-specific** — the
non-tty `serve` path grew at the same rate.

## Action ledger

### 1. Root cause + issue #65 (investigation)
Measured the leak profile on a pty: idle ~2 MB, +~2.7 MB/turn scripted, ~140 MB
on a live one-file-read turn, up to ~2.4 GB over 8 tool-using turns. Filed #65.
Established that `serve` leaks identically, so the fault is the common turn path,
not the renderer.

### 2. #218 — write-only sinks do not escape (compiler; in pin `e074852ca`)
`Print#`/write-only sinks no longer make their argument escape. A prerequisite:
it shrank the set of allocations forced to escape, which the region proofs below
build on. (Merged upstream as PR #219; in the pin before this campaign's harness
work.)

### 3. #67 — harness allocation-side fix (harness; merged `main` `62902ac`)
- `tui_wrap` built every display line as `cur = cur + s[i:i+1]` — a growing
  String plus a one-byte substring **per input byte**. Now one `s[start:end]`
  per line, and `tui_window` materializes only the visible pane
  (`tui_wrap_slice`/`tui_window_from`): per-frame allocation is O(rows), not
  O(transcript).
- `json_quote` and the request/wire builders wrote one sized `Alloc#` buffer
  instead of `std/json.json_encode_text` (substring per codepoint) +
  `std/string_builder.bv`; every builder in the path frees its `Malloc#` buffer
  (`req_finish`/`prompt_finish`/`stream_finish`).
- The system prompt + tool catalogue were rebuilt (and `AGENTS.md` re-read)
  every turn; `with_source` now reuses the assembled config.
- **Effect:** ~2.7 MB/turn → **~112 KB/turn**. Golden TUI bytes unchanged.

### 4. #68 — harness request cache (harness; merged `main` `58e56fd`)
- `TurnConfig.tools_json` — the request `tools` array rendered once per session,
  reused by `stream_step` (was ~16 KB/turn re-serialized every model call).
- `messages_to_openai_json`/`tools_to_openai_json` write the `[`/`]` brackets
  **into** the builder, so the array is built in one buffer, not two.
- `chat_lines`/`serve_lines` assemble the session config once and advance the
  scripted cursor with `with_source` (was re-reading `AGENTS.md` and
  re-rendering the prompt/catalogue every turn).
- **Effect:** ~112 → **~88 KB/turn**.

### 5. #221/#222 — compiler reclamation (on fork `codebender`, PR #222 open)
- **#221:** the hosted collection arena was `brk`-backed, corrupting libc
  `malloc`; made it `mmap`-backed; fixed `%State` arena-field injection.
- **#222:** model the 2-arg `Alloc#` source; transfer regions (fresh returns
  re-homed); scalar-projection release; classify `::`-qualified enum
  constructors; treat unresolved-type reads as conservative capture (not a
  user-operator effect); stop one root's escape proof demoting another root's
  transfer region.
- **Minimal repros** (`sb_leak`, `plus_leak`): pin 12.7/45 MB and 27.7/105 MB →
  **1.97/1.96 MB** and **2.6/5.3 MB** (flat).
- **Effect on the TUI:** ~88 → **~54 KB/turn**.

### 6. #223 — iteration regions (compiler; on PR #222)
A direct self-tail recursion that satisfies the region obligations now gets a
frame scoped to the **loop iteration** (enter at the loop head, leave at the
backedge and base-case returns), using the existing tail-loop lowering as the
iteration-boundary consumer. Refinements `dc301adde` (emit iteration frames in
the pass that owns the runtime gate) and `25fa50c09` (only iteration modes enter
a per-iteration frame).
- **Minimal repro** (`alloc`/`concat`/`json`): pin ~11 MB / ~11 MB / ~512 MB at
  N=100k/20k → **~1.9 MB** each (flat).
- **Effect on the TUI:** ~54 KB/turn — **no change**: codebender's per-turn parse
  loops are *mutual* recursion, which the direct-self-tail consumer cannot lower.

### 7. Iterative JSON parser (stdlib; on fork `codebender`)
Rewrote `std/json.bv`'s container walk as an **explicit-stack iterative parser**
(`JsonBuild`/`ObjectBuild` stack, one direct self-tail `json_parse_core` loop,
in-place appends) instead of the `json_value_depth ↔ json_object_depth ↔
json_object_entries` mutual recursion. Behavior is step-for-step identical
(depth 64, every error string, escapes/UTF-8/whitespace).
- **Effect:** per-parse transient −~32% (valgrind); the O(n²) `entries + added`
  whole-list copies are gone; **TUI ~54 → ~50 KB/turn**.
- The parse *result* still escapes into caller aggregates, so this is not the
  flat fix (see *Remaining*).

### 8. #224 — compiler bug found (filed)
A match-arm binding and a later `let` sharing a name store through the stale
binding (an i64 handle used as a pointer → invalid IR). Reproduces at
`3928a0ac8`/`25fa50c09`. Worked around in the JSON rewrite with scope-unique
local names. Filed as Randozart/briev-lang#224.

### 9. Aggregate-return escape partitioning (compiler; on `codebender`, PR #225)
The residual after the above was still **transient storage allocated under
escape barriers** — on the integrated pin the emitted IR carried **183
`BARRIER` functions**, including the whole turn path. Two classification-
evidence gaps kept them barred:

- **Implicit-receiver member defns were unclassified.** A member like
  `defn set_event(v) { event = v; }` names the receiver only through bare field
  identifiers, so both reclamation walks registered a shadow entry and every
  `p.set_event(…)` was an *unresolved method call*: capture + `unsupported`,
  which propagates through every caller's closure. **~2,000 unresolved method
  calls** in the harness; ~40 owners barred by this alone. Both walks now model
  the receiver as `params[0]` (bare read = `FieldLoad`, bare store =
  `FieldStore`).
- **A publisher suspended its whole call subtree.** A callable that stores a
  value into an incoming receiver was a barrier, so everything below it (and
  every transfer-region result dropped at a null parent) had no owner.
  `ReclamationPlan.publish_exports` now maps a publisher to the parameters it
  stores into its incoming receiver; the backend emits
  `__briev_region_export(ptr %param)` at the publisher's entry, which unlinks
  the value's record from every frame (the value lives on, owned by the
  receiver) — the publisher stops being a barrier. Same for `store ptr %v,
  ptr @global`. Computed stores and values reaching nested allocations keep the
  barrier (`publish_uncovered` / `check_export_exactness`).
- Call **images** (the synthesized per-callable allocation) no longer bar their
  owners; the HIR `global()` seed matches the AST walk's `external_storage`.

- **Effect:** TUI ~50 → **~43 KB/turn**; barriers **183 → 112**. The
  `req_msg_obj` per-message-object site (~48 KB/turn) is gone; the residual
  per-turn site is `builder_string`/`to_string` (~99 KB/turn).
- **Cost:** the harness build went from ~2 min to **~14 min** — a compile-time
  cost of the added analysis (flagged on PR #225). Runtime is unaffected in
  the tests run (harness `serve` 300 turns 0.40 → 0.41 s; `repro223`
  alloc/concat within noise).
- **Filed upstream as PR #225** (`fix/aggregate-escape-partition`).

### 10. Per-site allocation partitioning (compiler; on `codebender`)
Stream 9 left **113 `BARRIER` functions**. The residual is transient storage
allocated under escape barriers: a callable owning *any* allocation reachable
from an escape root is emitted as an all-or-nothing barrier, so everything
below it is plain `malloc` with no owner.

Per-site partition: an escaping `Alloc#`/`Malloc#` site (carrying an
`analysis_id`) is **permanently untracked** — the walks record it in
`ReclamationPlan.untracked_allocations`, the emitter marks the IR call
`; briev.untracked_alloc`, and `reclamation::lower` leaves it plain `malloc`
(never adopts). The enclosing owner can then be a region for everything else,
so callee transfer-region results re-home into its frame and are freed at
leave. Construction sites (no `analysis_id`) keep the owner a barrier —
conservative, never unsound.

- **Effect:** TUI ~40.0 → **~36.4 KB/turn** (interleaved, 2×40 turns);
  barriers **113 → 104**; the `coll_resize <- tui_window` per-turn site is
  gone.
- **Cost:** none measured (compile-time unchanged within noise).
- **Residual:** the turn path (`stream_step`, `turn_next`, `delta_step`, …)
  stays barred — its escaping allocations are returned aggregates
  (`TurnStep`, the `StreamCall` copy) and publisher/incoming stores, i.e.
  construction sites with no `analysis_id`. Dominant remaining sites:
  `builder_string`/`briev_str_substr`/`char_to_str` transfer results and
  `append_str` (StringBuilder buffer) growth. Needs a parity-safe site
  identity for construction sites (or an owner-level partitioned-region
  lowering).
- **Branch:** `fix/per-site-allocation-partition`.

## Rejected / dead-end approaches (do not retry)

- **Collection arena (`std/coll_arena.bv`) as a TUI workaround.** Only
  intercepts `coll_alloc`; the leaks are String/runtime allocations the barrier
  leaves untracked. Measured A/B within noise (~6350 vs ~6210 KB @20); dropped.
- **Manual `Free#(builder.ptr)` in `StringBuilder.to_string`.** Breaks the
  minimal repro (7600 vs 1968 KB flat) and hangs the TUI — it double-frees
  against the compiler-inserted `__briev_region_free`.
- **Harness-side `free` of a `String`.** `free x;` rejects locals
  (`is_mutable_location` requires a state field); `~<- x;` is a no-op for a
  `String` local; a manual `Free#` on an `Alloc#`-backed `String` double-frees.
  There is no harness-side dispose path at this pin.

## Remaining

The residual **~36.4 KB/turn** is still storage that escapes the region into
caller aggregates. Stream 9 reclaimed the publisher/barrier share and stream 10
partitioned the escaping `Alloc#`/`Malloc#` sites; what is left is dominated by
`builder_string`/`briev_str_substr`/`char_to_str` transfer results and
`append_str` (StringBuilder buffer) growth, all under the still-barred turn path
(`stream_step`, `turn_next`, `delta_step`, …). Those functions' escaping
allocations are **returned aggregates** (`TurnStep`, the `StreamCall` copy) and
**publisher/incoming stores** — construction sites with no `analysis_id`, so
stream 10's per-site partition cannot mark them. Closing it needs a parity-safe
site identity for construction sites (or an owner-level partitioned-region
lowering that untracks a returned aggregate's construction closure), and
possibly **whole-cluster (SCC) iteration scopes** for the remaining
mutual-recursion parse loops. Tracked in Randozart/briev-lang#223.

## Method / evidence

```
# scripted TUI probe (pty, VmRSS, child capped at 1.5 GB)
timeout 250 python3 -u /tmp/opencode/mem_tui.py <exe> 40 go

# build the harness against a pin/stdlib
BRIEVC=<brievc> BRIEV_STDLIB_PATH=<lib> scripts/build.sh <out>

# suite
scripts/test.sh -j            # 28 PASS / 0 FAIL at the integrated pin
```

## References

- Harness: #65 (leak), #66/#67, #68; docs `2026-12-04-tui-memory-flat.md`,
  `2026-12-05-tui-memory-residual.md`.
- Compiler (fork `codebender`): #218, #221/#222 (PR #222), #223, #224,
  #225 (PR #225); plans `2026-12-04-arena-hosted-mmap.md`,
  `2026-12-04-escape-partitioned-regions.md`,
  `2026-12-04-publisher-adoption.md`, `2026-12-05-iteration-regions.md`,
  `2026-12-05-json-iterative-parser.md`,
  `2026-12-06-aggregate-return-escape-partition.md`.
- Integrated pin: fork `codebender` @ `c13f58ebe`; harness `main` @ `4acac03`.
