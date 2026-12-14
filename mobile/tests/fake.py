#!/usr/bin/env python3
import json
from pathlib import Path
import sys
import time

# The companion invokes the harness three ways: `model`/`models` probes (the
# picker) and one `serve` per turn. This fake stands in for `codebender`.
KNOWN = ["chatgpt/alpha", "chatgpt/beta"]

if sys.argv[1:2] == ["models"]:
    print("\n".join(KNOWN), flush=True)
elif sys.argv[1:2] == ["model"]:
    if len(sys.argv) == 2:
        print("chatgpt/alpha", flush=True)
    elif sys.argv[2] in KNOWN:
        print(sys.argv[2], flush=True)
    else:
        print("error: not a selectable ChatGPT model", flush=True)
        sys.exit(1)
else:
    assert sys.argv[1:3] == ["serve", "--session"]
    # The turn must be pinned to the selected model when one is set.
    assert "--model" in sys.argv
    line, = sys.stdin.readlines()
    if line == "hello\n":
        for row in Path(__file__).with_name("tool.jsonl").read_text().splitlines():
            print(row, flush=True)
            time.sleep(.15)
    else:
        data = json.loads(line[line.index("{"):])
        assert "Read the fixture." in data["previous"][0]["assistant"]
        assert data["current_request"] == "follow\nup"
        print('{"type":"assistant_delta","text":"Thinking…"}', flush=True)
        time.sleep(30)
