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
| Briev only | Every layer is ours: JSON, HTTP, TLS, the model client, the loop. |
| Native binary | No interpreter, no runtime deps. `brievc` → `clang`-free link. |
| Contracts everywhere | Every `defn`/`node` carries `[pre][post]`. The compiler is a proof partner. |
| Pinned toolchain | `toolchain.toml` names the exact compiler commit. Stdlib gaps are fixed **upstream**, not patched locally. |
| Headless first | The binary speaks a JSONL protocol. A TUI, if we want one, is a separate client later. |

The stdlib today has: TCP, HTTP/1.1 **server**, JSON, filesystem, process
spawn, and a SHA-1. It does **not** have: DNS, a CSPRNG, TLS, an HTTP client,
or a model client. We build those, in that order.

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
L3  transport     dns.bv, tcp_client.bv, http_client.bv, tls.bv, sse framing
L2  crypto        sha256.bv, hmac.bv, hkdf.bv, aes_gcm.bv, x25519.bv, rand_csprng.bv
L1  encoding      json (extend std), base64.bv, hex.bv, bytes.bv, bigint.bv
L0  platform      syscalls (std/posix), fs, dir, time, process, net/socket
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

## 6. TLS 1.3 — the hard part

Hosted providers are HTTPS. We implement TLS 1.3 (RFC 8446) client-side,
targeting the common case:

- **Key exchange:** X25519 (primary), with the structure to add P-256 later.
- **Cipher suite:** `TLS_AES_128_GCM_SHA256` first, then `TLS_AES_256_GCM_SHA384`.
- **Signature verification:** Ed25519 first (small, simple), then ECDSA-P256.
  Skip RSA-PSS initially; fall back to a different provider if a server insists.
- **Extensions:** SNI, ALPN (`http/1.1`), supported_versions,
  key_share, signature_algorithms. Skip session resumption, 0-RTT, and PSK.
- **Certificate validation:** parse the chain, verify signatures up the chain,
  check the hostname, and trust the system CA bundle (`/etc/ssl/certs`). No
  custom trust store.

Non-negotiables: the transcript hash feeds the key schedule exactly as
specified; every record's nonce is derived from the sequence number; the AEAD
tag is always checked; `close_notify` is honoured. These are the failure modes
that are invisible until they are catastrophic.

Interop test: our client against `openssl s_server`, and against a real host
before any provider work.

## 7. Verification strategy

Contracts are the first line. On top of them:

| Layer | How it is checked |
|---|---|
| crypto | Known-answer tests: FIPS/RFC vectors for SHA-256, HMAC, HKDF; NIST GCM vectors; RFC 7748 X25519 vectors. |
| encoding | Round-trip and golden tests. |
| transport | Interop: our HTTP client against our HTTP server; our TLS client against `openssl s_server`. |
| model | A scripted local HTTP server replays canned SSE streams. |
| agent | Golden transcripts: scripted model → deterministic tool run → expected event stream. |
| e2e | A real OpenRouter call, gated behind `BAGENT_E2E=1` and an API key. |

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
- **Certificate parsing.** X.509 DER is fiddly. Decide early whether to parse
  ASN.1 in Briev or to lean on a narrower trust check.
