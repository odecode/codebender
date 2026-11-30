# Borrowed concepts

A catalog of mechanisms observed in the eleven harnesses studied in
*Harness Engineering* (arXiv:2609.00006) plus the four we inspected directly on
this machine (Claude Code, Codex, OpenCode, VITRIOL/Officina). Disposition is
ours: **Adopt** (take it), **Adapt** (take it, reshaped), **Defer** (real, not
yet), **Skip** (deliberately not).

## Loop and turn management

| Concept | Source | Disposition | Note |
|---|---|---|---|
| Linear while-loop | Mini-SWE, all | Adopt | Boring on purpose. |
| Middleware turn policies | Mistral Vibe | Defer | Adopt once we have 3+ orthogonal policies. |
| Cheap caps (malformed-response cap, wall-clock) | Mini-SWE, Claude, Codex | Adopt | A dozen lines; the floor. |
| Cheap stuck detection (identical-call hash → ask) | OpenCode | Adapt | Counter + permission ask, nothing more. |
| Five-scenario StuckDetector | OpenHands | Skip | Platform-tier investment, no evidence of payoff. |

## Tools

| Concept | Source | Disposition | Note |
|---|---|---|---|
| Start with a single bash tool | Mini-SWE | Adopt | Add tools only against observed failures. |
| Exact unique-substring edit + Unicode/whitespace canonicalization | Pi, Claude | Adopt | Highest accuracy lever. |
| Byte-fidelity overlay for edits | Pi | Adopt | Preserve exact bytes outside the match. |
| Fuzzy-cascade edit | OpenCode, Hermes | Adapt | Per-model; for weaker/local models. |
| `apply_patch` grammar-constrained DSL | Codex | Adapt | A per-model dialect option. |
| LLM edit-fixer subcall | Gemini CLI | Defer | Repair a failed match with a model. |
| RelativeIndenter | Aider | Defer | Best fix for indentation-sensitive matching. |
| Deferred / BM25 tool loading | Claude, Codex, Hermes | Defer | Only above ~15 tools. |
| Typed tool registry / router | Codex | Adopt | Adapted to our tool set. |
| 1:1 SaaS-API tool wrapping | — | Skip | Anti-pattern (Rec. 17). |

## Retrieval and context

| Concept | Source | Disposition | Note |
|---|---|---|---|
| ripgrep / glob / tree-sitter retrieval | all | Adopt | Deterministic. |
| Repo map (tree-sitter graph ranking) | Aider | Adapt | Deterministic, no embeddings. |
| Vector-embedding code RAG | 0/11 | Skip | Anti-pattern (Rec. 8, 16). |
| Hierarchical Markdown context files + JIT injection | all 11 | Adopt | AGENTS.md/CLAUDE.md discovery. |
| Skills (SKILL.md) as capability templates | 9/11 | Adopt | Prefer over MCP for capabilities. |
| SQLite FTS lexical memory | Hermes | Defer | If we need durable facts. |

## Compaction and memory

| Concept | Source | Disposition | Note |
|---|---|---|---|
| Threshold compaction + verbatim recent tail | Claude, Gemini | Adopt | Fixed buffer below the window. |
| Incremental (anchored) summary merge | Pi, OpenCode | Adopt | Never re-summarize from scratch. |
| Reactive compaction on overflow | Mistral Vibe, OpenHands | Adopt | Same routine, error-triggered. |
| Post-compaction file restore | Claude | Adopt | Re-inject touched files. |
| zstd JSONL rollouts + SQLite index | Codex | Adapt | We use JSONL sessions. |

## Model layer

| Concept | Source | Disposition | Note |
|---|---|---|---|
| Provider-neutral core | OpenCode | Adopt | Our position, per D2. |
| Per-model metadata table (dialect, cache, thinking) | OpenCode, Pi, Hermes | Adopt | First-class module. |
| Per-model tool dialect swap | OpenCode | Adopt | Strongest cross-model idea. |
| Declarative provider profiles | Hermes | Adapt | Config, not code. |

## Safety

| Concept | Source | Disposition | Note |
|---|---|---|---|
| Three-mode PLAN / DEFAULT / YOLO | Gemini CLI | Adopt | Human triage model. |
| Policy-as-code rules file | Codex (execpolicy) | Adopt | Adapted: a data file, not imperative. |
| Hardline floor under YOLO | Hermes | Adopt | Some patterns survive bypass. |
| OS sandbox (Landlock/seccomp/bwrap) | Codex, Gemini | Defer | Needed for unattended use. |
| Hook events (PreToolUse, etc.) | Claude | Adapt | A subset, as policy points. |
| Last-match-wins permission rulesets | OpenCode | Adopt | Simple and predictable. |

## Architecture and integration

| Concept | Source | Disposition | Note |
|---|---|---|---|
| Client/server split | OpenCode | Adopt | JSONL over stdio first; HTTP later. |
| Typed event protocol | Codex | Adopt | Our JSONL event schema. |
| JSONL extension RPC | Pi | Adopt | How extensions attach. |
| Git worktrees for isolation | Claude, OpenCode | Adopt | One per ticket/branch. |
| Snapshots for revert | OpenCode | Adopt | Git-based. |
| ACP server | 6/11 | Defer | Makes us consumable by IDEs/hosts. |
| MCP for external integrations | 8/11 | Defer | Integrations only, never core. |
| Sub-agents / multi-agent | — | Defer | Not an accuracy lever (Rec. 12). |
| Meta-harness orchestration | Omnigent | Skip | Out of scope. |
| Agent frameworks (LangChain et al.) | 0/11 | Skip | Anti-pattern (Rec. 15). |
| LSP integration | OpenCode | Defer | Useful later for edit quality. |

## The short list

If we adopt only five things beyond a linear loop, they are: **exact-substring
edit with canonicalization**, **deterministic retrieval (no RAG)**,
**AGENTS.md hierarchy + JIT**, **threshold compaction with incremental merge**,
and a **per-model metadata table**. Those are the levers with evidence behind
them.
