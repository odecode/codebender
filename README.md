# Codebender

Codebender is a native coding agent written in [Briev](https://github.com/Randozart/briev-lang). Run it in the directory you want to work on: it can search and read files, write and edit them, and run shell commands. Use the terminal UI for an interactive session, JSONL over stdio for a front end, or the [Android app](mobile/README.md) to work from your phone.

The harness under `src/` is entirely Briev, including the model client and tool loop. HTTP and SSE come from the pinned Briev standard library; a local stunnel relay handles TLS for live model calls. The optional Android client and its Linux companion are separate from the harness.

## Build on Linux

You'll need Git, Rust/Cargo (to build the compiler), clang, lld, LLVM, a C build toolchain, Z3 and OpenSSL development headers (`libssl-dev` on Debian/Ubuntu). From the repository root, fetch the exact compiler revision in [`toolchain.toml`](toolchain.toml) into a dedicated sibling directory:

```bash
repo=$(sed -n 's/^repo[[:space:]]*=[[:space:]]*"\([^"]*\)"/\1/p' toolchain.toml)
commit=$(sed -n 's/^commit[[:space:]]*=[[:space:]]*"\([^"]*\)"/\1/p' toolchain.toml)
git init ../briev-synced-main
git -C ../briev-synced-main fetch --depth 1 "$repo" "$commit"
git -C ../briev-synced-main checkout --detach FETCH_HEAD
(cd ../briev-synced-main && cargo build --release --bin brievc)
scripts/pin-check.sh
scripts/build.sh
./build/codebender version
```

Using another checkout? Set `BRIEV_ROOT` for `pin-check.sh`, and `BRIEVC` and `BRIEV_STDLIB_PATH` for the build and test scripts. The pin check warns on a different commit and fails on a different compiler version.

## Try one turn offline

This example replays a canned model response. It needs no account, key or relay, and keeps the demo separate from your saved chats:

```bash
./build/codebender run --prompt hi --scripted tests/fixtures/serve/text.jsonl \
  --session "$(mktemp -d)/demo.jsonl"
```

Look for `Hello from serve.` in the output. Add `--json` (alias `--raw`) to see the events instead of rendered text.

## Connect a live model

Install stunnel (`stunnel4` on Debian/Ubuntu), then run `scripts/relay.sh start`. On first use it installs the [example configuration](scripts/relay.conf.example) at `~/.config/codebender/relay.conf`. If you already have a custom configuration, check that it contains the stanzas for your provider. See [TLS relay setup](docs/tls-relay.md) for ports and troubleshooting.

**ChatGPT subscription:** Run the following, opening the login link in a browser on the same machine. Your account must permit plan sharing.

```bash
./build/codebender login
./build/codebender models                 # list the models available to your profile
./build/codebender tui                    # press Ctrl-P and select one before sending
```

The TUI and mobile companion share the model saved for your profile. Use `model` to inspect the effective default or `model <id>` to save a catalog choice. For `run` and `chat`, pass the desired `chatgpt/…` ID with `--model`. See [ChatGPT sign-in](docs/chatgpt-sign-in.md) for authentication details. `login-status` inspects the profile; `logout` disconnects it. Set `CODEBENDER_CHATGPT_PROFILE` to use a separate profile.

**OpenRouter API key:** Set `CODEBENDER_API_KEY` in your environment, then run `./build/codebender run --prompt "Explain this repository"`. To override a saved ChatGPT choice in the TUI, pass `--model openrouter/<provider>/<model>` with your chosen model ID.

## Work with a session

| To… | Use |
| --- | --- |
| Work interactively | `tui`. **Ctrl-T** toggles compact/full tool output; **Ctrl-P** or `/model` opens the model picker. |
| Scroll session history | **↑ / ↓** move one row, the mouse wheel moves three, and **Page Up / Page Down** move one screen. Hold **Shift** to select text in terminals that support it. |
| Switch chats while an agent works | **Ctrl-R** or `/sessions`, then arrows and Enter. Choose **+ New chat** or type `/new` to start another agent without interrupting the first. |
| Check progress | In the picker, `*` marks the current chat, `[running]` marks active turns, and `[unread]` marks background completions until you open the chat. |
| Inspect saved chats outside the TUI | `sessions` lists them; `sessions <id>` prints the saved messages as JSONL. |
| Send prompts from a script | `run --prompt <text>` for one turn; `chat` for one turn per stdin line. Both support `--json`. |
| Consume streamed events | `serve` emits JSONL for one prompt per stdin line; `serve-one` treats all of stdin as one multiline prompt. |

Each chat keeps its own draft and runs one turn at a time. If you press Enter while that chat is busy, your draft stays in the input line; submit it again when the turn ends. Agents share the working directory, so avoid asking them to edit the same files at once. Badges last for the current TUI process. Quitting the TUI stops its agent workers.

Use `--session <id>` to continue the same conversation across invocations. A bare ID names `~/.codebender/sessions/<id>.jsonl` (default ID: `default`); an explicit path is used as given. The transcript, `.wire.jsonl` and `.audit.jsonl` sidecars can contain prompts, model traffic and tool output. Treat them as private. Tools run with your account's permissions; the working directory is not a sandbox.

`write` and `edit` stage atomic replacements. They refuse symlink paths, multiply linked files, special files, and targets whose permissions or extended metadata they cannot safely preserve. Concurrent changes may require re-reading and retrying. The shell still has direct filesystem access; it does not use these safeguards.

Shell tools require Linux x86-64 with `close_range(CLOSE_RANGE_CLOEXEC)` (Linux 5.11+) and `no_new_privs`. They receive `/dev/null` as stdin, cannot inherit extra open descriptors across exec, and cannot gain privileges through setuid or file capabilities. Run as an unprivileged user.

**On Android:** Pair the app with the Linux companion over trusted Wi-Fi or Tailscale. The agent runs on the computer, not the phone. Use **⋮ → Sessions** to resume a chat and **⋮ → Session event log** to inspect messages, calls and results. The [mobile guide](mobile/README.md) covers pairing, building and transferring the APK.

## Test and contribute

```bash
scripts/test.sh tests/tier1/smoke.bv   # one offline test
scripts/test.sh -j                     # full Briev suite; defaults to nproc workers
scripts/test.sh -j 2                   # cap parallel builds on a smaller machine
scripts/eval.sh --scripted             # evaluate task outcomes without a live model
```

When the agent works on Codebender itself, `test_run` runs the smoke test and `test_lookup` checks for reusable evidence. Both take `{"suite":"smoke"}`. Reuse applies only to optional repeats, not the full suite or required checks.

See the [evaluation guide](eval/README.md) for how tasks are scored, [DESIGN.md](DESIGN.md) for the architecture, and the [contributor workflow](docs/workflow.md) for tickets and verification. Briev stdlib gaps are [tracked upstream](docs/stdlib-gaps.md) rather than vendored in the harness.
