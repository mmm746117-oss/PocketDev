#!/usr/bin/env python3
"""Opt-in private TLS gateway for trusted source. Linux/WSL only, NOT a sandbox."""
import argparse
import hmac
import http.server
import json
import os
import pathlib
import selectors
import shutil
import signal
import socket
import ssl
import subprocess
import tempfile
import time

MAX_BODY = 524288
MAX_SOURCE = 131072
MAX_OUTPUT = 65536
DEADLINE = 20
LANGUAGES = {"c": ("main.c", "cc"), "cpp": ("main.cpp", "c++"),
             "rust": ("main.rs", "rustc"), "python": ("main.py", "python3"),
             "javascript": ("main.js", "node")}

def validate(obj):
    if not isinstance(obj, dict) or set(obj) != {"version", "language", "operation", "source"}:
        raise ValueError("Invalid request fields")
    if type(obj["version"]) is not int or obj["version"] != 1:
        raise ValueError("Unsupported version")
    lang, operation, source = obj["language"], obj["operation"], obj["source"]
    if not isinstance(lang, str) or lang not in LANGUAGES:
        raise ValueError("Unsupported language")
    if operation not in ("compile", "run") or (operation == "compile" and lang in ("python", "javascript")):
        raise ValueError("Unsupported operation")
    if not isinstance(source, str) or "\x00" in source or len(source.encode("utf-8")) > MAX_SOURCE:
        raise ValueError("Invalid source")
    return lang, operation, source

def kill_group(proc):
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    proc.wait(timeout=3)

def execute(worker, tools, obj, timeout=DEADLINE):
    lang, operation, source = validate(obj)
    tool = tools.get(lang)
    if not tool:
        return {"status":"unavailable","output":"Toolchain is not installed or enabled.", "milliseconds":0}
    start = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="pocketdev-job-") as tmp:
        cwd = pathlib.Path(tmp)
        (cwd / LANGUAGES[lang][0]).write_bytes(source.encode("utf-8"))
        # Only an operator-selected PATH and toolchain paths. No gateway token or cloud credentials.
        env = {"PATH":os.defpath + ":/usr/local/bin", "HOME":tmp, "TMPDIR":tmp, "LANG":"C.UTF-8"}
        prlimit = shutil.which("prlimit", path=os.defpath)
        if not prlimit:
            raise OSError("Linux util-linux prlimit is required")
        # Apply limits before exec without Python preexec_fn (unsafe with threads).
        argv = [prlimit, "--core=0:0", "--cpu=20:21", "--fsize=33554432:33554432",
                "--nofile=64:64", "--as=4294967296:4294967296", "--",
                str(worker), lang, operation, tmp, tool]
        proc = subprocess.Popen(argv, cwd=tmp, env=env, stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                start_new_session=True)
        data = bytearray()
        status = None
        try:
            with selectors.DefaultSelector() as sel:
                sel.register(proc.stdout, selectors.EVENT_READ)
                while True:
                    remaining = timeout - (time.monotonic() - start)
                    if remaining <= 0:
                        status = "timeout"
                        break
                    events = sel.select(min(remaining, 0.1))
                    if not events:
                        continue
                    chunk = os.read(proc.stdout.fileno(), 8192)
                    if not chunk:
                        # Pipe closure is not proof of process exit.
                        try:
                            code = proc.wait(timeout=max(0.001, timeout - (time.monotonic() - start)))
                            status = "ok" if code == 0 else "failed"
                        except subprocess.TimeoutExpired:
                            status = "timeout"
                        break
                    remaining_bytes = MAX_OUTPUT - len(data)
                    data.extend(chunk[:remaining_bytes])
                    if len(chunk) > remaining_bytes:
                        status = "output_limit"
                        break
        finally:
            kill_group(proc)
            proc.stdout.close()
        return {"status":status, "output":data.decode("utf-8", errors="replace"),
                "milliseconds":int((time.monotonic()-start)*1000)}

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"
    def log_message(self, *_):
        pass
    def setup(self):
        self.request.settimeout(8)
        super().setup()
    def reply(self, status, obj):
        data = json.dumps(obj, ensure_ascii=True).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type","application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control","no-store")
        self.end_headers()
        self.wfile.write(data)
    def do_POST(self):
        if self.path != "/run":
            self.reply(404, {"error":"Not found"})
            return
        if not hmac.compare_digest(self.headers.get("Authorization","").encode("utf-8"), self.server.auth):
            self.reply(403, {"error":"Unauthorized"})
            return
        if self.headers.get("Transfer-Encoding") or self.headers.get_content_type() != "application/json":
            self.reply(400, {"error":"Expected JSON body"})
            return
        try:
            lengths = self.headers.get_all("Content-Length") or []
            if len(lengths) != 1:
                raise ValueError("Length")
            size = int(lengths[0])
            if not 0 < size <= MAX_BODY:
                raise ValueError("Length")
            data = self.rfile.read(size)
            if len(data)!=size:
                raise ValueError("Incomplete body")
            obj = json.loads(data)
            validate(obj)
        except (ValueError, UnicodeError, OSError):
            self.reply(400, {"error":"Invalid request"})
            return
        try:
            result = execute(self.server.worker,self.server.tools,obj)
        except (OSError, subprocess.SubprocessError, ValueError):
            self.reply(500, {"error":"Worker failure"})
            return
        self.reply(200,result)

class Server(http.server.HTTPServer):
    def get_request(self):
        sock, address = super().get_request()
        sock.settimeout(8)
        try:
            return self.tls.wrap_socket(sock, server_side=True), address
        except Exception:
            sock.close()
            raise

def make_server(host, port, worker, token, cert, key, tools):
    if not 32 <= len(token) <= 256 or any(not 33<=ord(c)<=126 for c in token):
        raise ValueError("Token must be 32–256 printable ASCII characters")
    server = Server((host,port), Handler)
    server.auth = ("Bearer " + token).encode("ascii")
    server.worker = pathlib.Path(worker).resolve(strict=True)
    server.tools = tools
    server.tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    server.tls.minimum_version = ssl.TLSVersion.TLSv1_2
    server.tls.load_cert_chain(cert,key)
    return server

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind",default="127.0.0.1")
    parser.add_argument("--port",type=int,default=8444)
    parser.add_argument("--worker",required=True)
    parser.add_argument("--cert",required=True)
    parser.add_argument("--key",required=True)
    parser.add_argument("--enable",nargs="+",choices=list(LANGUAGES),default=["c","cpp","rust"])
    parser.add_argument("--trusted-code-only",action="store_true",required=True)
    args=parser.parse_args()
    if os.geteuid()==0:
        parser.error("Do not run as root")
    if not shutil.which("prlimit", path=os.defpath):
        parser.error("Install util-linux prlimit")
    token=os.environ.pop("POCKETDEV_REMOTE_TOKEN","")
    tools={lang:os.path.abspath(path) for lang in args.enable
           if (path:=shutil.which(LANGUAGES[lang][1]))}
    # For rustup use an actual compiler binary, not a proxy requiring the user's HOME.
    if "rust" in tools and shutil.which("rustup"):
        tools["rust"]=subprocess.check_output(["rustup","which","rustc"],text=True).strip()
    with make_server(args.bind,args.port,args.worker,token,args.cert,args.key,tools) as server:
        print("Private trusted-code worker:", server.server_address, "enabled:", ", ".join(tools), flush=True)
        server.serve_forever()
if __name__ == "__main__":
    main()
