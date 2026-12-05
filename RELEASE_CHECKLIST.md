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
