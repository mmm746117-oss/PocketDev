# Platform evidence

| Topic | Classification | Evidence and next qualification |
|---|---|---|
| Native Rust on iOS | Toolchain available upstream | Rust lists ARM64 iOS as Tier 2 without host tools and requires the iPhoneOS SDK. The current Linux workspace provides Swift but no Rust or Apple SDK. Cross-target Cargo qualification is separate from device execution. [Rust platform support](https://doc.rust-lang.org/rustc/platform-support/apple-ios.html) |
| Codex desktop launch on iOS | Upstream/operating-system feasibility unverified | Official app-server plan integration uses a child process and stdio. The pinned Linux binary handshake passed. A portable Swift or Rust transport alone does not provide process/tool behavior inside an iOS app. Probe the pinned crates on Apple SDK, then evaluate a small in-process adapter and real device turns. |
| App Store distribution | Review restriction | Apple guideline 2.5.2 covers executable code and contains limited education provisions. LiveContainer behavior supplies separate device evidence. Establish permitted release flavors before public submission. [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/#software-requirements) |
| Hosted execution | Account and service restrictions | Actions runs approved workflows and produces job output/artifacts. Codespaces handoff opens its own authenticated environment. The existing worker is bounded by configured toolchains. Native remote PTY, workspace sync and a Codex host client remain open engineering work. |
| Embedded language runtimes | Isolation and coverage | Bundled Python, JavaScriptCore and Wasmi have earlier qualification for their listed workloads. Their shared iOS app process does not establish isolation between untrusted code and app data. Language capability and native parser availability are independently tracked in RUNTIME_GUIDE.md. |

The pinned app-server has an in-process transport. That removes the need for a local child process for the transport alone. It does not remove the environment manager or tool execution requirements. On this Linux executor the official sandbox blocked even an empty read-only thread with Bubblewrap's NETLINK_ROUTE operation-not-permitted error. The newer library probe covers compilation only and has not run on Apple hardware.


Host fallback is now a source-level candidate using the pinned upstream TLS-protected WebSocket protocol. Local Linux tool environment lacks Rust and Apple SDK, and external Git fetch failed DNS. The native compilation probe is separately queued through an Apple CI workflow if repository permissions allow it; no platform impossibility is inferred from this environment. Local OAuth callback, live agent turns and source sync remain open.
