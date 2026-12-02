# 2026-12-02 — Session persistence (#30): wire shape and malformed-line policy

Ticket #30: `src/agent/session.bv` — append typed messages (`Role`/`Message`,
DESIGN.md §3/§5) to a session file as JSONL, and load the file back into the
same transcript.

## Wire shape (one JSON object per line, compact)

```
{"role":"system","text":"..."}
{"role":"user","text":"..."}
{"role":"assistant","text":"...","tool_calls":[{"id":"...","name":"...","args":<raw>},...]}
{"role":"tool","text":"...","tool_call_id":"..."}
```

- Field names are stable; the role-specific extra is present per role
  (`tool_calls` for assistant — even `[]` — and `tool_call_id` for tool).
- String escaping reuses `agent/protocol.bv`'s `json_quote` (i.e. `std/json.bv`),
  so quotes, backslashes, control bytes and non-ASCII UTF-8 encode identically
  to the rest of the harness.
- `tool_call.args` is spliced **verbatim** — it is already JSON. On load it is
  recovered by scanning the raw line for the balanced value, **not** by
  parse-and-restringify, so it round-trips byte-for-byte even when it is not in
  a canonical form (spaces, nested objects, escaped quotes, numbers).

## Decision: malformed lines fail the whole load

`load_session` returns `Result<List<Message>, String>`; any blank line,
unparseable JSON, or missing/unknown `role` is an `Err` naming the 1-based
line number. A field of the **wrong type** is also an `Err`: `tool_calls`
present but not an array, or `text`/`tool_call_id`/`id`/`name` present but
not a string. It never returns a silently truncated transcript.

Absence and mistyping are distinct, and the code decides presence with
`json_get_value(v, key)`: it returns `Err` only when the key is **absent**,
and `Ok(value)` whenever the key is present — including `Ok(Null())` for a
JSON `null`. (Coalescing the `Err` case and a present non-string to a single
sentinel is exactly the bug that let a present non-array `tool_calls` load
silently as `[]`.)

| field | absent | present, correct type | present, wrong type |
| --- | --- | --- | --- |
| `tool_calls` | `[]` | the parsed array; length must equal the raw `args` scan | `Err("tool_calls is not an array")` |
| `text` | `""` | the string | `Err("text is not a string")` |
| `tool_call_id` | `""` | the string | `Err("tool_call_id is not a string")` |
| `id` / `name` (per call) | — | the string | `Err` (`tool_call missing string id` / `name`) |

A missing file is also an `Err` (not an empty transcript); an empty file is
`Ok([])`. This is the fail-fast posture (D4's spirit): corruption must be
visible, never quietly coerced away.

## Language gotcha found while implementing

A bare identifier in a `match` arm is a **catch-all binding**, not the enum
constructor. In `match m.role { System => … }`, `System` binds the scrutinee
and the arm always matches, so the first arm wins silently (no error). The
constructor must be qualified: `match m.role { Role.System => … }`. The same
applies to nullary enum values generally (`Role.System` is the value syntax,
`System` is not). `sess_role_wire` uses the qualified form for both.

## Verification

```
$ scripts/pin-check.sh                     # toolchain 957f3cd06, brievc 1.0.0
$ scripts/build.sh                         # built: build/codebender
$ ./build/codebender version               # codebender 0.0.1
$ scripts/test.sh tests/tier1/session.bv   # PASS session, 1/1 passed
$ scripts/test.sh                          # 31/31 tests passed; 16/16 files passed
```

`tests/tier1/session.bv` (+ `.golden`) builds a full transcript, pins the exact
JSONL bytes on disk, asserts a byte-faithful round trip, and pins the failure
paths (unparseable line, unknown role, blank line, missing file) plus the type
policy: a present non-array `tool_calls` (string / object / number / `null`), a
`tool_calls`/`args` count mismatch, and a present non-string `text` /
`tool_call_id` are all `Err`; the matching absent fields load as `[]` / `""`,
and an empty file is `Ok([])`. Deterministic: no timings, no run id, fixed
`/tmp` paths.
