#!/usr/bin/env python3
import hashlib
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import urllib.request

root = pathlib.Path(__file__).resolve().parent.parent
lock = json.loads((root / "PythonRuntime/dependency.json").read_text())

def verified(path):
    if not path.is_file() or path.stat().st_size != lock["size"]:
        return False
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest() == lock["sha256"]

with tempfile.TemporaryDirectory() as tmp:
    configured = os.environ.get("POCKETDEV_PYTHON_ARCHIVE")
    archive = pathlib.Path(configured).resolve() if configured else pathlib.Path(tmp) / "python.tar.gz"
    archive.parent.mkdir(parents=True,exist_ok=True)
    if not verified(archive):
        # Publish only checksum-verified downloads; never trust restored cache bytes.
        with tempfile.NamedTemporaryFile(dir=archive.parent,delete=False) as out:
            partial = pathlib.Path(out.name)
            try:
                digest = hashlib.sha256()
                size = 0
                with urllib.request.urlopen(lock["url"], timeout=60) as response:
                    while chunk := response.read(1024 * 1024):
                        size += len(chunk)
                        if size > lock["size"]:
                            raise SystemExit("Archive exceeds pinned size")
                        digest.update(chunk)
                        out.write(chunk)
                if size != lock["size"] or digest.hexdigest() != lock["sha256"]:
                    raise SystemExit("Pinned Python archive integrity mismatch")
                out.close()
                partial.replace(archive)
            finally:
                partial.unlink(missing_ok=True)
    else:
        print("Verified cached Python archive")
    subprocess.run([sys.executable, str(root / "Scripts/prepare_python.py"),
                    str(archive), lock["sha256"]], cwd=root, check=True)
