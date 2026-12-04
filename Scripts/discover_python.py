#!/usr/bin/env python3
"""Discover Python 3.13 iOS release assets without automatically trusting them."""
import json
import urllib.request

base = "https://api.github.com/repos/beeware/Python-Apple-support/releases"
candidates = []
seen = []
for page in range(1, 11):
    req = urllib.request.Request(f"{base}?per_page=100&page={page}", headers={
        "Accept": "application/vnd.github+json",
        "User-Agent": "PocketDev-dependency-audit",
    })
    with urllib.request.urlopen(req, timeout=20) as response:
        releases = json.load(response)
    for release in releases:
        if release["draft"]:
            continue
        for asset in release["assets"]:
            name = asset["name"].lower()
            if "3.13" in name or "3.13" in release["tag_name"]:
                seen.append((release["tag_name"], asset["name"], release["prerelease"]))
                if "ios" in name and "simulator" not in name and name.endswith((".tar.gz", ".tgz", ".zip")):
                    candidates.append({
                        "tag": release["tag_name"],
                        "prerelease": release["prerelease"],
                        "name": asset["name"],
                        "published_at": release["published_at"],
                        "asset_id": asset["id"],
                        "url": asset["browser_download_url"],
                        "digest": asset.get("digest"),
                        "size": asset["size"],
                    })
    print(f"Page {page}: {len(releases)} releases; {len(candidates)} candidates", flush=True)
    if candidates or len(releases) < 100:
        break
print(json.dumps(candidates, indent=2))
if not candidates:
    print("Observed Python 3.13 assets:", json.dumps(seen[:100], indent=2))
    raise SystemExit("No candidate found; inspect upstream release naming")
