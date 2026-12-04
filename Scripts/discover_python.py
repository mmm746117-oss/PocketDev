#!/usr/bin/env python3
"""Discover candidate releases; never silently select or trust a new binary."""
import json
import re
import urllib.request

url = "https://api.github.com/repos/beeware/Python-Apple-support/releases?per_page=100"
req = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json", "User-Agent": "PocketDev-dependency-audit"})
with urllib.request.urlopen(req, timeout=30) as response:
    releases = json.load(response)
candidates = []
for release in releases:
    if release["draft"] or release["prerelease"]:
        continue
    for asset in release["assets"]:
        if re.fullmatch(r"Python-3\.13-iOS-support\.\d+\.tar\.gz", asset["name"]):
            candidates.append({
                "tag": release["tag_name"],
                "published_at": release["published_at"],
                "asset_id": asset["id"],
                "url": asset["browser_download_url"],
                "digest": asset.get("digest"),
                "size": asset["size"],
            })
if not candidates:
    raise SystemExit("No matching stable assets found in first 100 releases")
print(json.dumps(candidates, indent=2))
