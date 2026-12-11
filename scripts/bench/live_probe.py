#!/usr/bin/env python3
"""live_probe.py — live-transport leak probe for codebender.

Runs the harness against a loopback chunked SSE server that streams N content
deltas per reply, for each turn count, and reports maxRSS (GNU time -v).

Usage:
    python3 scripts/bench/live_probe.py <binary> [--counts 3,8]
        [--deltas 500] [--delta-bytes 22000] [--sub tui] [--label live]
"""
import json, os, subprocess, sys, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TMP = os.path.join(os.environ.get("TMPDIR", "/tmp"), "opencode")
CWD = os.environ.get("CODEBENDER_ROOT", ROOT)
CFG = {"delta_bytes": 64, "deltas": 1, "sub": "tui"}


def sse_events():
    evs = []
    k = max(1, CFG["deltas"])
    per = max(1, CFG["delta_bytes"] // k)
    for _ in range(k):
        evs.append("data: " + json.dumps(
            {"choices": [{"index": 0, "delta": {"content": "y" * per}}]}) + "\n\n")
    evs.append("data: " + json.dumps(
        {"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}) + "\n\n")
    evs.append("data: " + json.dumps(
        {"choices": [], "usage": {"prompt_tokens": 7, "completion_tokens": 4}}) + "\n\n")
    evs.append("data: [DONE]\n\n")
    return evs


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0) or 0)
        if n:
            try:
                self.rfile.read(n)
            except Exception:
                pass
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Transfer-Encoding", "chunked")
        self.send_header("Connection", "close")
        self.end_headers()
        try:
            for ev in sse_events():
                b = ev.encode()
                self.wfile.write(f"{len(b):x}\r\n".encode() + b + b"\r\n")
                self.wfile.flush()
            self.wfile.write(b"0\r\n\r\n")
            self.wfile.flush()
        except Exception:
            pass

    def log_message(self, *a):
        pass


def main():
    args = sys.argv[1:]
    binary = args[0]
    counts = [10, 40]
    label = "live"
    i = 1
    while i < len(args):
        a = args[i]
        if a == "--counts":
            counts = [int(x) for x in args[i + 1].split(",")]; i += 2
        elif a == "--delta-bytes":
            CFG["delta_bytes"] = int(args[i + 1]); i += 2
        elif a == "--deltas":
            CFG["deltas"] = int(args[i + 1]); i += 2
        elif a == "--sub":
            CFG["sub"] = args[i + 1]; i += 2
        elif a == "--label":
            label = args[i + 1]; i += 2
        else:
            raise SystemExit(f"unknown arg {a}")
    os.makedirs(TMP, exist_ok=True)
    srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    env = os.environ.copy()
    env.update({"CODEBENDER_CONNECT_HOST": "127.0.0.1", "CODEBENDER_RELAY_PORT": str(port),
                "CODEBENDER_PATH": "/api/v1/chat/completions", "CODEBENDER_API_KEY": "dummy-live-key"})
    try:
        for n in counts:
            prompts = "".join(f"turn {j}\n" for j in range(n))
            sess = f"{TMP}/{label}_{n}.s.jsonl"; wire = f"{TMP}/{label}_{n}.w.jsonl"
            for f in (sess, wire):
                try: os.remove(f)
                except FileNotFoundError: pass
            cmd = ["/usr/bin/time", "-v", binary, CFG["sub"], "--session", sess, "--wire", wire]
            p = subprocess.run(cmd, input=prompts, text=True, cwd=CWD, env=env,
                               stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            rss = None
            for ln in p.stderr.splitlines():
                if "Maximum resident set size" in ln:
                    rss = int(ln.split(":")[1].strip())
            if rss is None:
                print(f"[{label}] n={n}: FAILED rc={p.returncode}\n{p.stderr[:400]}"); continue
            print(f"[{label}] {binary.split('/')[-1]}  n={n:>3}  maxRSS={rss:>9} KB")
    finally:
        srv.shutdown()


if __name__ == "__main__":
    main()
