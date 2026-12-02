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
unparseable JSON, missing/unknown `role`, non-array `tool_calls`, or
non-string `id`/`name` is an `Err` naming the 1-based line number. It never
returns a silently truncated transcript. A missing file is also an `Err`
(not an empty transcript); an empty file is `Ok([])`. This is the fail-fast
posture (D4's spirit): corruption must be visible.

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
JSONL bytes on disk, asserts a byte-faithful round trip, and pins the three
failure paths (unparseable line, unknown role, blank line) plus the
missing-file error. Deterministic: no timings, no run id, fixed `/tmp` paths.
