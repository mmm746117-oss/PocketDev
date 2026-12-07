# PocketDev UX evaluation

## 2026-12-07 milestone baseline and changes

Reference baseline: Build #52, native source commit 74f7435, CI qualified. Current candidate evaluated by source walkthrough and portable fixtures on Linux. iOS simulator/device, Windows, human studies and instrumented timings were unavailable this session. In-app timing and historical CI qualify only their original fixtures. No satisfaction or adoption measurement was collected.

### Journey walkthroughs

Actions below are counts of visible controls inferred from the route, starting from the stated screen. They exclude typing program text and have no elapsed-time, wrong-turn, unaided-discovery or participant evidence.

| Start and task | Before | Candidate | Evidence / next acceptance |
|---|---:|---:|---|
| Saved supported source selected; run locally from a closed terminal, default runtime | 3 actions: open Commands, select runtime, run file | 1 action: Run file locally or ⌘↩ | Source estimate. Portable tests cover runtime resolution and stale selection. Execute Maestro first-program flow and evaluate output, focus, touch targets and keyboard on iPad and iPhone. |
| Project Tasks open without a manifest | Generic load error and manual file/format reconstruction | 1 action creates and opens a valid starter; its task validates JSON | Source estimate and portable real-filesystem tests. Reopen Project Tasks and run the sample on device. |
| Diagnostics results ready; export a low-disclosure report | No structured redacted export | 1 action opens a system save sheet for the summary | Serialization tests verify detail exclusion and optional feedback. Actual share/export UI needs simulator or device coverage. |

Other roadmap journeys remain in the milestone rotation. Source walkthrough: project creation, Files import, Git clone/stage/push, editor/autocomplete, AI setup and reviewed edits, task review, and Trash recovery have app entry points. Public/authorized Git, live provider, and recovery behavior still require separate acceptance of the current build. Local model import, interactive debugger, GitHub job/artifact control, backend switching, and Windows continuation remain unavailable as complete journeys in the completion matrix. The main evaluator protocol covers evidence needed for each.

### Competitor research

Vendor docs describe workflow designs. Public issues are individual signals, with no estimate of frequency. Current research here is desk review.

| Product | Observed documentation or public signal | PocketDev application |
|---|---|---|
| VS Code | Welcome walkthroughs and command discovery; separate [iPad web keybinding issue](https://github.com/microsoft/vscode/issues/233536) | Maintain a discoverable palette and a touch equivalent. Test physical keyboard on iPad. [Product docs](https://code.visualstudio.com/docs/editing/getting-started/tips-and-tricks) |
| GitHub Codespaces | Exposes a Start action for a disconnected/stopped workspace. Client docs describe browser-specific troubleshooting. | Show the current backend and recovery action when adding hosted sessions. [Reconnect](https://docs.github.com/en/codespaces/troubleshooting/troubleshooting-your-connection-to-github-codespaces) |
| Working Copy | Clone catalog and Files/iCloud interop guide | Keep clone destination and Files transfer predictable. [User guide](https://workingcopy.app/manual.html) |
| Code App | First Python program guide, bundled runtimes and documented iOS limits; public issue list includes setting terminal directory as workspace | Surface supported local operations near the editor. Explain the current project/runtime. [Docs](https://code.thebaselab.com/) · [Issue list](https://github.com/thebaselab/codeapp/issues) |
| Replit | Run action produces a console entry with command and output | Provide one file-run action with a terminal entry. [Console docs](https://docs.replit.com/features/workspace-tools/console) |
| Cursor | Context-aware Tab suggestions and explicit keyboard acceptance | Preserve visible accept/dismiss and authority boundaries for future local inline AI. [Tab](https://cursor.com/en-US/tab) |
| Xcode | Launch metric, accessibility audit and Instruments templates | Use a separate opt-in native simulator scheme and physical-device profiling. [XCUIAutomation](https://developer.apple.com/documentation/xcuiautomation) · [Instruments](https://developer.apple.com/tutorials/instruments) |

### Issue tracker

| Priority | Issue / affected perspectives | Frequency | Status and acceptance |
|---|---|---|---|
| S1 | First-run execution hidden behind runtime selection. Beginner, student, iPad/iPhone, keyboard. | Unknown | Shipped source change. Verify first output and exact interaction count on a dedicated iPad and iPhone. |
| S1 | Detailed export may include runtime paths or logs. Beta and privacy-conscious users. | Unknown | Structured summary and separate explicit detailed export. Verify system save/share, inspect output and test accessibility. |
| S2 | Project Tasks gave no useful entry point without setup. New and offline users. | Unknown | Starter and open-in-editor action implemented. Verify edit/reload and first task completion. |
| S2 | Form sizes, hardware focus and discoverability unmeasured. Compact, keyboard/trackpad, VoiceOver and large-text users. | Unknown | Run the simulator accessibility audit, then evaluate voice/touch/keyboard on iPad and iPhone. |
| S2 | Runtime backend and cross-device continuation workflows are incomplete. iPad-only, offline and lower-spec Windows users. | Unknown | Continue the execution backlog in the existing roadmap. Review runtime/cost/privacy before an Actions or Codespaces release. |

### Verification and next measurements

Run Maestro and the separate Xcode UX scheme on a disposable simulator only. The flows, selector presence, scheme declarations, screenshot comparator on synthetic PNGs, Swift parsing and portable fixtures were checked locally, while native test execution remains pending. Start the next device milestone with a paired Build #52/candidate first-program and recovery study on iPad Air 5 (M1). Add iPhone compact/large-text and VoiceOver. On Windows, establish a low-spec hardware baseline when a native client exists. Use the evaluator's performance protocol to collect startup, editing/autocomplete, scrolling, memory/index, terminal, inference and thermal/battery measurements. No speed, memory or battery improvement is inferred from the source walkthrough. Preserve reduced CI.

## Pro 4–6 integrated candidate — 2026-12-07

Observed user evidence: the attached Build #52 iPadOS 26.6 diagnostics report contains 34 passes and one workspace replacement preparation failure. It supplies no observed touch/keyboard interaction counts, recovery time, or satisfaction rating. Severity S1 pending confirmation of affected scope. Canonicalized enumerated paths, added an alias regression, and improved diagnostic counts. Confirm on the next device run.

Source walkthrough on Linux: Project Agent now gives reviewed local file snapshots a distinct recovery path. Project Tasks presents an explicit batch summary, stop-between control and a failures-only filter. The execution chooser shows runtime availability and remote cost/source boundaries before navigation. GitHub repository and revision remain visible in build/run details. Confirm iPad/iPhone sheet dismissal, return focus, discovery, authorization, failure recovery and archive export at the next consolidated acceptance session. Portable fixtures and read-only public GitHub metadata checks do not qualify these interactions.

## Workspace overhaul, first native batch — 2026-12-07

Evidence is a source walkthrough and portable tests using synthetic projects. Persona findings below are simulated. Physical-device touches, elapsed time, keyboard reachability and accessibility scores remain unmeasured.

| Journey | Before | Candidate | Required observation |
|---|---|---|---|
| Student runs a script while reading AI output | Terminal reduced vertical space in the entire split view. Height was a Small/Large setting. | Terminal docks under the editor and the regular-width assistant stays alongside it. Dividers have drag and accessibility adjustment. | Run Python with interactive input and scroll back while AI is visible. Record faults at short window heights. |
| Keyboard user discovers a command | Exact substring matching with no category or history. | Fuzzy matching, sections, recent and frequent commands, and keyboard selection. | Try abbreviated Actions and Git commands, navigate with arrows, use Return and Escape. |
| iPad developer reopens a project | Selected file and tabs could restore. | Per-project layout and primary editor caret/scroll are recorded with bounds. | Reopen each of two projects and compare restoration in Runestone and Basic Editor, including external changes. |
| Beginner or voice-control user finds AI and local actions | Multi-file Agent was separate and often reached via menus. | Activity shortcuts and an Agent entry beside Ask/Edit. Existing review and consent still gate the work. | Confirm iPhone sheet handoff and return focus; count actions and record VoiceOver announcements. |
| User opens a file in a large project | Quick Open filtered by literal substring. | Recent tabs plus a cancellable fuzzy search across cached paths. | Compare open time and navigation errors on a matched repository. |

Portable baseline 74 passing tests. Candidate core tests cover panel budgets, prior-session decoding, per-project isolation, stale Unicode cursor offsets, file/command ranking and history bounds. No runtime speed or usability improvement is inferred from the model tests. Simulator and physical device qualifications are separate gates.

### Follow-up workspace checkpoint

Split orientation, second file and reading position now restore per project. The Explorer stages a single-file duplicate outside the visible tree and rejects case-insensitive destination conflicts. Hiding Terminal preserves its existing session within the open workspace. These transitions need the next native run and physical touch/keyboard checks.

The reusable Explorer benchmark ran seven alternating paired trials on Linux x86-64 with Swift 6.2.1, 10,100 synthetic entries and eight expansion states per trial. Median elapsed time for the eight operations was 335.035 ms when regrouping and sorting each time and 0.126 ms when reusing the tree. Output rows were compared for equality. The reused-tree measurement excludes the once-per-scan construction cost. This is a portable data-structure benchmark; iPad rendering, scrolling, launch time and energy remain unmeasured.

Source walkthrough of the routing follow-up found that available destinations had equal emphasis and nested Git staging passed a workspace-relative path to a nested repository. The chooser now recommends within the selected intent. Source Control uses the path relative to its active repository and groups network actions under a disclosure. Test choosing a Python/JavaScript file offline, a Rust file with trusted execution, workflow builds and Codespaces handoff. In a disposable nested repository, open one file inside and one file outside the active repository, then verify that only the correct path can be staged. Timing and interaction counts remain unmeasured.

## Overhaul coverage and gates

| Phase | Evidence available | Remaining acceptance work |
|---|---|---|
| A Workspace | Source review, geometry and session fixture tests | iPhone rotation, short keyboard viewports, external display and actual drag/restore. Toolbar customization is open. |
| B Commands | Portable ranking/history and new XCUI flow | Execute XCUI and physical keyboard focus tests. Custom bindings remain open. |
| C Explorer/projects | Native tree/filter source plus portable real-filesystem operations and hierarchy benchmark | Multiple selection, bulk operations, drag/drop, favorites and ZIP exchange remain open. |
| D Editor | Existing Runestone/Basic views, manual completion, find/replace, split/caret fixtures | Real editor restoration, keyboard and selection acceptance. Full folding, automatic AI ghost text and full semantic refactors remain open. |
| E Terminal | Native runtime baselines and editor dock source review | Docked auxiliary tabs, multiple named sessions, output search and physical live input acceptance. |
| F AI | Existing reviewed edits, provider settings and portable proposal fixtures; visible Agent entry | Unified timeline and mode history, provider profiles, broader tools, consented provider and device verification. |
| G Execution | Intent-based portable recommendations, reviewed local/remote interfaces | Network/quotas/preferences, richer shared configurations and persistent native remote sessions. |
| H Git/GitHub | Baseline offline Git, read-only public Actions metadata, native controls for reviewed operations | Actual nested staging with UI, merge conflict support and private signed-in build/cancel/export qualification. |
| I Presets | Native preset menu and model persistence tests | Real split/AI/Focus transition and per-project restoration in compact and regular widths. |
| J Reliability/accessibility | Safer remote-sheet fallback, accessibility labels and scripted audits | Simulator and VoiceOver execution and beginner onboarding journeys. |
| K Performance | Explorer data-structure benchmark | Measure end-to-end app startup, editor/terminal latency, memory, indexing and thermal behavior on M1. |
| L Desktop readiness | Versioned portable task/worker contracts and Linux core tests | Native Windows client, installed toolchain discovery, low-spec qualification and project interchange. |
| M Testing | Portable regressions, in-app fixtures, authoring of XCUI/Maestro flows and device checklist | Execute simulator/device UX flows and private service acceptance separately. |


## UI refinement follow-up — 2026-12-07
User screenshot shows root creation duplicated across toolbar/footer/Explorer menu, and chat switches taking persistent space. Candidate consolidates root creation and regular-width toolbar destinations, adds compact Explorer rows, moves AI mode/context into menus, and replaces persistent authorization switch with deliberate review/send confirmation. Appearance presets and accent controls are accessible in settings. Verify one root create control, compact navigation, no request on cancel or stale review, no automatic file upload in Ask, Edit active file requirement, Agent review, theme persistence and token preview. Source-only changes; simulator/device and interaction counts remain unverified.


## Second screenshot follow-up — 2026-12-07
Observed duplicate Explorer toggles, expanding tab strip, minimap width/lag report, and malformed AI replacement with literal escaped line separators. Candidate: one native toggle, fixed-height tabs, bounded asynchronous minimap ink and drag marker, guarded model output and session approval picker with undo. Verify keyboard and touch sidebar recovery, actual editor width and top blank area, minimap drag/frame times, escaped fixture rejection and valid literal escapes, manual versus auto edit, undo/stale protection, and session reset on provider/panel changes. No native/device verification yet.


## Third screenshot follow-up — 2026-12-07
Nested creation: test long press folder then New folder here, enter only child name, verify parent and reveal; repeat with selected folder plus menu, nested child, root selection and duplicate rejection. Chat: test model long identifiers and narrow width, permission selection, keyboard and VoiceOver. Minimap: scroll native editor without moving caret, drag marker in both directions, switch files, resize terminal, rotate and toggle wrap; compare scroll performance and short/long documents on physical iPad. Source changes and fixtures only, not device-qualified.

### Restricted Mode and scaling

Source walkthrough on the merged Build #58 baseline. Restricted Mode gives first-time users an explicit trust decision before their first project run. The Maestro flow now exercises that decision and repeats Run. Session-scoped auto edit still requires confirming what is sent and routes through syntax/snapshot validation. Six scale presets update SwiftUI layout and selected UIKit presentation without remounting the editor. App-wide system sheets, compact layouts at 150%, minimap viewport accuracy and SwiftTerm behavior on font change need device checks. No mobile test, usability observation, or performance improvement is claimed.
