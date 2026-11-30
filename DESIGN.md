# codebender — design

A coding agent harness, written **entirely in Briev**. No Rust, no TypeScript,
no Python in the harness itself. Bash appears only as build/plumbing glue.

Three purposes, in tension, resolved deliberately:

1. **A harness we like.** Our own tool loop, prompt assembly, tool set, and
   session model — shaped by what we learn, not inherited from a fork.
2. **Stress-test Briev.** The harness is a large, real, long-running program
   with networking, crypto, parsing, and concurrency. Building it finds
   language and stdlib gaps and forces them closed.
3. **Learn agentic software engineering.** A harness is the clearest possible
   lens on context management, tool design, verification, and failure modes.

## 1. Constraints and consequences

| Constraint | Consequence |
|---|---|
| Briev only | Every layer is ours: JSON, HTTP/1.1, SSE, the model client, the loop. TLS is the one exception (D7). |
| Native binary | No interpreter, no runtime deps beyond the TLS relay. `brievc` → `clang`-free link. |
| Contracts everywhere | Every `defn`/`node` carries `[pre][post]`. The compiler is a proof partner. |
| Pinned toolchain | `toolchain.toml` names the exact compiler commit. Stdlib gaps are fixed **upstream**, not patched locally. |
| Headless first | The binary speaks a JSONL protocol. A TUI, if we want one, is a separate client later. |

The stdlib today has: TCP, HTTP/1.1 **server**, JSON, filesystem, and process
spawn. It does **not** have: an HTTP client, SSE framing, DNS, or a model client.
We build those. TLS is outsourced to a local relay (D7), so no crypto is needed.

## 2. Shape

One native binary, `codebender`, subcommand-driven, JSONL in/out.

```
codebender run     --prompt <text> [--session <id>]   one-shot turn, streams JSONL events
codebender chat    [--session <id>]                   interactive; stdin lines -> events
codebender serve                                      JSONL protocol over stdio (future: socket)
codebender version | help
```

Everything the agent does is an **event** on stdout:

```json
{"type":"assistant_delta","text":"..."}
{"type":"tool_call","id":"call_1","name":"read","args":{"path":"src/codebender.bv"}}
{"type":"tool_result","id":"call_1","ok":true,"output":"..."}
{"type":"turn_end","reason":"stop","tokens":{"in":1234,"out":56}}
{"type":"error","message":"..."}
```

This is the contract between the harness core and any front end. A TUI, a test
runner, or a script all consume the same stream.

## 3. The turn loop

The heart of the harness. One **turn** = one user input → a sequence of
model calls and tool executions → a settled assistant message.

```
input(msg)
  history += user(msg)
  loop:
    req   = build_request(system_prompt, history, tools)
    resp  = model.stream(req)                 # SSE, assembled into one message
    history += assistant(resp)
    if resp has no tool_calls: break
    for call in resp.tool_calls:
      result = tools.dispatch(call)           # sandboxed, bounded
      history += tool(result)
    if steps > max_steps: break
  persist(session, history)
```

Design rules we are committing to early, because they are the ones that are
expensive to change later:

- **The transcript is the state.** History is an ordered list of typed messages,
  persisted as JSONL. No hidden mutable context.
- **Tools are pure functions of (args, cwd) → result.** No tool mutates loop
  state directly. This keeps replay and testing honest.
- **Every model call is logged verbatim** (request and raw SSE) to a session
  artifact. Debugging a harness without the wire is guesswork.
- **Bounded everything.** Max steps per turn, max tool output bytes fed back,
  max wall time per tool. Unbounded loops are the default failure.

## 4. Layering

Strictly bottom-up; each layer is independently testable.

```
L6  interface     cli.bv, protocol.bv (JSONL), sessions on disk
L5  agent         loop.bv, session.bv, prompt.bv, tools/*.bv
L4  model         openai.bv (chat completions), sse.bv (streaming), usage.bv
L3  transport     http_client.bv, sse framing, dns.bv (optional)
L2  encoding      json (extend std), base64.bv, hex.bv, bytes.bv, bigint.bv
L1  platform      syscalls (std/posix), fs, dir, time, process, net/socket
L0  external      TLS relay (stunnel/socat) — the only runtime dependency (D7)
```

## 5. Data model

The transcript is the only durable structure. A minimal shape:

```briev
enum Role { System, User, Assistant, Tool };

struct Message {
    role: Role,
    text: String,                 // assistant/user/system content
    tool_calls: List<ToolCall>,   // assistant-emitted calls
    tool_call_id: String,         // tool result correlation
};

struct ToolCall { id: String, name: String, args: String };  // args = raw JSON
```

JSON handling leans on `std/json.bv` (`JsonValue`, `json_parse`,
`json_stringify`). Where it is too weak (no streaming parse, object iteration
limits), we extend it upstream.

## 6. TLS — outsourced (D7)

Hosted providers are HTTPS, but we do **not** handroll TLS 1.3. A local relay
(`stunnel` or `socat`) terminates TLS; the harness speaks plain HTTP/1.1 to
`127.0.0.1:<port>`. Full detail in [docs/tls-relay.md](docs/tls-relay.md).

What this buys: the highest-risk subsystem, and its entire crypto dependency
(SHA-256, HMAC, HKDF, AES-GCM, X25519, X.509/ASN.1), leave the project. What it
costs: one external runtime dependency, and a relay that must be running.

What we keep in Briev: the HTTP/1.1 client and the SSE parser, including
incremental token streaming — so the networking exercise and the streaming UX
both survive. Local model servers need no relay at all (they are already plain
HTTP on loopback).

## 7. Verification strategy

Contracts are the first line. On top of them:

| Layer | How it is checked |
|---|---|
| encoding | Round-trip and golden tests. |
| transport | Interop: our HTTP client against our own server (`std/net/http_server.bv`); chunked and SSE framing against scripted streams. |
| model | A scripted local HTTP server replays canned SSE streams. |
| agent | Golden transcripts: scripted model → deterministic tool run → expected event stream. |
| e2e | A real OpenRouter call through the relay, gated behind an env flag and an API key. |

Every test is a `.bv` file with a `.golden` stdout pin, run by `scripts/test.sh`.

## 8. Stdlib gaps to close upstream

Tracked in [docs/stdlib-gaps.md](docs/stdlib-gaps.md). Each gap is fixed in a
Briev worktree and upstreamed; the harness then consumes it through the pin.
The harness never carries a private copy of a stdlib module.

## 9. Open questions

- **Async.** Briev's `spawn`/`yield` semantics are design-complete but
  runtime-eager (tasks execute inline). Does streaming need real concurrency,
  or is a blocking SSE read enough for v1? Leaning: blocking first, revisit.
- **Contracts on syscall wrappers.** How much can the prover discharge around
  `SysCall#`? Determines how much is proof vs. test.
- **JSON performance.** `json_stringify` via string concatenation may be too
  slow for large transcripts. May need a `StringBuilder` path or an arena.
- **Relay lifecycle.** Who starts and supervises the TLS relay — a systemd user
  unit, a wrapper script, or the harness itself? Leaning: a wrapper script for
  now; never the harness (it must not manage a security component).
