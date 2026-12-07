# Build guide

PocketDev's combined native device workflow builds an unsigned IPA on macOS. Build #49 has recorded iPad diagnostic evidence; Build #53 is the latest CI-qualified candidate. Build #52 device diagnostics recorded 34 passes and one workspace replacement failure; re-check that group on Build #53. Match results to the exact Git revision in PROJECT_STATUS.md.

Use the **Build unsigned IPA** workflow when an integrated milestone is ready, following the reduced-CI policy in AGENTS.md. Select the intended revision and runtime flavor, confirm runner allowance, and download the versioned artifact after all jobs succeed. Keep the previously verified archive. The build and package checks are separate from signing, installation, LiveContainer launch and device acceptance. Use RELEASE_CHECKLIST.md for that acceptance.

For the portable suite use `bash Scripts/test_core.sh` with Swift and SQLite development headers. A local Mac build needs Xcode and XcodeGen; choose the corresponding project spec and prepare its native dependencies using the workflow as the reference.
