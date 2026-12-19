# Contract sweep (#164), 2026-12-19

Compared with edc0ac3, 74 existing postconditions changed and two pure helpers
were added across 17 of 36 Briev source files. To reproduce the narrow Boolean
count, run this in each checkout (includes exported and multiline signatures):

```sh
cat $(git ls-files 'src/*.bv') | perl -0777 -ne 's{//[^\n]*}{}g; s/\s+//g; print scalar(()=/\]\[term==true\|\|term==false\]/g)," ",scalar(()=/\]\[term\|\|!term\]/g)," ",scalar(()=/\]\[term\.ok==true\|\|term\.ok==false\]/g),"\n"'
```

Before: `67 11 8`. After: `45 9 0`. These are exact patterns, not a measure
of proof coverage. Remaining work includes parser predicates and Result contracts
that only state the two variants. Don't replay I/O to specify its outcome.

## Evidence

- `scripts/pin-check.sh`: checkout and pin `3fe5deba2b7b86b144e7709ddee6cb47b1103c86`, version `1.0.0` (temporary Briev PR #311).
- `scripts/test.sh tests/tier1/tools_read_write.bv`: before `window=0,0,5`, after `window=2,0,5`, 1/1 passed.
- `scripts/test.sh tests/tier1/compaction.bv`: before `large=92233720368547757,92233720368547757`, after `large=1383505805528216371,7839866231326559435`, 1/1 passed.
- `scripts/test.sh tests/tier1/chatgpt_identity.bv`: 1/1 passed, including synthetic statx snapshots, not a simulated kernel.
- `../briev-synced-main/target/release/brievc build tests/tier1/tools_read_write.bv --stdlib-path ../briev-synced-main/lib --out /tmp/cb-contracts.CjsJqm/proof --verify-bodies`: `29 proven (1 own), 186 skipped (3 own)`. Includes imports. Skips include global-dependent read_effective_cap and aggregate read_bytes.
- `scripts/build.sh` built `build/codebender`; `./build/codebender version` printed `codebender 0.0.1`.
- `scripts/test.sh tests/tier1/smoke.bv`: 1/1 passed. `scripts/test.sh -j 8`: exit 0, 37 files and 39 test blocks passed.
