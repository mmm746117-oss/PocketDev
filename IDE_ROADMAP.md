# PocketDev — native mobile and PC development environment
Owner direction, 2026-12-06: maximize practical IDE capabilities. Treat VS Code and Codespaces as workflow references, not claims of binary or extension compatibility. Missing implementation is not a platform blocker.

## Refined product direction
Owner clarification, 2026-12-06: a native application for iPad and iPhone users that uses GitHub as a workaround for execution and other local platform limitations, while also supporting PC users. An iPad-only user must be able to use supported GitHub-backed workflows without owning a PC. Windows is the initial PC compatibility target; the desktop client implementation is to be evaluated.

### Execution architecture
- Native-first on each supported platform: use installed or bundled runtimes, local editor/index, Git and preview where available. Do not replace efficient local features with mandatory cloud calls.
- A shared capability-based router distinguishes local execution, GitHub Actions jobs, interactive Codespaces sessions and optional trusted self-hosted workers. Show the selected backend and reason, supported operations, availability, permissions and potential costs; no silent paid fallback or source upload.
- GitHub integration: sign in with appropriately scoped authorization; browse/open/clone authorized repositories; review changes and synchronization; configure or select approved workflows; request runs, inspect status/logs, cancel where supported, retrieve and verify artifacts. Preserve branch/commit identity and private-repository protections. Actions are bounded CI/build jobs, not a persistent interactive shell.
- Codespaces: evaluate and verify supported APIs and secure connection mechanisms before implementation claims. Target lifecycle, workspace file operations, terminal, package tools, LSP/DAP and private previews through authenticated supported channels. Surface unavailable access, idle timeouts, quotas and billing; retain native mode and optional trusted-host fallback.
- PC compatibility: portable project/task/configuration schemas, versioned backend contracts, GitHub account/repository interoperability, explicit sync/conflict resolution and shared tests. Keep existing SwiftUI/UIKit editor and native runtimes on iOS. Evaluate a Windows client and local tool adapters with measured feasibility; do not assume UIKit/SwiftUI code compiles unchanged on Windows.
- Budget and security: use included allowances where available; no mandatory paid subscription to PocketDev or mandatory PC host. Hosted services may have external costs and access conditions. No automatic secret disclosure, public-repository conversion, unapproved execution or bypass of OS protections. Keep build and artifact provenance visible.

### Additional acceptance gates
| Milestone | Evidence required |
|---|---|
| GitHub CI integration | Real authorized private test repository, correct workflow/commit association, actual run status/logs/artifact retrieval and supported cancellation, quota and auth failure handling |
| Interactive GitHub development | Real supported Codespaces connection and terminal/file workflow, reconnect, credential and lifecycle tests; documented fallback for unsupported APIs |
| Execution routing | Correct backend selection and explicit approvals, no unsupported local runtime claims, no unexpected billing or silent upload, offline degraded mode |
| Windows compatibility | Actual Windows build/run of the chosen client or supported PC interface, shared project/task format and cross-device sync/conflict tests, platform-specific capability matrix |
| Mobile-to-build workflow | Real iPad/iPhone repository editing, remote build, artifact retrieval and documented signing/install process; physical-device acceptance remains separate |

## Product contract
- One native, adaptive workspace for editing, running, debugging, testing, version control, AI assistance and deployment.
- Offline local mode and optional full remote development mode; no mandatory paid infrastructure.
- Native-first where supported; mature libraries and standards before bespoke engines; optional remote execution for workloads unavailable locally.
- Preserve working native runtimes, LiveContainer compatibility, existing projects and rollback artifacts.
- Features are complete only after appropriate behavioral tests, native compilation and relevant device acceptance. A mock UI or protocol fixture is not an end-to-end implementation.
- Do not weaken authentication, signing, filesystem boundaries, resource limits or user approval to bypass a platform limitation.

## Delivery backlog
| Batch | Feature areas | Acceptance |
|---|---|---|
| Pro 3 editor | Editable split panes, tab management/restoration, breadcrumbs, find/replace current file and workspace with regex/case/whole-word options, go to line, multicursor/selection, undo/redo, indentation, bracket matching, folding, minimap/overview, snippets, formatting, editor preferences/themes, broad syntax grammar coverage, touch and keyboard shortcuts, command palette, activity rail, configurable panels | Exercise real editor operations, Unicode/UTF-16 correctness, unsaved changes, large files, compact and regular layouts; identify grammar coverage separately from semantic support |
| Pro 4 AI | Streaming chat, provider presets including NVIDIA, model selection, configurable context, attachment review, inline suggestions, multi-file patches, approved create/rename/delete, diff review and rollback, project-aware retrieval, bounded agent tool calls, approved command execution, test/fix loop, cancellation, per-request cost/token feedback and scoped credentials | Real provider fixtures and optional live tests; incomplete edits never apply; no model-selected command executes without appropriate approval; context and tool results treated as untrusted |
| Pro 5 local developer workflow | Persistent terminal sessions where supported, direct run buttons, stdin/stdout/stderr, task configurations, problems/output/test panels, test discovery, Python debugger with breakpoints/step/variables/call stack, local Git branch/diff/staging/conflict resolution, repository clone/open/push/pull, safe file/folder move/copy/rename/delete, trash/recovery, ZIP import/export, Files integration, project templates, package/runtime capability display, local HTML preview and supported preview tooling | Real disposable repository and program fixtures; no synthetic debugger or terminal; distinguish locally supported packages from unsupported native modules |
| Pro 6 remote workspace | Persistent user-managed Linux/WSL workspace rather than per-request source bundles; authenticated connection (evaluate SSH or established remote protocol), host identity verification, file tree and bounded read/write with conflict detection, remote PTY terminal, process lifecycle and reconnect, language server sessions, DAP/debugging, remote task/test runners, Git, compilers and package managers, explicit local/remote workspace distinction, private forwarded development previews, optional containers/devcontainer support, GitHub-first Codespaces connection where supported, Actions orchestration and artifact retrieval, execution router, portable backend contracts and Windows client feasibility | End-to-end tests with real remote project, reconnect and stale-write protection, cancellation/cleanup, authentication, no public unauthenticated execution; deployment prerequisites documented |
| Pro 7 extensibility | Capability-based plugin API, language/tool adapters, themes and snippets, task providers, LSP/DAP integrations, evaluate VS Code web extension compatibility separately from Node/native extensions, import compatible settings/keybindings where feasible, optional file/cloud connectors when useful | Tested extension lifecycle, explicit permissions, isolation/limits, compatibility matrix; no universal Marketplace or desktop extension claim |
| Pro 8 polish/release | Project persistence, crash recovery, memory/thermal/battery, large-repo indexing, accessibility, hardware keyboard/trackpad, multitasking/multiwindow, iPhone layout, safe file sharing, screen privacy/lock where appropriate, diagnostics, deployment workflows, distribution review | Local portable and integrated CI, one consolidated iPad acceptance; external systems and physical iPhone tests separately recorded |

Cross-cutting requirements: real implementations, bounded resource usage, secure defaults, stale-edit detection, clear errors, no mandatory paid service, no silent uploads, no destructive operation without suitable review. Prioritize daily coding workflow over decorative features. Additional useful features discovered during implementation enter this backlog; this is not a frozen feature cap.

## Blocker register
For each actual blocker, record feature, exact failing condition, evidence, alternatives attempted or evaluated, supported fallback, remaining limitations, and the condition that would unblock it. Use states: planned, implemented/unverified, locally qualified, CI-qualified, device-qualified, externally qualified, blocked with evidence. Do not mark a whole feature qualified from a narrower fixture.

Known design constraints (not blanket reasons to abandon a feature):
- Native executable loading, subprocesses and arbitrary compiled dependencies on iPadOS require supported approaches; evaluate remote toolchains, interpreters and approved native components rather than promise a desktop Linux environment locally.
- Desktop Node/native VS Code extensions require their host/runtime and may not transfer directly; evaluate web extensions, remote extension hosts and native equivalents; respect distribution and licensing terms.
- Full remote workloads require a reachable, trusted host or service and its authentication; offline local mode remains available. Do not equate current bounded one-shot compiler or LSP bridge with a persistent remote workspace.
- iOS signing, entitlements, distribution review and physical-device behavior are distinct gates. Do not bypass platform protections.
- Third-party service API access, quotas, paid features, distribution licenses and user credentials are external dependencies; provide alternatives when possible.

## Build policy
Continue accumulating compatible batches on main; do not advance build/ipa on every feature. Preserve #49 device-verified and #50 CI-qualified baseline, perform available portable tests/review, use exact-key dependency caching, then trigger one coherent integrated IPA gate when ready (corrective runs as needed). Native SwiftUI compilation remains pending until an actual Apple SDK build. Never claim work or test results not performed. No intermediate device installs unless essential.
