# The downstream toolchain branch

Codebender is compiled by an exact Briev revision, named in `toolchain.toml`
(hard rule 5). Upstream is a small project and merges pull requests slowly, so
waiting for every fix to land upstream would stall the harness. Instead the pin
tracks a **downstream integration branch** in our fork.

## The branch

- Repo: `https://github.com/odecode/brief-lang.git` (the `odecode` fork)
- Branch: `codebender`
- Checkout: the sibling worktree `../briev-synced-main` (the directory name is
  historical; it is the checkout the build scripts resolve by default)

Contents: upstream `main` plus the PRs the harness needs and upstream has not
merged yet — compiler fixes (hard rule 7 blockers) and stdlib gaps (rule 2).

It is an ordinary merge branch. Upstream `main` is merged in as-is, and each of
our PR branches is merged with `--no-ff`, so the history shows what came from
where and a later `git merge origin/main` stays clean.

## The working model

1. A fix or stdlib gap is still opened **upstream first** (rules 2 and 7). The
   PR is the contribution; the branch is where the harness consumes it *now*.
2. The PR branch is merged into `codebender` with `--no-ff` and the pin is
   advanced to the branch head.
3. `scripts/toolchain-sync.sh` advances the branch: it merges new upstream
   `main` into it (and optionally more of our PR branches), rebuilds `brievc`,
   pushes the branch to the fork, and reports the new pin.
4. When upstream merges one of our PRs, the next sync pulls it in. Our copy of
   the change becomes a no-op or a trivial conflict, resolved by taking
   upstream. The branch is the union; it never needs to be rewound.

## Cost, accepted

Merging upstream can break the harness when upstream changes a behaviour we
depend on. That is accepted: the compiler moves, the harness follows, and the
breakage is worked through as a normal ticket. Churn against a moving compiler
is the point of the project.

## What this does not change

- **No private stdlib copies** (rule 2). Modules still land in the Briev repo
  (`lib/std/...`); the harness consumes them through the pin, never from `src/`.
- **Compiler bugs are still blockers** (rule 7): file upstream, mark the ticket
  blocked, and a separate agent fixes the compiler. The branch only changes
  *when the harness can pick the fix up* — immediately, not when upstream
  merges.
- **The verifier still works from a clean checkout at the pinned revision.**
