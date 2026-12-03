# 2026-12-03 — Session ids, `~/.codebender/sessions/`, `--json` (#50)

Ticket #50 lands the session-identity and output-mode surface the CLI was
missing: `--session <id>` resolves to a per-user session file, and `--json` is
the documented name for the raw-JSONL output mode (`--raw` stays as an alias).

## Resolution rules

A session argument is either a **bare id** or a **path**:

| Argument | Kind | Resolves to |
|---|---|---|
| `foo` | bare id (no `/`, not ending `.jsonl`) | `$HOME/.codebender/sessions/foo.jsonl` |
| `default` (absent) | default bare id | `$HOME/.codebender/sessions/default.jsonl` |
| `nested/foo` | path (contains `/`) | `nested/foo` verbatim |
| `foo.jsonl` | path (ends `.jsonl`) | `foo.jsonl` verbatim |
| `/tmp/x.jsonl` | path | `/tmp/x.jsonl` verbatim |

The default id is **`default`**. When the argument is a bare id, the CLI creates
`$HOME/.codebender/sessions/` (and `$HOME/.codebender/`) on first use — an
existing directory is success (idempotent). A path argument is used exactly as
given; no directory is created for it.

`$HOME` is `get_env("HOME")`, falling back to `/tmp` when it is unset or empty
(a writable absolute fallback). The wire sidecar always sits beside the session:
`<session>.wire.jsonl`.

## Shape

- `src/client.bv`:
  - `home_dir()` — `$HOME` or `/tmp`.
  - `resolve_session_path(arg, home)` — **pure**: the bare-id/path rule above.
  - `session_arg_is_path(arg)` — contains `/` or ends `.jsonl`.
  - `session_dir(home)`, `wire_path_for(session)`, `resolve_wire_path(wire_arg,
    session)` — the sidecar rule.
  - `ensure_session_dir(home)` / `ensure_dir_one(dir)` — the one filesystem side
    effect; EEXIST is success.
  - `with_session_paths(req, session, wire)` — a pure copy with resolved paths.
  - `parse_run_args` accepts `--json` as well as `--raw` (both set `raw`); the
    wire argument defaults to `""`, meaning "derive beside the session".
- `src/codebender.bv`:
  - `resolve_request_paths(req)` — resolve the parsed argument, creating the
    sessions directory for a bare id, then return a request with concrete
    session/wire paths. `run_command` / `chat_command` call it once.
  - `default_client_defaults()` now yields the session argument `default` and an
    empty wire path.
  - help text documents `--session <id>` and `--json`.

The resolution is a pure function of `(session arg, HOME)`: only `home_dir`
reads the environment and only `ensure_session_dir` touches the filesystem, so
the golden test pins the rules with a synthetic home and never touches the real
`$HOME`.

## Acceptance — the offline golden

`tests/tier1/cli_session.bv` (+ `tests/tier1/cli_session.golden`) pins:

1. the resolution rules (bare id, default id, absolute path, relative path,
   `.jsonl` path) and the `session_arg_is_path` predicate;
2. the wire sidecar (`<session>.wire.jsonl`, explicit `--wire` override);
3. the default id (`default`) and its resolution;
4. that `ensure_session_dir` creates the sessions directory (proved by a
   follow-up `create_dir` reporting EEXIST) and is idempotent;
5. that `--json` and `--raw` both select the raw mode and a plain run does not;
6. that `render_raw(evs)` is byte-for-byte `event_line` over the stream
   (`raw_matches_event_line=true`).

Hermetic: fixed synthetic paths, no timings, no network, no run ids. The one
filesystem side effect lives under the fixed `/tmp/cb-cli-session-home`.

## Verification

```
$ scripts/pin-check.sh
toolchain.toml commit : 1f661ee80669d59bbff02c54e65c698fae5dfcea
checkout HEAD         : 1f661ee80669d59bbff02c54e65c698fae5dfcea
toolchain.toml version: 1.0.0
brievc --version      : 1.0.0

$ scripts/build.sh
built: /home/otto/code/cb-wt-50/build/codebender

$ scripts/test.sh tests/tier1/cli_session.bv
== tests/tier1/cli_session.bv
PASS cli_session
1/1 passed

$ scripts/test.sh tests/tier1/cli_run.bv
== tests/tier1/cli_run.bv
PASS cli_run
1/1 passed
```

The compiled binary, with a synthetic home and a scripted (offline) source:

```
$ HOME=/tmp/cbhome ./build/codebender run --prompt hi --session foo
$ ls /tmp/cbhome/.codebender/sessions/
foo.jsonl  foo.jsonl.wire.jsonl

$ HOME=/tmp/cbhome2 ./build/codebender run --prompt hi --session /tmp/x.jsonl
$ ls /tmp/cbhome2          # no .codebender: a path is used verbatim
(empty)

$ ./build/codebender run --prompt hi --scripted /tmp/cb-scripted.jsonl --json > /tmp/a
$ ./build/codebender run --prompt hi --scripted /tmp/cb-scripted.jsonl --raw  > /tmp/b
$ diff /tmp/a /tmp/b       # identical
```

No stdlib gap was opened: `create_dir` (gap #11) was already merged into the
`codebender` toolchain branch. Upstream work: none; no compiler bug was hit.
