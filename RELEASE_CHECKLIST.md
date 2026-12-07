# PocketDev release candidate gates

## Current scope
Universal iPhone/iPad target, iOS 17+, full unsigned device IPA. CI verifies code and packaging; no distribution certification, App Store approval, signed build or current physical-device acceptance is implied.

## Consolidated acceptance
1. Install full IPA using the user's normal signing/LiveContainer procedure; verify launch and build number.
2. Run Diagnostics → Run All Tests (Offline + Online), export JSON. Online tests clone a public fixture only.
3. Check file selection/navigation, editor/Runestone completion, hardware keyboard, save/reopen, search/outline, terminal input, Python input/stop, JS and Wasm runner, Git. Test compact iPhone and regular iPad widths/rotation separately.
4. Optional BYOK actual provider request, Keychain save/load/remove, private remote worker and LSP with valid TLS. No credentials in reports.
5. Observe sustained editor latency, thermal state, memory pressure and battery during actual workloads. Linux timings are not device measurements.
6. Record failures and exact build/revision; retain previous known working IPA. No real projects needed for diagnostics.

## Public distribution blockers
- Owner chooses project license/distribution terms; do not assume permission to publish private repo.
- Inventory and verify exact third-party licenses, bundled notices and binary redistribution obligations (including transitive SwiftPM/Rust dependencies, native shell tools, libgit2 and CPython). Include required texts in final distributable; currently incomplete.
- Audit privacy manifests/required-reason API use and actual network/data flows, provide privacy/support information, app icon/screenshots and signed distribution build.
- Review applicable platform distribution rules and runtime restrictions at submission time; no claim that the full native runtime flavor is acceptable for App Store distribution.
- Physical iPhone/iPad verification, accessibility, security review, signing and distribution channel approval are separate gates.

### One consolidated workspace overhaul session

Use disposable projects. Compare Build #53 with the next candidate on iPad Air 5 (M1), then repeat key journeys on iPhone. Exercise LiveContainer separately from a signed native installation.

1. Launch offline, create a Python file, edit, save, run and enter interactive input. Open AI beside Terminal on iPad. Resize Terminal, AI and Explorer by drag and by VoiceOver adjustment. Check short windows, portrait, landscape, and software keyboard entry.
2. Select Focus, Developer, AI and Split. Verify the editor remains reachable and that resizing or leaving a preset preserves unsaved work. Switch projects, background and relaunch. Verify widths, active tab, caret and scroll with both editors. Reopen a project after a file has been changed externally.
3. Use Quick Open with abbreviated filenames and confirm recent files. Search the command palette for an abbreviated GitHub command and a term with no matches. Verify Return, arrows, Escape and touch selection. Check large text and keyboard/trackpad focus.
4. Open Ask, Edit and Agent in regular and compact views. Check modal dismissal, return focus, attachment review, cancellation, stale edit handling and diff approval. Verify explicit consent before transmitting anything.
5. Run the unified diagnostics and export the redacted report. Recheck Build #52 workspace replacement failure, native Git/Python/shell, online GitHub build review and retrieval only in a disposable authorized repository. Record app revision, install method, OS and device.

For the follow-up revision, hide and reopen a Terminal that is waiting for Python input and check that input, output and history remain usable. Switch projects with a two-file split, reopen, and verify orientation and both caret positions. Duplicate a binary file and compare bytes, then enter an existing destination and verify the original destination is preserved.

Verify the execution chooser's recommendations for a supported local file, GitHub workflow and remote workspace. Confirm each route keeps existing review and cost disclosures. Stage a single file in a nested repository and verify its path in Git status. In Diagnostics, confirm the workspace layout and duplicate protection groups complete.
