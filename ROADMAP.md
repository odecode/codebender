# codebender — roadmap

Phases are ordered by dependency, not by visible progress. Each phase ends
with a concrete acceptance check; a phase is not "done" until that check
passes on the pinned toolchain.

> **Two co-equal tracks** (see [docs/design-priorities.md](docs/design-priorities.md), D1).
> Track A is the accuracy core (model, edit, retrieval, context, loop).
> Track B is the Briev exercise stack (crypto, DNS, HTTP, TLS), which is also a
> dependency of Track A's model client. Phases 1–4 below are Track B; phases 5–6
> are Track A. They may proceed in parallel.

## Phase 0 — Scaffold ✅ (2026-11-29)

Repo, toolchain pin, build/test scripts, a compiling CLI (`version`/`help`/`argv`),
and a passing golden test.

**Acceptance:** `scripts/build.sh && ./build/codebender version` prints the version;
`scripts/test.sh` passes. ✅

## Phase 1 — Crypto core

Pure-Briev primitives, each with known-answer tests.

- `crypto/sha256.bv` — SHA-256 (needed by HMAC, HKDF, and TLS).
- `crypto/hmac.bv` — HMAC-SHA256.
- `crypto/hkdf.bv` — HKDF-Extract/Expand (TLS key schedule).
- `crypto/aes_gcm.bv` — AES-128/256-GCM (the record cipher).
- `crypto/x25519.bv` — X25519 ECDH (key share).
- `os/rand` extension — CSPRNG via `getrandom(2)` (syscall 318), seeded fallback.

**Acceptance:** every primitive matches published vectors (NIST/FIPS/RFC 7748)
in `tests/tier1/`. No `frgn`, pure Briev.

**Risks:** 64-bit modular arithmetic in `x25519` and `aes_gcm` GHASH — Briev's
`Int` is i64; verify wrapping semantics and the field reduction.

## Phase 2 — Network core

- `net/dns.bv` — resolver: read `/etc/resolv.conf`, UDP query to the nameserver,
  parse the answer (A records; AAAA later). Fallback: `/etc/hosts`.
- `net/tcp_client.bv` — thin layer over `std/net/socket.bv` `sock_connect`.
- `net/http_client.bv` — HTTP/1.1 request writer, response parser with
  `Content-Length` and `Transfer-Encoding: chunked`, redirects, TLS hook.

**Acceptance:** resolve a name, fetch `http://` from our own server (from
`std/net/http_server.bv`), and parse chunked responses.

## Phase 3 — TLS 1.3 client

Per [DESIGN.md §6](DESIGN.md). Client handshake, record layer, key schedule,
certificate validation, ALPN.

**Acceptance:** complete a handshake and an HTTPS GET against `openssl s_server`
(local, self-signed with a CA we generate) **and** against a real public host.

**Risks:** this is the highest-risk phase. Sequence: handshake to a local
server with a known key → interop with `openssl s_server` → a real host.

## Phase 4 — Model client

- `model/openai.bv` — OpenAI-compatible `POST /v1/chat/completions` with
  `tools`, `stream: true`.
- `model/sse.bv` — Server-Sent Events framing (`data:` lines, `[DONE]`).
- `model/stream.bv` — assemble deltas into one assistant message; accumulate
  tool-call fragments by index.

**Acceptance:** against a scripted local SSE server, reconstruct a text reply
and a tool call byte-for-byte. Then a live OpenRouter call.

## Phase 5 — Agent loop and tools

- `agent/loop.bv` — the turn loop ([DESIGN.md §3](DESIGN.md)).
- `agent/prompt.bv` — system prompt assembly (tool docs, repo context, rules).
- `agent/session.bv` — transcript persistence (JSONL), resume.
- `tools/{read,write,edit,bash,glob,grep}.bv` — the first tool set, each a pure
  `(args, cwd) → result` function.

**Acceptance:** a scripted model drives a real edit of a real file and the
result matches a golden transcript.

## Phase 6 — Interface and sessions

- `agent/protocol.bv` — the JSONL event contract.
- `cli.bv` — `run` / `chat` / `serve`, session ids, `--json` output.
- Session storage under `~/.codebender/sessions/`.

**Acceptance:** `codebender run --prompt "..."` streams a well-formed JSONL
transcript end-to-end.

## Phase 7 — Hardening, performance, evaluation

- Context management: truncation, summarization, token accounting.
- Sandboxing: filesystem scope, command allow/deny, timeouts.
- Performance: profile JSON, socket reads, string building.
- Evaluation: a small task suite run against the harness and against
  opencode/codex for comparison.

**Acceptance:** a benchmark table we trust, and a task suite that catches
regressions.
