# 2027-01-02 — Parallel TUI sessions (#184): blocked

[Briev #356](https://github.com/Randozart/briev-lang/issues/356) contains the standalone repro and full diagnostic. The pinned compiler emits an i64 call result as a pointer operand when the TUI updates an open chat's TurnConfig. No workaround or pin change. Implementation in progress on `cb-184-parallel` from `c9dfbc6`.

```sh
export BRIEV_ROOT=$PWD/../briev-main
export BRIEV_STDLIB_PATH=$BRIEV_ROOT/lib BRIEVC=$BRIEV_ROOT/target/release/brievc
scripts/pin-check.sh # checkout and pin 0f3cf359e78f2aa1a5bd2cc2c43745a23d262ed8, version 1.0.0
"$BRIEVC" check src/codebender.bv # OK
scripts/test.sh tests/tier1/smoke.bv
# == tests/tier1/smoke.bv
# PASS smoke
# 1/1 passed
scripts/build.sh
```

```
error: the compiler produced invalid IR for '/home/otto/code/cb184/build/codebender.ll'
  why:  Briev's emitted-module check rejected the module: line 94750: `%t828` is defined as `i64` but this instruction uses it as `ptr`
(line number not reported)
        %t828 is defined at line 2688: %t828 = icmp ne i64 %t827, 0
        %t827 is defined at line 2687: %t827 = call i64 @briev_str_eq(ptr %t192, ptr %t826)
  note: this is a compiler defect, not a mistake in your program
  fix:  the module is kept at '/home/otto/code/cb184/build/codebender.ll' — pass it, with the smallest program that reproduces it, to whoever maintains the compiler
```

After an independent compiler fix and pin update: rebuild, add a real PTY regression with two overlapping scripted slow tool calls, check switching, draft isolation, concurrent badges, unread clearing and worker cleanup, then run the picker/scroll tests and full suite. No native TUI acceptance or full-suite result yet.

## Resolved on the downstream pin

Briev PR #357 is included in Codebender PR #186. The interactive TUI now runs
one child per turn, polling the terminal and event pipes together. The picker
holds row order stable while jobs finish. The flags belong to this TUI only.

```
export BRIEV_ROOT=$PWD/../briev185 BRIEVC=$PWD/../briev185/target/release/brievc BRIEV_STDLIB_PATH=$PWD/../briev185/lib
scripts/pin-check.sh # checkout and pin 5d860c53c2982dd830256c6b0777fede5ec88c33; 1.0.0
"$BRIEVC" check src/codebender.bv # OK
scripts/build.sh && ./build/codebender version # codebender 0.0.1
scripts/test-tui-parallel.sh
# PASS: concurrent tools, live badges, unread clearing, draft isolation and worker cleanup
scripts/test-session-picker.sh
# PASS: multiline mobile prompt, catalog filtering, TUI resume and continuation
scripts/test-tui-scroll.sh
# PASS: resumed history, wheel, pages, arrows, scroll bounds and terminal restoration
scripts/test.sh -j # 38/38 files passed (8 parallel), exit 0
```

Real PTY, scripted SSE, isolated HOME and real gated shell tools; no live provider call.
