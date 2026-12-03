# 2026-12-03 — Streaming turn loop (#49): a pull/step API so a front end renders live

Ticket #49 (`src/agent/loop.bv`, L5 agent) restructures the turn loop into a
**pull/step** API so a front end renders deltas as they arrive. It stacks on #48
(the incremental streaming client, `src/model/stream_live.bv`) and lands on the
pinned toolchain with no upstream blocker.

## What it is

- `turn_begin(cfg, history, user_text) -> TurnState` appends the user message
  (prepending the system message when the transcript is empty) and returns the
  explicit state.
- `turn_next(state) -> TurnStep` advances the turn by **one streaming read or
  one tool dispatch**, returning `events` (the events *this* step produced),
  `state` (the advanced state), and `done`/`reason` (settled once done).
- `run_turn` is a thin driver over the two (`turn_begin` → `drive` → repeated
  `turn_next`), so existing callers (`client.bv`, the CLI) are unchanged.
- `TurnState` is an explicit `obj`: the transcript (`messages`), the accumulated
  `events`, the open `StreamCall`, the pending tool calls, the phase, the token
  totals and the persisted flag. There is no hidden mutable context
  (DESIGN §3: the transcript is the state; `TurnState` is the caller-visible
  handle).
- No callbacks: the caller pulls; the loop never calls back (Briev function-typed
  params are broken: upstream briev-lang#202).

## How deltas surface incrementally

`turn_next` opens the model call through the streaming seam in
`src/agent/model_source.bv`:

- `StreamSource.Live(ep, key)` → `src/model/stream_live.bv`'s socket handle (#48);
- `StreamSource.Scripted(bodies)` → the canned SSE body parsed once into framed
  events and fed through the **same** `ChatAssembler` the socket drives, one
  event per pull.

`stream_call_next` returns `Delta(text)` / `Done` / `Pending` / `Timeout` /
`Error`; `turn_next` maps a `Delta` to an `AssistantDelta` event in that step,
before the turn ends. `Done` settles the reply (`stream_call_reply`), logs the
wire, appends the assistant message, and either finishes (no tool calls) or
moves to dispatching the tool calls one per step.

## The D3 wire log

On `Done`, the loop appends one `{"request":...,"response":...}` record: the
request is `build_stream_request(...)` (the `"stream":true` envelope, exactly
what was sent) and the response is the raw SSE bytes received. For a scripted
call that is the canned body exactly; for a live call `StreamHandle` now retains
the decoded SSE bytes (`stream_raw`, added in #49) so the log stays verbatim.

## Verification

```
$ scripts/pin-check.sh
toolchain.toml commit : f8c35ac1103dfb6067353cee98620aee56d8ce09
checkout HEAD         : f8c35ac1103dfb6067353cee98620aee56d8ce09
toolchain.toml version: 1.0.0
brievc --version      : 1.0.0

$ scripts/build.sh && ./build/codebender version
built: <repo>/build/codebender
codebender 0.0.1

$ scripts/test.sh tests/tier1/loop.bv
PASS loop
1/1 passed

$ scripts/test.sh tests/tier1/loop_step.bv
PASS loop_step
1/1 passed

$ scripts/test.sh
33/33 tests passed; 23/23 files passed
```

- `tests/tier1/loop.bv` (+ `.golden`) is **byte-for-byte unchanged**: the
  transcript, event set, `max_steps`, tool-error feedback and wire records are
  identical. The only test-body change is that the wire check now rebuilds the
  request with `build_stream_request` (the loop streams), so the pinned stdout
  line stays `req0_verbatim=true` / `req1_verbatim=true`.
- `tests/tier1/loop_step.bv` (+ `.golden`) drives `turn_next` and pins the step
  sequence. It asserts `incremental=true` — an `AssistantDelta` appears in a step
  with `done=false` — and `tool_result_before_end=true` — a `ToolResult` also
  surfaces before the turn ends.

## Note

No stdlib gap was opened; `docs/stdlib-gaps.md` is unchanged. The pinned
toolchain's `State` type-name collision (upstream #198) was hit incidentally
while probing the state shape; it is **not a blocker** — the ticket names the
struct `TurnState`, and the existing note
[2026-12-02-state-type-collision.md](2026-12-02-state-type-collision.md) records
the disposition. The fix (`99237bf5e`) is not in the downstream `codebender`
branch the pin tracks, so the collision is still present on the pin.
