# Codebender — design priorities and tradeoffs

This document decides *what we optimize for and what we knowingly give up*. It
is the "why" behind `DESIGN.md`.

Sources: the OpenCode session *"Claude Code npm source"* (the harness comparison
and the code-performance analysis), `~/harness-compare/{ARCHITECTURE,ASSESSMENT}.md`,
and the paper *Harness Engineering: Anatomy, Architecture, and Evolution of
Coding Agents* (Barbaste et al., arXiv:2609.00006, July 2026), a source-code study
of eleven production harnesses (Claude Code, Codex CLI, Gemini CLI, Mistral Vibe,
OpenHands, Aider, Mini-SWE-Agent, Hermes, Pi, OpenCode, OpenClaw).

**Decided (2026-11-29):**
- **D1 — Purpose priority: co-equal.** Harness quality and Briev stress-testing
  are both first-class. Track B (the transport stack) is on the critical path,
  not deferred.
- **D2 — What we want: minimal and fast, with OpenCode-like UX and sensible
  defaults.** Small memory footprint and efficient execution are first-order
  design constraints, not optimizations to add later.
- **D3 — Measurement: deferred.** Build the eval suite once there is a loop to
  measure. Until then, design for measurement but do not build it.
- **D4 — Edit contract: exact first, cascade later (2026-11-30).** Implement
  `str_replace` with exact match + canonicalization and **fail-fast** for cloud
  models. The matcher is an ordered pipeline with fuzzy stages stubbed; a
  per-model table selects dialect and cascade depth. Detail:
  [docs/edit-contract.md](edit-contract.md).
- **D5 — Safety: minimal, full-access (2026-11-30).** The tool is intended to run
  with full system access to do arbitrary computer tasks. No approval prompts, no
  OS sandbox for now. Keep three cheap things regardless: a verbatim audit log,
  bounded execution (timeouts, output truncation), and a small hardline floor we
  can grow. The three-mode approval model (PLAN/DEFAULT/YOLO) is deferred.
- **D6 — UX: early, as a development instrument (2026-11-30).** The OpenCode-like
  UX is how we test, inspect, and improve the system, so it is not end-of-project
  polish. Define the JSONL event protocol in Phase 3, land a minimal client when
  the loop works (Phase 4), and make the interactive TUI a first-class phase
  (Phase 5). The TUI is Briev (raw mode, ANSI, tty).
- **D7 — TLS is external (2026-11-30).** We do **not** handroll TLS 1.3. A local
  TLS relay (`stunnel`/`socat`) terminates TLS; Briev speaks plain HTTP/1.1 to
  `127.0.0.1`. This drops the TLS crypto (SHA-256, HMAC, HKDF, AES-GCM, X25519,
  X.509/ASN.1) from the roadmap entirely. See
  [docs/tls-relay.md](tls-relay.md).
- **D8 — Compaction thresholds: borrow OpenCode's (2026-11-30).** Compact at
  `window − max(15%·window, 16k)`; keep a **15,000-token** verbatim tail; assume
  a 200k window when unknown; merge summaries incrementally; on overflow re-aim
  at 85/70/50/35% of the rejected size. Do not invent our own. See
  [docs/compaction.md](compaction.md).
- **D9 — Relay lifecycle: a wrapper script (2026-11-30).** A script starts and
  supervises the TLS relay. The harness never manages it — it should not own a
  security component. The harness fails clearly when the relay port is closed.
- **D10 — TUI v1 scope (2026-11-30).** The first TUI shows a **streaming
  transcript** and **tool activity**, nothing more. One model is used throughout
  early development, so no model picker yet. A diff view, session browser, and
  multi-model support come later.

---

## 1. The uncomfortable headline

On **pure code-writing accuracy**, the evidence says: **the model is most of the
outcome; the harness is a multiplier, and only a handful of harness surfaces
actually touch the number.** The paper's own conjecture is that a ~90-line
minimum viable harness on a frontier model would match Mini-SWE-Agent's
SWE-Bench numbers, and that going beyond them is primarily a *model* question.

Most of a production harness's code mass — sandboxing, permission UX, TUI,
transports, MCP catalogs, plugin marketplaces — buys *production readiness*, not
capability.

Codebender has a conflict the paper does not: two of our three purposes
(stress-test Briev, learn agentic SE) push us to build layers the paper says are
**not** accuracy levers. We have chosen to build them anyway (D1), consciously —
with one exception, TLS, which we outsource to an external relay (D7) — and to
keep the two goals separable so the accuracy core can still be reasoned about and
measured on its own.

## 2. The levers that actually move code accuracy

Ranked by evidence strength (paper Observations 2, 4, 5, 7, 9 and Recs. 1–8):

1. **Edit-tool contract matched to the model tier.** Exact unique-substring
   replacement for frontier models; a fuzzy cascade for weaker/open models;
   **never line numbers** (models drift on them). Called "one of the most
   important determinants of code-modification accuracy."
2. **Deterministic retrieval.** ripgrep/glob/tree-sitter/filesystem. **0 of 11
   systems use vector embeddings for code.** Code changes minute-to-minute;
   structure beats similarity.
3. **Hierarchical Markdown context files.** All 11 converged on
   AGENTS.md/CLAUDE.md-style auto-discovery. Top-level near the system prompt;
   nested files injected just-in-time when a tool touches that subtree.
4. **Compaction quality.** Threshold-triggered below the context window, verbatim
   recent tail, **incremental** summary merging (not from-scratch), and the same
   routine fired reactively on overflow.
5. **Tool-count discipline.** Start with bash alone; add tools only against
   observed failures; deferred/BM25 tool loading above ~15 tools.
6. **Per-model conditioning.** Cache breakpoints, thinking budget, reasoning
   effort, edit dialect — a maintained metadata layer, paid once. OpenCode's
   per-model tool dialect is the cleanest expression.
7. **Loop shape: linear is fine.** Sophistication does not predict results.
   Adopt middleware only at 3+ orthogonal turn policies.
8. **Not multi-agent.** ~15× tokens; not an accuracy lever. Add only for a
   concrete breadth-first exploration phase.

## 3. Purpose hierarchy

1. **A harness we like and fully control.** Own the whole stack. No borrowed
   abstractions we cannot see through.
2. **Stress-test Briev.** Build real systems in it; find and fix gaps upstream.
3. **Learn agentic software engineering.** Measure, iterate, keep what works.

1 and 2 are **co-equal** (D1). When they conflict, prefer the choice that keeps
both honest rather than silently dropping one.

## 4. Operating principles (from D2)

These are non-negotiable design constraints, applied from the first module:

- **Small footprint.** Target a binary and idle RSS orders of magnitude below the
  200–400 MB incumbents. No heavyweight dependencies (we have none). Prefer
  compact data structures and bounded buffers.
- **Efficient execution.** Stream, do not buffer twice. Parse SSE incrementally.
  Build strings with a builder or arena, never repeated concatenation. Avoid
  redundant copies of the transcript.
- **Bounded memory everywhere.** Tool-output truncation, compaction, per-turn
  caps. A harness that can grow without bound is a bug.
- **Sensible defaults.** It should work out of the box with no configuration.
  Configuration exists to change behavior, not to make it function.
- **OpenCode-like UX.** The eventual interaction model should feel like OpenCode:
  sessions, visible tool activity, clear permissions, a model picker — without
  its front-loaded setup burden. Headless JSONL is the substrate; the UX is a
  client on top of it.

## 5. Priorities: two co-equal tracks

Because D1 makes the transport first-class, the work is two tracks, not one
sequence. They share the interface (JSONL events) and the model layer.

**Track A — the accuracy core** (the paper's levers):
| # | Priority | Notes |
|---|---|---|
| A1 | Model client + streaming | OpenAI-compatible; OpenRouter, then local. |
| A2 | Edit tool: `str_replace`, exact + fail-fast | Highest accuracy lever. Cascade stages stubbed; per-model dialect. (D4) |
| A3 | Deterministic retrieval: read/glob/grep | No embeddings, ever. |
| A4 | Context: AGENTS.md discovery + compaction | Design the transcript for compaction from day one. |
| A5 | Linear, bounded turn loop | Boring on purpose. |
| A6 | JSONL interface + sessions | The contract for any front end. Define early. (D6) |
| A7 | Interactive TUI (OpenCode-like) | The development instrument: watch, inspect, decide. Briev. (D6) |
| A8 | Safety: minimal now, 3-mode later | Full-access is the intended mode; keep audit log + caps + floor. (D5) |

**Track B — the Briev exercise stack** (our goal; also a dependency of A1):
| # | Priority | Notes |
|---|---|---|
| B1 | HTTP/1.1 client | Chunked + Content-Length. Briev owns request framing and SSE. |
| B2 | SSE parser | Incremental; the model stream. |
| B3 | DNS resolver (optional) | `/etc/resolv.conf` + UDP. Not needed when a relay resolves. |

**Track B is not** a TLS stack. TLS is an external relay (D7); the TLS crypto
(SHA-256, HMAC, HKDF, AES-GCM, X25519, X.509/ASN.1) is descoped. See
[docs/tls-relay.md](tls-relay.md).

A1 depends on B1–B2 for hosted providers (through the relay). Track B is **not**
an accuracy lever; it is measured against Briev's capability, not against
edit-apply rate.

## 6. Tradeoffs we are making

1. **Briev-only over time-to-working.** Slower start, higher risk, building
   DNS/HTTP ourselves. We gain ownership, a ~1000× smaller footprint, and a real
   language stress test.
2. **Outsource TLS, own the rest.** We do not handroll TLS 1.3 (D7): a local
   `stunnel`/`socat` relay terminates it, and Briev speaks plain HTTP/1.1 to
   loopback. This is our single external runtime dependency. We keep Briev's
   HTTP client and SSE so streaming and the networking exercise survive.
3. **Provider-neutral over vendor-coupled.** OpenCode's position: a
   provider-neutral core with a per-model conditioning table.
4. **Minimal and fast over feature-rich.** Fewer tools, fewer abstractions,
   smaller footprint — even where the paper is silent. (D2)
5. **Single-agent over multi-agent.** Per the evidence; deferred until we can
   name a breadth-first task that needs it.
6. **Minimal tool surface over a rich one.** bash + read/write/edit + grep/glob
   first; add only against an observed failure.
7. **Contracts everywhere over raw velocity.** Briev requires `[pre][post]`; we
   treat the prover as a design partner.
8. **Measurement later, but designed-in now.** (D3) We do not build the eval
   suite yet, but we keep the accuracy core separable and log every model call
   verbatim, so measurement is cheap to add.

## 7. What we borrow from each harness

- **Claude Code** — prompt/tool-description craft; compaction below a fixed
  buffer with post-restore; CLAUDE.md-style discovery; hooks as policy points.
- **Codex** — policy-as-code (execpolicy), typed protocol, OS sandbox, the patch
  DSL edit contract, deferred/BM25 tool loading.
- **OpenCode** — provider-neutral model layer; **per-model tool dialect swap**;
  client/server split; LSP and snapshots; the UX target (D2).
- **Pi** — minimal core, per-model compat flags, byte-fidelity edit overlay with
  Unicode/whitespace canonicalization, JSONL extension surface.
- **Hermes** — declarative provider profiles, BM25 tool bridging, a hardline
  safety floor that survives YOLO mode, SQLite FTS for memory.
- **Mini-SWE-Agent** — the linear loop and the "measure before you build"
  discipline.
- **Gemini CLI** — the LLM edit-fixer subcall; PLAN/DEFAULT/YOLO modes.
- **Aider** — RelativeIndenter (relative-indentation markers for
  indentation-sensitive matching).

## 8. Architecture implications

- Keep the loop **linear and boring**; introduce composable policies only when we
  have three or more.
- **The transcript is the state.** Design it for compaction, replay, and exact
  tool-result reproduction from the start — and for a compact in-memory
  representation (D2).
- **Tools are pure functions** of `(args, cwd)` → result. Retrieval is
  deterministic. This keeps testing and replay honest.
- **Per-model metadata is a first-class module**, not scattered conditionals.
- **Keep Track A and Track B separable** in the module tree, so each can be
  measured and reasoned about alone.
- **Every model call is logged verbatim** (request and raw SSE) so measurement
  (D3) can be added without re-plumbing.

## 9. Open decisions

None. New decisions get a `D#` in the list at the top.

Not decisions, just next work: the tool set beyond the core; the TUI's second
iteration (diff view, session browser, model picker); and enabling the
edit-cascade and compaction-precompute stages when local models arrive.
