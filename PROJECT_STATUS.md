# PocketDev status — 0.5.0
2026-12-04
Added actual Foundation-backed local utilities pwd, ls, cd, cat, mkdir, echo, help, bounded transcript and command panel connected to workspace save/refresh. Interim utility subset, NOT SwiftTerm or ios_system, no pipes, quoting, flags, streaming or interactive stdin. Nested workspace, Runestone bridge and preview retained. No compile/device verification. Next: build manually within allowance, verify pinned editor API, add filesystem and utility tests, integrate SwiftTerm v1.99.5 and curated ios_system v3.0.6 artifacts per v3.0.7 manifest with checksums and licenses; then CPython and libgit2. Grammar integration and preview network isolation pending. Original research still not uploaded. No paid infrastructure.

Architecture decision: user approved best-fit performance-first native hybrid stack; see AGENTS.md. This is a policy update, not new runtime implementation. No benchmarks or build verification yet.

Build stabilization: added XCTest regression target and manual CI simulator test option (default true). Tests cover nested creation, duplicate and traversal rejection, actual command reads and unsupported commands. No tests executed yet. Connector cannot dispatch a new workflow; user must run Actions manually. Version remains 0.5.0 until build evidence. Next: inspect CI logs and fix failures before adding terminal dependencies.

Stabilization follow-up: command paths now resolve component by component with containment checks, reject traversal above root, and test root navigation and external symlink rejection. Tests authored but not executed. No new version or dependencies. Manual Actions run remains required for iOS compilation.

User reports successful build of v0.5.0. CI logs and regression test results not independently verified; exact run and run_tests setting unknown. Device launch and performance baseline remain pending. Next: validate installed IPA, workspace persistence, editor, native commands and offline preview before full terminal integration.

Device import reported as NovelForge, so previous build cannot establish PocketDev device acceptance. Source configuration already used com.pocketdev.workspace; cause unconfirmed without actual IPA. Added explicit product/display name, clean Payload staging, plist/executable identity assertions and unique run-specific artifact filenames. Rebuild and inspect new IPA; no verification yet.

Device screenshot confirms PocketDev launches in LiveContainer. Save/command gate reports external change, sidebar path truncated, command panel overlaps controls, editor light in dark UI. Normalized workspace root via FileManager and resolved URLs, relative labels now check prefix, separated containment errors from actual content conflicts, bounded command panel with material background. Root cause remains hypothesis; theme fix pending. Rebuild and retest; no device verification of patch yet.
