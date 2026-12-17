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
import stat
import subprocess
import tempfile
import threading
import uuid
from urllib.request import urlopen


def compact(data):
    return json.dumps(data, ensure_ascii=False, separators=(",", ":"))


MAX_SOURCE = 256 * 1024


def briev_files(root):
    paths = []
    for folder, dirs, names, fd in os.fwalk(root):
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        for name in names:
            if not name.endswith(".bv") or name.startswith("."):
                continue
            try:
                info = os.stat(name, dir_fd=fd, follow_symlinks=False)
                path = str((Path(folder) / name).relative_to(root))
                path.encode("utf-8")
            except (OSError, UnicodeError):
                continue
            if stat.S_ISREG(info.st_mode):
                paths.append(path)
                if len(paths) > 10000:
                    raise ValueError("Too many Briev files. Start the companion in a smaller folder.")
    return sorted(paths)


def briev_source(root, path):
    parts = path.split("/")
    if not path.endswith(".bv") or any(not p or p.startswith(".") or "\0" in p for p in parts):
        raise ValueError("Expected a project-relative Briev file")
    # Open each component relative to its parent, even if a turn replaces
    # a directory with a symlink between listing and opening the file.
    flags = os.O_RDONLY | os.O_NOFOLLOW
    try:
        folder = os.open(root, flags | os.O_DIRECTORY)
        try:
            for part in parts[:-1]:
                parent = folder
                folder = os.open(part, flags | os.O_DIRECTORY, dir_fd=parent)
                os.close(parent)
            fd = os.open(parts[-1], flags | os.O_NONBLOCK, dir_fd=folder)
        finally:
            os.close(folder)
        try:
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                raise ValueError("Expected a regular file")
            with os.fdopen(fd, "rb", closefd=False) as source:
                data = source.read(MAX_SOURCE + 1)
        finally:
            os.close(fd)
    except OSError:
        raise ValueError("File unavailable. Reopen Briev files to refresh.") from None
    if len(data) > MAX_SOURCE:
        raise ValueError("File exceeds the 256 KiB reader limit")
    try:
        return data.decode("utf-8")
    except UnicodeDecodeError:
        raise ValueError("Expected UTF-8 source") from None


class Chat:
    def __init__(self, binary, root):
        self.binary, self.root = binary, root
        self.changed = threading.Condition()
        self.process = None
        self.model = ""
        self.reset()
        self.model = self.active_model()

    def reset(self):
        self.chat = uuid.uuid4().hex
        self.events = []
        self.session = "mobile-" + self.chat
        self.busy = self.cancelled = False

    # probe — run the harness once and capture its stdout. Used for the model
    # commands (`model`, `models`), which do not touch the chat session, so they
    # are safe to run beside a serve turn. A non-zero exit is reported to the
    # caller, not raised.
    def probe(self, args):
        try:
            done = subprocess.run(
                [self.binary, *args], cwd=self.root, stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL, timeout=8 if args == ["models"] else 30)
        except Exception as exc:
            return 1, str(exc)
        return done.returncode, done.stdout.decode("utf-8", "replace").strip()

    # clean_error — the harness prints failures as `error: <msg>` on stdout.
    def clean_error(self, out):
        return out[7:] if out.startswith("error: ") else (out or "the model command failed")

    # active_model — the model this profile uses with no explicit `--model`:
    # its saved profile model, or the built-in default. Empty only if the
    # harness cannot be run at all.
    def active_model(self):
        code, out = self.probe(["model"])
        return out if code == 0 else ""

    def emit(self, event):
        with self.changed:
            self.events.append(event)
            self.changed.notify_all()

    def session_rows(self, *args):
        code, out = self.probe(["sessions", *args])
        if code:
            raise ValueError(out.removeprefix("error: ") or "Session unavailable")
        return [json.loads(row) for row in out.split("\n") if row]

    def resume(self, request):
        session = request.get("session")
        if not isinstance(session, str) or not session:
            raise ValueError("Invalid session")
        # Do I/O outside the poll lock. Don't discard a turn that started or
        # completed while the harness was checking the saved transcript.
        def unchanged():
            if self.busy or request.get("chat") != self.chat or request.get("pos") != len(self.events):
                raise ValueError("Chat changed or busy")
        with self.changed:
            unchanged()
        events = []
        for row in self.session_rows(session):
            role, text = row["role"], row["text"]
            if role == "user":
                events.append(dict(type="user", text=text))
            elif role == "assistant":
                if text:
                    events.append(dict(type="assistant_delta", text=text))
                for call in row["tool_calls"]:
                    events.append(dict(type="tool_call", **call))
            elif role == "tool":
                events.append(dict(type="tool_result", id=row["tool_call_id"], output=text))
        if not events:
            raise ValueError("No messages in session")
        events.append(dict(type="turn_end", reason="Restored"))
        with self.changed:
            unchanged()
            self.reset()  # rotate the poll cursor even on reselect
            self.session, self.events = session, events
            self.changed.notify_all()
        return {}

    def action(self, request):
        op = request["op"]
        # The model commands run the harness (up to 30s) and must NOT hold
        # `changed`: a concurrent long-poll would be starved past the client's
        # read timeout. They also never touch the serve process or session.
        if op == "briev_files":
            return dict(paths=briev_files(self.root))
        if op == "briev_source":
            return dict(source=briev_source(self.root, request["path"]))
        if op == "sessions":
            return dict(sessions=self.session_rows(), session=self.session)
        if op == "resume":
            return self.resume(request)
        if op == "models":
            return self.list_models()
        if op == "model":
            return self.choose_model(request.get("model", ""))
        with self.changed:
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
                            busy=self.busy or more, root=self.root.name,
                            model=self.model)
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

    def provider_models(self, provider):
        if provider == "chatgpt":
            code, out = self.probe(["models"])
            ids = [row for row in out.splitlines() if row.startswith("chatgpt/")]
            if code or not ids:
                raise ValueError(self.clean_error(out) or "No OpenAI models")
            return ids
        if not os.environ.get("CODEBENDER_API_KEY") or os.environ.get("CODEBENDER_HOST", "openrouter.ai") != "openrouter.ai":
            return []
        # Public catalog: neither the phone nor this request needs the API key.
        try:
            with urlopen("https://openrouter.ai/api/v1/models", timeout=6) as response:
                rows = json.load(response)["data"]
            return sorted({"openrouter/" + row["id"] for row in rows
                           if isinstance(row, dict) and isinstance(row.get("id"), str)
                           and row["id"] and row["id"].isascii() and row["id"].isprintable()
                           and " " not in row["id"]})
        except (OSError, ValueError, TypeError, KeyError) as exc:
            raise ValueError("OpenRouter catalog unavailable") from exc

    def list_models(self):
        names, errors = [], []
        for provider in ("chatgpt", "openrouter"):
            try:
                names.extend(self.provider_models(provider))
            except ValueError as exc:
                errors.append(str(exc))
        if not names:
            raise ValueError("; ".join(errors) or "No models available")
        return dict(models=names, model=self.model)

    def choose_model(self, name):
        name = (name or "").strip()
        if not name:
            return dict(model=self.model)
        with self.changed:
            if self.busy:
                raise ValueError("a turn is in progress")
        provider = name.partition("/")[0]
        if provider not in ("chatgpt", "openrouter") or name not in self.provider_models(provider):
            raise ValueError("not a selectable model: " + name)
        code, out = self.probe(["model", name])
        if code != 0 or out != name:
            raise ValueError(self.clean_error(out))
        with self.changed:
            self.model = name
            # No transcript event: `poll` reports the active model alongside
            # `chat` and `busy`, so every polling client (and a reconnecting one)
            # learns the new selection from the next poll.
            return dict(model=name)

    def kill(self):
        if self.process:
            try:
                os.killpg(self.process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass

    def turn(self, text):
        # The harness resumes the selected file. Send only the new request.
        end = None
        try:
            with tempfile.TemporaryFile() as inp:
                inp.write(text.encode())
                inp.seek(0)
                with self.changed:
                    if self.cancelled:
                        return
                    command = [self.binary, "serve-one", "--session", self.session]
                    # Pin the turn to the selected model so a choice made between
                    # turns applies to this one even if the saved default changes
                    # under us. Empty means "use the harness default".
                    if self.model:
                        command += ["--model", self.model]
                    p = self.process = subprocess.Popen(
                        command, cwd=self.root, stdin=inp, stdout=subprocess.PIPE,
                        start_new_session=True)
                with p.stdout:
                    for raw in p.stdout:
                        event = json.loads(raw)
                        kind = event["type"]
                        if kind == "turn_end":
                            end = event
                            continue
                        if kind not in ("assistant_delta", "tool_call", "tool_result", "error"):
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
        except (ValueError, KeyError, TypeError, AttributeError) as exc:
            # Surface the reason (e.g. "no available ChatGPT models") in the
            # body so a client can show it instead of a bare status code.
            message = str(exc) or "request rejected"
            data = compact(dict(error=message)).encode()
            self.send_response(409)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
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
