#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
rustup target add aarch64-apple-ios
export IPHONEOS_DEPLOYMENT_TARGET=17.0
cargo build --locked --manifest-path WasmRuntime/Cargo.toml --release --target aarch64-apple-ios
mkdir -p WasmRuntime/Prepared
cp WasmRuntime/target/aarch64-apple-ios/release/libpocketdev_wasm.a WasmRuntime/Prepared/
xcrun lipo -info WasmRuntime/Prepared/libpocketdev_wasm.a
