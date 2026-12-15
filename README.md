# codebender

A coding agent harness, written entirely in [Briev](https://github.com/Randozart/briev-lang).

No Rust, no TypeScript, no Python in the harness. Bash is build plumbing only.
The harness is a native binary compiled by `brievc`.

This is a deliberate stress test of the Briev language and a vehicle for
learning agentic software engineering: every layer — JSON, HTTP/1.1, SSE, the
model client, the tool loop — is ours, in Briev. The one exception is TLS, which
an external local relay terminates ([docs/tls-relay.md](docs/tls-relay.md)).

## Status

**Phases 0–5 are complete** on Briev. The current compiler revision is recorded in `toolchain.toml`.

- **0 — scaffold.** Toolchain pin, the `version`/`help`/`argv` CLI, and the test harness.
- **1 — network core.** The HTTP/1.1 client and SSE framing, added upstream and consumed through the pin.
- **2 — TLS relay.** `scripts/relay.sh` supervises an external relay; the harness speaks plain HTTP to loopback.
- **3 — model client and event protocol.** `src/model/openai.bv` (non-streaming chat), `src/model/stream.bv` (SSE delta assembly), `src/model/stream_live.bv` (incremental SSE over a socket, pull API), and the JSONL event contract `src/agent/protocol.bv`.
- **4 — agent loop and minimal client.** `src/agent/loop.bv` (the turn loop, with a pull/step API), the six tools, prompt assembly, session persistence, and the `run` / `chat` client (`src/client.bv`, `src/agent/render.bv`). Events render as readable text; `--json` emits the raw JSONL.
- **5 — interactive TUI.** `src/agent/tui.bv` — a full-screen streaming transcript with inline tool activity, over the pull/step API, with a pure frame builder (golden-testable headlessly) and a thin raw-mode key loop over `src/agent/term.bv`. `codebender tui`; a pipe degrades to plain frames. See [docs/phase5-tui.md](docs/phase5-tui.md).

Next is **Phase 6** — hardening, performance, evaluation. See
[ROADMAP.md](ROADMAP.md) for the plan and [DESIGN.md](DESIGN.md) for the
architecture.

## Prerequisites

- **Rust / cargo** and a C toolchain (`clang`/LLVM) to build the Briev compiler.
- The **pinned Briev checkout** — repo, branch, and commit in
  [`toolchain.toml`](toolchain.toml). The build scripts resolve it at
  `../briev-synced-main` by default.
- **System OpenSSL libcrypto** for PKCE and identity verification (Ubuntu/Debian build package `libssl-dev`).
- Live model calls use **stunnel** and either a provider API key or a ChatGPT account that permits plan sharing.

## Build

```bash
# 1. Fetch the pinned Briev checkout (the repo/branch/commit from toolchain.toml)
#    and build the compiler. Do this once per pin.
repo=$(sed -n 's/^repo[[:space:]]*=[[:space:]]*"\([^"]*\)"/\1/p' toolchain.toml)
commit=$(sed -n 's/^commit[[:space:]]*=[[:space:]]*"\([^"]*\)"/\1/p' toolchain.toml)
git init ../briev-synced-main
git -C ../briev-synced-main fetch --depth 1 "$repo" "$commit"
git -C ../briev-synced-main checkout --detach FETCH_HEAD
(cd ../briev-synced-main && cargo build --release --bin brievc)

# 2. Confirm the checkout matches the pin, then build the harness.
scripts/pin-check.sh
scripts/build.sh            # -> build/codebender

./build/codebender version  # smoke
```

Toolchain paths are overridable: `BRIEVC`, `BRIEV_STDLIB_PATH`, `BRIEV_ROOT`.

## Run

```bash
./build/codebender help
```

### Continue with ChatGPT

Start the relay with the checked-in configuration, then open the link printed by
`login` in a browser on the same machine. OpenAI will ask you to authorize
Codebender and share access to your plan. Account and workspace settings
determine which models you can use. [OpenAI sign-in guide](https://developers.openai.com/siwc/token-sharing-open-source/sign-in)

```bash
CODEBENDER_RELAY_CONF="$PWD/scripts/relay.conf.example" scripts/relay.sh start
./build/codebender login
./build/codebender tui
```

In the TUI, press **Ctrl-P** or type **/model** and press Enter. Use the arrow
keys to highlight an available subscription model, then press Enter to select it
or Esc to cancel. The next message uses your selection in the same conversation.
Codebender remembers the model for future TUI launches under this profile.
An explicit `--model` takes precedence on startup. For `run`, `chat`, or
`serve`, use `models` to list IDs and pass the desired ID via `--model`. The
bare `model` command prints the effective model and `model <id>` saves one, so
a front end (the mobile companion) and the TUI share the same per-profile
selection.

If you already run a custom relay, add the `[openai]` and `[openai-auth]` stanzas from
`scripts/relay.conf.example` to its configuration and restart it. Sign-in
receives the browser callback on `127.0.0.1:1455`. The verified TLS relay
connects port 8445 to `auth.openai.com` and port 8444 to `api.openai.com`.

Use `login-status` to inspect the selected local profile and `logout` to
revoke its renewable session and clear its tokens. To use a second account
or workspace, set `CODEBENDER_CHATGPT_PROFILE` to a distinct name before
signing in and before running commands for that account. The default profile
is `default`. Codebender stores profiles under `~/.codebender-chatgpt/` with
owner-only permissions. Each profile retains its client registration after
logout. You can also disconnect Codebender in ChatGPT Settings.

### Live model (needs the relay and a key)

```bash
scripts/relay.sh start                    # stunnel: loopback 8443 -> openrouter.ai
export CODEBENDER_API_KEY=sk-or-...       # bearer token; keep it out of logs

./build/codebender run --prompt "explain src/agent/loop.bv"   # one turn
./build/codebender chat                    # one turn per stdin line
./build/codebender serve                   # JSONL events over stdio (for scripts / front ends)
./build/codebender tui                     # full-screen TUI
```

The relay config is `~/.config/codebender/relay.conf` (see
`scripts/relay.conf.example`). Endpoint overrides: `CODEBENDER_RELAY_PORT`,
`CODEBENDER_CONNECT_HOST`, `CODEBENDER_HOST`, `CODEBENDER_PATH`.

### The TUI

```bash
./build/codebender tui
```

- **On a terminal:** full-screen; raw mode; the transcript streams assistant
  text as it arrives, with tool calls/results inline; a status line shows the
  model, session, step and token counts. Use Up/Down to scroll, Ctrl-T to toggle compact/full
  view, and Ctrl-C or Ctrl-D to quit. The terminal is restored on every exit path.
- **Through a pipe / in tests:** degrades to plain, deterministic frames (no raw
  mode, fixed size).
- Rendering is a **pure function of state**, so frames are golden-testable
  headlessly. Details: [docs/phase5-tui.md](docs/phase5-tui.md).

### Offline (no network, no key)

Use `--scripted <path>` to drive a turn from a canned SSE body:

```bash
./build/codebender run  --prompt hi --scripted tests/fixtures/serve/text.jsonl
./build/codebender tui  --scripted tests/fixtures/serve/text.jsonl
```

### Output modes

- default — readable text (`[assistant] …`, `[turn_end] …`);
- `--json` (alias `--raw`) — the raw JSONL event stream, one object per line.

### Sessions

`--session <id>`: a bare id resolves to `~/.codebender/sessions/<id>.jsonl`
(created on first use); a path is used verbatim. The verbatim wire log sits
beside it as `<session>.wire.jsonl`.

## Tests

```bash
scripts/test.sh                       # all tests (serial)
scripts/test.sh -j                    # parallel (bounded by min(nproc, 4))
scripts/test.sh tests/tier1/tui.bv    # one test
```

A test path compiles **only that file and its imports**, so the fast inner loop
is `brievc check <file>` (~7 s) or a single-file test; run the full suite once,
before committing.

### Optional smoke repeats

At the Codebender root, `test_run` with `{"suite":"smoke"}` executes
`scripts/test.sh tests/tier1/smoke.bv` and reports the observed exit code,
output and `recorded` flag. `test_lookup` takes the same arguments and never
runs tests. Only `decision: reuse` allows skipping an **optional** repeat;
cite the previous run ID rather than claiming a new run. `wait` means another
operation holds the checkout lock. Neither tool covers the full suite, replaces
required checks, or observes commands run separately through `bash`.

This Linux pilot assumes a quiet, trusted checkout, stable host libraries and
the default sibling Briev checkout. It runs with a fixed system PATH, C locale
and HOME. It uses GNU find/tar, Bash and sha256sum to fingerprint the checkout
(except root `.git` and generated `target/`), compiler, stdlib and system tool
binaries. Symlinks, nested repositories, incomplete discovery, more than 20,000
entries or over 256 MiB disable reuse. The private disposable record lives at
`$HOME/.codebender-smoke-<checkout digest>`; deleting it forces a miss.
Only runs with matching before/after snapshots can be recorded. Edits reverted
mid-run or external changes outside these inputs cannot be detected.

## Android client

See [Codebender for Android](mobile/README.md) to build the app and pair it with the Linux companion.

## Layout

```
src/
  codebender.bv     entry point / CLI dispatch (run / chat / serve / tui)
  agent/            turn loop, event protocol, session, TUI, terminal, audit, bounded execution
  model/            OpenAI-compatible client, streaming (SSE) assembly, live socket client
  tools/            read, write, edit (str_replace), glob, grep, bash
mobile/             standalone Android client and Linux HTTPS companion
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
