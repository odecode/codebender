# 2026-12-02 — Minimal client `run` / `chat` (#33)

Ticket #33 adds the last Phase 4 piece: the `run` and `chat` subcommands over
the turn loop (#32), rendering the protocol events as human-readable text, plus
a raw-JSONL mode for scripts.

## Shape

- `src/agent/render.bv` — the pure renderer (L6 interface on L5 `protocol.bv`):
  - `render_event(e)` — one event as one readable line;
  - `render_events(evs)` — the readable stream (one line per event);
  - `render_raw(evs)` — the identity on `event_line`: the JSONL unchanged.
  Rendering has no timestamps, host paths, run ids or terminal width, so it is
  golden-testable.
- `src/client.bv` — the client core:
  - `parse_args(args, defaults)` — pure, total argument parsing (`run`/`chat`,
    `--prompt`, `--raw`, `--session`, `--wire`, `--model`, `--scripted`,
    `--max-steps`); a missing value or an unknown flag is an explicit `Err`,
    never a silent default, and `run` without `--prompt` is rejected.
  - `run_source(req, source)` — one turn via `make_turn_config` + `run_turn`.
  - `chat_lines(req, source, bodies, lines)` — one turn per stdin line,
    threading the transcript and accumulating events.
  - `load_scripted(path)` / `live_endpoint()` / `live_key()` — the offline and
    live sources.
- `src/codebender.bv` — CLI dispatch: `run` and `chat` build a `TurnConfig` +
  `ModelSource`, call the loop, and emit via `emit_events` (readable vs raw).
  `serve` is out of scope (future).

## Offline seam

The live path needs the TLS relay and a key, which the suite must not depend on
(D7). Two seams, both deterministic:

1. **In-process, what the test uses.** `run_source` / `chat_lines` take a
   `ModelSource` by value; the test passes `ModelSource.Scripted(bodies)` built
   from canned SSE. Rendering is a pure function of the returned `List<Event>`,
   so the test pins the rendered bytes with no network. This is the seam the
   ticket calls for ("the renderer + a run_scripted helper are pure and called
   directly by the test").
2. **The compiled binary.** `run` / `chat` accept `--scripted <path>`: a JSONL
   file whose every line is one JSON string holding a raw SSE response body,
   consumed one body per model call (`load_scripted`). A real
   `./build/codebender run --prompt ... --scripted ...` therefore replays a
   scripted turn offline. This is why the flag exists rather than only the
   in-process seam: it lets a script or a manual smoke drive the binary
   deterministically.

Live runs are configured by environment (`CODEBENDER_RELAY_PORT`,
`CODEBENDER_CONNECT_HOST`, `CODEBENDER_HOST`, `CODEBENDER_PATH`,
`CODEBENDER_API_KEY`) and never manage the relay (D9). With no relay the
client fails clearly: `[error] connect_failed` / `[turn_end] error`.

`chat` reads stdin as a whole (`read_lines("/dev/stdin")`, a stdlib call — no
private reader) and runs a turn per line. A minimal client batches the input;
per-line streaming reads are a later concern.

## Acceptance — the offline golden

`tests/tier1/cli_run.bv` (+ `tests/tier1/cli_run.golden`) is hermetic and
deterministic: the fixture repo `tests/fixtures/loop/repo` (with its committed
`AGENTS.md`) supplies the working directory, the session/wire artifacts live at
fixed `/tmp` paths and are removed before and after, and no timings, run ids or
network output are printed. It pins:

1. parsing (recognised flags land in the request; a bare `run` is an explicit
   `Err` naming the missing `--prompt`);
2. a scripted turn — a real `read` of the fixture `AGENTS.md` — rendered as
   readable text;
3. raw mode byte-for-byte equal to `event_line` over the same events
   (`raw_matches_event_line=true`);
4. `chat` over two stdin lines: two turns, threaded transcript, rendered.

There is deliberately no interpreter `test` block: `brievc test`'s typed path
skips `desugar::rewrite_enum_variant_access`, so a block whose closure contains
a qualified imported-enum construction (`ModelSource.Scripted(...)`,
`protocol.Event` values) fails to compile (upstream #207, recorded for #32).
`brievc build`/`check`/native-test are unaffected, so the native golden is the
acceptance path.

## Verification

```
$ scripts/pin-check.sh
toolchain.toml commit : 1f661ee80669d59bbff02c54e65c698fae5dfcea
checkout HEAD         : 1f661ee80669d59bbff02c54e65c698fae5dfcea
toolchain.toml version: 1.0.0
brievc --version      : 1.0.0

$ scripts/build.sh && ./build/codebender version
built: build/codebender
codebender 0.0.1

$ scripts/test.sh tests/tier1/cli_run.bv
== tests/tier1/cli_run.bv
PASS cli_run
1/1 passed

$ scripts/test.sh
== tests/tier1
PASS audit
PASS bounded
PASS cli_run
... (all 31 tests)
PASS tools_read_write
31/31 tests passed; 20/20 files passed

$ ./build/codebender run --prompt "hello"           # relay down
[error] connect_failed
[turn_end] error in=0 out=0
```

No stdlib gap was opened: `docs/stdlib-gaps.md` is unchanged. Upstream work: none
(#207 is pre-existing and did not block this ticket).
