# 2026-11-30 — Edit tool (#11) blocked on two compiler defects

Implementing `src/tools/edit.bv` (`str_replace`, exact + fail-fast, D4) hit two
distinct codegen defects at the pinned toolchain. Per `AGENTS.md` hard rule 7
and [docs/upstream-bugs.md](upstream-bugs.md), the line is **stopped**, not
worked around.

- **Toolchain:** `brievc 1.0.0` @ `6d395c387c96eeb05e8d58e5adf76e5d7014f36a`
  (`toolchain.toml` pin). Linux x86_64.

## 1. Top-level `const NAME: Bool` emits invalid IR

- Upstream: <https://github.com/Randozart/briev-lang/issues/176>
- Minimal repro (`repro1.bv`):

  ```briev
  const FLAG: Bool = false;
  let done: Bool = false;
  node main [done == false][done == true] { println!("hi"); done = true; term; };
  ```

- Command: `brievc build repro1.bv --out /tmp/repro`
- Actual: `@FLAG = constant i8 false` → LLVM rejects the module
  (`constant expression type mismatch: got type 'i1' but expected 'i8'`).
- Note: the `let done: Bool = false;` global path was fixed 2026-11-11
  (`BUGS.md`); `const` did not receive the same `1`/`0` treatment.

## 2. Struct returned by value + passed as a defn argument emits invalid IR

- Upstream: <https://github.com/Randozart/briev-lang/issues/177>
- Minimal repro (`repro2.bv`):

  ```briev
  struct P { a: Int; n: Int; };
  defn mk(s: Int) -> P { term P { a: s, n: 1 }; };
  defn use_it(p: P) -> Int { term p.a; };
  let done: Bool = false;
  node main [done == false][done == true] {
      let x: P = mk(7);
      println!(use_it(x) as String);
      done = true; term;
  };
  ```

- Command: `brievc build repro2.bv --out /tmp/repro`
- Actual: `%t13 = call i64 @mk(...)` fed to `call i64 @use_it(ptr %t13)` — the
  return ABI packs the struct as `i64` while the parameter ABI is `ptr`.

The edit tool necessarily passes `EditRequest`/`CanonText` structs between
`defn`s, so both defects block the #11 deliverable. The module type-checks
(`brievc check src/tools/edit.bv` → `OK`); codegen fails only when a program
that uses it is built.

## What is nevertheless verified

The matcher logic is pinned by the reference interpreter (SPEC §8.11 blocks in
`tests/tier1/edit_logic.bv`). They execute and pass — 12/12 — because they do
not go through LLVM codegen:

```
$ brievc test tests/tier1/edit_logic.bv
TEST exact_unique_replaces_only_the_span#1 PASS
TEST exact_unique_preserves_multibyte_utf8#1 PASS
TEST replace_all_replaces_every_occurrence#1 PASS
TEST non_unique_fails_without_silent_pick#1 PASS
TEST non_unique_error_names_candidates#1 PASS
TEST missing_match_fails_and_preserves_bytes#1 PASS
TEST missing_error_lists_nearest_regions#1 PASS
TEST missing_with_no_similar_line_says_so#1 PASS
TEST canonical_stage_matches_crlf_file#1 PASS
TEST canonical_stage_ignores_trailing_whitespace#1 PASS
TEST exact_only_depth_does_not_reach_canonical#1 PASS
TEST fuzzy_stages_are_present_and_off#1 PASS
12/12 tests passed; 0/1 files passed
```

The runner still marks the *file* FAIL because, after the blocks, it also
compiles the file natively — which hits defect #176.

## Status

`src/tools/edit.bv` and `tests/tier1/edit_logic.bv` are committed on branch
`cb-11-edit-tool` as work-in-progress. `scripts/test.sh` is **red** on that
branch until #176 and #177 are fixed upstream and the pin is bumped (the smoke
test and all non-tool tests are unaffected). Ticket #11 is labelled `blocked`.
Do not weaken the design to dodge either defect; fix the compiler.

## Resolution (2026-11-30) — unblocked

Both defects are fixed and merged into the pinned downstream `codebender`
toolchain branch; the pin advanced from
`6d395c387c96eeb05e8d58e5adf76e5d7014f36a` to
`d52fcf5fdbae1bfce355bbf521c48c7ecc33a0f5` (`toolchain.toml`;
[docs/toolchain-branch.md](toolchain-branch.md)).

- **#176** (top-level `const Bool` → invalid IR) — fixed upstream.
- **#177** (struct returned by value passed as an argument → invalid IR) — fixed
  upstream.

`src/tools/edit.bv` needed **no changes**: it never worked around either defect
(it passes `EditRequest`/`CanonText`/`EditOutcome` structs by value — the exact
shape #177 fixed), so fixing the compiler simply made the existing code compile.
The module builds natively and `brievc test` runs it.

### What the now-reachable native build exposed

With #176 fixed, `brievc test` reached the link step and surfaced a second,
unrelated issue in `tests/tier1/edit_logic.bv`: the file had no entry `node`.
`brievc test` builds and runs every `*.bv` file natively *in addition to*
running its `test { }` blocks; a file with no `beginprogram` entry makes the
backend emit a bootstrap `_start`, which collides with the C runtime's `_start`:

```
/usr/bin/x86_64-linux-gnu-ld.bfd: /tmp/edit_logic-*.o (symbol from plugin): in
function `init_state': (.text+0x0): multiple definition of `_start';
/lib/x86_64-linux-gnu/Scrt1.o:(.text+0x0): first defined here
```

This is **not** a compiler defect: a program needs an entry node, and every
other test file (upstream's included) carries one. `edit_logic.bv` gained a
trivial `node main [beginprogram][true] { endprogram 0; };` so its native build
links; the assertions remain the `test { }` blocks.

A new fixture, `tests/tier1/edit.bv` (+ `edit.golden`), drives `str_replace`
end-to-end natively — it reads and writes a temp file, so a native build
exercises the struct-passing path (#177's shape) and pins byte fidelity (CRLF,
trailing whitespace, multi-byte UTF-8) on the real backend. `edit_logic` pins
the matcher in the interpreter; `edit` pins the same contract through LLVM.

### Verification

```
$ scripts/pin-check.sh
toolchain.toml commit : d52fcf5fdbae1bfce355bbf521c48c7ecc33a0f5
checkout HEAD         : d52fcf5fdbae1bfce355bbf521c48c7ecc33a0f5
toolchain.toml version: 1.0.0
brievc --version      : 1.0.0

$ scripts/build.sh
built: /home/otto/code/cb-wt-11/build/codebender

$ scripts/test.sh
PASS audit
PASS bounded
PASS edit
TEST exact_unique_replaces_only_the_span#1 PASS
TEST exact_unique_preserves_multibyte_utf8#1 PASS
TEST replace_all_replaces_every_occurrence#1 PASS
TEST non_unique_fails_without_silent_pick#1 PASS
TEST non_unique_error_names_candidates#1 PASS
TEST missing_match_fails_and_preserves_bytes#1 PASS
TEST missing_error_lists_nearest_regions#1 PASS
TEST missing_with_no_similar_line_says_so#1 PASS
TEST canonical_stage_matches_crlf_file#1 PASS
TEST canonical_stage_ignores_trailing_whitespace#1 PASS
TEST exact_only_depth_does_not_reach_canonical#1 PASS
TEST fuzzy_stages_are_present_and_off#1 PASS
PASS edit_logic
PASS model_table
PASS smoke
12/12 tests passed; 6/6 files passed
```

`scripts/test.sh` exits 0. Ticket #11 is unblocked.
