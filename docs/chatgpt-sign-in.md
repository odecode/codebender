# ChatGPT subscription sign-in

Codebender registers as a native public client under its own name. Each login
binds a loopback listener, creates a fresh PKCE verifier, state and nonce,
and waits up to five minutes for the browser. The issued client ID binds the
profile to its registration. OpenSSL checks the ID token's RS256 signature
against OpenAI's published JWKS. Codebender checks issuer, audience, expiry,
nonce, subject continuity and the granted plan scope before storing credentials.
The user chooses the account in the browser on subsequent sign-ins.
[OpenAI registration and sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in)

Selecting a model with the `chatgpt/` prefix routes the turn and compaction
requests to the public Responses API. Each request sends the required history,
groups local functions into a namespace, and sets `stream: true` and
`store: false`. Text arrives incrementally. Codebender accepts tool calls
from a completed response and returns their results with the original call IDs.
Explicit failures and interrupted streams end the turn with an error.
[OpenAI inference guide](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference)

## Picking a model inside the TUI

Press Ctrl-P or submit `/model` to open the current profile’s subscription
catalog. Up and Down move the highlight, Enter selects, and Esc returns to
the conversation. The picker preserves a draft opened with Ctrl-P. A selection
updates the active model for subsequent turns and saves the TUI default for
that profile. Starting the TUI with `--model` overrides the saved default.

## Validation on December 12, 2026

The Linux native build used the repository's pinned brievc 1.0.0 at
`826c1a400493c6085246c62a106438a4ad73e88e`. The integration check used an
isolated home directory, synthetic credentials and two local Briev HTTP fixtures.
It covered registration, a signed ID token carrying the current login nonce,
a model list after rotating the refresh token, and a two-call turn that read
`example.txt` and returned its contents. Premature EOF and an explicit
`response.incomplete` each produced a turn error. Logout sent the replacement
refresh token to the revocation endpoint, then removed locally saved tokens.
The credential file mode was 0600. The turn and wire records contained no
fixture bearer or refresh token.

For a focused check on the pinned checkout, run

```bash
scripts/pin-check.sh
scripts/build.sh build/chatgpt
scripts/test.sh tests/tier1/chatgpt_responses.bv tests/tier1/stream_live.bv
../briev-synced-main/target/release/brievc build tests/tier1/chatgpt_identity.bv --out build/chatgpt-tests --stdlib-path ../briev-synced-main/lib
build/chatgpt-tests/chatgpt_identity | diff -u tests/tier1/chatgpt_identity.golden -
```

The pinned `brievc test` command drops libraries declared with `#Link` during
its separate link step. This affects the identity test and existing tests
that link the live authentication path, including `cli_run`. The normal
native build resolves libcrypto. The full suite and a personal-account
consent flow were outside this validation. [Briev issue #237](https://github.com/Randozart/briev-lang/issues/237)

`scripts/test.sh tests/tier1/tui_model_picker.bv` passed. A separate
pseudo-terminal check exercised the native TUI against a local Briev provider
fixture in an isolated network namespace. The first request used one model.
After switching with Ctrl-P and the arrow keys, the second request used the
other model and included the prior user and assistant messages plus the draft.
The check also covered cancellation, the `/model` command, hidden catalog
entries, profile isolation, and the saved model after relaunch.
