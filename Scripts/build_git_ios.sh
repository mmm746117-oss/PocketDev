#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
pin=0060d9cf5666f015b1067129bd874c6cc4c9c7ac
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
git init -q "$work/source"
git -C "$work/source" remote add origin https://github.com/libgit2/libgit2.git
git -C "$work/source" fetch --depth=1 origin "$pin"
git -C "$work/source" checkout --detach FETCH_HEAD
test "$(git -C "$work/source" rev-parse HEAD)" = "$pin"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
cmake -S "$work/source" -B "$work/build" \
  -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$work/install" \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTS=OFF -DBUILD_CLI=OFF \
  -DUSE_SSH=OFF -DUSE_HTTPS=SecureTransport -DUSE_SHA256=Builtin \
  -DUSE_NTLMCLIENT=OFF -DUSE_GSSAPI=OFF -DREGEX_BACKEND=builtin \
  -DUSE_BUNDLED_ZLIB=ON -DUSE_ICONV=OFF
cmake --build "$work/build" --parallel 4
cmake --install "$work/build"
lib="$work/install/lib/libgit2.a"
test -f "$lib"
xcrun lipo "$lib" -verify_arch arm64
mkdir -p GitRuntime/Prepared
cp "$lib" GitRuntime/Prepared/
cp -R "$work/install/include" GitRuntime/Prepared/
cp "$work/source/COPYING" GitRuntime/Prepared/COPYING
printf '%s\n' "$pin" > GitRuntime/Prepared/source-commit.txt
shasum -a 256 GitRuntime/Prepared/libgit2.a
