# Upstream compiler bugs

Briev is under active development; defects are expected. Our rule (`AGENTS.md`
hard rule 7): they are **blockers, not workarounds**.

## Why we do not work around a compiler bug

- A workaround hides the defect. It will resurface later and cost more.
- It corrupts the project's purpose: finding and fixing the bug *is* the value of
  building the harness in Briev.
- It leaves harness code depending on a bug — code that breaks when the bug is
  fixed.

## What to do

1. **Stop.** Do not hack around it, special-case it, or shim it.
2. **Reduce** it to the smallest possible reproduction.
3. **File an issue upstream** at <https://github.com/Randozart/briev-lang/issues>.
4. **Mark the Codebender ticket `blocked`** and link the upstream issue.
5. **Resume** when the fix lands upstream — or sooner, by merging the fix branch
   into the downstream `codebender` toolchain branch
   ([toolchain-branch.md](toolchain-branch.md)); bump the pin in `toolchain.toml`
   and record it.

The fix is done by a **separate agent or developer**. The harness agent files the
issue and moves on — unless a ticket explicitly says to fix the compiler, in
which case that work happens in the Briev repo, not here.

## What the upstream issue must contain

- **Title:** short and specific (the symptom, not the guess).
- **Compiler:** `brievc --version` and `git rev-parse HEAD` of the checkout.
- **Platform:** OS, arch, and anything unusual.
- **Minimal reproduction:** a `.bv` file, as small as it can be while still
  reproducing, included inline.
- **Exact command(s):** e.g. `brievc build repro.bv --out /tmp/repro`.
- **Expected vs actual:** what should happen, and what does.
- **Output:** the full error, panic, or the wrong runtime result.
- **Already tried:** anything ruled out, so the fixer does not repeat it.

## Copy-paste template

```markdown
**Compiler:** brievc X.Y.Z @ <commit>
**Platform:** Linux x86_64, <distro>

**Minimal reproduction**
```briev
<smallest .bv that reproduces>
```

**Command**
```bash
brievc build repro.bv --out /tmp/repro && /tmp/repro/repro
```

**Expected:** <...>
**Actual:**   <...>

**Output**
```
<full error / panic / wrong result>
```

**Already tried:** <...>
```

## Related

- Missing stdlib capability → a **pull request** upstream (rule 2), not a blocking
  issue. See [stdlib-gaps.md](stdlib-gaps.md).
- The pin and how to advance it: `toolchain.toml`, `scripts/pin-check.sh`, and
  `scripts/toolchain-sync.sh` (the downstream `codebender` branch —
  [toolchain-branch.md](toolchain-branch.md)).
