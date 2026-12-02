# 2026-12-02 — `State` type-name collision (upstream #198)

Found while implementing ticket #27 (glob/grep) — specifically while probing
which contract forms the pinned compiler accepts. A user-declared type named
`State` collides with the compiler's generated program-state type `%State` and
emits invalid IR. It is **not** specific to the tools.

- **Upstream:** <https://github.com/Randozart/briev-lang/issues/198>
- **Toolchain:** `brievc 1.0.0` @ `6cccc93ffb1bbe68b9a38b87af42b216f081c30c`
  (`toolchain.toml` pin). Linux x86_64 (Ubuntu 26.04.1).
- **Minimal repro:**

  ```briev
  struct State { n: Int; };
  let done: Bool = false;
  node main [done == false][done == true] { done = true; term; };
  ```

- **Command:** `brievc build repro.bv --out /tmp/repro`
- **Actual:** the module defines `%State` twice — once for the program state and
  once for the user struct — and LLVM rejects it
  (`redefinition of type`). Merely declaring the type is enough; it need not be
  referenced. Any other name (`StateX`, `Ctx`, `Session`, …) compiles.

## Disposition

The defect is filed upstream per `AGENTS.md` rule 7. It is **not a blocker for
#27**: the colliding identifier was incidental to a probe, and neither
`glob.bv` nor `grep.bv` uses it — `grep.bv`'s accumulator is named `GrepState`.
No harness code works around the defect; the tools simply avoid a name that
happens to collide. When #198 is fixed upstream and the pin advances, nothing
here needs to change.
