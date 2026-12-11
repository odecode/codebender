#!/usr/bin/env python3
"""mock_bench.py — local mock model for the mocked tool-call benchmark.

Serves the OpenAI chat-completions SSE protocol (Codebender's natural tool
format). For the k-th model request it returns the k-th step of a
read -> edit -> grep cycle on `data.txt`; the edit toggles STATE=A <-> STATE=B.
After `--calls` tool calls it returns a final content answer.

Usage: python3 scripts/bench/mock_bench.py --port <p> [--calls N]
"""
import argparse, json, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CALLS = 500
counter = {"k": 0}
lock = threading.Lock()


def sse_events(k):
    """Return the SSE body (str) for model request number k (1-based)."""
    if k > CALLS:
        evs = [
            {"choices": [{"index": 0, "delta": {"content": "done"}}]},
            {"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]},
            {"choices": [], "usage": {"prompt_tokens": 12, "completion_tokens": 2}},
        ]
    else:
        step = (k - 1) % 3
        if step == 0:
            name, args = "read", {"path": "data.txt"}
        elif step == 1:
            edits = (k - 1) // 3  # 0-based edit index
            if edits % 2 == 0:
                old, new = "STATE=A", "STATE=B"
            else:
                old, new = "STATE=B", "STATE=A"
            name, args = "edit", {"path": "data.txt", "old_string": old, "new_string": new}
        else:
            name, args = "grep", {"pattern": "STATE", "root": "."}
        evs = [
            {"choices": [{"index": 0, "delta": {"tool_calls": [
                {"index": 0, "id": f"call_{k}", "type": "function",
                 "function": {"name": name, "arguments": ""}}]}}]},
            {"choices": [{"index": 0, "delta": {"tool_calls": [
                {"index": 0, "function": {"arguments": json.dumps(args)}}]}}]},
            {"choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]},
            {"choices": [], "usage": {"prompt_tokens": 12, "completion_tokens": 6}},
        ]
    body = "".join("data: " + json.dumps(e) + "\n\n" for e in evs)
    body += "data: [DONE]\n\n"
    return body


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0) or 0)
        if n:
            try:
                self.rfile.read(n)
            except Exception:
                pass
        with lock:
            counter["k"] += 1
            k = counter["k"]
        body = sse_events(k).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        try:
            self.wfile.write(body)
            self.wfile.flush()
        except Exception:
            pass

    def log_message(self, *a):
        pass


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--calls", type=int, default=500)
    a = ap.parse_args()
    global CALLS
    CALLS = a.calls
    srv = ThreadingHTTPServer(("127.0.0.1", a.port), Handler)
    srv.serve_forever()


if __name__ == "__main__":
    main()
