#!/usr/bin/env python3
"""Check the pinned Codex app-server protocol with no account or project access."""

import argparse
import json
import os
from pathlib import Path
from queue import Empty, Queue
import subprocess
import tempfile
from threading import Thread
from time import monotonic


WIRE_LINE_LIMIT = 2 * 1024 * 1024


def reply(process, request_id):
    messages = Queue(maxsize=1)

    def read():
        try:
            for _ in range(64):
                line = process.stdout.readline(WIRE_LINE_LIMIT + 1)
                if not line or len(line) > WIRE_LINE_LIMIT or not line.endswith(b"\n"):
                    raise ValueError("App-server response ended or exceeded the line limit.")
                payload = json.loads(line)
                if isinstance(payload, dict) and type(payload.get("id")) is int and payload["id"] == request_id:
                    messages.put(payload)
                    return
            raise ValueError("Response was missing among bounded notifications.")
        except (OSError, ValueError) as failure:
            messages.put(failure)

    worker = Thread(target=read, daemon=True)
    worker.start()
    try:
        result = messages.get(timeout=15)
    except Empty:
        raise RuntimeError("Timed out waiting for Codex app-server.")
    if isinstance(result, Exception):
        raise result
    if not isinstance(result.get("result"), dict) or "error" in result:
        # Never print arbitrary remote/protocol error bodies.
        raise RuntimeError(f"App-server RPC {request_id} failed.")
    return result["result"]


def send(process, payload):
    process.stdin.write(json.dumps(payload, separators=(",", ":")).encode() + b"\n")
    process.stdin.flush()


def probe(binary):
    start = monotonic()
    with tempfile.TemporaryDirectory(prefix="pocketdev-codex-probe-") as isolated:
        env = {key: os.environ[key] for key in ("PATH", "SystemRoot") if key in os.environ}
        env.update(HOME=isolated, USERPROFILE=isolated, CODEX_HOME=isolated)
        with subprocess.Popen(
            [str(binary), "--listen", "stdio://"], cwd=isolated, env=env,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        ) as process:
            try:
                send(process, {"id": 1, "method": "initialize", "params": {"clientInfo": {
                    "name": "pocketdev_probe", "title": "PocketDev protocol probe", "version": "0.1",
                }}})
                hello = reply(process, 1)
                send(process, {"method": "initialized"})
                send(process, {"id": 2, "method": "model/list", "params": {"limit": 10}})
                catalog = reply(process, 2)
                rows = catalog.get("data")
                if (not isinstance(hello.get("userAgent"), str) or not isinstance(rows, list)
                        or not rows or not all(isinstance(row, dict) and isinstance(row.get("id"), str) for row in rows)):
                    raise RuntimeError("Unexpected protocol shape.")
                print(f"initialize and model/list passed ({len(rows)} catalog entries, {monotonic() - start:.2f} s)")
            finally:
                process.kill()
                process.wait(timeout=5)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path, help="Path to a verified codex-app-server executable")
    args = parser.parse_args()
    probe(args.binary.resolve(strict=True))
