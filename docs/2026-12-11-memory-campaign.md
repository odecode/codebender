# Codebender memory campaign

**Branch** `fix/codebender-memory-campaign`

**Status** Targeted native tests and memory probes. The full application build and suite are deferred.

Long agent sessions grew in resident memory as Codebender streamed replies, ran tools, and logged each exchange. This campaign removes allocations that Codebender can avoid or release at a clear ownership boundary. Peak resident set size (RSS) includes temporary allocations and allocator overhead, so a lower peak does not by itself identify a leak or prove that a long session will stay flat.

## Changes and where they live

| Change | Layer | What changed and why |
| --- | --- | --- |
| Stream buffer teardown and raw SSE accumulation, `40313d5` ([PR #104](https://github.com/odecode/codebender/pull/104), merged into main) | Codebender | [The assembler](../src/model/stream.bv) releases its text builder and every tool-argument builder on completion or discard. Materialized reply strings survive teardown. [The live transport](../src/model/stream_live.bv) uses a builder for the decoded SSE body, which avoids recopying the entire response on every read. [The call wrapper](../src/agent/model_source.bv) and [turn loop](../src/agent/loop.bv) clean up on malformed input, timeout, and log-write failure. |
| Content-only SSE JSON path, `eb43ccd` ([#96](https://github.com/odecode/codebender/issues/96)) | Codebender | [The scanner](../src/model/stream_delta.bv) validates a common single-choice envelope and materializes just the content string. It reuses the stdlib decoder for escapes. Usage, tool fragments, finish reasons, unfamiliar shapes, and malformed input go through the ordinary JSON parser. This avoids allocating a full JSON tree for each ordinary content delta. |
| File-tool and compaction buffers, `5c02e38` | Codebender | [Edit](../src/tools/edit.bv), [grep](../src/tools/grep.bv), and [glob](../src/tools/glob.bv) release builder backing storage at terminal conversion. Edit canonicalization reads line offsets from the builder's used byte count, so it avoids materializing a growing text prefix for each line. Its iterative scan also keeps stack usage flat. [Compaction](../src/agent/compaction.bv) appends transcript text directly to the summary prompt builder and releases it after conversion. |
| Shell setup and audit output, `cf11908` | Codebender | [The shell runner](../src/agent/bounded.bv) creates the pipe and poll set before allocating exec vectors or forking. It releases the parent's exec buffers immediately after fork and closes descriptors and frees the poll set if fork fails. [Audit logging](../src/agent/audit.bv) escapes large fields directly into the final record builder, writes its bytes including the newline, and frees the buffer even when the file cannot be opened. |
| Shared streaming request body, `82eeda2` | Codebender | [The turn loop](../src/agent/loop.bv) encodes the request once and passes those bytes to [the transport](../src/model/stream_live.bv) and both logs. It clears the stored request when the call settles or fails. This removes a whole-body serialization from every live request. |
| TUI pending replies and frame rendering, `ca53fbb` | Codebender | [The display](../src/agent/tui_display.bv) accumulates a pending reply in one lazily allocated builder. Wrapping reads its bytes directly and copies only visible lines. The completed transcript takes ownership of the settled string and the builder is released. Each frame is assembled in one builder. [The TUI driver](../src/agent/tui.bv) draws the prompt immediately and skips transport steps that leave the display unchanged. |

## Measurements

These Linux measurements used production components in small native probes. The streaming probes used a loopback model server and verified that Codebender's file tools really ran. The before and after variants of each comparison used the same compiler, workload, and probe. RSS figures are medians of three runs unless indicated otherwise.

| Comparison | Workload | Peak RSS before | Peak RSS after |
| --- | --- | ---: | ---: |
| `40313d5` stream teardown and accumulation | 64 streamed requests and 32 verified file-tool calls, one run per version on the repository pin | 313.4 MiB | 207.8 MiB |
| `eb43ccd` content scanner | 16 requests and eight verified file-tool calls, 8,000 content characters split into 50 events per reply | 8.9 MiB | 5.0 MiB |
| `eb43ccd` content scanner | Same workload, split into 500 events per reply | 52.6 MiB | 15.4 MiB |
| `5c02e38` edit canonicalization | 1,000 lines with CRLF and trailing whitespace, with byte offsets verified | 63.8 MiB | 2.3 MiB |
| `cf11908` audit encoding | 64 model records containing roughly 64 KiB in each body | 10.7 MiB | 2.1 MiB |
| `cf11908` pipe-failure cleanup | 200 shell setup attempts under a forced file-descriptor limit | 14.4 MiB | 2.0 MiB |
| `82eeda2` request reuse | 16 streamed requests with 128 KiB of repeated context | 6.36 MiB | 6.05 MiB |
| TUI pending replies and frames | 500 content deltas, a redraw for each delta, and a final frame containing a tool call and result | 12.0 MiB | 3.7 MiB |

The audit logs, request bodies, and TUI frame output matched byte-for-byte in their respective comparisons. The baseline edit probe crashed at 2,000 lines. The revised edit completed all three runs at that size, with a median peak of 2.8 MiB.

The savings in this table cannot be added together. Each row measures a different path, baseline, or workload. The 64-request streaming run still showed growing memory after the fix. The full CLI baseline was measured earlier, but the patched full build was stopped during compiler analysis, so there is no matched full CLI result for this campaign.

## Compiler and standard library

All campaign fixes above live in **Codebender source and tests**. [Codebender’s toolchain pin](../toolchain.toml) still selects the downstream compiler and stdlib at `49d7050`.

- **Compiler validation.** The initial comparisons and focused stream tests used the repository pin `49d7050`. We also built upstream Briev `fa78e51c18a79a46eec10cd15b5b06b5105b282c` from [upstream main](https://github.com/Randozart/briev-lang/commit/fa78e51c18a79a46eec10cd15b5b06b5105b282c) and ran its native hello example. The later probes used that compiler and its matching stdlib. Use `BRIEVC` and `BRIEV_STDLIB_PATH` when repeating those runs.
- **Stdlib facilities used.** Codebender uses `StringBuilder`, `builder_free`, `into_string`, the existing JSON string decoder, and the stdlib byte-buffer slice helper. The campaign changes where Codebender uses these APIs and who owns the resulting allocations.
- **Upstream ownership work.** The upstream commit strengthens the compiler analysis for calls that retain values. It is separate from the observed Codebender savings. Earlier compiler and stdlib reclamation work is recorded in the [previous TUI memory campaign](2026-12-05-tui-leak-campaign.md).

## Validation and remaining work

Focused checks included native assembler and live-stream tests, edit and UTF-8 byte mapping, grep/glob, output caps, compaction, bounded shell execution, audit output, and a TUI render golden. The application was type-checked without a full native build. No full-suite result is claimed.

An experimental cursor for the live stream's delta queue was dropped after it crashed in the native loopback probe. A separate larger coalescing probe also crashed on its baseline. Neither result is evidence of a validated queue fix. The TUI still retains session display history, and the turn state still collects emitted events. Those are places to measure in longer interactive sessions. The file read tool also still loads the whole file before applying its output cap.

## Follow-up on streamed event retention (#65)

The TUI consumes each step's events as it draws them. It now disables the turn-wide event list. The serve driver emits the same JSONL and appends returned events directly to its session list. The default `turn_begin` API still retains all events for buffered callers.

On `34c69cc` plus this change, `scripts/pin-check.sh` confirmed Briev `49d7050`. `brievc check src/codebender.bv` and individual checks of `tests/tier1/{loop_step,tui,serve}.bv` each returned `OK`. An isolated native probe using the production event-list functions delivered 20,000 assistant deltas in each mode. Its turn state contained 20,000 entries with history enabled and zero with history disabled. This count measures event retention within one turn. Whole-session RSS also includes the transcript, display blocks, and compiler-managed allocations.

## Full CLI follow-up on the optimized Briev pin

The baseline is the local event-retention commit `3019507`. Both release binaries used Briev and its matching standard library at `59469be0`. All changes measured here are in Codebender.

- The TUI writes visible rows and the status line straight to buffered output, so a streamed fragment no longer requires assembling and copying a second full frame.
- The streaming assembler passes one content fragment directly to its caller. The serve CLI emits each event and discards it after use. Clients that request buffered event history still receive it. Common printable fragments go directly to stdout, with the original JSON encoder handling quotes, backslashes and control characters.
- The turn loop writes messages into the final request builder and writes wire records from their owned buffer. The chunked HTTP decoder copies only a nonempty unread tail. Compaction counts the exact encoded size of each message without allocating a serialized copy. Its parity test covers every role, raw tool arguments, escapes and multibyte text.

### Process memory

Each turn used two streamed responses from a deterministic loopback HTTP model and ran a real file read or edit. Each response included 160 eight-byte fragments. The server verified every tool result and checked the file after edits. Peak resident memory is Linux VmHWM for the Codebender process alone, sampled every 2 ms and at each model request. The table gives medians of three fresh processes per cell. Baseline values are from the preceding event-retention measurement on the same host and benchmark. TUI runs used plain frames.

| Mode | Turns | Baseline MiB | Revised MiB | Reduction |
|---|---:|---:|---:|---:|
| serve | 4 | 5.61 | 4.96 | 11.6% |
| serve | 16 | 17.17 | 13.52 | 21.2% |
| serve | 64 | 86.62 | 60.11 | 30.6% |
| tui | 4 | 8.70 | 5.32 | 38.8% |
| tui | 16 | 29.89 | 15.96 | 46.6% |
| tui | 64 | 137.04 | 70.79 | 48.3% |

### Lost heap

Valgrind Memcheck measured definitely plus indirectly lost bytes at exit. Scripted runs replayed identical recorded responses and executed the tools. The HTTP runs exercised real sockets and chunk decoding against the local model fixture. TCP batching can affect allocation counts in the HTTP runs. Each heap cell represents one run.

| Model source | Mode | Turns | Baseline lost bytes | Revised lost bytes | Reduction |
|---|---|---:|---:|---:|---:|
| scripted | serve | 2 | 2,090,797 | 1,796,162 | 14.1% |
| scripted | serve | 8 | 8,689,196 | 7,327,984 | 15.7% |
| scripted | tui | 2 | 3,105,565 | 1,988,754 | 36.0% |
| scripted | tui | 8 | 12,761,510 | 8,098,442 | 36.5% |
| HTTP | serve | 8 | 6,008,561 | 4,903,509 | 18.4% |
| HTTP | tui | 8 | 10,658,293 | 6,684,073 | 37.3% |

Both modes still leak. The largest loss record in each revised HTTP profile involved `q_take`, which rebuilds the remaining delta list on each dequeue. Other large records included string copying, slicing and turn-step allocations. These records identify allocation sites and include indirectly lost data. An experimental queue replacement failed the native streaming check and was dropped. Session history and visible transcript state also consume legitimate memory as turns accumulate.

### Validation

The two versions produced byte-identical stdout, session transcripts, wire logs and final files in every benchmark comparison. Audit records matched after excluding only timestamps and durations. A separate native check compared a scrolled ANSI frame containing multibyte text with the original frame encoder, byte for byte.

The following commands passed with the pinned compiler and standard library selected through the build script environment. The full suite was skipped at the user's request.

```bash
scripts/pin-check.sh
scripts/build.sh "$out"
"$out/codebender" version
scripts/test.sh -j3 tests/tier1/{stream_live,loop_compaction,serve,tui,tui_long_run,loop_step,request,protocol,stream,session,audit}.bv
scripts/test.sh tests/tier1/compaction.bv
```

All 12 focused native test files passed. The release executable reported `codebender 0.0.1`.

## Follow-up on the pending-fragment queue

The comparison starts at PR #107’s previous head, `2bdc02c`. Both executables used Briev and its matching standard library at `59469be0`. The fixes are in Codebender.

The live stream now keeps reusable byte offsets into the assembler’s accumulated reply. A dequeue copies one owned fragment and advances its cursor. It no longer allocates a replacement list containing the rest of the batch. The stream releases the offset buffer on close. Common single-line SSE events feed the model assembler directly. Split, multiline, and CRLF events use the standard incremental SSE parser. Scripted calls can read ordinary frames one at a time from the recording.

Serve and the TUI now consume consecutive text fragments directly during an open, unbuffered call. Serve emits the JSON record immediately. The TUI draws each fragment as it arrives. This removes a temporary turn-step object, a one-element event list and an event wrapper for each such fragment. Each output step handles at most 128 fragments in a loop to bound its stack use. Buffered callers still receive their events. Completion, error handling and tool dispatch continue through the existing turn loop.

### Full-process memory

Each measurement used the native CLI with a local HTTP model fixture. Each response streamed 160 eight-byte fragments plus the tool or finish records. Every turn made two model calls and performed a real file read or edit. The server verified each tool result. The table shows median peak Codebender RSS across three 64-turn sessions per executable in MiB, sampled from Linux VmHWM. The TUI used its plain-frame mode.

| Mode | Previous peak MiB | Revised peak MiB | Reduction |
|---|---:|---:|---:|
| serve | 60.23 | 36.13 | 40.0% |
| tui | 72.66 | 41.95 | 42.3% |

### Unreachable heap at exit

Each cell is one eight-turn Valgrind Memcheck run. Values sum definitely and indirectly lost bytes. Live HTTP measurements can vary with socket batching. Recorded responses make the second workload deterministic. The CSV lists the two loss categories separately.

| Mode | Model source | Previous bytes | Revised bytes | Reduction |
|---|---|---:|---:|---:|
| serve | HTTP | 5,052,776 | 1,991,538 | 60.6% |
| serve | recorded | 7,327,984 | 5,119,219 | 30.1% |
| tui | HTTP | 6,789,645 | 2,701,296 | 60.2% |
| tui | recorded | 8,098,442 | 5,889,677 | 27.3% |

For every measured pair, the two releases emitted identical stdout, session transcripts, wire logs, and final edited-file bytes. Audit records matched after excluding only timestamps and elapsed times. Memcheck found no invalid memory access in these final workloads.

### Remaining leaks and limits

Both modes still lose heap memory. Full live profiles show residual allocations in string slicing, builder operations and processing model responses. Allocation stacks alone do not identify which reference should own each allocation. The recorded workload also includes reading the JSONL file and decoding its outer JSON strings. A standalone loader test on the same recording lost 4,137,776 bytes while returning 222,456 bytes of decoded bodies. An isolated alternative reduced that loss, but its full CLI crashed on a valid Unicode input after a blank line. The patch keeps the original file loader.

An additional live HTTP run delivered 6,000 fragments per response, made two model calls and completed one verified file read. The outputs of both executables matched. A separate, heavily escaped 6,000-fragment recording crashed in both executables before either emitted a delta. A debugger showed repeated calls to the pinned standard library’s JSON string parser. The HTTP stream measurements and ordinary recorded workloads above completed successfully.

### Reproducing the checks

Set `BRIEVC` and `BRIEV_STDLIB_PATH` to the pinned build and matching standard library, and `BRIEV_ROOT` to that checkout. Focused native fixtures covered streaming, the turn loop, compaction, serve, scripted CLI input and the TUI. The full suite was skipped locally.

```bash
scripts/pin-check.sh
scripts/build.sh "$out"
scripts/test.sh -j3 tests/tier1/{stream,stream_live,loop,loop_step,loop_compaction,serve,tui,tui_long_run,cli_run,cli_session}.bv
```

The live-stream fixture checks a growing queue, multiline CRLF events, Unicode, a trailing unterminated event, and reading the delivered text after close. Additional before/after checks matched split UTF-8 input, malformed JSON, malformed HTTP chunks, and scripted loader diagnostics. The ANSI renderer also matched its reference bytes.

## Recorded response decoding

The previous Codebender changes landed in `ef7da1d`. This follow-up pins the same optimized Briev compiler with the JSON standard library from `dc692811f`. The two Codebender source trees used in the comparison are identical. The implementation and regression fixtures are in [Briev PR #229](https://github.com/Randozart/briev-lang/pull/229).

A recording stores each model response as a JSON string containing SSE frames. The old parser entered another stack frame on each alternation between ordinary text and escapes. It also kept temporary builder storage. The new parser scans iteratively. Plain text needs one slice. Escaped text uses one scratch buffer bounded by the size of that token, released on both success and failure. The writer also releases the buffers it uses to encode strings, arrays and objects.

### Memory and output checks

Each eight-turn session used 16 model responses and eight verified file reads or edits. The table gives the sum of definitely and indirectly lost bytes at exit from one Memcheck run per cell. The HTTP server ran locally and streamed 160 short fragments per response. Socket batching can change the HTTP result between runs. The recorded workload used the same saved responses.

| Mode | Source | Previous lost bytes | Revised lost bytes | Reduction |
|---|---|---:|---:|---:|
| serve | HTTP | 1,991,538 | 1,924,002 | 3.4% |
| serve | recorded | 5,119,219 | 1,690,089 | 67.0% |
| tui | HTTP | 2,701,296 | 2,664,948 | 1.3% |
| tui | recorded | 5,889,677 | 2,460,547 | 58.2% |

In an isolated run of Codebender's recording loader, both versions returned 222,456 bytes of decoded response bodies. Lost heap fell from 4,137,776 to 746,968 bytes (81.9%). The revised profile still includes a 259,249-byte loss record rooted in `read_whole`. Most remaining lost bytes in this probe are indirect.

For the 64-turn HTTP workload, each run made 128 model calls and verified 64 file operations. Values below are median peak resident memory in MiB across three native runs per mode and revision.

| Mode | Previous peak MiB | Revised peak MiB |
|---|---:|---:|
| serve | 36.13 | 35.69 |
| tui | 41.95 | 41.31 |

The two builds produced identical stdout, session transcripts, wire logs and final files in these runs. Audit records matched after excluding timestamps and elapsed times. Memcheck reported zero memory-access errors. Its HTTP profiles still attribute lost allocations to chunked reads, string slices and stream assembly.

The previously failing 427,495-byte recording delivered all 6,000 fragments in order. The assembled transcript matched their concatenation and the raw wire response matched the recorded SSE. Six shorter loader cases retained their previous output and diagnostics, including Unicode after a blank line, malformed input, trailing data and an empty response.

Seven native Briev JSON fixtures passed, including a 6,000-record exact-decoding test with Unicode and embedded NULs, malformed escape checks and the existing 200,000-byte round trip. The new fixture reported zero lost bytes under Memcheck. The interpreter passed its Unicode round-trip test. Codebender passed the focused fixtures below with the verified pin. The full suite was skipped locally.

```bash
scripts/pin-check.sh
scripts/build.sh "$out"
scripts/test.sh -j3 tests/tier1/{stream,stream_live,sse,serve}.bv
```

## Request memory over 500 tool calls

Codebender main `650bfc40` used the Briev pin `dc692811f`. The patch uses `fa7ab8052`, which adds two standard-library operations to that pin. Both builds used the same optimized brievc 1.0.0 executable.

On each call, main serialized all earlier messages again and materialized the resulting request as an owned String. The patched turn owns one reusable buffer and remembers the byte and character offsets after the last encoded message. Appending a message preserves the prefix. Replacing the history, including compaction, invalidates it. Completion and failure both release the buffer.

The HTTP client copies the borrowed request bytes into its outgoing packet. Codebender borrows the raw response until it finishes logging, escapes the exchange once, and shares the encoded fields between wire and audit records. Builders with a single writer update their byte and character counts in place. These changes avoid whole-request String copies and the allocation of replacement builder descriptors for individual writes. The HTTP byte-body API and in-place append operations live in the Briev standard library. The request cache, log handling, and decisions about which buffers have a single writer live in Codebender. [Briev PR #230](https://github.com/Randozart/briev-lang/pull/230)

### Measurements

Each run used a fresh home and working directory. The existing loopback HTTP benchmark performed real read, edit and grep operations, then returned a final assistant reply. The 500-call runs made 501 model requests. The server ran in a separate process.

| Build | Tool calls | Definitely lost bytes | Indirectly lost bytes | Combined MiB |
|---|---:|---:|---:|---:|
| Main | 300 | 39,814,663 | 6,228,555 | 43.91 |
| Patch | 300 | 2,570,532 | 3,425,420 | 5.72 |
| Main | 500 | 106,224,199 | 12,457,846 | 113.18 |
| Patch | 500 | 4,268,388 | 5,699,644 | 9.51 |

At 500 calls, the patch reduced lost heap by 91.6%. Memcheck reported 0 bytes possibly lost, 65,536 bytes reachable and zero memory-access errors. A positive residual remains at both workload sizes.

| Native measurement, median of three alternating runs | Main | Patch |
|---|---:|---:|
| Peak resident memory (MiB) | 155.35 | 16.81 |
| Elapsed time (seconds) | 1.33 | 0.89 |

Peak readings in KiB were 159044, 159092, 159076 on main and 17392, 17216, 17136 on the patch. Peak RSS includes live data and allocator overhead. The heap rows measure allocations Valgrind classified as lost at exit.

| Original allocation site | Directly lost bytes on main | Directly lost bytes on patch |
|---|---:|---:|
| `append_str` | 48,760,960 | 0 |
| `briev_bits_to_str` | 29,417,778 | 890,107 |
| `json_quote_into` | 24,093,952 | 0 |

The table groups direct losses by the first named frame after the allocator. The remaining profile includes JSON tree construction and lookup and owned string slices produced during HTTP and SSE processing. An isolated 500-iteration probe created an assembler, fed one tool-call delta, settled the reply, and closed the assembler each time. It returned all 500 expected tool calls and lost 2,210,739 bytes. At 100 iterations it lost 441,939 bytes. A separate 500-iteration parse-and-read probe using the same pinned JSON library lost zero bytes. In the native IR, `asm_feed_content` suspends the compiler’s allocation region while the scalar-only parse helper uses a closed region. These observations narrow the remaining investigation to ownership across the streaming call boundary. The standalone probe uses different inputs from the CLI benchmark, so its bytes cannot be subtracted from the CLI results.

The final executable matched main on stdout, session transcripts, every wire record and final file contents. All audit fields matched after excluding the timestamp and elapsed duration. The benchmark checked every tool name in order and every successful result. Native tests cover replacement by different messages of equal count, request-buffer release on settlement, and JSON escaping across a buffer growth with Unicode and embedded NUL. Connection failure and unsuccessful wire and audit writes produced the same diagnostics as main, with zero Memcheck errors. Recorded eight-turn serve and TUI sessions matched their reference outputs. A 6,000-fragment stream reproduced its transcript and complete wire response. The full suite was skipped locally at the user's request.

The benchmark runner on the development machine is `scripts/bench/mockbench.sh` from `8f60497`. Pass the CLI executable, one repetition and the call count. For heap measurements, wrap the executable with Valgrind Memcheck using `--leak-check=full --leak-resolution=low --show-leak-kinds=definite --errors-for-leak-kinds=none --error-exitcode=97 --num-callers=12`. Use a separate empty `HOME` and `TMPDIR` for each repetition.

## Streamed tool calls and transcript buffers

This round compares Codebender main at `795d8ce1` with the next campaign patch. Both native builds used the same optimized brievc 1.0.0 executable. The previous standard-library pin was `fa7ab8052`. The new pin is `c7110c4f0` on the fork branch `fix/codebender-json-view`.

The Briev standard library now lets a caller validate a JSON document or a framed range, walk object members and array entries by byte offset, and decode the selected values. The validator returns a boolean, so the assembler keeps no reference to the validation tree. The emitted code for the framed validation helper enters a closed allocation region. [Briev PR #233](https://github.com/Randozart/briev-lang/pull/233)

Codebender uses those offsets for streamed replies and tool arguments. Complete SSE frames can share the received packet. A continuation appends to the existing argument builder when the tool ID and name are already settled. The socket reader accumulates partial HTTP headers in one temporary byte buffer and scans only the new bytes plus up to three bytes of overlap. The session, wire and audit writers can emit JSONL from an owned encoder buffer and release it after a successful or failed write. Bulk session serialization uses one growing builder, and the audit result writer appends fields directly.

### End-to-end measurements

The local mock model served one HTTP request per tool call plus a final assistant response. The tools performed real file reads, edits and searches. Each measurement used an empty home and working directory. Heap figures come from Memcheck. Peak RSS comes from three alternating pairs of native runs.

| Build | Tools | Model requests | Definitely lost bytes | Indirectly lost bytes | Total lost MiB |
|---|---:|---:|---:|---:|---:|
| Main | 300 | 301 | 2,566,448 | 3,429,147 | 5.72 |
| Patch | 300 | 301 | 833,898 | 902,165 | 1.66 |
| Main | 500 | 501 | 4,269,397 | 5,698,677 | 9.51 |
| Patch | 500 | 501 | 1,355,230 | 1,516,007 | 2.74 |

At 500 calls, lost heap fell by 71.2%. Native peak RSS fell from 16.86 to 7.12 MiB. The individual peaks in KiB were 16964, 17368, 17268 on main and 7256, 7288, 7568 on the patch. The patched 500-call process had 0 bytes possibly lost and 65,536 bytes still reachable at exit. Both heap workloads reported zero invalid memory accesses.

There is still a leak. The patched 500-call run lost 1,135,174 more bytes than the 300-call run, about 5.5 KiB per additional model/tool iteration across those two measurements. An isolated assembler released its explicit buffers, returned all 500 expected tool calls, and lost 178,880 bytes, down from 2,210,739 on main. Those probe bytes measure a different workload and cannot be subtracted from the CLI total.

A diagnostic build with frame pointers enabled traced direct losses over 100 tool calls. The largest identified paths from the string allocator included 48,847 bytes copied from socket buffers in the stream step, 43,680 bytes in key slices made by the JSON parser, 17,226 bytes copying HTTP headers, and 15,147 bytes extracting the header block. Builder descriptors allocated by `with_capacity` accounted for another 28,032 directly lost bytes. The separately owned backing buffers are explicitly released. Direct-site counts exclude indirect losses and come from the diagnostic executable.

A separate upstream-only reproducer retains a single four-byte field while repeatedly parsing and discarding the rest of a JSON document. On upstream main `fa78e51c1`, it lost 157,104 bytes at 100 iterations and 787,504 at 500. Removing the allocating global and passing the same input inline produced zero lost bytes at both counts. This establishes a compiler ownership case independently of Codebender. It does not account for every remaining CLI allocation. [Briev issue #232](https://github.com/Randozart/briev-lang/issues/232)

### Reproduction and compatibility checks

Use the local `scripts/bench/mockbench.sh` runner from Codebender commit `8f60497` with the executable, `1` repetition and either `300` or `500` tools. For heap runs, wrap the executable with the Memcheck flags listed in the preceding section. All ordered tool results, stdout, session JSONL, wire records and final files matched the main build. Audit records matched after excluding only timestamps and elapsed times.

The focused fixtures were `stream`, `stream_live`, `session`, `audit`, `loop`, `loop_step` and `loop_compaction`. A separate 32-case comparison matched field reads against the existing tree parser, including overflow, fractional numbers, nested values, duplicate keys and Unicode strings. Additional loopback checks split the HTTP header delimiter at all three interior boundaries and compared short and oversized headers, unsupported transfer encoding, and an HTTP error with a response body. Connection, wire-log and audit-log failures matched main under Memcheck. Recorded serve and TUI sessions matched the reference, as did the complete transcript and wire response for 6,000 streamed fragments. The full suite was skipped locally at the user's request.

### Consuming the Briev #232 fix

Codebender pins Briev `dc1279c9e`, which combines the previous pin (`c7110c4f0`) with the entry-loop reclamation fix (`cb7b7f675`). The compiler can release the previous iteration’s allocations when it proves the loop only publishes a replacement field and cannot read the old value. The standard library matches the previous pin.

With the release compiler built by `cargo build --locked --release --bin brievc`, the native `tests/fixtures/load/reclamation_global_entry.bv` reproducer completed 50,000 updates under a 32 MiB address-space limit and printed `done`. Running `prlimit --as=33554432 -- /usr/bin/time -f %M ./reclamation_global_entry 50000` on the compiled fixture measured 1,876 KiB peak RSS. At 500 updates, Memcheck reported zero bytes definitely, indirectly or possibly lost, zero errors and 65,688 bytes still reachable at exit. These figures measure the isolated Briev fixture. Codebender’s `scripts/test.sh tests/tier1/stream_live.bv` passed all three tests with the same compiler and standard library.
