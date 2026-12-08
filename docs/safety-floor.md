# The minimal safety floor, audited (issue #72)

Decision **D5** ([design-priorities.md](design-priorities.md)) keeps three cheap
things regardless of the deferred three-mode approval model:

1. a **verbatim audit log**,
2. **bounded execution** (timeouts, output truncation), and
3. a small **hardline floor** we can grow.

This note maps that floor across the whole tool surface (`read`/`write`/`edit`/
`bash`/`glob`/`grep`) and the model path, records what was fixed, and states the
known gaps. It is the deliverable of ticket #72; the three-mode approval model
stays deferred.

## Coverage table

| Surface | Output cap | Timeout | Audit-logged |
|---|---|---|---|
| `read` | 64 KiB default (`READ_DEFAULT_MAX_BYTES`), **1 MiB hard ceiling** (`READ_MAX_BYTES`, added here); paged with `offset`; `truncated` + full size reported | none (local file I/O) | yes — `tool_call` + `tool_result` |
| `write` | n/a — writes bytes; the result is a one-line summary | none (local file I/O) | yes |
| `edit` | one-line summary; an error diagnostic is bounded (≤ 3 candidate lines × 80-byte snippets) | none (local file I/O) | yes |
| `bash` | 64 KiB default (`DEFAULT_MAX_OUTPUT`), **1 MiB ceiling** (`MAX_MAX_OUTPUT`); truncation marker travels with the capture | 120 s default (`DEFAULT_TIMEOUT_MS`), **600 s ceiling** (`MAX_TIMEOUT_MS`); SIGKILL to the whole process group | yes |
| `glob` | 200 matches default (`DEFAULT_MAX_MATCHES`) **and** a **64 KiB byte cap** on the rendered output (`GLOB_MAX_BYTES`, added here) with a marker | none (local walk) | yes |
| `grep` | 200 matches **and** a **2 KiB per-line cap** (`GREP_MAX_LINE_BYTES`) **and** a **64 KiB total cap** (`GREP_MAX_BYTES`, added here), each with a marker | none (local walk) | yes |
| model path | **none per call — known gap** (see below). Across turns the transcript is bounded by D8 compaction | 30 s poll deadline per read (`DEFAULT_READ_DEADLINE_MS`); no total-call cap | yes — `model_call` (verbatim request + raw response) in the audit log, and the D3 wire sidecar |

"Audit-logged" means the call lands in the session's verbatim audit log,
`<session>.audit.jsonl` (see below), before/after it runs.

## What the audit log is now

`src/agent/audit.bv` had the record primitives but **nothing called them**: the
loop dispatched every tool without recording it, so the floor's first pillar was
built but not wired. Issue #72 wires it in:

- `src/agent/loop.bv` derives `TurnConfig.audit_path = <session>.audit.jsonl`
  (no caller change — every session gets one) and, on every turn:
  - records **each model call** (`kind:"model_call"`: the request body and the
    raw response, verbatim) — the main call *and* the compaction summarizer call;
  - records **each tool call** (`kind:"tool_call"`: tool name + verbatim args)
    before it runs, and **its result** (`kind:"tool_result"`: status, truncation
    flag, and the capped captured text) after.
- A failed audit write fails the turn with `cannot write audit log …`, exactly
  like the existing wire-log failure — the safety record is not silently lost.
- The audit log's JSON escaping is now byte-for-byte the harness's canonical
  `protocol.json_quote` / `request.req_quote` (`"`→`\"`, `\`→`\\`, every control
  byte → `\u00XX`), and is built in one sized buffer (linear, not the former
  quadratic `acc + s[i:i+1]`), so recording a large model request stays cheap.

The D3 wire sidecar (`<session>.wire.jsonl`) is retained unchanged: it is the
measurement record. The audit log is the safety record and is self-contained.

## Fixed here

- **glob/grep byte caps (issue #39).** The former "bounded" was a *match count*,
  so one pathological long line (minified bundle, one-line JSON) was returned
  whole. Now `grep` caps each hit line at 2 KiB and the whole render at 64 KiB;
  `glob` caps the render at 64 KiB. Each cap appends an explicit, greppable
  marker. Tests: `tests/tier1/tools_output_caps.bv` (+ `.golden`).
- **read hard ceiling.** `read`'s `max_bytes` was caller-set with no ceiling, so
  a request could lift the "bound" arbitrarily. It is now clamped to
  `READ_MAX_BYTES` (1 MiB), matching `bash`. Test: `tests/tier1/tools_read_write.bv`
  (case 8).
- **Audit coverage.** Every model call and every tool call is recorded in the
  verbatim audit log. Test: `tests/tier1/loop.bv` (`== audit ==` section, asserting
  model request/response and tool call/result are present and verbatim) and
  `tests/tier1/audit.bv` (the record shapes, including `model_call` and a non-exec
  `tool_result`).
- **No secret leak through `bash` (issue #85).** #80 made the bash tool pass the
  harness's full `environ` to the child to fix an empty-environment link failure,
  which leaked `CODEBENDER_API_KEY` (the OpenRouter bearer token) to any
  model-chosen command. `run_with_timeout` now builds a **curated** `envp`
  (`PATH`, `HOME`, `LANG`, `TERM`, `CC`, `CFLAGS`; PATH synthesized from a
  standard fallback when the parent lacks it) and passes that to `execve`, so the
  token never crosses the exec boundary while a clang-linking grandchild still
  resolves its helpers (the #80 behavior). Test: `tests/tier1/tools_bash.bv`
  case 10 (`printenv CODEBENDER_API_KEY` finds nothing; `printenv PATH` is
  present), which fails against the pre-#85 `Environ#()` pass-through.

## Known gaps

- **Model response size.** A single model response has no harness byte cap: the
  SSE stream and the assembled assistant message grow with the response. It is
  bounded across turns by D8 compaction
  ([compaction.md](compaction.md)) and by the provider's own output limit, but a
  single pathological response is unbounded. Deliberately **not** truncated
  here: capping a model's answer would discard output the user asked for, and the
  right bound is context management, not response truncation. Recorded as a known
  gap for a follow-up.
- **Retrieval walk enumeration.** `glob`/`grep` call `walk_files` (src/tools/tree.bv),
  which enumerates the whole tree and sorts the full file list *before* the match
  cap applies. Output is now byte-bounded (above), but memory is proportional to
  the file count of a pathological tree. Out of scope for #72 (output caps);
  recorded as a known gap.

## Reproduce

```bash
scripts/build.sh
scripts/test.sh tests/tier1/audit.bv tests/tier1/loop.bv \
    tests/tier1/tools_output_caps.bv tests/tier1/tools_read_write.bv
scripts/test.sh -j          # full suite (pre-commit evidence on the ticket)
```

The pre-commit `scripts/build.sh` + `scripts/test.sh -j` run is cited on the
ticket and in the PR body.
