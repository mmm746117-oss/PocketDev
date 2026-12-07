# Language and execution capabilities

Root manifest detection in the execution chooser is informational. A manifest can name tools and commands, and PocketDev does not execute it based on its presence.

| Format | Local | Trusted worker | GitHub Codespaces / Actions |
|---|---|---|---|
| Python | Bundled Python scripts/REPL when available; compile-only edit validation | Bounded Python script | Existing Codespaces browser handoff or configured remote workflow |
| JavaScript and CommonJS | JavaScriptCore scripts, CommonJS loader; compile-only edit validation for `.cjs` | Bounded Node.js run | Configure project dependencies in the remote environment |
| C, C++, Rust | Editor and applicable intelligence; use a compatible Wasm artifact where supported | Bounded build/run of an explicit source bundle with installed toolchains | Use a compatible devcontainer or workflow for the full build |
| WebAssembly | Bundled numeric-export runner on enabled builds | No direct Wasm worker route | Compile or test with the chosen remote toolchain |
| JSON | Syntax-only checks, formatting and task validation | Via an authorized project workflow | Repository workflow when required |
| HTML and CSS | WKWebView preview for trusted projects | No direct worker preview | Codespaces browser handoff; remote previews are external to the app |
| TypeScript, Go, Swift, Java/Kotlin, C#/.NET, Ruby, PHP, Lua, Dart, Zig, Perl, R and Julia | Text editing and grammar-dependent highlighting. No native project toolchain qualified. | No direct adapter in the current worker | Requires a provisioned compatible Codespace, Actions runner or independently operated host |

Native execution flavors, platform gates and supported runtimes are detailed in [RUNTIME_GUIDE.md](RUNTIME_GUIDE.md). No persistent native remote terminal, package manager sessions or general project debugger are qualified.
