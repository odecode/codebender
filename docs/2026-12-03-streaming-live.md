# 2026-12-03 — Streaming model client (#48): incremental SSE over the socket

Ticket #48 (`src/model/stream_live.bv`, L4 model) landed on the pinned toolchain
with no upstream blocker. It is the missing wire between the transport and the
assembler: `openai.chat` (#8) sets `stream:false` and reads a whole body, and
`stream.assemble` (#9) settles a **complete** SSE body — neither renders a token
as it arrives. This module drives the socket incrementally behind a PULL API, so
a front end (loop #49, TUI #53) renders live without a callback (Briev
function-typed params are broken: upstream briev-lang#202).

## What it is

- `src/model/stream_live.bv` — the live client.
  - `stream_open(ep, key, model, messages_json, tools_json) -> Result<StreamHandle, String>`
    connects, sends the request with `"stream":true`, and reads/validates the
    status line + headers.
  - `stream_open_ms(..., deadline_ms)` is the same with an explicit read budget
    (tests, short-lived callers).
  - `stream_next(h) -> StreamStep` reads at most one socket chunk, feeds
    `sse_feed`, and returns what settled: `Delta(text)`, `Done`, `Pending`
    (bytes but no complete event), `Timeout` (read budget elapsed), or
    `Error(msg)`.
  - `stream_reply(h) -> Result<ChatReply, String>` settles the reply with
    `stream.bv`'s `asm_finish`, so it is byte-for-byte what `assemble` yields.
  - `stream_close(h)` closes the socket; always called.
- The request envelope is `build_chat_request` (#8) with exactly one byte
  changed: `"stream":true`. The D3 verbatim log stays the caller's job.
- Pull, not push: `asm_feed` already returns the `assistant_delta` events per
  content piece; the module queues the pieces one read produces and returns them
  one per `stream_next`, so the caller sees deltas in order regardless of how TCP
  segments the bytes.

## Framing

The response body may be framed three ways, and the module streams all three:

- `Transfer-Encoding: chunked` — decoded incrementally with the pinned stdlib's
  split-safe chunk scanner (`std/net/http_client.bv`, PR #185). A recv may end
  mid size-line, mid chunk, or mid trailer.
- `Content-Length: N` — bounded at N body bytes.
- neither — delimited by connection close (HTTP/1.1 for the `Connection: close`
  request `http_request` always sends).

Whatever comes out goes to `std/net/sse.bv`, which buffers a partial `data:`
line across recvs. Nothing buffers the whole body.

## Bounded

Every read is guarded by a poll(2) deadline over a monotonic budget (the
`src/agent/bounded.bv` house pattern). A stalled peer surfaces as `Timeout`; it
cannot hang the caller.

## The scripted server (offline, hermetic)

`tests/tier1/stream_live.bv` forks a scripted accept/respond loop on
`127.0.0.1` (no relay, no key), serving four exchanges on one port:

1. **raw, close-delimited SSE** — three content deltas + `finish_reason` +
   `usage` + `[DONE]`, each event written on its own. The pull sequence is
   `delta:Hel`, `delta:lo, `, `delta:world!`, `done`.
2. **a tool call split across fragments** — the settled `ChatReply` matches
   `assemble` on the whole body (`{"a":1,"b":2}`, `call_9`/`edit`).
3. **the same body framed `Transfer-Encoding: chunked`**, one SSE event per HTTP
   chunk — the incremental chunk decoder is what makes the deltas surface.
4. **the same body framed by `Content-Length`** — the read stops when the
   declared byte count is consumed.
5. **a stall** — one event, then the connection is held open. With a 150 ms
   budget the pull after the delta returns `timeout`.

The server only answers the "good" stream when the request body it received
carried `"stream":true`, so the golden proves the streaming envelope reached the
wire.

## Verification

```
$ scripts/pin-check.sh
toolchain.toml commit : 1f661ee80669d59bbff02c54e65c698fae5dfcea
checkout HEAD         : 1f661ee80669d59bbff02c54e65c698fae5dfcea
toolchain.toml version: 1.0.0
brievc --version      : 1.0.0

$ scripts/build.sh && ./build/codebender version
built: <repo>/build/codebender
codebender 0.0.1

$ scripts/test.sh tests/tier1/stream_live.bv
TEST stream_envelope_is_chat_plus_stream#1 PASS
TEST chunk_framing_helper#1 PASS
PASS stream_live
2/2 tests passed; 1/1 files passed

$ scripts/test.sh
33/33 tests passed; 22/22 files passed
```

`tests/tier1/stream_live.golden` pins the pulled sequence (the deltas in order,
the terminal step) and the settled reply, and `brievc test` enforces it (the
runner fails on a one-line stdout mismatch).

## Note

No stdlib gap was opened. The pinned stdlib already had every primitive this
needed: `std/net/socket.bv` (`sock_tcp`/`sock_connect`/`sock_send`/
`sock_close`), `std/net/evented.bv`'s one-bounded-read `recv_into`,
`std/net/http_client.bv`'s request writer + header helpers + incremental chunk
scanner, `std/net/sse.bv` framing, and `std/os/poll.bv`. So `docs/stdlib-gaps.md`
is unchanged.

Tool-call fragments are settled rather than surfaced as their own step: the
assembler's `asm_feed` (#9) folds them internally and returns only
`AssistantDelta` events, and the protocol has no fragment event type. The
settled calls arrive through `stream_reply`, byte-for-byte matching `assemble`.
