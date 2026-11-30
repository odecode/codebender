# codebender

A coding agent harness, written entirely in [Briev](https://github.com/Randozart/briev-lang).

No Rust, no TypeScript, no Python in the harness. Bash is build plumbing only.
The harness is a native binary compiled by `brievc`.

This is a deliberate stress test of the Briev language and a vehicle for
learning agentic software engineering: every layer — JSON, HTTP/1.1, SSE, the
model client, the tool loop — is ours, in Briev. The one exception is TLS, which
an external local relay terminates ([docs/tls-relay.md](docs/tls-relay.md)).

## Status

Phase 0 complete: scaffold, toolchain pin, a compiling CLI, and a passing test.

See [ROADMAP.md](ROADMAP.md) for the plan and [DESIGN.md](DESIGN.md) for the
architecture.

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
src/            harness source (Briev)
  codebender.bv   entry point / CLI dispatch
  agent/          turn loop, session, prompt, protocol
  model/          model client, SSE, streaming assembly
  net/            http client, sse framing, dns (optional)
  tools/          read, write, edit, bash, glob, grep
  util/           bytes, hex, base64, bigint
tests/          *.bv tests with .golden stdout pins
scripts/        build / test / pin-check (bash plumbing)
docs/           stdlib gaps and supporting notes
toolchain.toml  pinned Briev compiler revision
```

## Principle

The harness never carries a private copy of a Briev stdlib module. Gaps are
fixed upstream and consumed through the pin. See
[docs/stdlib-gaps.md](docs/stdlib-gaps.md).
