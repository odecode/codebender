# 2026-12-02 — Turn loop (#32) resolved on the fixed pin

Ticket #32 (`src/agent/loop.bv`, the turn loop) was **blocked** on upstream
compiler defects #204 (returning a `Bool` parameter emitted invalid IR, hit by
the edit tool's `replace_all` extraction) and #205 (reassigning a struct-typed
local). Both are fixed on the pinned toolchain:

- **Pin:** `1f661ee80669d59bbff02c54e65c698fae5dfcea` (downstream `codebender`
  branch, `brievc 1.0.0`), from `toolchain: bump pin to 1f661ee80 (#204 + #205)`.
- `scripts/pin-check.sh` → checkout HEAD == `1f661ee8…`; `brievc 1.0.0`.
- `brievc check src/agent/loop.bv` → `OK`; the whole file (including the `edit`
  dispatch through `arg_bool_or`) now codegens.

The obsolete `2026-12-02-turn-loop-blocked.md` is replaced by this note.

## What the turn loop is

`run_turn(cfg, history, user_text)` appends the user message (prepending the
system message when the transcript is empty), then loops:

```
req = messages_to_openai_json(msgs) + tools_to_openai_json(tools)
resp = model_call(cfg.source, steps, ...)   # Live or Scripted, as data
history += assistant(resp); log the raw request/response (D3)
if resp has no tool calls: stop
dispatch each tool call; append a tool result per call
repeat until stop, max_steps, or a model error
```

- The transcript is the state (`src/agent/session.bv`); the loop returns the
  full `List<Message>` and the protocol `List<Event>`.
- The model is injectable **as data** (`ModelSource.Live` / `ModelSource.Scripted`)
  because function-typed parameters are still broken upstream (#202); no callback.
- `max_steps` (default 100) bounds the model calls. A tool error, an unknown tool,
  and unparseable args are fed back as a tool result with `ok=false` — never fatal.
- Each model call's raw request body and raw response body are appended verbatim
  to the `<session>.wire.jsonl` sidecar (D3).

## Acceptance — a scripted turn drives a real edit

`tests/tier1/loop.bv` (+ `tests/tier1/loop.golden`) is the Phase 4 acceptance.
It is hermetic and deterministic: a committed fixture `AGENTS.md`
(`tests/fixtures/loop/repo/AGENTS.md`) supplies the repo context, the edit target
and the session/wire artifacts live at fixed `/tmp` paths, and no timings or run
ids are printed. The scripted SSE bodies are built in the test (no network).

The scripted model's first reply emits an `edit` tool call with exact args
against `/tmp/codebender-loop-edit.txt` (`world` → `briev`, `replace_all`
omitted); the loop dispatches it through the real `str_replace`, the file changes
to `hello briev\n`, and the second reply is text-only. The golden pins the
settled transcript (system + user + assistant-with-tool-calls + tool result +
final assistant), the token totals, the protocol events, and the D3 sidecar
checks. Additional scenarios prove `max_steps` bounds a looping script
(reason `max_steps`) and that a scripted tool error is fed back (`ok=false`) and
the turn still completes (reason `stop`, `ok=true`).

## Two WIP bugs fixed (source bugs, not compiler defects)

1. **`make_turn_config`'s postcondition was too weak** to discharge `run_turn`'s
   precondition (`cfg.max_steps > 0`, non-empty paths), so the checker rejected
   the call site. The postcondition now names `term.max_steps > 0`,
   `term.session_path`, and `term.wire_path`. Honest strengthening, not a
   weakened contract.
2. **`run_write`/`run_edit`/`run_glob`/`run_grep` always returned `tool_ok`**,
   even when the outcome's `ok` was false, so a failed tool result was reported
   to the model and the protocol as `ok=true`. They now return `tool_fail(...)`
   on failure, matching the loop's documented contract and `run_read`/`run_bash`.
   Caught by the tool-error scenario (`failed_event=true`).

## New upstream finding — test-engine typed path (#207)

Writing an interpreter `test` block in `tests/tier1/loop.bv` exposed a **new**
compiler defect, filed upstream:
<https://github.com/Randozart/briev-lang/issues/207>.

`brievc test`'s typed compile path (`pipeline::compile_to_typed`, used by
`test_engine::run_tests`) does **not** run
`desugar::rewrite_enum_variant_access`, which `brievc check`
(`parse_and_check`) and `brievc build` (`compile.rs`) both run. A qualified
construction of an **imported** enum variant (`Color.Red`, `Event.AssistantDelta`)
is therefore left as field access and fails with `undefined variable 'Color'`.
Minimal repro (three files) and the exact outputs are in the issue.

This does **not** block #32: the acceptance is the native golden path, which uses
the build pipeline and is unaffected. The `test` block was omitted for that
reason; when #207 is fixed the interpreter assertion can be added back. This is
recorded as a rule-7 finding, not worked around in product code.

## Verification

```
$ scripts/pin-check.sh
toolchain.toml commit : 1f661ee80669d59bbff02c54e65c698fae5dfcea
checkout HEAD         : 1f661ee80669d59bbff02c54e65c698fae5dfcea
toolchain.toml version: 1.0.0
brievc --version      : 1.0.0

$ scripts/build.sh && ./build/codebender version
built: build/codebender
codebender 0.0.1

$ brievc check src/agent/loop.bv
OK

$ scripts/test.sh tests/tier1/loop.bv
== tests/tier1/loop.bv
PASS loop
1/1 passed

$ scripts/test.sh
31/31 tests passed; 19/19 files passed
```

`tests/tier1/loop.golden` pins the exact stdout: the JSONL transcript, the turn
summary (`ok=true reason=stop steps=2 in=32 out=8 persisted=true`), the target
bytes (`hello briev\n`), the protocol event lines, the wire sidecar checks
(`records=2`, every request/response verbatim), and the `max_steps` / tool-error
scenarios.

No stdlib gap was opened: `docs/stdlib-gaps.md` is unchanged.
