#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
unset CODEBENDER_API_KEY
python3 tests/catalog.py
python3 tests/reader.py
work=$(mktemp -d)
pid=
stop_companion() {
    if [[ -n $pid ]]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        pid=
    fi
}
trap 'stop_companion; rm -rf "$work"' EXIT

start_companion() {
    python3 companion.py 127.0.0.1 --port 0 --binary tests/fake.py \
        --state-dir "$work/state" > "$work/log" &
    pid=$!
    for i in {1..50}; do
        if grep -q '^127' "$work/log"; then
            code=$(tail -1 "$work/log")
            return
        fi
        sleep .1
    done
    echo "Companion did not start" >&2
    return 1
}
if [[ -n ${ECJ:-} ]]; then
    compiler=(java -jar "$ECJ" -17 -proc:none)
else
    compiler=(javac)
fi
"${compiler[@]}" -cp "${JSON_JAR:?set JSON_JAR to org.json jar}" -d "$work" src/io/odecode/mobile/Connection.java src/io/odecode/mobile/ToolRun.java src/io/odecode/mobile/EventLog.java src/io/odecode/mobile/ModelMenu.java src/io/odecode/mobile/Briev.java src/io/odecode/mobile/ChatBlock.java src/io/odecode/mobile/LineSelection.java tests/Smoke.java
start_companion
timeout 15 java -ea -cp "$work:$JSON_JAR" io.odecode.mobile.Smoke "$code"
initial_pin_and_token=${code#*/}
stop_companion

start_companion
[[ ${code#*/} == "$initial_pin_and_token" ]]
stop_companion

python3 companion.py --state-dir "$work/state" --rotate-key
start_companion
rotated_pin_and_token=${code#*/}
[[ ${rotated_pin_and_token%/*} != "${initial_pin_and_token%/*}" ]]
[[ ${rotated_pin_and_token#*/} != "${initial_pin_and_token#*/}" ]]
stop_companion

start_companion
[[ ${code#*/} == "$rotated_pin_and_token" ]]
echo "PASS: pairing persists on restart and changes on explicit rotation"
