#!/usr/bin/env python3
from pathlib import Path
import sys
import time

# Stand in for session and model probes and one serve-one invocation per turn.
KNOWN = ["chatgpt/alpha", "chatgpt/beta"]

if sys.argv[1:] == ["sessions"]:
    print('{"id":"saved","title":"Fix the picker"}')
elif sys.argv[1:] == ["sessions", "saved"]:
    print('{"role":"user","text":"Fix the picker"}')
    print('{"role":"assistant","text":"Done","tool_calls":[]}')
elif sys.argv[1:2] == ["sessions"]:
    sys.exit(1)
elif sys.argv[1:2] == ["models"]:
    print("\n".join(KNOWN), flush=True)
elif sys.argv[1:2] == ["model"]:
    if len(sys.argv) == 2:
        print("chatgpt/alpha", flush=True)
    elif sys.argv[2] in KNOWN + ["openrouter/vendor/model:free"]:
        print(sys.argv[2], flush=True)
    else:
        print("error: not a selectable ChatGPT model", flush=True)
        sys.exit(1)
else:
    assert sys.argv[1:3] == ["serve-one", "--session"]
    assert "--model" in sys.argv
    prompt = sys.stdin.read()
    if prompt == "hello":
        assert sys.argv[3].startswith("mobile-")
        for row in Path(__file__).with_name("tool.jsonl").read_text().splitlines():
            print(row, flush=True)
            time.sleep(.15)
    else:
        assert sys.argv[3] == "saved"
        assert prompt == ("Explain these lines\n\ntests/reader.bv:L1\n\n    // Reader fixture\n\n"
                          "tests/reader.bv:L3-L4\n\n        term value;\n    };")
        print('{"type":"assistant_delta","text":"Thinking…"}', flush=True)
        time.sleep(30)
