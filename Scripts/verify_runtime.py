#!/usr/bin/env python3
"""Verify pinned binary archives before attempting an Xcode build."""
import hashlib
import pathlib
import re
import tempfile
import urllib.request
import zipfile

manifest = pathlib.Path(__file__).resolve().parents[1] / "RuntimeArtifacts/Package.swift"
entries = re.findall(r'\.binaryTarget\(name: "([^"]+)", url: "([^"]+)", checksum: "([a-f0-9]{64})"\)', manifest.read_text())
if {name for name, _, _ in entries} != {"ios_system", "files", "shell", "text", "awk"}:
    raise SystemExit("Unexpected runtime manifest entries")
for name, url, expected in entries:
    digest = hashlib.sha256()
    total = 0
    with tempfile.TemporaryFile() as archive:
        with urllib.request.urlopen(url, timeout=60) as response:
            while chunk := response.read(1024 * 1024):
                total += len(chunk)
                if total > 512 * 1024 * 1024:
                    raise SystemExit(f"{name}: archive exceeds 512 MiB")
                digest.update(chunk)
                archive.write(chunk)
        if digest.hexdigest() != expected:
            raise SystemExit(f"{name}: SHA256 mismatch: {digest.hexdigest()}")
        archive.seek(0)
        with zipfile.ZipFile(archive) as z:
            if not any(p.endswith(".xcframework/Info.plist") for p in z.namelist()):
                raise SystemExit(f"{name}: missing XCFramework metadata")
        print(f"{name}: verified SHA256 and archive metadata ({total} bytes)", flush=True)
print("Archive preflight passed; device ABI and embedding still require Xcode validation.")
