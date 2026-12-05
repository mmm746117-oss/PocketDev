#!/usr/bin/env python3
"""Explicit HTTPS snapshot-to-stdio LSP gateway for a trusted host.
One request at a time, fresh language server process per operation.
No arbitrary executable, workspace write, or command invocation from clients.
"""
import argparse
import hmac
import json
import os
from pathlib import Path
import queue
import signal
import ssl
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

MAX_BODY = 2 * 1024 * 1024
MAX_HTTP = 524288
MAX_SOURCE = 262144
METHODS = {"textDocument/completion": "completionProvider",
           "textDocument/hover": "hoverProvider",
           "textDocument/definition": "definitionProvider",
           "textDocument/references": "referencesProvider"}

def encode(message):
    body = json.dumps(message, ensure_ascii=False, separators=(",", ":")).encode()
    if len(body) > MAX_BODY:
        raise ValueError("frame too large")
    return f"Content-Length: {len(body)}\r\n\r\n".encode() + body

def read_frame(stream):
    headers = {}
    total = 0
    while True:
        line = stream.readline(8193)
        total += len(line)
        if not line or total > 8192 or not line.endswith(b"\r\n"):
            raise ValueError("invalid header")
        if line == b"\r\n":
            break
        name, sep, value = line[:-2].partition(b":")
        if not sep or name.lower() in headers:
            raise ValueError("invalid header")
        headers[name.lower()] = value.strip()
    length = headers.get(b"content-length", b"")
    if not length.isdigit() or not 0 < int(length) <= MAX_BODY:
        raise ValueError("invalid frame size")
    body = stream.read(int(length))
    if len(body) != int(length):
        raise ValueError("short frame")
    message = json.loads(body)
    if not isinstance(message, dict) or message.get("jsonrpc") != "2.0":
        raise ValueError("invalid RPC")
    return message

def validated(root, request):
    if not isinstance(request, dict):
        raise ValueError("invalid request")
    path, text, language, method, pos = (request.get(k) for k in ("path", "text", "language", "method", "position"))
    if (not isinstance(path, str) or len(path.encode()) > 1024 or
        any(not p or p.startswith(".") or "\\" in p or ":" in p or "\0" in p for p in path.split("/"))):
        raise ValueError("invalid path")
    target = root.joinpath(*path.split("/"))
    if not target.resolve().is_relative_to(root) or any(p.is_symlink() for p in [target, *target.parents] if p != root and p.is_relative_to(root)):
        raise ValueError("path escapes root")
    if not isinstance(text, str) or len(text.encode()) > MAX_SOURCE or "\0" in text:
        raise ValueError("invalid source")
    if language not in {"python", "javascript", "swift", "rust", "c", "cpp", "html", "css", "json"} or method not in METHODS:
        raise ValueError("unsupported operation")
    if not isinstance(pos, dict) or any(type(pos.get(k)) is not int or pos[k] < 0 for k in ("line", "character")):
        raise ValueError("invalid position")
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    if pos["line"] >= len(lines) or pos["character"] > len(lines[pos["line"]].encode("utf-16-le")) // 2:
        raise ValueError("position outside document")
    # Strict decode rejects a cursor inside a surrogate pair.
    lines[pos["line"]].encode("utf-16-le")[:pos["character"] * 2].decode("utf-16-le")
    return target.as_uri(), text, language, method, pos

def query(root, command, request, timeout=12):
    uri, text, language, method, pos = validated(root, request)
    deadline = time.monotonic() + timeout
    messages = queue.Queue(maxsize=16)
    stop = threading.Event()
    # Never use shell=True; executable/arguments are configured by the host operator only.
    environment = {k: v for k, v in os.environ.items() if k != 'POCKETDEV_LSP_TOKEN'}
    process = subprocess.Popen(command, cwd=root, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                               stderr=subprocess.DEVNULL, env=environment, start_new_session=os.name == 'posix')
    def reader():
        try:
            while not stop.is_set():
                message = read_frame(process.stdout)
                while not stop.is_set():
                    try:
                        messages.put(message, timeout=.1)
                        break
                    except queue.Full:
                        pass
        except Exception:
            try:
                messages.put_nowait(None)
            except queue.Full:
                pass
    threading.Thread(target=reader, daemon=True).start()
    def send(method=None, params=None, id=None, response=None):
        message = response if response is not None else {"jsonrpc":"2.0","method":method,"params":params or {}}
        if id is not None:
            message["id"] = id
        data = encode(message)
        # Bound even a blocked stdin write (server may fail to consume input).
        done = queue.Queue(maxsize=1)
        def write():
            try:
                process.stdin.write(data)
                process.stdin.flush()
                done.put(True)
            except Exception:
                done.put(False)
        threading.Thread(target=write, daemon=True).start()
        if not done.get(timeout=max(.01, deadline-time.monotonic())):
            raise RuntimeError("server write failed")
    def wait(id):
        for _ in range(256):
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("server deadline")
            message = messages.get(timeout=remaining)
            if message is None:
                raise RuntimeError("server closed")
            if message.get("id") == id and "method" not in message:
                if "error" in message or "result" not in message:
                    raise RuntimeError("server request rejected")
                return message["result"]
            if "method" in message and "id" in message:
                if message["method"] == "workspace/configuration":
                    items = message.get("params", {}).get("items", [])
                    reply = {"result":[None] * min(len(items), 128)}
                else:
                    reply = {"error":{"code":-32601,"message":"Client request unsupported"}}
                send(response={"jsonrpc":"2.0","id":message["id"],**reply})
        raise RuntimeError("too many server messages")
    try:
        send("initialize", {"processId":None,"rootUri":root.as_uri(),"capabilities":{
            "general":{"positionEncodings":["utf-16"]},
            "textDocument":{"completion":{"completionItem":{"snippetSupport":False}}}
        }}, id=1)
        result = wait(1)
        capabilities = result.get("capabilities", {})
        if capabilities.get("positionEncoding", "utf-16") != "utf-16" or not capabilities.get(METHODS[method]):
            raise ValueError("server capability unavailable")
        send("initialized")
        send("textDocument/didOpen", {"textDocument":{"uri":uri,"languageId":language,"version":1,"text":text}})
        params = {"textDocument":{"uri":uri},"position":pos}
        if method == "textDocument/references":
            params["context"] = {"includeDeclaration":True}
        send(method, params, id=2)
        answer = wait(2)
        # Read-only result. Do not apply returned edits or execute returned commands.
        send("textDocument/didClose", {"textDocument":{"uri":uri}})
        return answer
    finally:
        stop.set()
        # On POSIX terminate the process group as well as its direct child.
        if os.name == "posix":
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        elif process.poll() is None:
            process.terminate()
        try:
            process.wait(timeout=1)
        except subprocess.TimeoutExpired:
            pass
        if os.name == "posix":
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        elif process.poll() is None:
            process.kill()
        process.wait(timeout=1)
        process.stdin.close()
        process.stdout.close()

def make_handler(root, command, token):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # Never log tokens, paths or source.
        def setup(self):
            super().setup()
            self.connection.settimeout(8)
        def reply(self, code, value):
            data = json.dumps(value, ensure_ascii=False).encode()
            if len(data) > MAX_HTTP:
                code, data = 413, b'{"error":"result too large"}'
            self.send_response(code)
            self.send_header("Content-Type","application/json")
            self.send_header("Content-Length",str(len(data)))
            self.send_header("Cache-Control","no-store")
            self.end_headers()
            self.wfile.write(data)
        def do_POST(self):
            auth = self.headers.get("Authorization","")
            if self.path != "/lsp" or not hmac.compare_digest(auth.encode(), ("Bearer "+token).encode()):
                self.reply(403,{"error":"denied"})
                return
            try:
                length = int(self.headers.get("Content-Length","0"))
                if self.headers.get("Transfer-Encoding") or not 0 < length <= MAX_BODY:
                    raise ValueError("size")
                request = json.loads(self.rfile.read(length))
                answer = query(root,command,request)
                self.reply(200,{"result":answer})
            except Exception:
                self.reply(400,{"error":"request or server failed"})
    return Handler

class TLSHTTPServer(HTTPServer):
    # Set a timeout before TLS handshake, not only inside the HTTP handler.
    def __init__(self, address, handler, context):
        self.context = context
        super().__init__(address, handler)
    def get_request(self):
        connection, address = super().get_request()
        try:
            connection.settimeout(8)
            return self.context.wrap_socket(connection, server_side=True), address
        except OSError:
            connection.close()
            raise

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", required=True, type=Path)
    parser.add_argument("--cert", required=True)
    parser.add_argument("--key", required=True)
    parser.add_argument("--bind", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    token = os.environ.get("POCKETDEV_LSP_TOKEN","")
    if not 32 <= len(token) <= 256 or not all(33 <= ord(c) <= 126 for c in token) or not command:
        parser.error("set POCKETDEV_LSP_TOKEN (32-256 printable ASCII chars) and supply a trusted stdio server command")
    root = args.root.resolve(strict=True)
    if not root.is_dir():
        parser.error("root must be a directory")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(args.cert,args.key)
    with TLSHTTPServer((args.bind,args.port),make_handler(root,command,token),context) as server:
        print("PocketDev HTTPS LSP bridge listening (no request logging)",flush=True)
        server.serve_forever()

if __name__ == "__main__":
    main()
