# Implementation workflow

How work gets planned, done, and verified on Codebender. The core is
tracker-agnostic; a Linear mapping follows. This is the process the project's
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
| Any → Blocked | Reason recorded; a dependency ticket linked. |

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

- **Branch:** `cb-<id>-<slug>` (e.g. `cb-42-sha256-kat`).
- **Commit:** `CB-<id>: <imperative summary>`.
- **PR:** title `CB-<id>: <summary>`; body contains the acceptance evidence.
- **Upstream changes:** any Briev stdlib work is a *separate* upstream PR in the
  Briev repo, linked from the ticket and labelled `needs-upstream`.
- **Definition of done:** see `AGENTS.md` (compiles on the pin, has a test that
  fails before and passes after, contracts present, `scripts/test.sh` green,
  stdlib gap recorded).

## Verification

- The verifier works from a **clean checkout** at the pinned toolchain.
- Acceptance is re-run, not read. Output is captured.
- A failing verification returns the ticket to In Progress with a reason — never
  silently fixed by the verifier.
- Because Track B (crypto/TLS) is verified against known-answer vectors and
  interop, its evidence is vectors and cross-implementation checks, not just
  "it ran."

## Tracker: Linear (free plan)

Linear Free is $0 with unlimited members, 2 teams, 250 active issues (excluding
archive), and includes the API, webhooks, MCP access, and the agent platform.

**Setup**

- **Workspace:** Codebender.
- **Team:** one team, `Codebender` (the free plan allows two; keep the second in
  reserve). Split work with **projects**: `Track A — Harness Core`,
  `Track B — Briev Toolchain`, `Meta`.
- **Cycles:** use for short sprints; one cycle per work batch.
- **Labels:** `track:a`, `track:b`, `area:crypto`, `area:net`, `area:model`,
  `area:loop`, `area:tools`, `area:context`, `area:safety`, `type:feature`,
  `type:bug`, `type:spike`, `needs-upstream`.
- **Workflow states:** Linear defaults (Backlog, Todo, In Progress, In Review,
  Done, Canceled) plus `Blocked`.
- **Archive discipline:** the 250 cap counts every non-archived issue, including
  Done. Archive closed tickets routinely so the cap never becomes the wall.

**Agent access**

- Agents read and update tickets through Linear's **MCP server** (included on
  Free). The project's `AGENTS.md` defines which transitions an agent may make.
- The **GitHub integration** links branches, commits (magic words like `CB-42`),
  and PRs back to issues automatically, so state moves without manual edits.

## Guardrails

- Never weaken a contract to make a ticket pass.
- Never vendor a stdlib module into `src/`; fix it upstream.
- Never mark Done without attached evidence.
- Never let the verifier be the author.
- Do not discard prior runs, snapshots, or artifacts.
