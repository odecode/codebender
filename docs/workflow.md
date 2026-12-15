# Implementation workflow

How work gets planned, done, and verified on Codebender. The core is
tracker-agnostic; a GitHub Issues mapping follows. This is the process the project's
`AGENTS.md` points agents at.

## Principles

1. **Every unit of work is a ticket** with checkable acceptance criteria.
2. **Small tickets.** One deliverable, verifiable in one session.
3. **Implementer ≠ verifier.** The agent that writes the code does not accept it.
4. **Traceable.** ticket ↔ branch ↔ commit ↔ PR ↔ evidence, always linked.
5. **The human owns priority and acceptance.** Agents propose; the planner decides.
6. **Record reality.** Evidence is the exact commands run and their output. No
   claim of success that was not executed.

## Roles

| Role | Who | Owns |
|---|---|---|
| Planner | human | Priority, ticket authoring, design decisions, final acceptance |
| Implementer | an agent | The work on one ticket, tests, evidence, PR |
| Verifier | a different agent (or human) | Independent reproduction and acceptance |

## Ticket lifecycle

```
Backlog ──▶ Todo ──▶ In Progress ──▶ In Review ──▶ Done
                 │                      │
                 └────────▶ Blocked ◀───┘        Canceled
```

| Transition | Gate |
|---|---|
| Backlog → Todo | Ticket has context, deliverable, acceptance criteria, track. |
| Todo → In Progress | An implementer claims it; a branch is cut. |
| In Progress → In Review | Tests pass locally; evidence attached; PR opened. |
| In Review → Done | A verifier reproduces the acceptance on a clean checkout. |
| Any → Blocked | Reason recorded. A dependency ticket, or an **upstream Briev issue** for a compiler bug, is linked. |

## Ticket template

```
Context      why this exists (link the design doc / decision)
Deliverable  what exists when it is done (one sentence)
Acceptance   checkable statements (each is a command or an observation)
Evidence     what the implementer must attach (commands + output)
Track        A (accuracy core) | B (Briev exercise) | meta
Labels       area:*, type:feature|bug|spike, needs-upstream?
Depends on   ticket ids
```

A ticket that cannot state its acceptance as commands is not ready.

## Conventions

- **Branch:** `cb-<id>-<slug>` (e.g. `cb-42-http-client`), where `<id>` is the
  issue number.
- **Commit:** `#<id>: <imperative summary>` — GitHub links `#<id>` automatically.
- **PR:** title `#<id>: <summary>`; body contains the acceptance evidence and
  `Closes #<id>` so the issue closes on merge.
- **Upstream changes:** any Briev stdlib work is a *separate* upstream PR in the
  Briev repo, linked from the issue and labelled `needs-upstream`. The PR branch
  is also merged into the downstream `codebender` toolchain branch so the harness
  can consume it before upstream merges ([toolchain-branch.md](toolchain-branch.md)).
- **Definition of done:** see `AGENTS.md` (compiles on the pin, has a test that
  fails before and passes after, contracts present, `scripts/test.sh` green,
  stdlib gap recorded).

## Test economy

[Proposed test evidence tools](test-evidence.md) cover optional repeats only;
the checks below remain required.

The compiler is slow, so the cost is **how often** you compile. Follow
`AGENTS.md` §"Test economy":

- Inner loop: `brievc check <file>` (type-check only, ~7 s) — iterate here.
- Per change: `scripts/test.sh tests/tier1/<file>.bv` (~1 min).
- Once per ticket, immediately before commit: `scripts/build.sh` + the full
  suite (`scripts/test.sh -j` for the parallel run). Not between edits, and
  **not after committing** — cite the pre-commit run as the evidence.

A test path compiles only that file and its imports; it does **not** require
`scripts/build.sh` first. Rebuilding the whole harness binary per edit is the
single biggest time sink, and running the full suite "just to be safe" while
iterating wastes minutes per edit.

## Verification

- The verifier works from a **clean checkout** at the pinned toolchain.
- **Do not re-run the full test suite.** `scripts/test.sh -j` is expensive and
  redundant — the implementer already ran it green pre-commit (cited in the PR).
  Verify the *behavior* directly (scope, build, the specific acceptance) instead.
- **The implementer stops when the PR is open.** Do not review your own diff,
  re-run suites, or polish after the PR — independent review is the verifier's
  job (see `AGENTS.md` §"Stop when done").
- Acceptance is re-run, not read. Output is captured.
- A failing verification returns the issue to In Progress with a reason — never
  silently fixed by the verifier.
- Because Track B (crypto/TLS) is verified against known-answer vectors and
  interop, its evidence is vectors and cross-implementation checks, not just
  "it ran."

## Tracker: GitHub Issues

GitHub Issues is free for public and private repositories and has no issue cap.
Everything lives next to the code; there is no external service.

**Setup**

- **Repo:** `codebender` (public or private; Issues work on both). A GitHub
  remote must exist for issues and PRs.
- **Workflow states via a Projects (v2) board** with a `Status` field: `Backlog`,
  `Todo`, `In Progress`, `In Review`, `Done`, `Blocked`. GitHub Issues themselves
  are only open/closed; the board carries the states.
- **Labels:** `track:a`, `track:b`, `meta`, `area:crypto`, `area:net`,
  `area:model`, `area:loop`, `area:tools`, `area:context`, `area:safety`,
  `type:feature`, `type:bug`, `type:spike`, `needs-upstream`, `blocked`.
- **Milestones** for phases (`Phase 1 — Crypto core`, and so on).
- **Issue form:** `.github/ISSUE_TEMPLATE/ticket.yml` enforces the ticket
  template, so every issue arrives with context, deliverable, acceptance
  criteria, and evidence requirements.

**Process files are not harness code.** Everything under `.github/` and `docs/`
is project configuration and documentation — YAML and Markdown, not Briev. The
"Briev only" rule governs the harness under `src/`.

**Agent access**

- Agents use the **GitHub CLI** (`gh issue view/create/edit`, `gh pr create`) or
  the **GitHub MCP server** — both free.
- Work links to issues by referencing `#<id>` in the branch name, commits, and PR
  body; `Closes #<id>` closes the issue on merge.
- The `Status` field is updated by the agent (via `gh project` or the Projects
  API); GitHub's built-in automations can move cards on open/close/merge.

**Notes**

- No issue cap, so no archive discipline is needed.
- The repo is the system of record for both code and work.

## Compiler bugs

Briev will have defects; they are **blockers, not workarounds** (`AGENTS.md` hard
rule 7). When a ticket hits one:

1. Stop; do not work around it.
2. Reduce it to a minimal reproduction.
3. File an issue upstream at <https://github.com/Randozart/briev-lang/issues>
   ([docs/upstream-bugs.md](upstream-bugs.md) has the required contents and a
   template).
4. Mark the Codebender ticket `blocked` and link the issue.
5. A separate agent or developer fixes it upstream; merge the fix branch into
   the downstream `codebender` toolchain branch
   ([toolchain-branch.md](toolchain-branch.md)) and bump the pin, then resume.

## Guardrails

- Never weaken a contract to make a ticket pass.
- Never vendor a stdlib module into `src/`; fix it upstream.
- Never work around a compiler bug; file it upstream and mark the ticket blocked.
- Never mark Done without attached evidence.
- Never let the verifier be the author.
- Do not discard prior runs, snapshots, or artifacts.
