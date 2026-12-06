# Batch G runtime guide

## WebAssembly
Full native Git IPA includes a Rust Wasmi interpreter, statically linked for ARM64 iOS. The initial interface supports import-free core binary .wasm modules, zero to two signed i32 arguments and one i32 return value. Copy a compiled binary into Workspace using Files, refresh, select the .wasm file, then Commands → Run Wasm. Enter the exported function name and arguments separated by whitespace.

A module can be compiled on a trusted host with wat2wasm, e.g.:
    
    (module (func (export "add") (param i32 i32) (result i32)
      local.get 0 local.get 1 i32.add))

With add exported, enter 19 23 and expect 42. No WAT compiler, WASI, host imports, npm or JIT is included. Fuel limits execution including start functions; it is not a hard wall-clock guarantee for validation. Run trusted modules only. iOS execution is subject to device verification.

## JavaScript
Use the JavaScript REPL for expressions and persistent session variables. Select a .js or .cjs file and Run file for a fresh CommonJS entry. Local require supports explicit ./ and ../ paths confined to the workspace, .js/.cjs/.json and directory index.js/index.cjs. __filename and __dirname are relative workspace metadata; process.argv is a limited argument shim. JS options sets one argument per line. No Node.js built-ins, package resolution, npm or ESM. Each evaluation has bounded workspace read attempts and bytes, and each module context has a bounded module cache. JavaScriptCore still has no hard execution timeout; run trusted scripts only.

### Numeric export browser (Batch G extension)
Inspect a selected binary to list up to 128 supported functions without instantiating it. Choose a function and enter whitespace-separated values matching its displayed signature. Supported inputs/results: signed i32/i64 and f32/f64 (finite inputs); up to 8 arguments and 4 results, including void. Results are typed strings; i64 does not pass through JavaScript numbers. Unsupported references/SIMD signatures are omitted. No WASI or host imports. Previous two-i32 ABI remains available for regression compatibility. Limits and fresh instances unchanged.

## Project Tasks

Put a UTF-8 `pocketdev.tasks.json` file at the project root. Open **Project Tasks** from the project menu or command palette. Select a task, then confirm its local execution. PocketDev saves both editors and verifies the manifest and entry file still match what was selected before it runs the task.

```json
{
  "version": 1,
  "tasks": [
    { "id": "check-config", "name": "Check configuration", "kind": "validate_json", "path": "config.json" },
    { "id": "check-app", "name": "Check Python syntax", "kind": "check_python", "path": "app.py" },
    { "id": "run-tests", "name": "Run JavaScript tests", "kind": "run_javascript", "path": "tests.cjs" }
  ]
}
```

Supported operations are `validate_json`, `run_javascript` for .js/.cjs, and `check_python` and `run_python` for .py where bundled CPython is available. Use up to 24 case-insensitively unique ASCII IDs and existing relative paths. The 16 KiB manifest and 64 KiB entry snapshots are read locally. Execution uses the bundled runtimes and displayed errors or output. Use trusted project code: imports can access additional workspace files, Python interruption is cooperative, and JavaScript has no hard timeout. This format excludes shell commands and custom arguments and can be checked into Git.
