# Android reader verification, 2026-12-16

Local checks from the repository root with JDK 17 on PATH.

- `JSON_JAR=/tmp/json.jar mobile/tests/test.sh` (org.json 20240303) passed both Python suites, Java assertions including HTTPS source retrieval and path rejection, and pairing restart and rotation checks.
- `BT=/tmp/android-15 API=/tmp/android-35/android.jar KEYSTORE=/tmp/reader.jks mobile/build.sh` built the debug APK. The signer verified v2 and v3 signatures.
- `scripts/build.sh` and `scripts/test.sh -j` both reported `brievc not found` at the default pinned compiler path. No harness code changed.
- Device verification remains open. On a paired phone, open Briev files during a turn, filter for src/agent, open loop.bv, search for defn, cycle matches and adjust text size. Check that long lines wrap, Back preserves the filter and chat keeps receiving events.
