import SwiftUI

struct CommandPanel: View {
    @State private var engine: CommandSession
    @State private var running = false
    @State private var showRuntimes = false
    #if NATIVE_WASM
    @State private var showWasm = false
    #endif
    @State private var useJavaScript = false
    @State private var resetJavaScript = false
    @State private var showJavaScriptOptions = false
    @State private var javaScriptArguments = ""
    @State private var javascript: JavaScriptRuntime
    #if NATIVE_SHELL
    @State private var nativeEngine: NativeShellBackend
    @State private var useNative = false
    #endif
    #if NATIVE_PYTHON
    @State private var usePython = false
    @State private var resetREPL = false
    @State private var scriptArguments = ""
    @State private var scriptInput = ""
    @AppStorage("pythonLiveInput") private var liveInput = true
    @State private var waitingForInput = false
    @State private var showScriptOptions = false
    static let python = PythonWorker()
    #endif
    @State private var input = ""
    @State private var histories: [String: [String]] = [:]
    private var history: [String] { histories[runtimeTitle, default: []] }
    @State private var historyIndex = 0
    @State private var draft = ""
    @FocusState private var commandFocused: Bool
    @Environment(\.workspaceScale) private var scale
    @ScaledMetric(relativeTo: .body) private var dynamicBodySize = 17.0
    @AppStorage("terminalFontSize") private var preferredTerminalFont = 13.0
    private var terminalFont: Double { scale.points(dynamicBodySize * min(24, max(11, preferredTerminalFont)) / 17) }
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var terminalRenderer = true
    @State private var transcript = "Local utilities — type help. Select a runtime from the menu."
    let root: URL
    let selectedScript: URL?
    @Binding var requestedRun: LocalFileRun?
    let beforeRun: () -> Bool
    let afterRun: () -> Void
    let presented: Bool
    let onInputFocus: (Bool) -> Void
    init(root: URL, selectedScript: URL? = nil, requestedRun: Binding<LocalFileRun?> = .constant(nil), beforeRun: @escaping () -> Bool, afterRun: @escaping () -> Void,
         presented: Bool = true, onInputFocus: @escaping (Bool) -> Void = { _ in }) {
        _engine = State(initialValue: CommandSession(root: root))
        _javascript = State(initialValue: JavaScriptRuntime(root: root))
        #if NATIVE_SHELL
        _nativeEngine = State(initialValue: NativeShellBackend(root: root))
        #endif
        self.root = root
        self.selectedScript = selectedScript
        _requestedRun = requestedRun
        self.beforeRun = beforeRun
        self.afterRun = afterRun
        self.presented = presented
        self.onInputFocus = onInputFocus
    }
    var body: some View {
        VStack(alignment: .leading) {
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: horizontalSizeClass == .compact ? 8 : 12) {
                Menu {
                    Button("Local utilities") {
                        useJavaScript = false
                        #if NATIVE_SHELL
                        useNative = false
                        #endif
                        #if NATIVE_PYTHON
                        usePython = false
                        #endif
                    }
                    #if NATIVE_SHELL
                    Button("Native shell") {
                        useJavaScript = false
                        useNative = true
                        #if NATIVE_PYTHON
                        usePython = false
                        #endif
                    }
                    #endif
                    #if NATIVE_PYTHON
                    Button("Python REPL") { useJavaScript = false; usePython = true }
                    #endif
                    Button("JavaScript REPL") {
                        useJavaScript = true
                        #if NATIVE_PYTHON
                        usePython = false
                        #endif
                    }
                } label: {
                    Label(runtimeTitle, systemImage: "terminal")
                }.disabled(running)
                #if NATIVE_PYTHON
                if usePython, let selectedScript, selectedScript.pathExtension.lowercased() == "py" {
                    Button { runScript(selectedScript) } label: {
                        Label("Run file", systemImage: "play.fill")
                    }.disabled(running)
                    Button("Options") { showScriptOptions = true }.disabled(running)
                }
                #endif
                if useJavaScript, let selectedScript, ["js","cjs"].contains(selectedScript.pathExtension.lowercased()) {
                    Button { runJavaScriptFile(selectedScript) } label: { Label("Run file", systemImage: "play.fill") }.disabled(running)
                    Button("JS options") { showJavaScriptOptions = true }.disabled(running)
                }
                #if NATIVE_WASM
                if let selectedScript, selectedScript.pathExtension.lowercased() == "wasm" {
                    Button("Run Wasm") { if beforeRun() { showWasm = true } }.disabled(running)
                }
                #endif
                Spacer(minLength: 0)
                if running { ProgressView().controlSize(.small) }
                if canSendInput { Text("Input").foregroundStyle(.secondary) }
                Menu {
                    Button("Runtime information") { showRuntimes = true }
                    Toggle("SwiftTerm output", isOn: $terminalRenderer)
                    Button("Clear output") { transcript = "" }
                    if useJavaScript { Button(resetJavaScript ? "Reset queued" : "Reset JavaScript REPL") { resetJavaScript = true }.disabled(running) }
                    #if NATIVE_PYTHON
                    if usePython {
                        Button(resetREPL ? "Reset queued" : "Reset REPL") { resetREPL = true }.disabled(running)
                        Button("Python smoke test") {
                            input = "import sys, math, json, sqlite3, hashlib, zlib; assert math.sqrt(81)==9; assert json.loads(json.dumps([1,2]))==[1,2]; assert sqlite3.connect(':memory:').execute('select 42').fetchone()==(42,); assert zlib.decompress(zlib.compress(b'alpha'))==b'alpha'; print(sys.version); print('PYTHON SMOKE PASS')"
                            execute()
                        }.disabled(running)
                    }
                    #endif
                } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("Terminal options") }
                    .accessibilityIdentifier("terminal.options")
            }.font(.caption)
            }
            if terminalRenderer { TerminalOutput(transcript: transcript, fontSize: terminalFont, onInput: terminalInput) }
            else { ScrollView { Text(transcript).font(.system(size: terminalFont, design: .monospaced)).textSelection(.enabled).accessibilityIdentifier("terminal.transcript").frame(maxWidth: .infinity, alignment: .leading) } }
            HStack {
                TextField(canSendInput ? "Enter response" : "Command", text: $input).font(.system(size: max(14, terminalFont), design: .monospaced)).autocorrectionDisabled().textInputAutocapitalization(.never).focused($commandFocused).onSubmit(execute)
                if horizontalSizeClass == .compact {
                    Menu {
                        Button("Previous command",systemImage:"chevron.up") { recall(-1) }.disabled(running || historyIndex == 0)
                        Button("Next command",systemImage:"chevron.down") { recall(1) }.disabled(running || historyIndex >= history.count)
                    } label: { Image(systemName:"clock.arrow.circlepath").accessibilityLabel("Command history") }
                } else {
                    Button { recall(-1) } label: { Image(systemName: "chevron.up") }.disabled(running || historyIndex == 0)
                    Button { recall(1) } label: { Image(systemName: "chevron.down") }.disabled(running || historyIndex >= history.count)
                }
                Button(running ? (canSendInput ? "Send" : "Running") : "Run", action: execute).disabled(running && !canSendInput)
                #if NATIVE_PYTHON
                if running && usePython {
                    if waitingForInput { Button("EOF") { _ = PDSubmitPythonEOF() } }
                    Button("Stop", role: .destructive) { PDRequestPythonStop() }
                }
                #endif
            }
        }.padding(scale.points(8)).frame(maxHeight: .infinity)
        .onChange(of: presented) { _, visible in if !visible { commandFocused = false } }
        .onChange(of: commandFocused) { _, focused in onInputFocus(focused) }
        .onChange(of: requestedRun, initial: true) { _, request in
            guard let request else { return }
            requestedRun = nil
            if running {
                transcript = String((transcript + "\nA command is already running. Run the file again when it finishes.\n").suffix(65536))
            } else {
                runRequestedFile(request)
            }
        }
        .onChange(of: runtimeTitle) { _, title in
            historyIndex = history.count
            draft = ""
            input = ""
            transcript = String((transcript + "\n--- " + title + " ---\n").suffix(65536))
        }
        #if NATIVE_WASM
        .sheet(isPresented: $showWasm) {
            if let selectedScript { WasmRunnerView(file:selectedScript,root:root) }
        }
        #endif
        .sheet(isPresented:$showJavaScriptOptions) {
            NavigationStack {
                Form {
                    Section("Arguments (one per line)") { TextEditor(text:$javaScriptArguments).frame(minHeight:100) }
                    Text("CommonJS local files, JSON modules and process.argv only. Not Node.js or npm.").font(.caption)
                }.navigationTitle("JavaScript run options").toolbar { Button("Done") { showJavaScriptOptions = false } }
            }
        }
        .sheet(isPresented: $showRuntimes) {
            NavigationStack {
                Form {
                    Section("Available runtimes") {
                        LabeledContent("Local utilities", value: "Built in")
                        #if NATIVE_SHELL
                        LabeledContent("Native shell", value: "Bundled")
                        #else
                        LabeledContent("Native shell", value: "Not bundled")
                        #endif
                        #if NATIVE_PYTHON
                        LabeledContent("CPython", value: "3.13")
                        #else
                        LabeledContent("CPython", value: "Not bundled")
                        #endif
                        LabeledContent("JavaScriptCore", value: "System framework")
                        #if NATIVE_WASM
                        LabeledContent("WebAssembly", value: "Wasmi interpreter")
                        #endif
                    }
                    Section("Current session") {
                        LabeledContent("Selected", value: runtimeTitle)
                        LabeledContent("History entries", value: String(history.count))
                        Button("Clear current runtime history") {
                            histories[runtimeTitle] = []
                            historyIndex = 0
                            draft = ""
                        }.disabled(running)
                    }
                    Section("Execution limitations") {
                        Text("Run trusted code only. JavaScript has no hard execution timeout. Node.js and npm are not included. Python Stop is cooperative; native shell commands may not be interruptible.")
                    }
                }.navigationTitle("Runtime information")
                    .toolbar { Button("Done") { showRuntimes = false } }
            }
        }
        #if NATIVE_PYTHON
        .sheet(isPresented: $showScriptOptions) {
            NavigationStack {
                Form {
                    Section("Arguments (one per line)") { TextEditor(text: $scriptArguments).frame(minHeight: 80) }
                    Toggle("Live input", isOn: $liveInput)
                    if !liveInput { Section("Standard input (provided before execution)") { TextEditor(text: $scriptInput).frame(minHeight: 120) } }
                }.navigationTitle("Python run options").toolbar { Button("Done") { showScriptOptions = false } }
            }
        }
        #endif
        #if NATIVE_PYTHON
        .onDisappear { if running && usePython { PDRequestPythonStop() } }
        .task(id: running && usePython) {
            guard running && usePython else { return }
            while !Task.isCancelled {
                let chunk = PDDrainPythonOutput()
                transcript += chunk
                if transcript.count > 65536 { transcript = String(transcript.suffix(65536)) }
                waitingForInput = PDPythonWaitingForInput()
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        #endif
    }
    private func runRequestedFile(_ request: LocalFileRun) {
        switch request.runtime(selected: selectedScript, pythonAvailable: WorkspaceTaskRunner.pythonAvailable) {
        case .javaScript:
            useJavaScript = true
            #if NATIVE_PYTHON
            usePython = false
            #endif
            runJavaScriptFile(request.file)
        case .python:
            #if NATIVE_PYTHON
            useJavaScript = false
            usePython = true
            runScript(request.file)
            #endif
        case nil:
            transcript = String((transcript + "\nThe selected file or its runtime is no longer available.\n").suffix(65536))
        }
    }

    private var runtimeTitle: String {
        if useJavaScript { return "JavaScript REPL" }
        #if NATIVE_PYTHON
        if usePython { return "Python REPL" }
        #endif
        #if NATIVE_SHELL
        if useNative { return "Native shell" }
        #endif
        return "Local utilities"
    }
    private var canSendInput: Bool {
        #if NATIVE_PYTHON
        return running && usePython && waitingForInput
        #else
        return false
        #endif
    }
    private func terminalInput(_ bytes: ArraySlice<UInt8>) {
        #if NATIVE_PYTHON
        if running && usePython && bytes.elementsEqual([3]) { PDRequestPythonStop(); return }
        #endif
        guard !running || canSendInput else { return }
        if bytes.elementsEqual([13]) || bytes.elementsEqual([10]) { execute(); return }
        if bytes.elementsEqual([127]) || bytes.elementsEqual([8]) {
            if !input.isEmpty { input.removeLast() }; return
        }
        if bytes.elementsEqual([3]) { input = ""; return }
        guard let value = String(bytes: bytes, encoding: .utf8), value.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return }
        guard input.utf8.count + value.utf8.count <= 8192 else { return }
        input += value
    }
    private func recall(_ offset: Int) {
        if historyIndex == history.count { draft = input }
        historyIndex = max(0, min(history.count, historyIndex + offset))
        input = historyIndex == history.count ? draft : history[historyIndex]
        commandFocused = true
    }
    #if NATIVE_PYTHON
    private func finishPython(_ result: String) {
        transcript += PDDrainPythonOutput() + result
        waitingForInput = false
    }
    private func runScript(_ file: URL) {
        guard !running, beforeRun() else { return }
        do {
            guard try WorkspaceFiles.safeFile(root: root, file: file),
                  (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 2_000_000 else {
                transcript += "\nInvalid or oversized script."
                return
            }
            let source = try String(contentsOf: file, encoding: .utf8)
            guard let library = Bundle.main.resourceURL?.appendingPathComponent("python3.13") else { return }
            // Encode strings as JSON literals to avoid interpolating executable syntax.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes]
            let code = String(decoding: try encoder.encode(source), as: UTF8.self)
            let filename = String(decoding: try encoder.encode(file.path), as: UTF8.self)
            let arguments = scriptArguments.isEmpty ? [] : scriptArguments.components(separatedBy: "\n")
            guard scriptArguments.utf8.count + scriptInput.utf8.count <= 65536 else { transcript += "\nRun options exceed 64 KiB."; return }
            let args = String(decoding: try encoder.encode(arguments), as: UTF8.self)
            let stdin = String(decoding: try encoder.encode(scriptInput), as: UTF8.self)
            let wrapped = """
            import sys as _pd_sys
            import os as _pd_os
            import io as _pd_io
            _pd_old_stdin = _pd_sys.stdin
            _pd_file = \(filename)
            _pd_old_path = _pd_sys.path[:]
            _pd_old_argv = _pd_sys.argv[:]
            try:
                _pd_sys.path.insert(0, _pd_os.path.dirname(_pd_file))
                _pd_sys.argv = [_pd_file] + \(args)
                if \(liveInput ? "False" : "True"): _pd_sys.stdin = _pd_io.StringIO(\(stdin))
                _pd_namespace = {'__name__': '__main__', '__file__': _pd_file, '__package__': None}
                exec(compile(\(code), _pd_file, 'exec'), _pd_namespace)
            finally:
                _pd_sys.path[:] = _pd_old_path
                _pd_sys.argv[:] = _pd_old_argv
                _pd_sys.stdin = _pd_old_stdin
            """
            guard let lease = RuntimeGate.shared.acquire() else { transcript += "\nAnother runtime is busy."; return }
            PDResetPythonConsole()
            running = true
            transcript += "\n$ python " + file.lastPathComponent + "\n"
            Task { @MainActor in
                defer { running = false; RuntimeGate.shared.release(lease) }
                let result = await Self.python.execute(source: wrapped, library: library)
                finishPython(result)
                if transcript.count > 65536 { transcript = String(transcript.suffix(65536)) }
                afterRun()
            }
        } catch { transcript += "\n" + error.localizedDescription }
    }
    #endif
    private func runJavaScriptFile(_ file: URL) {
        guard !running, beforeRun() else { return }
        do {
            guard try WorkspaceFiles.safeFile(root: root, file: file),
                  (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 2_000_000 else {
                transcript += "\nInvalid or oversized script."
                return
            }
            let source = try String(contentsOf: file, encoding: .utf8)
            let base = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
            let full = file.resolvingSymlinksInPath().standardizedFileURL.path
            guard full.hasPrefix(base) else { return }
            let args = javaScriptArguments.isEmpty ? [] : javaScriptArguments.components(separatedBy:"\n")
            transcript += "\n$ js " + file.lastPathComponent + "\n"
            runJavaScript(source, fresh:true, entryPath:String(full.dropFirst(base.count)), arguments:args)
        } catch { transcript += "\n" + error.localizedDescription }
    }
    private func runJavaScript(_ source: String, fresh: Bool = false, entryPath: String? = nil, arguments: [String] = []) {
        running = true
        let reset = !fresh && resetJavaScript
        if !fresh { resetJavaScript = false }
        Task { @MainActor in
            defer { running = false }
            let runtime = fresh ? JavaScriptRuntime(root: root) : javascript
            let result = await runtime.execute(source, reset: reset, entryPath:entryPath, arguments:arguments)
            transcript += "\n" + result.output + (result.succeeded ? "" : "[JavaScript failed]\n")
            if transcript.count > 65536 { transcript = String(transcript.suffix(65536)) }
        }
    }
    private func execute() {
        #if NATIVE_PYTHON
        if running && usePython {
            if PDSubmitPythonInput(input) { transcript += PDDrainPythonOutput() + input + "\n"; input = ""; waitingForInput = false }
            return
        }
        #endif
        guard !running, !input.isEmpty, beforeRun() else { return }
        guard input.utf8.count <= 8192 else { transcript += "\nCommand exceeds 8 KiB."; return }
        if useJavaScript {
            let line = input
            if history.last != line { histories[runtimeTitle, default: []].append(line) }
            if history.count > 100 { histories[runtimeTitle, default: []].removeFirst(history.count - 100) }
            historyIndex = history.count
            draft = ""
            input = ""
            transcript += "\n> " + line + "\n"
            runJavaScript(line)
            return
        }
        guard let lease = RuntimeGate.shared.acquire() else { transcript += "\nAnother runtime is busy."; return }
        #if NATIVE_PYTHON
        if usePython { PDResetPythonConsole() }
        #endif
        running = true
        let line = input
        if history.last != line { histories[runtimeTitle, default: []].append(line) }
        if history.count > 100 { histories[runtimeTitle, default: []].removeFirst(history.count - 100) }
        historyIndex = history.count
        draft = ""
        input = ""
        transcript += "\n$ " + line + "\n"
        Task { @MainActor in
            defer { running = false; RuntimeGate.shared.release(lease) }
            do {
                #if NATIVE_PYTHON
                if usePython {
                    if let library = Bundle.main.resourceURL?.appendingPathComponent("python3.13"),
                       FileManager.default.fileExists(atPath: library.path) {
                        let reset = resetREPL
                        resetREPL = false
                        let result = await Self.python.execute(source: line, library: library, repl: true, reset: reset)
                        finishPython(result)
                    } else { transcript += "Python standard library missing." }
                    if transcript.count > 65536 { transcript = String(transcript.suffix(65536)) }
                    afterRun()
                    return
                }
                #endif
                #if NATIVE_SHELL
                if useNative { transcript += try await nativeEngine.execute(line) }
                else { transcript += try await engine.execute(line) }
                #else
                transcript += try await engine.execute(line)
                #endif
            }
            catch { transcript += error.localizedDescription }
            if transcript.count > 65536 { transcript = String(transcript.suffix(65536)) }
            afterRun()
        }
    }
}
