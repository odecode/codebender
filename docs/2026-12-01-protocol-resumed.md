# 2026-12-01 — Event protocol (#6) resumed after the #175 fix reached the pin

Ticket #6 (`src/agent/protocol.bv`, the JSONL event protocol, DESIGN.md §2) was
previously **blocked** on upstream compiler defect
<https://github.com/Randozart/briev-lang/issues/175>: binding two pointer-typed
payload fields of a multi-payload enum variant emitted invalid IR. The natural
event type — `enum Event { ToolCall(String, String, String); ToolResult(String,
Bool, String); … }` — has exactly that shape, so it could not be built.

The #175 fix has landed in the pinned toolchain. The pin in `toolchain.toml` is
`094977dac1c4c6de8d8def4e9a6f68d9d077f57d` (downstream `codebender` branch,
`brievc 1.0.0`), which contains the fix. The obsolete blocked note from the old
branch is not carried forward.

## Two non-defect issues in the WIP, fixed without changing the design

The pre-existing WIP did not compile on this pin for two reasons unrelated to
#175; both are ordinary language/source issues, not compiler defects, so neither
is a rule-7 blocker:

1. **`output` is a reserved lexer keyword.** Using it as a `match` binding
   (`ToolResult(id, ok, output)`) fails to parse (`expected pattern`). Renamed
   the binding to `body`; the wire field name stays `"output"`.
2. **`defn emit_event(e: Event) [true][true] -> Void` is rejected** — the
   compiler reports a `[true][true]` contract as asserting nothing (the same as
   an omitted contract). The brackets were dropped for that one callable, with a
   comment stating why; every other callable keeps honest contracts.

The event type is unchanged: a closed `enum Event`, one mapping to the wire
`type`, escaping through the stdlib JSON encoder (`std/json.bv`), and
`tool_call.args` embedded verbatim.

## Verification

```
$ scripts/pin-check.sh   # pin 094977dac, brievc 1.0.0
$ brievc build src/agent/protocol.bv --out /tmp/protobuild   # OK
$ brievc test tests/tier1/protocol.bv                         # PASS (golden pinned)
$ scripts/test.sh                                             # 18/18 tests, 9/9 files
```

`tests/tier1/protocol.golden` pins the exact stdout bytes for one of every
event, including a string exercising quotes, newlines, tabs, backslashes and
non-ASCII UTF-8 (`café ☃ 🚀`).
