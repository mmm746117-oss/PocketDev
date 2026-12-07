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

## Execution backends and GitHub Actions

Open **Execution backends** from project management or the command palette. PocketDev explains which routes support the selected file. Local JS/CJS and bundled Python run on the device. The trusted worker still requires source-bundle review and approval. The GitHub Actions route works on the repository's remote revision and never sends the editor buffer. Codespaces can list existing sessions for a repository and hand off to the browser. Native file and terminal sessions are still pending.

Open **GitHub Actions**, enter `owner/repository`, and load workflows and recent runs. Public metadata can be browsed without a credential. Private access uses a session-only, repository-scoped token with Actions read permission. Dispatch and cancellation require Actions write. Dispatch supports a branch or tag and a JSON object containing up to ten explicit string inputs. Review the destination and potential GitHub charges before dispatch. No automatic retries or paid fallback. [Workflow API](https://docs.github.com/en/rest/actions/workflows#create-a-workflow-dispatch-event)

Select a run for its commit SHA, status, jobs and artifacts. Open full logs in GitHub. The newer native per-job preview shows the first 128 KiB of completed job output when the token has permission. It uses plain text and does not upload or export the log. Supported artifact export verifies the advertised SHA-256 and checks the ZIP signature and size before offering the system file exporter. Maximum archive 64 MiB. PocketDev does not extract or run the archive. Download redirects are restricted to HTTPS GitHub Actions or Azure Blob hosts and get a fresh request without the token. [Run API](https://docs.github.com/en/rest/actions/workflow-runs) · [Artifact API](https://docs.github.com/en/rest/actions/artifacts)

Use **GitHub Codespaces** to list existing sessions for a repository with a session-only token that has Codespaces read permission. Before opening a session, review the handoff and possible compute charges. The browser uses its own GitHub authentication. The app never forwards the token to the browser. Session create/delete and native editing/terminal transport remain pending. [Codespaces API](https://docs.github.com/en/rest/codespaces/codespaces#list-codespaces-in-a-repository-for-the-authenticated-user)
