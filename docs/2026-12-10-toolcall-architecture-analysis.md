# 2026-12-10 — What each harness does per tool call (syscall-level)

**Status:** Measurement record. Same mocked workload as
[2026-12-10](2026-12-10-mocked-toolcall-benchmark.md), profiled with `strace -f -c`.

**Why:** the mocked benchmark showed Codebender ~4–32× faster **per tool call**
than Claude Code / OpenCode / Codex, with the model latency removed. That is not
a claim about the language — it is a claim about **what each harness does per
tool call**. This note measures that work directly: the syscall profile of one
read→edit→grep cycle, N=20, per harness. The differences are architectural and
they compound.

## Method

- The same mock (`mock_bench.py`) drives the same read→edit→grep cycle (N=20).
- Each harness runs under `strace -f -c` (follow children, summary only). We
  read the **call counts** — these are the architectural signal. (strace inflates
  syscall *time*, so the seconds column is not the wall time; counts are.)
- One run each; counts are stable enough to compare orders of magnitude.

## Syscalls per tool call

| harness | total syscalls | **per tool call** | execve | fork/clone* | futex | readlink | openat | read | poll |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Codebender** | 912 | **46** | 1 | 0 | 0 | 0 | 3 | 54 | 21 |
| Claude Code | 22,903 | 1,145 | 2 | 30 | 8,377 | 1,056 | 1,520 | 503 | 6 |
| OpenCode | 73,650 | 3,682 | 8 | 95 | 46,903 | 88 | 1,171 | 1,024 | 21 |
| Codex | 179,498 | **8,975** | 416 | 410 | 28,153 | 16,682 | 5,749 | 22,257 | 270 |

`fork/clone*` = fork + vfork + clone + clone3. Counts are totals over the run
(≈21 model calls / 20 tool calls).

## What each one is doing

### Codebender — 46 syscalls/call, one process, no threads
`read`/`edit`/`grep` are **in-process Briev functions**: they open, read, and
rewrite a file with a handful of syscalls and no child process. The 197 `write`s
and 54 `read`s are mostly the HTTP request/response to the mock; `execve` is
**1** (the process itself), `fork/clone` is **0**, `futex` is **0** — it is
single-threaded and spawns nothing. There is almost no per-call machinery beyond
the work itself.

### Claude Code — 1,145 syscalls/call, heavily threaded, fs-metadata bound
`execve` is **2** and `fork` **0** — the file tools are in-process, not
subprocesses. The cost is elsewhere: **8,377 `futex`** (thread coordination — a
large threaded native binary), and **1,520 `openat` + 1,056 `readlink`** — it
touches a lot of filesystem metadata per call (config / skills / plugin / project
discovery). It also sits in **`epoll_pwait2`** (410). So Claude Code is
*thread- and fs-discovery-bound*, not spawn-bound, on these tools.

### OpenCode — 3,682 syscalls/call, the async runtime dominates
**46,903 `futex`** (82% of syscall time) and **57,926 `poll`** — the bun event
loop and thread pool. This is runtime machinery, not tool work: thousands of
`poll`/`futex` per model call just keeping the async pipeline alive. It spawns a
few helpers (`execve` 8, `vfork` 7, `clone` 48 — LSP / git for the `patch` tool),
but the bulk is the JS runtime's scheduler.

### Codex — 8,975 syscalls/call, a subprocess + path-resolution per call
Every tool call is a **`bash -lc` exec through a sandbox**: **416 `execve`** and
**410 `fork/clone`** — **~20 execve and ~20 spawns per tool call**. On top of
that, **16,682 `readlink`** (path canonicalization — resolving cwd/sandbox roots
and the command each time) and **22,257 `read`** and **5,749 `openat`** (loading
the command's dynamic libs/binaries each spawn). It is *subprocess- and
path-resolution-bound*; the ~210 ms/tool-call in the wall benchmark is the
fork+exec+canonicalize of a fresh shell for every step.

## Interpretation — the costs compound

The per-tool-call cost is a product of independent architectural choices:

| factor | Codebender | Claude Code | OpenCode | Codex |
|---|---|---|---|---|
| tool execution | in-process | in-process | in-process | **subprocess per call** |
| runtime | none (native) | threaded native | bun (async) | threaded native + sandbox |
| threads | 1 | many (futex) | many (futex) | many (futex) |
| per-call fs resolution | minimal | high (readlink/openat) | moderate | **very high (readlink)** |
| per-call subprocesses | 0 | ~0 | ~1 | **~20** |

None of these is "the language". Codebender's win is that it does **none** of the
per-call machinery the others pay: no thread pool to coordinate, no async event
loop to pump, no filesystem re-discovery, no shell to spawn and sandbox. The
others each pay a different subset, and the subsets **stack**: Codex pays
subprocess + path resolution + threading; OpenCode pays event loop + threading;
Claude Code pays threading + fs discovery. Codebender pays the tool work and
nothing else — 46 syscalls where the others do 1,145–8,975.

## Caveats

- **Counts, not time.** `strace` inflates syscall latency; compare the counts and
  the *kind* of work, not the strace seconds. The wall numbers are in the
  benchmark note.
- **`futex`/`poll` include idle threads/event-loop ticks**, so they overstate
  "busy" work — but they are real per-call overhead the runtime imposes.
- One run each; a single mocked workflow (read→edit→grep). Codex's shell mapping
  is heavier than a native read/edit by construction.
