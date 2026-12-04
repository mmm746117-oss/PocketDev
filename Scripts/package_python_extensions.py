#!/usr/bin/env python3
"""Convert bundled CPython extensions using CPython's iOS .fwork/.origin convention."""
import pathlib
import plistlib
import re
import sys
import subprocess

app = pathlib.Path(sys.argv[1]).resolve()
lib = app / "python3.13" / "lib-dynload"
frameworks = app / "Frameworks"
if not lib.is_dir() or not (frameworks / "Python.framework").is_dir():
    raise SystemExit("Missing embedded Python framework or lib-dynload")
modules = sorted(lib.rglob("*.so"))
if not modules:
    raise SystemExit("No native extension modules found")
for binary in modules:
    relative = binary.relative_to(lib)
    module = ".".join((*relative.parts[:-1], binary.name.split(".")[0]))
    if not re.fullmatch(r"[A-Za-z0-9_.]+", module):
        raise SystemExit(f"Invalid module name: {module}")
    folder = frameworks / (module + ".framework")
    folder.mkdir(exist_ok=False)
    target = folder / module
    binary.rename(target)
    marker = binary.with_suffix(".fwork")
    marker.write_text(target.relative_to(app).as_posix() + "\n")
    (folder / (module + ".origin")).write_text(marker.relative_to(app).as_posix() + "\n")
    (folder / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleExecutable": module,
        "CFBundleIdentifier": "com.pocketdev.workspace.python." + module.replace("_", "-"),
        "CFBundleName": module,
        "CFBundlePackageType": "FMWK",
        "CFBundleVersion": "1",
        "CFBundleShortVersionString": "1.0",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "MinimumOSVersion": "17.0",
    }))
    subprocess.run(["xcrun", "lipo", str(target), "-verify_arch", "arm64"], check=True)
    print(f"Packaged {module}")
if list((app / "python3.13").rglob("*.so")):
    raise SystemExit("Unconverted Python extension outside lib-dynload")
print(f"Packaged {len(modules)} extension frameworks; final signing required.")
