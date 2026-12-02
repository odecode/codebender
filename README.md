# codebender

A coding agent harness, written entirely in [Briev](https://github.com/Randozart/briev-lang).

No Rust, no TypeScript, no Python in the harness. Bash is build plumbing only.
The harness is a native binary compiled by `brievc`.

This is a deliberate stress test of the Briev language and a vehicle for
learning agentic software engineering: every layer — JSON, HTTP/1.1, SSE, the
model client, the tool loop — is ours, in Briev. The one exception is TLS, which
an external local relay terminates ([docs/tls-relay.md](docs/tls-relay.md)).

## Status

Phases 0–3 are complete on the pinned toolchain:

- **0 — scaffold.** Toolchain pin, the `version`/`help`/`argv` CLI, and the test harness.
- **1 — network core.** The HTTP/1.1 client and SSE framing, added upstream and consumed through the pin.
- **2 — TLS relay.** `scripts/relay.sh` supervises an external relay; the harness speaks plain HTTP to loopback.
- **3 — model client and event protocol.** `src/model/openai.bv` (non-streaming chat), `src/model/stream.bv` (SSE delta assembly), and the JSONL event contract `src/agent/protocol.bv`.

Next is **Phase 4** — the agent loop, the tool set, and a minimal `chat`/`run`
client. Until that lands the binary exposes only the CLI stub; the model layers
are exercised by the test suite. See [ROADMAP.md](ROADMAP.md) for the plan and
[DESIGN.md](DESIGN.md) for the architecture.

## Build and run

```bash
# Requires the pinned Briev checkout (see toolchain.toml).
scripts/build.sh
./build/codebender version
./build/codebender help

# Tests
scripts/test.sh
```

Toolchain paths are overridable: `BRIEVC`, `BRIEV_STDLIB_PATH`, `BRIEV_ROOT`.

## Layout

```
src/
  codebender.bv     entry point / CLI dispatch
  agent/            event protocol, audit log, bounded execution, model table
  model/            OpenAI-compatible client, streaming (SSE) assembly
  tools/            edit (str_replace, exact + fail-fast)
tests/tier1/        *.bv tests with .golden stdout pins
scripts/            build / test / pin-check / relay (bash plumbing)
docs/               design notes, stdlib gaps, the upstream-bug process
toolchain.toml      pinned Briev compiler revision
```

Transport — the HTTP/1.1 client and SSE framing — is Briev **stdlib**, consumed
through the pin, not vendored under `src/` (see Principle).

## Principle

The harness never carries a private copy of a Briev stdlib module. Gaps are
fixed upstream and consumed through the pin. See
[docs/stdlib-gaps.md](docs/stdlib-gaps.md).
