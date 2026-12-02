# 2026-12-02 — Streaming assembly (#9): SSE deltas into one assistant message

Ticket #9 (`src/model/stream.bv`, L4 model) landed on the pinned toolchain with
no upstream blocker. It consumes the SSE chunk stream an OpenAI-compatible
provider returns for `"stream":true` and settles it into the same `ChatReply`
that the non-streaming client (#8) produces: concatenated text, plus tool calls
assembled from index-keyed `function.arguments` fragments, plus usage.

## What it is

- `src/model/stream.bv` — the assembler. `asm_new` / `asm_feed` / `asm_finish`
  are the incremental API; `asm_feed` returns the `assistant_delta` protocol
  events for each content piece as it arrives (the caller emits them; the model
  layer never writes to stdout). `assemble` is the whole-body convenience
  (`sse_parse` then feed).
- Framing is delegated to the pinned `std/net/sse.bv` (upstream PR #178). Chunk
  JSON is parsed with `std/json.bv`; the value types and helpers (`ToolCall`,
  `ChatReply`, `field_value`/`field_str`/`field_int`, `json_quote`) are reused
  from `openai.bv`, not duplicated.
- `assistant_delta` events come from `src/agent/protocol.bv`. That module is a
  dependency leaf (only `std/json` + `std/result`), so importing it from the
  model layer adds no cycle; the "L6 interface" label in DESIGN §4 describes the
  event contract's role, not its position in the dependency graph.

## The canned streams (offline)

Text stream — reconstructed byte-for-byte as `Hello, world!`, with one
`assistant_delta` per content piece:

```
data: {"choices":[{"index":0,"delta":{"content":"Hel"}}]}

data: {"choices":[{"index":0,"delta":{"content":"lo, "}}]}

data: {"choices":[{"index":0,"delta":{"content":"world!"}}]}

data: [DONE]
```

Tool-call stream — two calls whose fragments **interleave** by index; the
arguments of each reassemble to valid JSON and the final list is index-ordered:

```
data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"read","arguments":""}}]}}]}

data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":1,"id":"call_2","type":"function","function":{"name":"glob","arguments":""}}]}}]}

data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"path\":\""}}]}}]}

data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":1,"function":{"arguments":"{\"p\":\""}}]}}]}

data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"src/x.bv\"}"}}]}}]}

data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":1,"function":{"arguments":"*.bv\"}"}}]}}]}

data: {"choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}

data: {"choices":[],"usage":{"prompt_tokens":11,"completion_tokens":7}}

data: [DONE]
```

Reassembled: `call_1`/`read` args `{"path":"src/x.bv"}`, `call_2`/`glob` args
`{"p":"*.bv"}`, both `json_ok=true`; `finish_reason=tool_calls`; usage in=11
out=7.

## Verification

```
$ scripts/pin-check.sh
toolchain.toml commit : 6cccc93ffb1bbe68b9a38b87af42b216f081c30c
checkout HEAD         : 6cccc93ffb1bbe68b9a38b87af42b216f081c30c
toolchain.toml version: 1.0.0
brievc --version      : 1.0.0

$ scripts/build.sh && ./build/codebender version
built: /home/otto/code/cb-wt-9/build/codebender
codebender 0.0.1

$ scripts/test.sh tests/tier1/stream.bv
TEST text_reconstructs_byte_for_byte#1 PASS
TEST tool_args_split_reassemble#1 PASS
TEST multiple_calls_by_index#1 PASS
TEST index_order_independent_of_arrival#1 PASS
TEST done_terminates#1 PASS
TEST assistant_delta_events#1 PASS
TEST usage_and_finish_captured#1 PASS
TEST malformed_chunk_is_err#1 PASS
PASS stream
8/8 tests passed; 1/1 files passed

$ scripts/test.sh
31/31 tests passed; 12/12 files passed
```

`tests/tier1/stream.golden` pins the exact stdout (the deltas as they arrive,
the reassembled tool calls, the `[DONE]` stop, and the malformed-chunk error).

## Note

No stdlib gap was opened: `std/net/sse.bv` framing + `std/json.bv` chunk parsing
were sufficient, so `docs/stdlib-gaps.md` is unchanged.
