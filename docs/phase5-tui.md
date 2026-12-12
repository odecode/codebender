# Phase 5 — interactive TUI (issue #53), recorded 2026-12-03

Phase 5's acceptance is the TUI. This note records what landed, how it is
structured, and the exact commands that prove it on the pinned toolchain
(`3a9d7d9ff`, `brievc 1.0.0`).

## What landed

- **`src/agent/tui.bv`** — the TUI. The frame is a pure function of
  `(TuiState, cols, rows)`; the live loop only reads keys and prints frames.
  - `render_frame(st, cols, rows) -> String` — the full-screen ANSI frame
    (`clear_screen`, each transcript line + `erase_to_end`, a bold status line).
  - `render_frame_plain(st, cols, rows) -> String` — the same frame as plain
    lines, the non-tty degradation (no escape bytes at all).
  - `TuiState` — the display model: completed `blocks`, the in-progress
    assistant `pending` text the deltas accumulate into, the input line, the
    status counters, and `scroll`.
  - `tui_apply_event` / `tui_apply_events` — the single event → state mapping.
  - `tui_drive` / `tui_pump` — the live driver: one `turn_next` per step, events
    projected and the frame repainted **after each step** (nothing is buffered
    to the end of the turn).
  - `tui_interactive` / `tui_key_loop` — the raw-mode key loop. Printable
    characters enter the prompt. Up/Down scroll, Ctrl-T toggles the display
    mode, Enter submits, DEL edits, and Ctrl-C or Ctrl-D quits.
  - `tui_run_lines` — the non-tty / scripted session driver (one turn per stdin
    line).
- **`src/agent/term.bv`** — added `read_key()` and `KEY_EOF`, a thin wrapper
  over the stdlib `read_byte` (the same `std/os/tty.bv` surface #51 landed).
- **`src/codebender.bv`** — the `tui` subcommand: on a terminal it runs
  `tui_interactive`; on a pipe it degrades to `tui_run_lines` with the plain
  renderer and the fixed 24×80 fallback. `src/client.bv`'s parser accepts `tui`.
- **`tests/tier1/tui.bv` + `tests/tier1/tui.golden`** — the headless golden.

## Live deltas

The TUI consumes the #49 pull/step API directly (`turn_begin`/`turn_next`).
Each `turn_next` yields the events one step produced; `tui_apply_events` folds
them into `TuiState` and `tui_pump` repaints. An `AssistantDelta` therefore
appears in the transcript the moment the model streams it — the golden's
`-- frame 1..3 --` show `[assistant] Hel` → `Hello, ` → `Hello, world!` before
the turn settles, and the test prints `incremental=true`.

## Non-tty safety

`render_frame_plain` is the degraded renderer: no raw mode, no escape
sequences, a fixed size (`term.bv`'s 24×80 fallback when stdin is not a
terminal). The golden drives this renderer over a scripted session, so the
frames are stable and byte-for-byte reproducible. The ANSI builder is pinned
separately in the same golden with ESC shown as `<E>`.

## Evidence (exact commands + outcome)

```
$ ./build/codebender version
codebender 0.0.1

$ ./build/codebender run --prompt "Say hello." \
      --scripted tests/fixtures/serve/text.jsonl --session /tmp/cb-e2e.jsonl --json
{"type":"assistant_delta","text":"Hello from serve."}
{"type":"turn_end","reason":"stop","tokens":{"in":7,"out":4}}
$ jq -c . /tmp/cb-e2e.out >/dev/null && echo ALL_LINES_ARE_JSON=true
ALL_LINES_ARE_JSON=true
```

The TUI, degraded to plain frames (stdin not a terminal, scripted model):

```
$ printf 'Say hello.\n' | ./build/codebender tui \
      --scripted tests/fixtures/serve/text.jsonl --session /tmp/cb-tui-e2e.jsonl
[user] Say hello.
[assistant] Hello from serve.
... (23-line pane) ...
[streaming] model=openrouter/deepseek/deepseek-v4.1-flash steps=0 ...
```

The headless golden:

```
$ scripts/test.sh tests/tier1/tui.bv
== tests/tier1/tui.bv
PASS tui
1/1 passed
```

The full suite and the binary smoke are cited in the commit/PR (run once,
before the commit).

## Scope and limitations (v1, per D10)

- No diff view, session browser, or model picker (D10): the first TUI shows the
  streaming transcript and tool activity, nothing more.
- Lines are hard-wrapped to the terminal width (byte wrap), not word-wrapped.
- The key loop is blocking: a key pressed while a model call is in flight is
  handled after the turn settles. The stdlib tty lane has no non-blocking input
  (`std/os/tty.bv` states this), and the loop is single-threaded by design.
- The live tty path is not in the golden (no pty in the test harness); it is
  the same pure frame builder driven by `read_key`, and is exercised manually.

## Compiler note (non-blocking)

The build emits a `has no observable effect` warning for `tui_on_delta`,
`tui_scroll_up`, `tui_scroll_down`, and `tui_toggle_mode` — functions whose
only effect is a write
to a field of the `TuiState` `obj` through its setters. The warning is a false
positive: the built binary applies the deltas, scrolls and mode flips correctly
(the golden
pins both). The liveness analysis does not treat an `obj`-field write reached
through a setter as observable. This is not blocking and no workaround was
added; it is recorded here.

### Transcript colors (#115)

Interactive frames mark users in blue, the assistant in green, tool results in
white and errors in magenta. Each tool keeps its name and has its own ANSI
foreground. Read uses cyan, edit yellow, grep bright magenta, glob bright blue,
write bright yellow, bash bright cyan and tree bright green. Other tools use
magenta. Each wrapped row resets its color before the next row. Piped TUI
output remains plain text.

The feature pins Briev `b5a419ae0`. The previous compiler could release a
transcript line while the window still owned it. With the new pin,
`scripts/test.sh tests/tier1/tui_color.bv` passed and Memcheck reported zero
errors on the compiled fixture. The existing `tui` and `tui_long_run`
fixtures also passed. A scripted terminal session ran a read tool and rendered
the user, tool call, result and assistant reply with their expected colors.

## Prompt key regression check

Run `./build/chatgpt/codebender tui --session /tmp/cb-prompt-keys.jsonl --scripted tests/fixtures/serve/text.jsonl` in a terminal.
Type `jkvq`, press Ctrl-T twice, then press Enter. The session's user message
should contain all four letters. On December 12, 2026, a pseudo-terminal check
reproduced the old shortcut behavior, then verified that the rebuilt binary
saved every lowercase and uppercase ASCII letter in order and preserved the
draft across both view toggles.
