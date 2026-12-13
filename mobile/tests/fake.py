#!/usr/bin/env python3
import json
from pathlib import Path
import sys
import time

assert sys.argv[1:3] == ["serve", "--session"]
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
