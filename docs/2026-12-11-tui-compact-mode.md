# TUI compact/verbose display toggle (issue #114)

The TUI rendered everything: the full body of a `read`, the full arguments of
every tool call (an `edit`'s `old_string`/`new_string`, often multi-line), and
all assistant/tool text. Issue #114 adds a second, more compact display mode.
The **compact** view is the default. The original implementation used **v** as
the toggle. The prompt now uses **Ctrl-T** so you can type the letter **v**.

## The two modes

- **compact** (the default, `TUI_MODE_COMPACT = 1`) — a render-time projection
  of the same transcript:
  - a tool **result**'s body (the file contents a `read` returns) is dropped,
    leaving only its `[result ok]`/`[result error]` marker line;
  - a tool **call** keeps its name, but each string argument VALUE is
    ellipsised to one line — `edit {"path":"src/client.bv",
    "old_string":"this is a lo…","new_string":"this is a lo…}`. Every attribute
    key survives; only values shrink;
  - assistant and tool messages, the user line, and `turn_end` are unchanged.
- **full** (`TUI_MODE_FULL = 0`) — exactly as before #114. `v` toggles to it.

## Where it lives

`src/agent/tui_display.bv` (pure):

- `mode: Int` on `TuiState`; `set_mode`, `tui_mode_toggle`, `tui_is_compact`,
  `tui_mode_label`.
- `tui_compact_block` / `tui_compact_blocks_at` / `tui_view_blocks` — the
  projection. `tui_window` renders `tui_view_blocks(st)` instead of
  `st.blocks`, so toggling re-renders the WHOLE transcript, including blocks
  recorded before the toggle.
- `tui_compact_args` (with `tui_compact_args_at`, `tui_str_end`,
  `tui_preceded_by_colon`, `tui_compact_value`) — a byte scan of the call's
  `args` JSON that copies keys verbatim and shortens `"…"` string values longer
  than `TUI_ARG_VALUE_MAX` (16 bytes, incl. the 3-byte `…`) to that width with
  a trailing ellipsis. A non-object or malformed body is returned verbatim.
- the status line now carries `mode=<full|compact>`; `v` is the keybinding in
  `src/agent/tui.bv`'s `tui_key_loop` (`TUI_KEY_V = 118`).

## Acceptance

`tests/tier1/tui.bv` (+ `.golden`) scenario E renders the same turn in both
modes and asserts:

```
mode_default=compact           # the default is the compact view
compact_has_file_contents=false   # the `read` body (AGENTS.md) is gone
compact_frame=...              # tool call, marker, assistant, turn_end kept
compact_edit=[tool] edit {"path":"src/client.bv","old_string":"this is a lo…,"new_string":"this is a lo…}
compact_edit_has_path=true     # every attribute key survives
compact_edit_has_old=true
compact_edit_has_new=true
compact_edit_one_line=true     # no newline in the call
compact_edit_ellipsised=true
mode_after_v=full              # `v` shows the full view
full_has_file_contents=true    # the `read` body returns
full_frame=...
mode_after_second_v=compact    # the toggle is symmetric
```

The `mode=` status-line token also shifts `tests/tier1/tui.golden` and
`tests/tier1/tui_long_run.golden`; both are regenerated (only the status lines
change, plus tui.golden's new compact section).

```
$ scripts/test.sh tests/tier1/tui.bv tests/tier1/tui_long_run.bv
== tests/tier1/tui.bv
PASS tui
1/1 passed
== tests/tier1/tui_long_run.bv
PASS tui_long_run
1/1 passed
```

The full suite (`scripts/test.sh -j`) and the binary smoke (`scripts/build.sh`)
were run once, before the commit:

```
$ scripts/build.sh
built: .../build/codebender
$ ./build/codebender version
codebender 0.0.1
$ scripts/test.sh -j
running 30 test file(s), 8 at a time
... 30 x "PASS <name>" / "1/1 passed" ...
exit 0 (no FAILED line)
```


## Not done / notes

- No stdlib gap: `byte_at` (prelude) is the only helper needed; no new upstream
  module. `docs/stdlib-gaps.md` is unchanged.
- `tui_toggle_mode` joins `tui_scroll_up`/`tui_scroll_down`/`tui_on_delta` in
  the compiler's `has no observable effect` warning (a false positive for an
  `obj`-field write reached through a setter; the golden proves the mode
  actually flips). Recorded in `docs/phase5-tui.md`; no workaround added.
