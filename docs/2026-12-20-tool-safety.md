# Tool safety (#166), 2026-12-20

The shell used to run `cd -- 'cwd' && first; second`. If `cd` failed,
`second` still ran in the harness directory. We now change directory only in
the forked child, before starting the shell. A close-on-exec setup pipe
distinguishes setup failure from a real exit 127. Child processes inherit
neither interactive stdin nor extra harness descriptors across exec. Setup
fails closed if the required Linux protections aren't available.

The write and edit tools now hold directory descriptors, lock existing files,
and publish a complete file by same-directory rename after write, sync and
close. Edit reads from the locked descriptor. Existing targets must be owned,
readable, owner-writable regular files with one link, ordinary permissions and
no listed extended attributes. Group changes and inherited ACLs are refused.
New targets use 0644 subject to umask, with no-replace publication.

## Limits

- D5 still allows arbitrary shell scripts, absolute paths and `..`. No sandbox,
  approval gate or protection against a valid but unintended overwrite. Run as
  a non-root user in trusted directories. Shell redirection bypasses the tools.
- Advisory locks coordinate participating writers. Snapshot revalidation is
  not a compare-and-swap: another process can still change a directory entry
  between the last check and rename. Re-read after a conflict.
- Replacement changes inode identity. File sync is not directory sync; no
  guarantee of persistence through power loss. Failed writes may create
  parent directories. Temp cleanup is best effort, especially after crashes.

## Evidence

Against 25025e6 with the new regression assertions:

- `scripts/test.sh tests/tier1/tools_bash.bv` failed with `setup blocked=false command_nul=false cwd_nul=false`.
- `scripts/test.sh tests/tier1/tools_read_write.bv` failed with `ambiguous blocked=false` and the original 17-byte file became 5 bytes.

After the change both commands passed (1/1 each). `scripts/test.sh tests/tier1/mutation.bv` passed (1/1): the test applies a two-byte process file-size limit, checks both failed publications leave the original intact, and covers link refusal, mode preservation, contention, competing creators, stale edits and cleanup.

- `scripts/pin-check.sh`: Briev 1.0.0, checkout and pin `3fe5deba2b7b86b144e7709ddee6cb47b1103c86`.
- `brievc check src/codebender.bv`: `OK`.
- `scripts/build.sh`: built `build/codebender`; `./build/codebender version`: `codebender 0.0.1`.
- `scripts/test.sh tests/tier1/smoke.bv`: 1/1 passed.
- `scripts/test.sh -j 8`: exit 0, 38 files and 39 test blocks passed.
