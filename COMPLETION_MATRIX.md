# PocketDev completion matrix

Build #52 (74f7435) passed integrated CI, including the native iOS Release build and the 63-test Swift core suite. Build #49 (4030088) remains the latest recorded iPad diagnostic pass (24/24). Device and live provider qualification of the current candidate remain pending.

| Requirement | Status | Evidence and remaining gate |
|---|---|---|
| Native universal iPadOS/iOS, offline workspace, no mandatory subscription or PC for offline work | Device verified | #49 iPad diagnostics cover the included offline baseline. CI confirmed iPhone target metadata; physical iPhone and iPad-only remote build-to-deploy await qualification. |
| Projects, Files import, tree, tabs and split editors, session persistence, search/replace, keyboard shortcuts, palette, snippets, themes, JSON formatting and sampled overview | Partially implemented | #49 covers core workspace and offline search/index; #50 includes explorer and tabs. Later Pro 2–3 portable operations pass; current native UI needs Apple/device qualification. |
| Folding, editable multicursor, full minimap, general formatter/linter adapters, semantic rename/actions/refactors | Not implemented | Sampled overview and reviewed multi-occurrence replacement exist. Native editor integration and language coverage remain open. |
| Syntax highlighting, lexical intelligence, symbol navigation, limited offline Python analysis and optional LSP | Partially implemented | Device-qualified baseline index; expanded grammar mappings and UI pending device tests. Real Jedi interoperability in earlier CI covers one-shot bridge only. Persistent LSP and general semantic tooling remain open. |
| SwiftTerm and native shell, CPython interactive input, JSCore REPL/modules, WebAssembly and HTML preview | Device verified | #49 diagnostic runtime groups; earlier interactive iPad results are user-reported. HTML preview needs separate UI evidence. Package management, full Node compatibility, persistent shell process control and broader previews remain open. |
| Git status, stage/unstage, commits, branches/diff, HTTPS clone/fetch/pull/push | Partially implemented | #49 diagnostics cover offline Git and public HTTPS. Private authentication, actual push, advancing/divergent pull, merge/conflict workflows and device recovery remain gates. |
| Workspace rename/removal, recovery, move/copy, templates and ZIP import/export | Partially implemented | Project Trash has local binary/folder recovery and conflict fixtures; native UI qualification is pending. File/folder rename and move now have local real-filesystem and remapping coverage. Native UI, copy, templates and archive interchange remain open. |
| External AI, model discovery, streaming, cancellation, chat history, Keychain, usage and reviewed completion | Locally verified | Portable fixtures cover payloads, catalogs, transcripts, SSE, usage and insert guards. Native SwiftUI compiles in #52. Device transport/UI, live models, billing and Keychain need separate qualification. |
| Project Agent edit/create, lexical retrieval, bounded verification and repair–retest | Locally verified | Portable authorization, content checks, rollback and plan tests. Native orchestration, approved rename/removal and semantic retrieval remain open. |
| Automatic AI inline completion, model tools, cloud escalation | Partially implemented | Manual cursor completion and approved fixed verification operations exist. Automatic inference, generalized tool workflows and routing remain open. |
| Tasks, tests, Problems/Output panels and real local debugging | Partially implemented | Version 1 project tasks with review and fixed local JSON/JS/Python operations are locally verified at the parser/JSON/stale-check layer. Native runtime and UI qualification, test discovery, structured diagnostics, breakpoints, stepping, variables and call stacks remain open. |
| Trusted-host execution and remote sessions | Partially implemented | Real bounded C/C++/Rust/Python/Node HTTPS worker and Jedi fixtures qualified in earlier CI. Private live deployment, persistent workspace/PTY, remote files, reconnect, forwarding, devcontainers and DAP remain open. |
| GitHub Actions orchestration, cost visibility, artifact provenance and Codespaces | Not implemented | Repository CI can build PocketDev and produce artifacts. In-app GitHub auth, runs/logs/cancel, artifact retrieval, allowances, and interactive Codespaces need implementation. |
| Capability router and shared project, execution, AI, task, debug and extension contracts | Partially implemented | Existing versioned LSP and worker contracts and portable Swift core are reusable. Version 1 project tasks add a portable manifest. Unified routing, shared document state, debugging and extension interfaces remain open. |
| Local AI Studio, model import/download, inference, resource governance and benchmarks | Not implemented | No bundled engine or measured model qualification on iPad or Windows. |
| Windows client, installed toolchains and interoperable workflows | Not implemented | WSL is an optional worker host. Native Windows client, cross-platform testing and interoperability remain open. |
| Reliability, accessibility, performance, release and deploy | Partially implemented | Disposable diagnostics, baseline CI/IPA, bounded indexing and separate launch gates exist. Latest native regression, recovery drills, accessibility, long workloads, privacy, license inventory, signing and deployment remain open. |
| Publish accumulated checkpoints and run native CI for them | CI verified | The repository owner connection published all eight checkpoints with matching source trees. Build #51 found two SwiftUI type-check failures; corrective Build #52 passed native CI. |

## Completion order

1. Finish Pro 4/5 daily workflows and data recovery on the existing app. Gate current behavior with portable, native and device evidence at the appropriate milestone.
2. Establish portable task and backend contracts; integrate GitHub Actions against real authorized test workflows, then qualify supported interactive Codespaces and trusted-host sessions.
3. Qualify local inference and Windows interoperability against real runtimes and hardware; expand DAP, LSP and extensions under explicit trust boundaries.
4. Run end-to-end self-development and release acceptance, including recovery, accessibility, signed delivery and measured performance.

## User experience gate

See [UX_EVALUATION.md](UX_EVALUATION.md) for the milestone evidence, competitor patterns and prioritized UX issues. Local tests cover direct execution routing, privacy-safe diagnostic serialization and the task starter. iPhone/iPad UI automation, accessibility audit execution, observed human outcomes and physical performance measurements are still pending. Keep the existing feature and release gates.
