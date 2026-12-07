#!/usr/bin/env bash
# Pin the source supplied by the operator. No install, clone, auth or network server.
set -euo pipefail
if [ "$(uname -s)" != Darwin ] || ! command -v xcrun >/dev/null || ! command -v cargo >/dev/null; then
    echo "iOS Codex check requires macOS, Xcode with the iPhoneOS SDK, and upstream Rust." >&2
    exit 2
fi
test "$#" -eq 1 || { echo "Usage: bash Scripts/probe_codex_ios.sh <pinned-codex-checkout>" >&2; exit 2; }
cd "$1"
test "$(git rev-parse HEAD)" = 2d42293d1d32079068f1e4ed8aa70fdbf146ec01
test -z "$(git status --porcelain --untracked-files=no)"
export SDKROOT="$(xcrun --sdk iphoneos --show-sdk-path)"
export IPHONEOS_DEPLOYMENT_TARGET=17.0
cd codex-rs
cargo check --locked --target aarch64-apple-ios -p codex-app-server --lib
