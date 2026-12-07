#!/usr/bin/env python3
"""Opt-in, live Codex qualification on an owner-authenticated isolated host.

Requires the official Codex executable and an existing ChatGPT login.
No credentials are read, exported or printed by this script.
This is a real inference request, not a fixture or a CI test.
"""
import argparse
import json
import os
import queue
import shutil
import subprocess
import tempfile
import threading
import time
from pathlib import Path

LIMIT = 2 * 1024 * 1024

class QualificationError(Exception):
    pass

class Session:
    def __init__(self, executable, root):
        env = os.environ.copy()
        for key in ("OPENAI_API_KEY", "CODEX_API_KEY", "CODEX_ACCESS_TOKEN", "ACCESS_TOKEN"):
            env.pop(key, None)
        self.process = subprocess.Popen(
            [executable, "app-server", "--listen", "stdio://"],
            cwd=root, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        self.messages = queue.Queue(maxsize=128)
        self.reader = threading.Thread(target=self.read, daemon=True)
        self.reader.start()
        self.deadline = time.monotonic() + 180

    def read(self):
        try:
            while True:
                line = self.process.stdout.readline(LIMIT + 1)
                if not line or len(line) > LIMIT or not line.endswith(b"\n"):
                    raise QualificationError("Stream closed or exceeded limit.")
                message = json.loads(line)
                if not isinstance(message, dict):
                    raise QualificationError("Invalid RPC response.")
                self.messages.put(message, timeout=5)
        except (OSError, ValueError, QualificationError, queue.Full):
            try:
                self.messages.put_nowait(None)
            except queue.Full:
                pass

    def send(self, obj):
        self.process.stdin.write(json.dumps(obj, separators=(",", ":")).encode() + b"\n")
        self.process.stdin.flush()

    def next(self):
        for _ in range(16384):
            remaining = self.deadline - time.monotonic()
            if remaining <= 0:
                raise QualificationError("Timed out; completion unverified.")
            try:
                item = self.messages.get(timeout=remaining)
            except queue.Empty:
                raise QualificationError("Timed out; completion unverified.") from None
            if item is None:
                raise QualificationError("Protocol stream closed.")
            if "method" in item and "id" in item:
                self.send({"id": item["id"], "error": {"code": -32601, "message": "No escalation authorized."}})
                continue
            return item
        raise QualificationError("Too many requests.")

    def rpc(self, ident, method, params):
        self.send({"id": ident, "method": method, "params": params})
        for _ in range(128):
            item = self.next()
            if item.get("id") == ident and "method" not in item:
                if "error" in item or not isinstance(item.get("result"), dict):
                    raise QualificationError(method + " rejected; inspect host locally.")
                return item["result"]
        raise QualificationError("Missing RPC response.")

    def close(self):
        if self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait(timeout=5)

def qualify(executable, write):
    with tempfile.TemporaryDirectory(prefix="pocketdev-codex-live-") as directory:
        root = Path(directory).resolve()
        marker = "POCKETDEV_LIVE_OK"
        session = Session(executable, str(root))
        try:
            session.rpc(1, "initialize", {"clientInfo": {"name": "pocketdev_live", "title": "PocketDev live qualification", "version": "0.1"}})
            session.send({"method": "initialized"})
            account = session.rpc(2, "account/read", {"refreshToken": False}).get("account")
            if not isinstance(account, dict) or account.get("type") != "chatgpt":
                raise QualificationError("Official host ChatGPT login required; no API-key fallback.")
            thread = session.rpc(3, "thread/start", {
                "cwd": str(root), "approvalPolicy": "never",
                "sandbox": "workspace-write" if write else "read-only", "ephemeral": True,
            })
            sandbox = thread.get("sandbox", {})
            expected = "workspaceWrite" if write else "readOnly"
            if (thread.get("cwd") != str(root) or thread.get("modelProvider") != "openai"
                    or thread.get("approvalPolicy") != "never" or sandbox.get("type") != expected
                    or sandbox.get("networkAccess", False)):
                raise QualificationError("Unexpected provider, sandbox or workspace policy.")
            if write and any(p != str(root) for p in sandbox.get("writableRoots", [])):
                raise QualificationError("Unexpected writable roots.")
            tid = thread.get("thread", {}).get("id")
            if not isinstance(tid, str) or not tid:
                raise QualificationError("Missing thread ID.")
            policy = {"type": expected, "networkAccess": False}
            if write:
                policy.update(writableRoots=[str(root)], excludeSlashTmp=True, excludeTmpdirEnvVar=True)
            prompt = (
                "Create only result.txt in the current disposable workspace, with exact text "
                + marker + " and optionally a newline. Do not touch any other files. Then reply " + marker + "."
                if write else "Reply only with " + marker + ". Do not read or write files or execute commands."
            )
            session.send({"id": 4, "method": "turn/start", "params": {
                "threadId": tid, "cwd": str(root), "approvalPolicy": "never",
                "sandboxPolicy": policy, "input": [{"type": "text", "text": prompt, "text_elements": []}],
            }})
            turn_id, output = None, ""
            for _ in range(16384):
                item = session.next()
                if item.get("id") == 4 and "method" not in item:
                    if "error" in item:
                        raise QualificationError("Authenticated turn rejected.")
                    turn_id = item.get("result", {}).get("turn", {}).get("id")
                params = item.get("params")
                if not isinstance(params, dict) or params.get("threadId") != tid:
                    continue
                method = item.get("method")
                if method == "turn/started":
                    turn_id = params.get("turn", {}).get("id")
                elif method == "item/agentMessage/delta" and turn_id and params.get("turnId") == turn_id:
                    delta = params.get("delta")
                    if isinstance(delta, str):
                        output += delta
                        if len(output.encode()) > LIMIT:
                            raise QualificationError("Output limit exceeded.")
                elif method == "turn/completed":
                    turn = params.get("turn", {})
                    if not turn_id or turn.get("id") != turn_id:
                        continue
                    if turn.get("status") != "completed" or marker not in output:
                        raise QualificationError("Real turn did not complete with expected streamed output.")
                    target = root / "result.txt"
                    if write and (target.is_symlink() or not target.is_file() or target.stat().st_size > 128
                                  or target.read_text(encoding="utf-8").strip() != marker):
                        raise QualificationError("Expected real file change not verified.")
                    if not write and target.exists():
                        raise QualificationError("Unexpected file write.")
                    print("PASS: authenticated genuine Codex turn and streamed marker"
                          + ("; actual disposable workspace file verified" if write else ""))
                    return
            raise QualificationError("No verified completion.")
        finally:
            session.close()

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--codex", default="codex", help="Path to official native Codex executable")
    parser.add_argument("--allow-live-inference", action="store_true", required=True,
                        help="Authorize a real turn against the host's existing ChatGPT account allowance")
    parser.add_argument("--verify-write", action="store_true",
                        help="Also authorize creation of a marker file in a disposable directory")
    args = parser.parse_args()
    executable = shutil.which(args.codex)
    if not executable:
        parser.exit(1, "Official Codex executable not found.\n")
    try:
        qualify(executable, args.verify_write)
    except (QualificationError, OSError, ValueError):
        # Avoid dumping arbitrary server messages, paths, or credentials.
        parser.exit(1, "Live qualification failed or incomplete; inspect official host locally.\n")
