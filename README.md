# codebender

A coding agent harness, written entirely in [Briev](https://github.com/Randozart/briev-lang).

No Rust, no TypeScript, no Python in the harness. Bash is build plumbing only.
The harness is a native binary compiled by `brievc`.

This is a deliberate stress test of the Briev language and a vehicle for
learning agentic software engineering: every layer — JSON, HTTP/1.1, SSE, the
model client, the tool loop — is ours, in Briev. The one exception is TLS, which
an external local relay terminates ([docs/tls-relay.md](docs/tls-relay.md)).

## Status

Phases 0–5 are complete on the pinned toolchain:

- **0 — scaffold.** Toolchain pin, the `version`/`help`/`argv` CLI, and the test harness.
- **1 — network core.** The HTTP/1.1 client and SSE framing, added upstream and consumed through the pin.
- **2 — TLS relay.** `scripts/relay.sh` supervises an external relay; the harness speaks plain HTTP to loopback.
- **3 — model client and event protocol.** `src/model/openai.bv` (non-streaming chat), `src/model/stream.bv` (SSE delta assembly), and the JSONL event contract `src/agent/protocol.bv`.
- **4 — agent loop and minimal client.** `src/agent/loop.bv` (the turn loop), the six tools, prompt assembly, session persistence, and the `run` / `chat` client (`src/client.bv`, `src/agent/render.bv`). Events render as readable text; `--raw` emits the JSONL unchanged.
- **5 — interactive TUI.** `src/agent/tui.bv` — a full-screen streaming transcript and inline tool activity over the #49 pull/step API, with a pure frame builder (golden-testable headlessly) and a thin key loop over `src/agent/term.bv`. `codebender tui`; a pipe degrades to plain frames. See [docs/phase5-tui.md](docs/phase5-tui.md).

Next is **Phase 6** — hardening, performance, evaluation. See
[ROADMAP.md](ROADMAP.md) for the plan and [DESIGN.md](DESIGN.md) for the
architecture.

## Build and run

```bash
# Requires the pinned Briev checkout (see toolchain.toml).
scripts/build.sh
./build/codebender version
./build/codebender help

# One turn against a live model (needs the TLS relay; see docs/tls-relay.md).
./build/codebender run --prompt "explain src/agent/loop.bv"

# Raw JSONL for scripts.
./build/codebender run --prompt "..." --raw

# Interactive: one turn per stdin line.
./build/codebender chat

# Full-screen TUI (raw mode on a terminal; plain frames through a pipe).
./build/codebender tui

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
