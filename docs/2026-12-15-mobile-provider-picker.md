# Mobile provider picker (#156)

The picker now includes OpenRouter when the companion has `CODEBENDER_API_KEY` and uses the OpenRouter live host. The public catalog request sends no key. The catalog is for discovery; availability, pricing, and account restrictions on inference still apply. The selected ID retains its provider prefix in the profile preference; only the outer `openrouter/` is removed on the wire. See `mobile/README.md` for setup.

Checks on the pinned checkout:

- `scripts/pin-check.sh`: checkout and pin `644a6b14a3fe16f90e9a8aa40dd3440b402f007c`, compiler `1.0.0`.
- `brievc check src/codebender.bv`: `OK`.
- `scripts/test.sh -j2 tests/tier1/model_command.bv tests/tier1/model_table.bv`: both passed.
- `scripts/test.sh tests/tier1/smoke.bv`: `PASS smoke`, run `smoke-1797344320997457031`.
- `scripts/build.sh` built `build/codebender`; `./build/codebender version`: `codebender 0.0.1`.
- `scripts/test.sh -j`: 37 files passed, exit 0.
- `JSON_JAR=$HOME/Android/lib/json-20240303.jar mobile/tests/test.sh`: catalog test OK; mobile smoke and pairing persistence/rotation passed.
- `ANDROID_HOME=$HOME/Android/Sdk mobile/build.sh`: `Verifies`; v2/v3 signatures verified.

A live public catalog probe returned 469 IDs. A scripted `serve-one` turn using the saved `openrouter/openai/example:free` preference logged `openai/example:free` as the wire model. No paid inference or physical-device interaction was tested.
