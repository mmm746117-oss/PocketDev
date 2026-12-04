#!/usr/bin/env python3
import hashlib
import json
import pathlib
import subprocess
import sys
import tempfile
import urllib.request

root = pathlib.Path(__file__).resolve().parent.parent
lock = json.loads((root / "PythonRuntime/dependency.json").read_text())
with tempfile.TemporaryDirectory() as tmp:
    archive = pathlib.Path(tmp) / "python.tar.gz"
    digest = hashlib.sha256()
    size = 0
    with urllib.request.urlopen(lock["url"], timeout=60) as response, archive.open("wb") as out:
        while chunk := response.read(1024 * 1024):
            size += len(chunk)
            if size > lock["size"]:
                raise SystemExit("Archive exceeds pinned size")
            digest.update(chunk)
            out.write(chunk)
    if size != lock["size"] or digest.hexdigest() != lock["sha256"]:
        raise SystemExit("Pinned Python archive integrity mismatch")
    subprocess.run([sys.executable, str(root / "Scripts/prepare_python.py"),
                    str(archive), lock["sha256"]], cwd=root, check=True)
