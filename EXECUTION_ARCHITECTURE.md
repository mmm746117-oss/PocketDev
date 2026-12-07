# Execution architecture

`ExecutionCapabilities` derives selected-file support from the existing native and worker contracts. It reports worker compile/run separately and detects top-level manifests from the existing Explorer scan. `ExecutionRouter` chooses a recommendation based on intent. The Run button continues to prefer the saved file's native runtime. A recommendation does not start a run.

| Path | Input and permission boundary | Output |
|---|---|---|
| Local Terminal | Save and verify the current workspace file, require workspace trust, run on the existing bundled runtime | Terminal transcript, status and supported input |
| Trusted Worker | Trusted workspace, reviewed source bundle, explicitly configured HTTPS endpoint and token | Bounded compile/run output and status |
| GitHub Actions | Trusted workspace for dispatch, reviewed repo/ref/workflow/inputs and external allowance notice | Job and artifact metadata; bounded log and artifact access |
| GitHub Codespaces | Explicit browser handoff to an existing authenticated workspace | External interactive environment |

Project-wide dependency resolution, manifest-aware task execution, user-defined runtime registration, sync and native interactive remote sessions remain open. Never apply remote output as a workspace update without conflict and consent checks.
