# Stdlib gaps the harness needs

Each row is something codebender needs that Briev's stdlib does not yet provide.
The rule: **fix it upstream**, never carry a private copy. Work lands in a Briev
worktree, is upstreamed, and reaches the harness through the pin in
`toolchain.toml`. Until upstream merges, it reaches the harness through the
downstream `codebender` toolchain branch ([toolchain-branch.md](toolchain-branch.md)).

Status legend: ☐ not started · ◐ in progress · ☑ upstreamed · ✗ descoped

| # | Need | Proposed stdlib path | Status | Notes |
|---|---|---|---|---|
| 1 | HTTP client | `std/net/http_client.bv` | ◐ | PR #180 open; merged into `codebender`. Server exists; client does not. Request writer + response parser (Content-Length, chunked), redirects. |
| 2 | SSE framing | `std/net/sse.bv` | ◐ | PR #178 open; merged into `codebender`. Incremental `data:`/`event:`/`[DONE]` parsing. |
| 3 | DNS resolver | `std/net/dns.bv` | ☐ | `/etc/resolv.conf` + UDP A-record query. **Optional** while the relay resolves names. |
| 4 | TCP client helper | `std/net/socket.bv` | ☑ | `sock_connect` already present. |
| 5 | JSON extensions | `std/json.bv` (extend) | ☐ | Only if streaming parse or object iteration proves too weak. |
| 6 | CSPRNG | `std/os/rand.bv` (extend) | ✗ | Descoped with TLS (D7). `std/os/rand.bv` is deterministic splitmix64; sufficient for jitter. |
| 7 | SHA-256 / HMAC / HKDF / AES-GCM / X25519 | `std/crypto/*` | ✗ | Descoped with TLS (D7). |
| 8 | ASN.1 / X.509 | `std/crypto/asn1.bv`, `x509.bv` | ✗ | Descoped with TLS (D7). |
| 9 | TLS 1.3 client | `std/net/tls.bv` | ✗ | Descoped. Handled by an external relay; see [tls-relay.md](tls-relay.md). |
| 10 | Bounded process spawn (fork + pipe + poll + kill + wait) | `std/os/process.bv` (fill the stub) | ☐ | Not a blocker: the harness implements it over the raw `std/posix/syscall.bv` lane in `src/agent/bounded.bv` (fs.bv's house pattern). A shared lane would remove the duplicated fork/exec dance; revisit when `os/process.bv` is filled. A `cwd` parameter on the spawn lane would also let `src/tools/bash.bv` drop its `cd -- <quoted cwd> &&` prefix. |
| 11 | `mkdir` (create a directory) | `std/os/fs.bv` (extend) | ◐ | PR #199 open; merged into `codebender` at `957f3cd06`. `SYS_MKDIR` existed but no wrapper. `create_dir(path)` is a thin `mkdir(2)` (mode 0755); the harness's `write` tool composes a recursive create-all from it. |
| 12 | Terminal control (isatty, raw mode, size, blocking key read) | `std/os/tty.bv` (fill the stub) | ☑ | The stub is now the ioctl(2) layer: `isatty`, `raw_enter`/`raw_restore` (cfmakeraw flags over a saved termios), `winsize` (TIOCGWINSZ), and `read_byte`. Merged into `codebender` at `a911b97f7` (upstream PR #210); the harness wrapper is `src/agent/term.bv` (issue #51). |
| 13 | Transient heap-string ownership: a `String` returned by a callable and dropped by the caller is never reclaimed, and there is no way for the harness to free one | upstream compiler reclamation (drop/last-use ownership) + a `String` dispose path | ☐ | Filed as Randozart/briev-lang#223 (repro survives PR #222). `free x;` rejects locals (`is_mutable_location` requires a state field), `~<- x;` is a no-op for a `String` local, and a manual `Free#` on an `Alloc#`-backed String double-frees against the compiler-inserted `__briev_region_free`. The per-call `json_parse`/`sse` storage is the dominant per-turn residual in the TUI (issue #65). |
| 14 | Environment enumeration: read the raw `KEY=VALUE` entries of the captured `environ` (to build a curated `envp` for `execve`), not just a value lookup | `std/env.bv` (extend) | ☐ | `get_env` returns a *value* String only; `execve(2)` needs the original `KEY=VALUE` C entries, and rebuilding them from `get_env` allocates-and-leaks one String per key (gap #13). The bash tool therefore reads the captured environ directly in `src/agent/bounded.bv` (`env_entry_matches` / `environ_entry` / `envp_collect`) — a local read over the compiler-owned pointer, not a vendored module. A `std/env.bv` entry enumerator (or an `envp` parameter on the spawn lane, gap #10) would remove the walk. Exposed by issue #85 (curated child env for the bash tool). |
| 15 | Decode a complete recorded response with bounded stack use and release temporary JSON buffers | `std/json.bv` | ◐ | Pinned on the memory campaign branch. [Briev PR #229](https://github.com/Randozart/briev-lang/pull/229) |
| 16 | Append through a single writer and frame an HTTP request from borrowed bytes | `std/string_builder.bv`, `std/net/http_client.bv` | ◐ | Pinned at `fa7ab8052`. [Briev PR #230](https://github.com/Randozart/briev-lang/pull/230) |
| 17 | Validate and read selected fields of streamed JSON without retaining the parse tree | `std/json_view.bv` | ◐ | Pinned at `c7110c4f0`. [Briev PR #233](https://github.com/Randozart/briev-lang/pull/233) |
| 18 | Streaming file/tree SHA-256 for local test evidence (#143) | `std/checksum.bv` | ☐ | Separate from TLS (#7). The Linux smoke pilot uses bounded system `sha256sum` on a normalized GNU tar stream, not a private implementation. Native hashing would remove this tool dependency. |

When a gap is closed upstream, replace its row status and record the upstream
commit here. When a gap is descoped, keep the row (with ✗) so the decision is
visible.
