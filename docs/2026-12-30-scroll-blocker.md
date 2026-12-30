# Scroll navigation (#174) — compiler blocker resolved

On Briev 5ceac71b8, `brievc check tests/tier1/tui.bv` returned OK.
`scripts/test.sh tests/tier1/tui.bv tests/tier1/tui_long_run.bv tests/tier1/tui_model_picker.bv`
failed: `tui` panicked in LLVM emission on a foreach list literal
([standalone reproducer](https://github.com/Randozart/briev-lang/issues/337));
`tui_long_run` reported a missing `poll_readable` import in `tty_scroll_event`;
`tui_model_picker` passed. Live terminal verification is pending.

## Resolved

With Briev c9cb57e58 (Randozart/briev-lang#338), the original literal inputs
compile. The shared input reader now lives alongside the picker, which already
imports the polling dependency. `scripts/build.sh && ./build/codebender version`
printed `codebender 0.0.1`. `scripts/test-tui-scroll.sh` passed on an isolated
six-row terminal with a resumed session. `scripts/test-session-picker.sh` passed.
`scripts/test.sh -j 3 tests/tier1/tui.bv tests/tier1/tui_long_run.bv tests/tier1/tui_model_picker.bv tests/tier1/tui_color.bv tests/tier1/smoke.bv`
passed all five targeted tests. Full suite left to CI.
