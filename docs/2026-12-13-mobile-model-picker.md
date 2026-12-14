# Mobile model picker (2026-12-13)

The Android client (`mobile/`) can now switch the active model and see which one
is active, matching the TUI's Ctrl-P picker (`src/agent/tui_models.bv`). The
selection is the **same per-profile preference the TUI writes**, so a model
chosen on the phone applies to the next TUI launch and vice versa.

## Why the harness needed a primitive

The TUI picker fetches the catalog (`oauth_models`) and saves a choice
(`oauth_save("model-" + oauth_profile(), …)`) in-process. The mobile companion
is a separate Python process that drives the compiled binary; it cannot call
those functions. Rather than duplicate the private-store format in Python
(which would violate "one source of truth" and drift from the TUI), the harness
grew a CLI surface over the same store:

```
codebender model            # print the effective model id
codebender model <id>       # validate, then save it as this profile's default
```

- `src/auth/store.bv`: `save_subscription_model(id)` — the setter, holding the
  same lock and writing the same `model-<profile>` record the TUI uses.
- `src/client.bv`: `effective_model_of(saved)` — the pure precedence (a valid
  saved subscription id wins, else `default_model_id`).
- `src/codebender.bv`: the `model` subcommand; and `serve` now takes its default
  from `saved_subscription_model()` exactly as `tui` does, so a saved selection
  applies to `serve` turns with no `--model`.

`effective_model_of` requires a *selectable* id (via `subscription_model_id`),
so a stale or corrupt record can never surface as the active model — it falls
through to the default. The `model` setter validates but does not require the
id to be in the live catalog (the catalog needs the relay/sign-in); the
companion adds that stricter check on top, because it is network-exposed.

## Companion protocol (`mobile/companion.py`)

Three ops were added; `poll` gained a field:

| op | request | response |
|---|---|---|
| `models` | `{"op":"models"}` | `{"models":[…],"model":<active>}` |
| `model` | `{"op":"model"}` | `{"model":<active>}` |
| `model` | `{"op":"model","model":<id>}` | `{"model":<id>}` |
| `poll` | (as before) | + `"model":<active>` |

- The companion runs `codebender model`/`codebender models` as short-lived
  subprocesses (`Chat.probe`), **without holding the poll condition lock** — a
  30 s probe would otherwise starve a concurrent long-poll past the client's
  read timeout.
- `model <id>` is refused while a turn is in flight, and the id must be in the
  catalog `models` just returned.
- Every `serve` turn is now launched pinned: `serve --session … [--model <id>]`.
  The explicit `--model` means a selection made between turns applies to the
  next turn even if the saved default changes under us.
- Rejections now carry a reason: the 409 body is `{"error":"…"}`, which the
  client surfaces (the old bare 409 could not).
- The polling response reports `model` instead of emitting a synthetic
  transcript event, so a reconnecting client learns the current model without
  replaying anything.

## Android (`mobile/src/io/odecode/mobile/`)

- `Connection.java`: a `Connection.Rejected` (IOException subclass) carries the
  server's `{"error"}` message; non-200 bodies are read from `getErrorStream`.
- `MainActivity.java`: a **model chip** under the title shows the active model's
  short name (the part after the provider prefix) and opens the picker on tap;
  the **⋮** menu gains **Choose model**. The picker lists the profile catalog in
  a single-choice dialog, confirms the choice with a `model` request, and updates
  the chip only on success. The chip mirrors `poll`'s `model` field, so it is
  correct after a reconnect. The chip is tappable only when online and idle.

## Verification (exact commands)

```bash
brievc check src/codebender.bv                                   # OK  (~7 s)
scripts/test.sh tests/tier1/model_command.bv                     # PASS
JSON_JAR=… mobile/tests/test.sh                                  # PASS (model picker…)
cd mobile && ./build.sh                                          # signed APK
scripts/build.sh                                                 # binary
```

- `tests/tier1/model_command.bv` (+ `.golden`) pins the pure precedence, the
  store round-trip under a synthetic `HOME` (the environ-clobber trick, since
  `SetEnv#` is not lowered by this backend), and that a non-subscription id is
  refused without clobbering the selection.
- The mobile JVM test exercises the real companion for `models` / `model`
  (select, reject, re-poll) against the fake harness.
- End-to-end against the compiled binary: `codebender model chatgpt/gpt-4o`
  then `printf 'hi\n' | codebender serve --scripted …` with **no** `--model`
  produced a wire request whose `"model"` was `chatgpt/gpt-4o`.

## Limits

- The picker lists ChatGPT subscription models only. `openrouter/…` models are
  chosen on the host with `--model` and are not in the catalog; the mobile app
  does not offer them.
- Saving a model requires a signed-in host profile and the relay up (the catalog
  call needs the network); the error is shown verbatim in a toast.
