#!/usr/bin/env python3
"""mock_bench.py — 3-protocol mock model for the cross-harness tool-call benchmark.

One local server, selected by --harness, serves that harness's protocol and its
natural tool names, driving a read -> edit -> grep cycle on `data.txt`
(STATE=A <-> STATE=B toggled by the edit). After --calls tool calls it answers
with a final text message.

Protocols:
  codebender, opencode -> OpenAI chat completions SSE
  claude               -> Anthropic Messages SSE
  codex                -> OpenAI Responses SSE

Usage: mock_bench.py --port P --harness {codebender|opencode|claude|codex} [--calls N]
"""
import argparse, json, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CALLS = 500
HARNESS = "codebender"
COUNT_FILE = None
state = {"k": 0}
lock = threading.Lock()


def cycle_step(k):
    """Return (name, args_dict) for the k-th tool call, in this harness's dialect."""
    step = (k - 1) % 3
    if step == 0:
        if HARNESS == "claude":
            return "Read", {"file_path": "data.txt"}
        if HARNESS == "codex":
            return "exec_command", {"cmd": "cat data.txt"}
        return "read", {"path": "data.txt"}
    if step == 1:
        edits = (k - 1) // 3
        old, new = ("STATE=A", "STATE=B") if edits % 2 == 0 else ("STATE=B", "STATE=A")
        if HARNESS == "claude":
            return "Edit", {"file_path": "data.txt", "old_string": old, "new_string": new}
        if HARNESS == "codex":
            return "exec_command", {"cmd": f"sed -i 's/{old}/{new}/' data.txt"}
        if HARNESS == "opencode":
            patch = f"*** Begin Patch\n*** Update File: data.txt\n@@\n-{old}\n+{new}\n*** End Patch\n"
            return "patch", {"patchText": patch}
        return "edit", {"path": "data.txt", "old_string": old, "new_string": new}
    if HARNESS == "claude":
        return "Grep", {"pattern": "STATE", "path": "."}
    if HARNESS == "codex":
        return "exec_command", {"cmd": "grep STATE ."}
    if HARNESS == "opencode":
        return "grep", {"pattern": "STATE", "path": "."}
    return "grep", {"pattern": "STATE", "root": "."}


def _sse(events):
    out = ""
    for ev in events:
        out += "event: " + ev["type"] + "\n"
        out += "data: " + json.dumps(ev) + "\n\n"
    return out


def chat_body(k):
    if k > CALLS:
        evs = [
            {"choices": [{"index": 0, "delta": {"content": "done"}}]},
            {"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]},
            {"choices": [], "usage": {"prompt_tokens": 12, "completion_tokens": 2}},
        ]
    else:
        name, args = cycle_step(k)
        evs = [
            {"choices": [{"index": 0, "delta": {"tool_calls": [
                {"index": 0, "id": f"call_{k}", "type": "function",
                 "function": {"name": name, "arguments": ""}}]}}]},
            {"choices": [{"index": 0, "delta": {"tool_calls": [
                {"index": 0, "function": {"arguments": json.dumps(args)}}]}}]},
            {"choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]},
            {"choices": [], "usage": {"prompt_tokens": 12, "completion_tokens": 6}},
        ]
    return "".join("data: " + json.dumps(e) + "\n\n" for e in evs) + "data: [DONE]\n\n"


def anthropic_body(k):
    if k > CALLS:
        return _sse([
            {"type": "message_start", "message": {"id": f"msg_{k}", "type": "message", "role": "assistant",
             "model": "mock", "content": [], "stop_reason": None, "stop_sequence": None,
             "usage": {"input_tokens": 12, "output_tokens": 1}}},
            {"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}},
            {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "done"}},
            {"type": "content_block_stop", "index": 0},
            {"type": "message_delta", "delta": {"stop_reason": "end_turn", "stop_sequence": None},
             "usage": {"output_tokens": 2}},
            {"type": "message_stop"},
        ])
    name, args = cycle_step(k)
    return _sse([
        {"type": "message_start", "message": {"id": f"msg_{k}", "type": "message", "role": "assistant",
         "model": "mock", "content": [], "stop_reason": None, "stop_sequence": None,
         "usage": {"input_tokens": 12, "output_tokens": 1}}},
        {"type": "content_block_start", "index": 0,
         "content_block": {"type": "tool_use", "id": f"toolu_{k}", "name": name, "input": {}}},
        {"type": "content_block_delta", "index": 0,
         "delta": {"type": "input_json_delta", "partial_json": json.dumps(args)}},
        {"type": "content_block_stop", "index": 0},
        {"type": "message_delta", "delta": {"stop_reason": "tool_use", "stop_sequence": None},
         "usage": {"output_tokens": 6}},
        {"type": "message_stop"},
    ])


def responses_body(k):
    usage = {"input_tokens": 12, "input_tokens_details": None, "output_tokens": 6,
             "output_tokens_details": None, "total_tokens": 18}
    if k > CALLS:
        item = {"type": "message", "role": "assistant", "id": f"msg_{k}",
                "content": [{"type": "output_text", "text": "done"}]}
    else:
        name, args = cycle_step(k)
        item = {"type": "function_call", "call_id": f"call_{k}", "name": name,
                "arguments": json.dumps(args)}
    return _sse([
        {"type": "response.created", "response": {"id": f"resp_{k}"}},
        {"type": "response.output_item.done", "item": item},
        {"type": "response.completed", "response": {"id": f"resp_{k}", "usage": usage}},
    ])


def body_for(k):
    if HARNESS in ("codebender", "opencode"):
        return chat_body(k)
    if HARNESS == "claude":
        return anthropic_body(k)
    return responses_body(k)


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
            state["k"] += 1
            k = state["k"]
            if COUNT_FILE:
                try:
                    with open(COUNT_FILE, "w") as f:
                        f.write(str(k))
                except Exception:
                    pass
        body = body_for(k).encode()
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

    def do_GET(self):
        self.send_response(404)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *a):
        pass


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--harness", default="codebender",
                    choices=["codebender", "opencode", "claude", "codex"])
    ap.add_argument("--calls", type=int, default=500)
    ap.add_argument("--count-file", default=None)
    a = ap.parse_args()
    global CALLS, HARNESS, COUNT_FILE
    CALLS, HARNESS, COUNT_FILE = a.calls, a.harness, a.count_file
    ThreadingHTTPServer(("127.0.0.1", a.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
