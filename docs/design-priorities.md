# Codebender — design priorities and tradeoffs

**Status: draft for discussion.** This document decides *what we optimize for and
what we knowingly give up*. It is the "why" behind `DESIGN.md`.

Sources: the OpenCode session *"Claude Code npm source"* (the harness comparison
and the code-performance analysis), `~/harness-compare/{ARCHITECTURE,ASSESSMENT}.md`,
and the paper *Harness Engineering: Anatomy, Architecture, and Evolution of
Coding Agents* (Barbaste et al., arXiv:2609.00006, July 2026), a source-code study
of eleven production harnesses (Claude Code, Codex CLI, Gemini CLI, Mistral Vibe,
OpenHands, Aider, Mini-SWE-Agent, Hermes, Pi, OpenCode, OpenClaw).

---

## 1. The uncomfortable headline

On **pure code-writing accuracy**, the evidence says: **the model is most of the
outcome; the harness is a multiplier, and only a handful of harness surfaces
actually touch the number.** The paper's own conjecture is that a ~90-line
minimum viable harness on a frontier model would match Mini-SWE-Agent's
SWE-Bench numbers, and that going beyond them is primarily a *model* question.

Most of a production harness's code mass — sandboxing, permission UX, TUI,
transports, MCP catalogs, plugin marketplaces — buys *production readiness*, not
capability. That is not an argument against building it. It is an argument for
being **deliberate about what we spend effort on**, and for **measuring** instead
of guessing.

Codebender has a genuine conflict here that the paper does not: two of our three
purposes (stress-test Briev, learn agentic SE) push us to build layers the paper
says are not accuracy levers. We accept that consciously and keep the two goals
separated.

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

## 3. Codebender's purpose hierarchy

When goals conflict, this is the order that resolves them:

1. **A harness we like and fully control.** Own the whole stack. No borrowed
   abstractions we cannot see through.
2. **Stress-test Briev.** Build real systems in it; find and fix gaps upstream.
3. **Learn agentic software engineering.** Measure, iterate, keep what works.

Constraint that shapes everything: **Briev only, zero third-party runtime
deps.** Bash is build plumbing, not the harness.

## 4. Priorities, in build order

| # | Priority | Leverage | Notes |
|---|---|---|---|
| P1 | Model access (client + streaming) | prerequisite | OpenAI-compatible first; OpenRouter, then local. |
| P2 | Edit tool with exact-substring contract | **highest accuracy lever** | Plus a per-model metadata table. |
| P3 | Deterministic retrieval: read/glob/grep | high | No embeddings, ever. |
| P4 | Context: AGENTS.md discovery + compaction | high | Design the transcript for compaction from day one. |
| P5 | Linear, bounded turn loop | medium | Boring on purpose. |
| P6 | Safety: 3-mode approval, policy-as-code | unmeasured | Needed for unattended use, not for accuracy. |
| P7 | JSONL interface + sessions | enables measurement | The contract for any front end. |
| P8 | Briev exercise layers (crypto, DNS, TLS, HTTP) | **our goal, not an accuracy lever** | Necessary for P1; also the language stress test. |

Note the ordering tension: P8 is a *dependency* of P1 (hosted APIs need TLS), yet
P8 is explicitly **not** an accuracy lever. This is the core tradeoff of the
project and it should be a conscious choice, not an accident.

## 5. Tradeoffs we are making

1. **Briev-only over time-to-working.** We accept a slower start, higher risk,
   and building TLS/DNS/HTTP ourselves. We gain ownership, an ~1000× smaller
   footprint than the 200–400 MB incumbents, and a real language stress test.
2. **Own the transport over shelling out to `curl`/`openssl`.** More Briev
   exercised; no external runtime dependency; but TLS 1.3 is the highest-risk
   item in the project. (Decided: native.)
3. **Provider-neutral over vendor-coupled.** We take OpenCode's position: a
   provider-neutral core with a per-model conditioning table, not Claude
   Code/Codex's co-designed coupling.
4. **Single-agent over multi-agent.** Per the evidence. Multi-agent is deferred
   until we can name a breadth-first task that needs it.
5. **Minimal tool surface over a rich one.** bash + read/write/edit + grep/glob
   first; add only against an observed failure.
6. **Contracts everywhere over raw velocity.** Briev requires `[pre][post]`; we
   treat the prover as a design partner. Cost: more upfront thought.
7. **Measurement over feature count.** We will build a small task suite from our
   own repos, scoring pass rate, **edit-apply failure rate**, turns/task,
   tokens/turn — or we are guessing.
8. **Keep the accuracy core separable from the Briev exercise.** So we can
   measure the core without the transport mass confusing the picture.

## 6. What we borrow from each harness

- **Claude Code** — prompt/tool-description craft; compaction below a fixed
  buffer with post-restore; CLAUDE.md-style discovery; hooks as policy points.
- **Codex** — policy-as-code (execpolicy), typed protocol, OS sandbox, the patch
  DSL edit contract, deferred/BM25 tool loading.
- **OpenCode** — provider-neutral model layer; **per-model tool dialect swap**;
  client/server split; LSP and snapshots.
- **Pi** — minimal core, per-model compat flags, byte-fidelity edit overlay with
  Unicode/whitespace canonicalization, JSONL extension surface.
- **Hermes** — declarative provider profiles, BM25 tool bridging, a hardline
  safety floor that survives YOLO mode, SQLite FTS for memory.
- **Mini-SWE-Agent** — the linear loop and the "measure before you build"
  discipline.
- **Gemini CLI** — the LLM edit-fixer subcall; PLAN/DEFAULT/YOLO modes.
- **Aider** — RelativeIndenter (relative-indentation markers for
  indentation-sensitive matching).

## 7. Architecture implications

- Keep the loop **linear and boring**; introduce composable policies only when we
  have three or more.
- **The transcript is the state.** Design it for compaction, replay, and exact
  tool-result reproduction from the start.
- **Tools are pure functions** of `(args, cwd)` → result. Retrieval is
  deterministic. This keeps testing and replay honest.
- **Per-model metadata is a first-class module**, not scattered conditionals.
- **Separate the accuracy core from the transport/exercise layers** in the
  module tree, so each can be measured and reasoned about alone.

## 8. Open decisions (need your input)

- **D1 — Purpose priority.** Is Briev stress-testing *co-equal* with harness
  quality (build TLS ourselves, accept the cost), or *subordinate* (get the loop
  working first, treat transport as a later exercise)? This is the biggest fork.
- **D2 — "A harness just how you like it."** What specifically do you want that
  the incumbents do not? This is purpose #1 and I cannot infer it.
- **D3 — Measurement.** Commit to a small eval suite in v1, or defer?
- **D4 — Edit contract.** Exact-substring only, or fuzzy cascade from the start
  (we may run weaker local models later)?
- **D5 — Safety posture.** Three-mode approval (PLAN/DEFAULT/YOLO) now, or
  minimal until the loop works?
