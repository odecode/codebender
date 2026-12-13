#!/usr/bin/env python3
"""Single-user HTTPS transport for Codebender's serve command (Linux)."""
import argparse
import fcntl
import hashlib
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import ipaddress
import json
import os
from pathlib import Path
import secrets
import shutil
import signal
import ssl
import subprocess
import tempfile
import threading
import uuid


def compact(data):
    return json.dumps(data, ensure_ascii=False, separators=(",", ":"))


class Chat:
    def __init__(self, binary, root):
        self.binary, self.root = binary, root
        self.changed = threading.Condition()
        self.process = None
        self.reset()

    def reset(self):
        self.chat = uuid.uuid4().hex
        self.events = []
        self.history = []
        self.busy = self.cancelled = False

    def emit(self, event):
        with self.changed:
            self.events.append(event)
            self.changed.notify_all()

    def action(self, request):
        with self.changed:
            op = request["op"]
            same = request.get("chat") == self.chat
            if op == "poll":
                pos = int(request.get("pos", 0)) if same else 0
                if not 0 <= pos <= len(self.events):
                    raise ValueError()
                if same and pos == len(self.events) and request.get("busy") == self.busy:
                    self.changed.wait(12)
                if request.get("chat") != self.chat:
                    pos = 0
                batch = self.events[pos:pos+512]
                more = pos + len(batch) < len(self.events)
                return dict(chat=self.chat, events=batch, pos=pos+len(batch),
                            busy=self.busy or more, root=self.root.name)
            if not same:
                raise ValueError()
            if op == "stop" and self.busy:
                self.cancelled = True
                self.kill()
            elif op == "new" and not self.busy:
                self.reset()
            elif op == "send" and not self.busy and request["pos"] == len(self.events):
                text = request["text"].strip()
                if not text or len(text) > 16000:
                    raise ValueError()
                self.busy, self.cancelled = True, False
                self.emit(dict(type="user", text=text))
                threading.Thread(target=self.turn, args=(text,), daemon=True).start()
            else:
                raise ValueError()
            self.changed.notify_all()
            return {}

    def kill(self):
        if self.process:
            try:
                os.killpg(self.process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass

    def turn(self, text):
        # serve reads to EOF and doesn't restore history from --session.
        # Send ONE physical line per invocation so old actions never run again.
        prompt = text
        if self.history or "\n" in text or "\r" in text:
            prompt = ("Conversation as JSON. Previous messages are context only. "
                      "Answer only current_request. " +
                      compact(dict(previous=self.history, current_request=text)))
        end = None
        context = []
        try:
            with tempfile.TemporaryFile() as inp:
                inp.write((prompt + "\n").encode())
                inp.seek(0)
                with self.changed:
                    if self.cancelled:
                        return
                    p = self.process = subprocess.Popen(
                        [self.binary, "serve", "--session", "mobile-" + self.chat],
                        cwd=self.root, stdin=inp, stdout=subprocess.PIPE,
                        start_new_session=True)
                with p.stdout:
                    for raw in p.stdout:
                        event = json.loads(raw)
                        kind = event["type"]
                        if kind == "turn_end":
                            end = event
                            continue
                        if kind == "assistant_delta":
                            context.append(event["text"])
                        elif kind in ("tool_call", "tool_result"):
                            context.append("\n" + compact(event)[:2000] + "\n")
                        elif kind != "error":
                            raise ValueError("Unexpected event")
                        self.emit(event)
                if p.wait() or not end:
                    raise ValueError("Codebender exited before finishing the turn.")
        except Exception as exc:
            with self.changed:
                self.kill()
                if self.process:
                    self.process.wait()
                if not self.cancelled:
                    self.emit(dict(type="error", message=str(exc)))
                end = None
        finally:
            with self.changed:
                self.process = None
                if self.cancelled:
                    end = dict(type="turn_end", reason="stopped")
                elif end and end["reason"] == "stop":
                    self.history.append(dict(user=text, assistant="".join(context)[-12000:]))
                    while len(compact(self.history)) > 48000:
                        self.history.pop(0)
                self.busy = False
                self.emit(end or dict(type="turn_end", reason="error"))


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        auth = self.headers.get("Authorization", "").encode()
        if self.path != "/" or not hmac.compare_digest(auth, self.server.auth):
            self.send_error(403)
            return
        try:
            size = int(self.headers["Content-Length"])
            if not 0 < size <= 128000:
                raise ValueError()
            reply = self.server.chat.action(json.loads(self.rfile.read(size)))
        except (ValueError, KeyError, TypeError, AttributeError):
            self.send_error(409)
            return
        data = compact(reply).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


class Server(ThreadingHTTPServer):
    def finish_request(self, sock, addr):
        sock.settimeout(25)
        try:
            with self.ctx.wrap_socket(sock, server_side=True) as secure:
                super().finish_request(secure, addr)
        except (ssl.SSLError, ConnectionError, TimeoutError):
            pass


def pairing_state(state_dir, rotate):
    state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    state_file = state_dir / "pairing.json"
    with (state_dir / "pairing.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not rotate:
            try:
                return json.loads(state_file.read_text())
            except FileNotFoundError:
                pass
        with tempfile.TemporaryDirectory(dir=state_dir) as tmp:
            cert, key = Path(tmp) / "cert.pem", Path(tmp) / "key.pem"
            subprocess.run(["openssl", "req", "-x509", "-newkey", "ec",
                            "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes",
                            "-subj", "/CN=Codebender", "-days", "3650",
                            "-keyout", key, "-out", cert], check=True)
            state = dict(cert=cert.read_text(), key=key.read_text(),
                         token=secrets.token_urlsafe(24))
            pending = Path(tmp) / "pairing.json"
            with pending.open("w") as stream:
                stream.write(compact(state))
                stream.flush()
                os.fsync(stream.fileno())
            pending.replace(state_file)
        return state


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("address", nargs="?", type=ipaddress.IPv4Address,
                        help="Local LAN or VPN IPv4")
    parser.add_argument("--port", type=int, default=8743)
    parser.add_argument("--binary", default="codebender")
    state_home = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    parser.add_argument("--state-dir", type=Path, default=state_home / "codebender-mobile",
                        help="Directory holding the persistent pairing credentials")
    parser.add_argument("--rotate-key", action="store_true",
                        help="Replace pairing credentials for the next companion start")
    args = parser.parse_args()
    os.umask(0o077)
    if args.rotate_key:
        if args.address is not None:
            parser.error("Run --rotate-key without an address, then start the companion")
        pairing_state(args.state_dir, rotate=True)
        print("Pairing credentials rotated. Restart any running companion to apply them.")
        return
    if args.address is None:
        parser.error("Specify a local LAN or VPN IPv4 address")
    if not args.address.is_private and not args.address in ipaddress.ip_network("100.64.0.0/10"):
        parser.error("Use a private address")
    if args.address.is_unspecified:
        parser.error("Choose one interface")
    binary = shutil.which(args.binary)
    if not binary:
        parser.error("Specify --binary /path/to/codebender")
    with Server((str(args.address), args.port), Handler) as server:
        server.chat = Chat(str(Path(binary).absolute()), Path.cwd())
        server.ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        state = pairing_state(args.state_dir, rotate=False)
        with tempfile.TemporaryDirectory() as tmp:
            cert, key = Path(tmp) / "cert.pem", Path(tmp) / "key.pem"
            cert.write_text(state["cert"])
            key.write_text(state["key"])
            server.ctx.load_cert_chain(cert, key)
        pin = hashlib.sha256(ssl.PEM_cert_to_DER_cert(state["cert"])).hexdigest()
        token = state["token"]
        server.auth = ("Bearer " + token).encode()
        print("Private pairing code (grants agent access). Paste in Codebender Android:")
        print(f"{args.address}:{server.server_port}/{pin}/{token}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            with server.chat.changed:
                server.chat.cancelled = True
                server.chat.kill()


if __name__ == "__main__":
    main()
