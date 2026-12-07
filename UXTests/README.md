# PocketDev UX checks

Run this suite at a major milestone on a dedicated iPhone or iPad simulator. The Maestro flows clear PocketDev data to start from a blank app. Use a disposable simulator without real projects.

## Build and run

On a Mac with compatible Xcode and XcodeGen, build the standard simulator configuration using `project.yml`. With the intended disposable simulator booted and selected:

```sh
xcodegen generate
xcodebuild -skipPackagePluginValidation -project PocketDev.xcodeproj -scheme PocketDev \
  -configuration Debug -sdk iphonesimulator -destination "id=SIMULATOR_UDID" -derivedDataPath build-ux build
xcrun simctl install SIMULATOR_UDID build-ux/Build/Products/Debug-iphonesimulator/PocketDev.app
maestro --device SIMULATOR_UDID test UXTests/Maestro
```

Use the local Maestro CLI and adjust the simulator identifier. It runs without a hosted service. If a Codex client with MCP is already managing that simulator, the optional local integration runs as `maestro mcp`. Keep this opt-in on a machine with the CLI installed. The [Maestro MCP setup](https://docs.maestro.dev/get-started/maestro-mcp.md) covers compatible clients.

Use the separate Xcode scheme for native accessibility checks and process-launch measurements. It is outside the normal build scheme and does not trigger CI.

```sh
xcodebuild -project PocketDev.xcodeproj -scheme PocketDevUX \
  -destination "id=SIMULATOR_UDID" -resultBundlePath build-ux/PocketDev-UX.xcresult test
```

Run on iPhone and iPad as separate configurations. A simulator Debug build tests basic user paths and automation selectors. Use Release builds and real hardware with Instruments for performance evidence. The standard simulator flavor excludes some bundled runtimes, including CPython and Wasmi. Qualify those paths separately in the full device build.

## Record evidence

Record build SHA, simulator model, OS, appearance, text size, orientation, and flow results in `UX_EVALUATION.md`. Store screenshots from disposable fixtures for visual comparison with the same settings and review changes before updating baselines. Track the first-program output and offline diagnostics export affordance. A screenshot is supporting evidence; manual VoiceOver and keyboard/trackpad checks are separate. Playwright applies to browser-served previews only. Run device measurements and accessibility review in one consolidated session under the reduced-CI policy.

For repeated screenshot comparison, use `python3 UXTests/compare_screenshot.py baseline.png candidate.png` with Pillow available. It emits changed pixel counts and exits 1 for a difference. Use a declared channel/pixel tolerance only when needed, and review the actual images before accepting a new baseline. An image size mismatch is a configuration error. No simulator or test package depends on Pillow.

For the Explorer data-structure benchmark, run `bash UXTests/benchmark_explorer.sh` with Swift available. It verifies matching rows and compares repeated tree rebuilding with reuse across seven paired trials. Record device/UI measurements separately.
