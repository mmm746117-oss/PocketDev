# PocketDev

Native offline-first iOS coding workspace targeting iPad and iPhone (iOS/iPadOS 17+). Development project. Source visibility does not imply a public release or license grant.

## Features
- Workspace editor with optional Runestone syntax highlighting, outline, search, local symbol index and completion.
- Native shell, CPython, Git, JavaScriptCore and bounded WebAssembly (full native build).
- Optional BYOK coding assistant and approved multi-file proposals.
- Optional private Linux/WSL remote compilers and language-server bridge.
- Consolidated diagnostics with JSON export.

## Build
Use the GitHub Actions unsigned IPA workflow. Full device builds are experimental and require separate signing/launch acceptance; CI is not device certification. See PROJECT_STATUS.md for current evidence. The current GitHub source is publicly readable.

## Guides
- [Runtimes](RUNTIME_GUIDE.md)
- [Coding agent](AGENT_GUIDE.md)
- [Language server](LSP_BRIDGE.md)
- [Remote execution](REMOTE_WORKER.md)
- [Release gates](RELEASE_CHECKLIST.md)

No mandatory paid service. Optional provider APIs may charge usage fees. Remote execution requires a trusted isolated computer; it is not a sandbox.

Workspace Pro development: folder tree, file tabs, quick-open, docked BYOK chat and responsive panels are being integrated. See PROJECT_STATUS.md for qualification evidence; do not assume VS Code extension compatibility.

## Product direction
See the [completion matrix](COMPLETION_MATRIX.md) for current implementation and qualification evidence and the [IDE roadmap](IDE_ROADMAP.md) for the maximum-feasible iPad IDE backlog, local/remote architecture and acceptance criteria. Roadmap entries are goals, not claims of current support.
