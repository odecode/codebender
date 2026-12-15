# Session picker (#147) — unblocked by pin #148

On `644a6b14a3fe16f90e9a8aa40dd3440b402f007c`, `scripts/pin-check.sh` matched and `brievc check src/agent/tui.bv` and `brievc check tests/tier1/session_resume.bv` both returned `OK`. The original blocker is recorded below for reference.

Acceptance on cb-147-sessions:

- `scripts/build.sh && ./build/codebender version` → `codebender 0.0.1`
- `scripts/test-session-picker.sh` → `PASS: multiline mobile prompt, catalog filtering, TUI resume and continuation` (invalid ID and symlink rejection are expected)
- `scripts/test.sh tests/tier1/smoke.bv` → `PASS smoke`, `1/1 passed` (smoke-1797327851308319355)
- `scripts/test.sh -j` → 37 PASS, exit 0
- `ANDROID_HOME=$HOME/Android/Sdk mobile/build.sh` → `Verifies`, v2 and v3 true
- `JSON_JAR=$HOME/Android/lib/json-20240303.jar mobile/tests/test.sh` → both HTTPS smoke and pairing checks passed. JVM tests use a fake harness; no device UI or live provider was tested.

## Original failure

`scripts/pin-check.sh` matched brievc 1.0.0 at `2102a3e4826cac1a115c5370d7a36e2999d83c19`. `brievc check src/agent/session_catalog.bv` returned `OK`. Both `brievc check src/agent/tui.bv` and `brievc check tests/tier1/session_resume.bv` failed:

```
error: type errors:
  undefined variable 'items'
```

[Briev #257](https://github.com/Randozart/briev-lang/issues/257) contains the standalone reproduction (`brievc check simple.bv`, same result). [Codebender #147](https://github.com/odecode/codebender/issues/147) is blocked pending a compiler fix and pin update. The catalog and TUI are partial, not acceptance-tested. Android and companion work remains.

## Upstream main retest

Fetched `origin/main` at `816b43ace791f7a0717bf626e1baf70d766812ec` into a separate worktree. `cargo build --release --bin brievc` succeeded (brievc 1.0.0). From the Codebender root, with `root=/tmp/tmp.dovRX3FjSD/briev` and `export BRIEV_STDLIB_PATH=$root/lib`, each command exited 1 with the same `undefined variable 'items'` diagnostic above:

```sh
"$root/target/release/brievc" check /tmp/tmp.MnhCqfkDXS/simple.bv
"$root/target/release/brievc" check src/agent/tui.bv
"$root/target/release/brievc" check tests/tier1/session_resume.bv
```

`simple.bv` is the reproduction in Briev #257. `scripts/pin-check.sh` confirmed the downstream pin was unchanged.
