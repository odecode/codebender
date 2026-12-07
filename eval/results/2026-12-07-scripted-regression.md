# 2026-12-07 — offline (scripted) suite + seeded regression

**Status:** Deterministic, network-free run of the suite against `build/codebender`
with canned SSE responses. Reproduced by the commands below; pin and date in the headers.

## `scripts/eval.sh` (offline, correct scripts)

```
# codebender eval — codebender / scripted / model anthropic/claude-sonnet-4.5
# date: 2026-12-07T09:24:16Z
# pin: 49d7050a039d09d97504875f4e883746890984ba

| task | harness | model | success | turns | tokens (in/out) | wall (s) | peak RSS (MB) |
|---|---|---|---|---|---|---|---|
| create-file | codebender | anthropic/claude-sonnet-4.5 | PASS | 2 | 24/12 | 0.00 | 2.4 |
| edit-two-files | codebender | anthropic/claude-sonnet-4.5 | PASS | 5 | 60/30 | 0.00 | 2.5 |
| find-and-edit | codebender | anthropic/claude-sonnet-4.5 | PASS | 4 | 48/24 | 0.00 | 2.6 |
```

## `scripts/eval.sh --selftest` (seeded regression: correct must PASS, seeded-wrong must FAIL)

```
task               good     wrong    verdict
create-file        PASS     FAIL     ok
edit-two-files     PASS     FAIL     ok
find-and-edit      PASS     FAIL     ok
seeded regression: OK (every task PASSes on the correct script, FAILs on the seeded-wrong script)
```

The self-test fails (non-zero) if any task does not distinguish the correct
script from the seeded-wrong one, so the suite catches regressions instead of
always passing.
