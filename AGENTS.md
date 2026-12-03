# codebender — agent operating manual

Read this before changing anything. It is short on purpose.

## What this is

A coding agent harness written **entirely in Briev**. The deliverable is a
native binary (`codebender`) plus the stdlib improvements it forces into Briev
upstream.

## Design context (read before designing anything)

- `docs/design-priorities.md` — what we optimize for, the two co-equal tracks,
  and the tradeoffs. **Decisions D1–D10 are settled; §9 lists what remains.**
- `docs/borrowed-concepts.md` — what we take, adapt, defer, or skip from the
  eleven studied harnesses, with the evidence.
- `docs/edit-contract.md` — the edit tool: dialects, the matcher cascade, and the
  fail-fast rule for cloud models (D4).
- `docs/compaction.md` — compaction thresholds, borrowed from OpenCode (D8).
- `docs/tls-relay.md` — TLS is external (D7); a wrapper script supervises the
  relay (D9). Never add TLS crypto to the roadmap.
- `docs/upstream-bugs.md` — how to file a Briev compiler bug (hard rule 7).
- `docs/workflow.md` — the ticket-driven process and conventions.
- `DESIGN.md` — the architecture. `ROADMAP.md` — the phases.

Do not relitigate settled decisions in a ticket. If you think one is wrong, open
a ticket that says so with evidence; do not silently diverge.

## Hard rules

1. **Briev only.** No Rust, TypeScript, Python, or any other language in the
   harness. Bash is allowed **only** for build/test/plumbing scripts under
   `scripts/`. If you feel you need another language, stop and record why in
   `docs/` — that is a design decision, not a shortcut.

2. **No private stdlib copies.** When you need something the stdlib lacks, add
   it upstream in the Briev checkout, then consume it through the pin — the
   downstream `codebender` branch until upstream merges
   ([docs/toolchain-branch.md](docs/toolchain-branch.md)). Update
   `docs/stdlib-gaps.md`. Never vendor a module into `src/`.

3. **Contracts on every callable.** Every `defn` and `node` carries `[pre][post]`.
   The postcondition describes the returned value. Contracts are the spec —
   do not weaken one to make code pass; fix the code.

4. **Verify before extending.** Build and run the test for the layer you touch
   before moving up. A green `scripts/test.sh` is the floor, not the goal.

5. **Pin awareness.** `toolchain.toml` names the compiler repo, branch and
   commit. The pin tracks the downstream `codebender` branch in our fork, not
   upstream `main` ([docs/toolchain-branch.md](docs/toolchain-branch.md)). If the
   checkout moves, update the pin and say so in the commit.

6. **Record reality.** When a phase's acceptance check passes (or a blocker is
   found), record the exact command and outcome in `ROADMAP.md` or a dated note
   under `docs/`. Do not claim success that was not run.

7. **Compiler bugs are blockers, never workarounds.** Briev is young and will
   have defects — miscompiles, crashes, wrong codegen, missing diagnostics. These
   are expected. When you hit one:
   - **Stop.** Do not hack around it, special-case it, or "make it work" with a
     local shim. A workaround hides a compiler bug, and it will bite again.
     Finding the bug *is* part of the project's value.
   - **File an issue upstream** at
     <https://github.com/Randozart/briev-lang/issues> with a **minimal
     reproduction**, the exact command(s), the compiler version and commit
     (`brievc --version`, `git rev-parse HEAD`), expected vs actual behavior, and
     the full error output. See [docs/upstream-bugs.md](docs/upstream-bugs.md).
   - **Mark the ticket `blocked`** and link the upstream issue.
   - A **separate agent or developer** fixes the compiler. Do not fix it here
     unless the ticket explicitly says to; then merge the fix branch into the
     downstream `codebender` branch and bump the pin
     ([docs/toolchain-branch.md](docs/toolchain-branch.md)).

   This is distinct from a missing stdlib capability, which is a *pull request*
   upstream (rule 2), not a blocking issue.

## Workflow (ticket-driven)

Work is tracked in **GitHub Issues** and driven one ticket at a time. The full
process is in [docs/workflow.md](docs/workflow.md). The essentials:

- **One ticket = one deliverable** with acceptance criteria stated as commands.
- **Claim before working.** Move the ticket Todo → In Progress, then cut a branch
  `cb-<id>-<slug>` from `main`.
- **Commit** as `#<id>: <summary>`; open a PR that links the ticket (`Closes
  #<id>`) and carries the evidence.
- **The author is never the verifier.** Move to In Review; a different agent (or
  the human) reproduces acceptance on a clean checkout.
- **Evidence is exact commands and their output.** No claim of success that was
  not run.
- **Upstream work is separate.** A stdlib change is its own PR in the Briev repo,
  linked from the ticket and labelled `needs-upstream`.

## Working loop

```bash
brievc check tests/tier1/smoke.bv  # FAST inner loop: type-check only (~7 s)
scripts/test.sh tests/tier1/smoke.bv   # one test (~1 min)
scripts/build.sh            # compile src/codebender.bv -> build/codebender
./build/codebender version        # smoke
scripts/test.sh             # all tests (slow: 24 files, minutes)
scripts/pin-check.sh        # confirm the toolchain matches the pin
```

## Test economy — keep the loop fast

The compiler is slow, so the cost is **how often** you compile, not how fast.
A full `scripts/test.sh` compiles all 24 test files serially (~15+ min under
load); `scripts/build.sh` is ~2 min; `brievc check <file>` is ~7 s. Do not run
the heavy commands per edit.

- **Inner loop (every edit):** `brievc check <file>` — type-check only, no
  codegen or link. Iterate here until it is clean.
- **Per change:** `scripts/test.sh tests/tier1/<file>.bv` — the one file you
  changed (~1 min).
- **Once per ticket, immediately before commit:** `scripts/build.sh` (binary
  smoke) and the full suite (`scripts/test.sh -j`). Cite that run in the commit
  message / PR body. Do **not** run the full suite after committing — the
  evidence is the pre-commit run, and a second run is pure waste.
- A test path compiles **only that file and its imports**; it does not need
  `scripts/build.sh` first. Rebuilding the whole harness binary mid-iteration is
  the single biggest time sink.
- If a full suite is unavoidable, run it with `scripts/test.sh -j` (parallel;
  see the script) rather than serially.

## Stop when done

When the deliverable is implemented, its test passes, and the PR is open with
the evidence, **stop**. Do not re-read your own diff, re-run suites, or polish
comments afterward. Independent review is the **verifier's** job (the author is
never the verifier); post-PR polishing is wasted time and re-triggers slow
compiles. If you are tempted to review, that is the signal you are finished.

## Layout and layering

Bottom-up, strictly: platform → encoding → crypto → transport → model → agent →
interface. A layer may depend only on layers below it. See `DESIGN.md §4`.

## Definition of done for a change

- It belongs to a ticket, and the ticket's acceptance criteria are met.
- Compiles on the pinned toolchain with no new errors.
- Has a test (golden or known-answer) that fails before and passes after.
- Contracts are present and honest.
- `scripts/test.sh` is green.
- Evidence (exact commands + output) is attached to the ticket.
- A different agent or the human has reproduced the acceptance.
- Any stdlib gap it exposed is recorded in `docs/stdlib-gaps.md`.
