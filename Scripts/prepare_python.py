#!/usr/bin/env python3
"""Prepare a locally supplied, checksum-pinned BeeWare iOS support archive."""
import argparse
import hashlib
import pathlib
import shutil
import tarfile
import tempfile
import plistlib

p = argparse.ArgumentParser()
p.add_argument("archive", type=pathlib.Path)
p.add_argument("sha256")
p.add_argument("--output", type=pathlib.Path, default=pathlib.Path("PythonRuntime/Prepared"))
a = p.parse_args()
with a.archive.open("rb") as f:
    digest = hashlib.file_digest(f, "sha256").hexdigest()
if digest != a.sha256.lower():
    raise SystemExit("Python archive SHA256 mismatch")
if a.output.exists():
    raise SystemExit("Output already exists; remove it explicitly before preparing again")
with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    with tarfile.open(a.archive, "r:gz") as tar:
        tar.extractall(root, filter="data")
    frameworks = [p for p in root.rglob("Python.xcframework") if p.is_dir() and not p.is_symlink() and (p / "Info.plist").is_file()]
    print("Archive top-level entries:", sorted(p.name for p in root.iterdir()), flush=True)
    print("Physical XCFramework candidates:", [str(p.relative_to(root)) for p in frameworks], flush=True)
    if len(frameworks) != 1:
        raise SystemExit("Expected exactly one Python.xcframework")
    xc = frameworks[0]
    info = plistlib.loads((xc / "Info.plist").read_bytes())
    slices = [s for s in info["AvailableLibraries"]
              if s["SupportedPlatform"] == "ios"
              and not s.get("SupportedPlatformVariant")
              and "arm64" in s["SupportedArchitectures"]]
    if len(slices) != 1:
        raise SystemExit("Expected exactly one ARM64 iOS device slice")
    device = xc / slices[0]["LibraryIdentifier"]
    lib = device / "lib" / "python3.13"
    common = xc / "lib" / "python3.13"
    if not ((lib / "encodings" / "__init__.py").is_file() or (common / "encodings" / "__init__.py").is_file()):
        raise SystemExit("Missing Python 3.13 standard library")
    framework = device / slices[0]["LibraryPath"]
    if not (framework / "Headers" / "Python.h").is_file():
        raise SystemExit("Missing Python C API header")
    a.output.mkdir(parents=True)
    shutil.copytree(framework, a.output / "Python.framework", symlinks=True)
    if common.is_dir():
        shutil.copytree(common, a.output / "python3.13", symlinks=True)
    if lib.is_dir():
        shutil.copytree(lib, a.output / "python3.13", symlinks=True, dirs_exist_ok=True)
    else:
        print("No device-specific library at", lib.relative_to(root))
        print("Device entries:", sorted(p.name for p in device.iterdir()))
        # Some support releases place platform-specific modules in platform-config.
        candidates = [p for p in device.rglob("lib-dynload") if p.is_dir() and not p.is_symlink()]
        print("Device extension directories:", [str(p.relative_to(root)) for p in candidates])
        if len(candidates) == 1:
            shutil.copytree(candidates[0], a.output / "python3.13" / "lib-dynload", dirs_exist_ok=True)
    prepared = a.output / "python3.13"
    if not (prepared / "encodings" / "__init__.py").is_file():
        raise SystemExit("Prepared standard library incomplete")
    if not list((prepared / "lib-dynload").rglob("*.so")):
        print("XCFramework directories:", [str(p.relative_to(xc)) for p in xc.rglob("*") if p.is_dir() and len(p.relative_to(xc).parts) <= 3])
        raise SystemExit("No device extension binaries found; inspect archive layout")
    versions = xc.parent / "VERSIONS"
    if versions.is_file():
        shutil.copy2(versions, a.output / "VERSIONS")
    (a.output / "archive.sha256").write_text(digest + "\n")
print("Device slice staged; extension framework conversion, licenses and signing still required.")
