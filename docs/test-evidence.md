# Proposal: can we reuse this test run? (#141)

An agent resumes a session and sees that `scripts/test.sh -j` passed. Did
anyone edit a file since then? Ask the checkout, not the transcript. A matching
pass lets the agent skip an **optional repeat** and cite the original run.
It does not replace a requested rerun, independent verification, or a required
pre-commit check. This proposal does not change those rules.

## Two tools, one decision

Start with explicitly registered, deterministic local suites. For the pilot,
`full` means exactly `scripts/test.sh -j` at the Codebender checkout root.
Enable reuse only after validating its input and completion assumptions below.
Unknown suite IDs are argument errors, never shell commands.

```json
{"tool":"test_lookup","args":{"suite":"full"}}
{"decision":"run","reason":"no_record"}
{"tool":"test_run","args":{"suite":"full"}}
{"suite":"full","command":"scripts/test.sh -j","exit_code":0,"recorded":true,"run_id":"r17"}
{"tool":"test_lookup","args":{"suite":"full"}}
{"decision":"reuse","suite":"full","command":"scripts/test.sh -j","exit_code":0,"run_id":"r17","finished_at":"2026-12-14T12:00:00Z"}
```

- `test_lookup` is read-only. Recompute the key now; never accept a digest
  from the model. Only `reuse` means a matching pass. Report “Previously
  passed at …, run …; not rerun.” Recheck after edits, not once per session.
- `test_run` **always executes** and saves the observed outcome automatically.
  No separate “mark passed” call: hashing after an unrelated `bash` invocation
  could attach a pass to files the tests never saw. Return bounded diagnostics
  and the actual outcome even if recording fails. Never suppress ordinary `bash`.
- A matching failure returns `decision: run`, `reason: previous_failure`,
  run ID, time and exit code. Investigate before retrying; it is not a pass.
  Missing, uncertain or malformed evidence means `run`, not “tests failed”.
  A tool error is never permission to skip. Do not retry in a loop.

## What counts as the same state?

Scope records to the local user and canonical checkout root. Compute SHA-256
of a versioned, length-prefixed byte encoding of these inputs:

1. **Suite:** ID, definition version, exact executable and ordered arguments,
   working directory and input/exclusion policy. Never infer that a single-file
   test covers the full suite, or vice versa.
2. **Worktree:** walk the actual filesystem, sorting by raw relative path
   bytes. Encode path, type, permission bits and file content digest; include
   directories, binary files, tests, fixtures, scripts, lockfiles, unstaged,
   untracked **and ignored** inputs. Do not hash mtimes, Git status or just
   HEAD. Exclude root `.git` metadata and only explicitly reviewed output-only
   paths (e.g. `/build/` only if no test reads it). A suite reading Git
   metadata needs that dependency modeled before reuse. No blanket `.gitignore`
   filter. Reject symlinks, nested checkouts and special files in v1 rather
   than following outside the root or silently omitting inputs.
3. **Execution context:** platform, effective allow-listed child environment,
   resolved tool binaries and external dependency contents. For Codebender,
   include the actual `brievc` binary and stdlib tree used by `scripts/test.sh`,
   not just `toolchain.toml` or the version string. Include resolved job count
   for `-j`. Hash sensitive values locally; do not persist or print them.

Bound traversal time, file count and bytes. On unreadable, changing, unsupported
or over-budget inputs, return `run: incomplete_snapshot`; never use a partial
hash. If external inputs cannot be pinned or fingerprinted (live services,
clock-dependent or flaky tests), disable reuse for that suite. Identical hashes
are evidence about declared inputs, not proof of determinism.

## Recording without stale passes

Keep a small, disposable index outside the worktree in private user state,
keyed by checkout, suite and fingerprint. It survives session changes and
compaction; the transcript and audit log remain the evidence of execution.
Store schema version, key, run ID, command identity, finish time, status and
exit code, not source bytes, environment dumps or raw logs. Bound index size
by evicting oldest entries; eviction only causes misses. This is local advice,
not an attestation against a malicious process running as the same user.

1. Serialize runs per checkout and suite. Take the initial fingerprint and
   atomically mark the suite pending before launching. Invalidate any earlier
   result for that key (all keys for the suite if fingerprinting failed).
   Lookups during a run report `in_progress` (wait, don't start a duplicate).
   A stale pending marker after a crash cannot authorize reuse. If persistent
   invalidation fails, don't launch via this tool; report the error explicitly.
2. Fingerprint immediately before and after the bounded run. Require a quiet
   checkout: reject observed concurrent edits. Matching endpoints cannot detect
   an edit reverted mid-run; where exclusive use cannot be assumed, disable
   reuse or run against an isolated snapshot. Never label the final tree with
   the result of a run that started on a different tree.
3. Publish one complete record by atomic replacement. Only normal exit zero
   with confirmed complete suite execution and matching snapshots qualifies.
   `BashOutcome.ok` alone includes nonzero exits. A timeout, signal, incomplete
   discovery, truncated completion evidence, changed inputs or failed publish
   must leave no fallback to an older green result for this key. Preserve the
   observed failure or uncertainty. A later successful run can restore reuse.

## Pilot and acceptance

Implement in Briev at L5 (`src/tools/`), using the bounded execution and audit
paths. Register both operations together in `prompt.bv`, `request.bv` and
`loop.bv`. No automatic shell interception or hidden loop state. Keep the
600 s shell ceiling; if the full suite cannot finish within it, pilot a smaller
registered suite instead. Before enabling `full`, ensure discovery errors in
`scripts/test.sh` cannot silently skip files (its `find` process substitutions
currently discard errors). Compare expected and completed tests, not output
containing the word “passed”.

Proposed golden test: `scripts/test.sh tests/tier1/tools_test_evidence.bv`.
Use a temporary checkout and a deterministic fixture runner with an invocation
counter outside the tree. Assert decisions **and** execution counts:

| Sequence | Expected |
|---|---|
| Lookup → run green → lookup from a new session | Miss → recorded → reuse; one execution |
| Touch only; then edit same-size bytes with restored mtime | Reuse; then miss |
| Add ignored fixture, rename, delete, chmod, change compiler or suite arguments independently | Each misses |
| Change only a reviewed output; switch checkout | Reuse; then miss |
| Force rerun after green; fail, time out or crash | No old pass; lookup never launches tests |
| Edit during run, corrupt index, exceed walk budget or encounter symlink | No reusable result |
| Two sessions overlap; user explicitly requests rerun after a pass | No partial hit; explicit run executes |

Measure lookup time versus suite time and avoided invocations on repeated
unchanged checkouts. Ship only if the lookup saves time and the negative cases
produce zero false passes. Leave dependency-based partial reuse and shared CI
results for separate decisions.
