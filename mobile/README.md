# Codebender for Android

An Android 8+ client and single-user Linux companion for Codebender. Build the matching harness with `scripts/build.sh` before starting the companion. It needs the `sessions` and `serve-one` commands.

## Connect

1. Build the debug APK as described below, then install it on Android. The app only requests internet access.
2. On the machine where the TUI works, use the absolute path to this directory’s `companion.py`. Use the same shell environment and keep the usual model relay running. You'll need Python 3.9+ and OpenSSL. Run `hostname -I` to find the machine's private IPv4 address or `tailscale ip -4` for Tailscale.
3. In the directory you want Codebender to work in, run the following command, replacing the address and paths.

```sh
python3 /path/to/codebender/mobile/companion.py 192.168.1.42 --binary ~/codebender/build/codebender
```

If `codebender` is on PATH you can omit `--binary`. If you normally use a launcher such as `codebender-live`, pass its executable path to `--binary` so it can set up the relay and model environment. Leave the companion running. Use the same trusted Wi-Fi network or a private VPN on both devices. Allow TCP port 8743 from the phone only. Use --port to change it. Never forward this port to the public internet.

4. Transfer the entire printed code privately to the phone, paste it into the app and tap **Connect**. Try “Summarize this repository without editing anything.” Tap a tool row to inspect arguments and output. To group consecutive calls between responses, enable **⋮ → Collapse tool calls**. Tap a count such as **3 tool calls** to show or hide that group. Failed calls are flagged even when collapsed. The setting is saved on the phone and is off by default. Select text to copy it. The square stops the active process group. Changes already made remain on disk.
5. The model chip under the title shows the active model; tap it (or use the top-right **⋮** menu → **Choose model**) to switch. Expand **OpenAI** for the host’s signed-in ChatGPT catalog or **OpenRouter** for its live catalog. For OpenRouter, export `CODEBENDER_API_KEY` in the companion’s environment and keep the OpenRouter relay running for turns. Type in **Search models** to see matching IDs across both providers without expanding them first. Selecting a model saves it as the host profile’s default for the next turn.
6. Open **⋮ → Sessions** between turns to resume a saved chat, newest first. Each title comes from the first prompt, with the session ID underneath. The TUI shares this list: use **Ctrl-R** or `/sessions`, then arrows and Enter (Esc cancels). The plus button or `/new` in the TUI starts a fresh chat. Closing the app leaves work running. Reopen to catch up. Ctrl+C on the computer stops the companion. Each restart clears the in-memory chat and reuses the saved pairing credentials. If the address or port changes, paste the updated printed code. Tap the retry status or use the top-right menu to pair again.

## Code in chat

Use triple backticks with `briev` or `bv` on the opening line and the closing backticks on their own line. Chat uses the file reader’s syntax colors and saved text size for these blocks and for excerpts sent with **Ask →**. Untagged blocks with recognizable Briev declarations or `term` statements also get highlighting. Swipe sideways inside a block to read long lines, or tap **Copy** to copy just the code. Replies are formatted when the assistant finishes a text block, not on each streaming update.

## Read Briev source

Start the updated companion in the project root and open **⋮ → Briev files** on the paired phone. Filter by any part of the path, then tap a file. Try filtering for `src/agent` in Codebender. The reader shows the working copy as it was when opened, including uncommitted changes. Go back and reopen a file to refresh it. Reading works during a turn and sends no prompt to the model.

Long lines wrap under the same line number. **A−** and **A+** adjust the saved text size. **Find in file** matches case-sensitive text. Use **↑** and **↓** to cycle through matching lines. Back returns to the filtered list, then to chat.

To ask about code, tap a **line number** to highlight or deselect it. For a block, tap the first number and long-press the last. Repeat for separate blocks in the same file. **Clear** removes all highlights. Tap **Ask →** to preview the selected text with its path and line ranges, then enter a prompt. **Back** lets you adjust the selection without losing your prompt. **Send** posts one message to the current chat, including a resumed session, and leaves any draft in the chat composer alone. Wait for any running turn to finish before sending. The prompt and excerpts together must fit within 16,000 characters.

The paired companion supports `briev_files` and `briev_source` (with a relative `path`). These read-only operations cover regular UTF-8 `.bv` files up to 256 KiB, including untracked and ignored files. Hidden paths and symlinks are excluded. The list is limited to 10,000 files.

The native highlighter adapts common token rules from the [Briev TextMate grammar](https://github.com/odecode/briev-grammar/tree/e56be090fe22d21ba852380977b829781bd64982) under [Apache 2.0](res/raw/briev_license.txt). It handles comments, strings, contracts, keywords, types, numbers, calls and intrinsics. Embedded render markup has no separate highlighting.

## Read a session’s event log

Open **⋮ → Session event log** to see messages, tool calls, results, errors and turn endings in chronological order. The list updates during a turn without jumping to the newest entry. Consecutive assistant fragments appear as one message. Tap a row for its full, selectable text; **Back** returns to the list.

For an older chat, first select it under **⋮ → Sessions**. Its log shows the events reconstructed from the saved transcript, not the original stream timing or the host’s raw audit and wire files.

## Trust and limits

Treat the code like a password. It contains the address, a SHA-256 certificate pin and a random bearer token. Anyone with it and network access can direct Codebender with your account's permissions. Use a restricted account or isolated workspace for sensitive projects. The working directory is not a sandbox. The app stores the code in private preferences with backups disabled. Forgetting it removes the local copy. To revoke access, stop the companion, run `python3 /path/to/codebender/mobile/companion.py --rotate-key`, then start it again and pair with the newly printed code. Use the same `--state-dir` option for both commands if you set one. Credentials are stored in the user state directory (`~/.local/state/codebender-mobile` by default, or under `$XDG_STATE_HOME` if set). Model calls and Codebender's own session and wire files on the host still follow its usual behavior.

There is one active chat per companion. The app uses HTTPS long polling with a cursor. The transcript stays in companion memory until reset or exit. Very large transcripts can consume memory on both devices. Paired devices can read chats across working directories under the host account’s `~/.codebender/sessions/`. Resuming does not change the working directory. Avoid writing to the same session simultaneously from two clients. This version has no background notifications or approval prompts.

The companion speaks three extra operations for the model picker. `models` returns the profile's ChatGPT catalog and the active model; `model <id>` validates the id against that catalog, runs the harness's `codebender model <id>` command (persisting the same per-profile selection the TUI writes) and reports the new active model; `model` with no id just reports the active one. Every `poll` response carries the active `model`, so all clients stay in sync. Selecting a model is refused with HTTP 409 while a turn is running, and all three ops run the harness without holding the poll lock.

The companion uses `sessions` to list chats and `resume` to replay the selected transcript without running tools. It launches `serve-one --session <id>` for each new message. The harness loads the saved history and treats stdin, including line breaks, as one request. Each message is limited to 16,000 characters.

## Get an update from your phone

With both devices on Tailscale, ask Codebender to run this from the repository root and return the URL:

```sh
export ANDROID_HOME="$HOME/Android/Sdk"
mobile/build.sh && scripts/share-apk.sh
```

Open the link in your phone browser within 15 minutes. Open the downloaded APK and confirm **Update**. Android may ask you to allow installs from that browser. Use the same signing key as before to keep your pairing. For a fresh link without rebuilding, run `scripts/share-apk.sh` alone.

The script needs a running systemd user manager, BusyBox httpd, OpenSSL, curl and the Android build tools. It verifies and serves a snapshot of just the APK over HTTP on the host's Tailscale IPv4 address (Tailscale encrypts the connection). Keep the random link private: anyone who can reach that address and knows the link can download the APK until expiry. The phone must be allowed to reach the printed TCP port. No companion restart is needed.

## Build and verification

From this `mobile/` directory, set `ANDROID_HOME` and run `./build.sh` on Linux with JDK 17, Android SDK platform 35, build tools 35.0.0, zip and Bash. This produces Codebender.apk and verifies the signature. Keep the generated debug key under ~/.android for your own upgrades. If you installed an APK signed with a different key, uninstall it before installing your locally signed build. For a custom signing key set KEYSTORE and KEY_PASS.

Run `JSON_JAR=/absolute/path/to/json-20240303.jar tests/test.sh` with the org.json library from Maven Central. This test runs the Java networking code on a JVM against the real HTTPS companion and a fake executable that replays the tool section of Codebender's tests/tier1/serve.golden and answers the model-picker probes. It checks bad pins and tokens, tool delivery, replay, multiline follow-up context, live output, cancellation, reset, the model catalog/select/reject path, and pairing credential persistence and rotation. It does not exercise Android UI or a live model.
