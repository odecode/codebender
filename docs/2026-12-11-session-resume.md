# 2026-12-11 — Session resume (#81): wire `load_session` into the clients

Ticket #30 shipped `src/agent/session.bv`: append typed `Message`s to a session
JSONL file and `load_session` it back into the same transcript. But nothing in
production called `load_session` — every reference outside the module was in a
test. So `--session <id>` named only the **write** target: running twice with
the same id started a **fresh** conversation, and `chat` / `serve` / `tui`
threaded history only *within* one invocation. Codebender could persist a
conversation but not continue one.

## What changed

The transcript is durable state (DESIGN.md §3, "the transcript is the state").
A new invocation continues the prior conversation by loading the session file
back in and handing it to the loop as the turn's **starting history** — the
same `List<Message>` the loop already threads.

`src/agent/session.bv` gains the one resume entry point:

- `load_session_or_empty(path)` — an **absent** file is `Ok([])` (a fresh
  session, not an error); a **present** file is loaded with `load_session`'s
  fail-fast policy (a malformed line is an `Err`, never a silently truncated
  transcript — D4).

`src/client.bv` gains the production seam and resuming drivers:

- `resume_history(session_path)` — the client's name for the above.
- `run_source_with(req, source, history)` — `run_source` continuing `history`
  (`run_source`/`chat_lines`/`serve_session` stay, delegating with `[]`).
- `chat_lines_with(..., history)`, `serve_session_with(..., history, ...)`.

`src/agent/tui.bv` gains `tui_run_lines_with(..., history, ...)` and
`tui_interactive_with(..., history, ...)` (`tui_run_lines` / `tui_interactive`
stay, delegating with `[]`).

`src/codebender.bv` wires the resume at each subcommand: `run`, `chat`,
`serve`, `tui` call `resume_history(req.session_path)` after resolving the
paths and thread the loaded transcript into the resuming driver. A load error
is surfaced before any turn: `println!("error: ...")` for `run`/`chat`/`tui`
and a protocol `{"type":"error",...}` event for `serve`, matching each
command's existing startup-failure posture.

## Why an absent file is empty, not an error

Absence and corruption are deliberately distinct. A missing session is the
normal first-invocation case and must start clean; a *present* but malformed
file is corruption and must be visible (the same policy `load_session` already
documents). `resume_history` checks `file_exists` first, so `run --session new`
does not fail merely because the file does not exist yet.

## Evidence

`tests/tier1/session_resume.bv` (+ `.golden`), offline and deterministic (fixed
`/tmp` paths, in-memory scripted SSE), pins:

1. an absent session is `Ok([])` (`absent_count=0`);
2. two consecutive `run` invocations over the same `--session` continue the
   transcript — the second turn's captured `request` in the D3 wire sidecar
   carries the first turn's assistant reply (`wire2_has_first_reply=true`),
   while a fresh (non-resuming) turn does **not** (`fresh_has_first_reply=false`)
   — the exact before/after the ticket asks for;
3. a present-but-malformed session is a named `Err`;
4. `chat`, `serve` and `tui` thread the same loaded history (`chat_resumed`,
   `serve_wire_has_seed=true`, `tui_wire_has_seed=true`).

Verification commands and output are in the commit message / PR body for
`cb-81-session-resume`.

## Language gotcha (not a bug)

A precondition stated as `param::Length > 0` is **not** discharged by an
earlier `req.session_path != ""` guard: the prover does not bridge the two
spellings. The new resume entry points take `[param != ""]` — the same spelling
their call sites already establish (`req.session_path != ""`) — so the client
can prove the precondition. This mirrors the existing `safe_append_*` helpers
in `loop.bv`, which use `path != ""` for exactly this reason.