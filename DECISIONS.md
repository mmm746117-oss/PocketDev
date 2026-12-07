# Engineering decisions

- **Codex.** Pin the app-server for protocol work. The official in-process entry point changes the feasibility path from a presumed desktop subprocess to a potential Rust library adapter. Require Apple compilation, sandbox/tool review and a real on-device turn before qualification.
- **Trust.** Default to Restricted Mode for each open workspace with an explicit session decision. Keep editing and inspection available. An edit permission is independent of the provider send confirmation.
- **AI source.** Validate exact accepted replacement bytes and recheck the editor snapshot after asynchronous syntax validation. Preserve user escapes and support undoing a verified checkpoint, even when the original source was invalid.
- **Zoom.** Use component layout and typography tokens, separate fonts, and minimum touch targets. Preserve native edit surfaces and project panel state.
