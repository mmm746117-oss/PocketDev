# Verification

- `bash Scripts/test_core.sh` runs the portable Swift suite with SQLite available.
- The official host smoke uses `python3 Scripts/probe_codex_app_server.py /path/to/verified/codex-app-server`. Add `--check-thread` on a host with supported sandbox primitives to test empty read-only thread startup. Neither test invokes inference or credentials.
- `bash Scripts/probe_codex_ios.sh /path/to/pinned-codex` runs the locked app-server library check on a macOS Rust/Xcode host. It is not a device turn or binary packaging test.
- Use [UXTests/README.md](UXTests/README.md) for simulator flows and [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) for the consolidated physical-device session. Report compilation, simulator, device and external-account evidence separately.
