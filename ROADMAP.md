# codebender — roadmap

Phases are ordered by dependency, not by visible progress. Each phase ends
with a concrete acceptance check; a phase is not "done" until that check
passes on the pinned toolchain.

> **Two co-equal tracks** (see [docs/design-priorities.md](docs/design-priorities.md), D1).
> **Track A** is the accuracy core (model, edit, retrieval, context, loop).
> **Track B** is the Briev exercise stack: the HTTP/1.1 client and the SSE
> parser. **TLS is an external relay** (D7, [docs/tls-relay.md](docs/tls-relay.md));
> the TLS crypto is descoped. Track B is also a dependency of Track A's model
> client. Phases 1–2 are Track B; phases 3–5 are Track A. They may proceed in
> parallel.

## Phase 0 — Scaffold ✅ (2026-11-29)

Repo, toolchain pin, build/test scripts, a compiling CLI (`version`/`help`/`argv`),
and a passing golden test.

**Acceptance:** `scripts/build.sh && ./build/codebender version` prints the version;
`scripts/test.sh` passes. ✅

## Phase 1 — Network core (Track B)

- `net/http_client.bv` — HTTP/1.1 request writer; response parser with
  `Content-Length` and `Transfer-Encoding: chunked`; redirects; connects to a
  configurable `host:port` (the relay, or a local model server).
- `net/sse.bv` — incremental Server-Sent Events framing (`data:`, `event:`,
  `[DONE]`), so the model stream is parsed as it arrives.
- `net/dns.bv` — *optional.* Resolver over `/etc/resolv.conf` + UDP. Not needed
  while the relay resolves names; kept as an exercise.

**Acceptance:** fetch `http://` from our own server (`std/net/http_server.bv`) and
parse a chunked response; parse a scripted SSE stream incrementally.

## Phase 2 — TLS relay (Track B, small)

- Wire the relay per [docs/tls-relay.md](docs/tls-relay.md); base-URL handling so
  a provider is just `http://127.0.0.1:<port>`.
- A **wrapper script** starts and supervises the relay (D9); the harness never
  manages it.
- Fail with a clear message when the relay port is closed.

**Acceptance:** a GET through `127.0.0.1:8443` returns the provider's model list,
from both `curl` and the Briev client.

## Phase 3 — Model client and event protocol (Track A)

- `model/openai.bv` — OpenAI-compatible `POST /v1/chat/completions` with
  `tools`, `stream: true`.
- `model/stream.bv` — assemble SSE deltas into one assistant message; accumulate
  tool-call fragments by index.
- `agent/protocol.bv` — the JSONL event contract, defined **now** (D6) so the
  client can attach without re-plumbing.

**Acceptance:** against a scripted local SSE server, reconstruct a text reply
and a tool call byte-for-byte. Then a live OpenRouter call.

## Phase 4 — Agent loop, tools, minimal client (Track A)

- `agent/loop.bv` — the turn loop ([DESIGN.md §3](DESIGN.md)).
- `agent/prompt.bv` — system prompt assembly (tool docs, repo context, rules).
- `tools/{read,write,edit,bash,glob,grep}.bv` — the first tool set, each a pure
  `(args, cwd) → result` function. The edit tool is `str_replace`, exact +
  fail-fast, with a stubbed cascade (D4, [docs/edit-contract.md](docs/edit-contract.md)).
- `agent/session.bv` — transcript persistence (JSONL), resume. The resume half
  is wired into every client (issue #81): `run` / `chat` / `serve` / `tui` load
  an existing `--session` transcript at start and continue it; an absent file
  starts empty. Evidence: [docs/2026-12-11-session-resume.md](docs/2026-12-11-session-resume.md).
- Context: AGENTS.md discovery, and compaction using OpenCode's thresholds (D8,
  [docs/compaction.md](docs/compaction.md)).
- A **minimal client**: `codebender chat` prints events as readable text, so we
  can watch the loop work while building (D6).

**Acceptance:** a scripted model drives a real edit of a real file and the
result matches a golden transcript; `chat` shows a live turn.

## Phase 5 — Interactive TUI (Track A) ✅ (2026-12-03)

- A Briev TUI (raw mode, ANSI, tty): a **streaming transcript** and **visible tool
  activity** — v1 scope (D10). Diff view, session browser, and a model picker come
  later; early development uses a single model.
- `cli.bv` — `run` / `chat` / `serve`, session ids, `--json` output.
- Session storage under `~/.codebender/sessions/`.
- `src/agent/tui.bv` (issue #53): a pure frame builder
  (`render_frame` / `render_frame_plain`) over a `TuiState`, plus a thin I/O loop
  (`tui_drive`) that pulls the #49 step API so deltas render as they arrive. The
  `tui` subcommand degrades to plain, deterministic frames when stdout is not a
  terminal. Detail and evidence: [docs/phase5-tui.md](docs/phase5-tui.md).

**Acceptance:** `codebender run --prompt "..."` streams a well-formed JSONL
transcript end-to-end, and the TUI renders a live session. ✅
(`run --json` validated line-by-line with `jq`; the TUI's live-render property
and frames are pinned by `tests/tier1/tui.bv` + `.golden`.)

## Phase 6 — Hardening, performance, evaluation

- Context management: truncation, summarization, token accounting.
- Safety: the minimal floor is in place and audited across the whole tool
  surface (issue #72) — a verbatim audit log (`<session>.audit.jsonl`),
  bounded execution (timeouts, output caps), and a hardline floor. Coverage
  table and known gaps: [docs/safety-floor.md](docs/safety-floor.md). The
  three-mode approval model is deferred (D5).
- Performance: profile JSON, socket reads, string building.
- Evaluation: a small task suite run against the harness and against
  opencode/codex for comparison. Landed as `eval/` + `scripts/eval.sh`
  (issue #71): three deterministic tasks with byte-exact checkers, a runner
  that records success/turns/tokens/wall/peak-RSS, a seeded-regression
  self-test, and a cross-harness comparison. Evidence:
  `eval/results/2026-12-07-*`.

**Acceptance:** a benchmark table we trust, and a task suite that catches
regressions.
