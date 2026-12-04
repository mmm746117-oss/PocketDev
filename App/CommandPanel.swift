import SwiftUI

struct CommandPanel: View {
    @State private var engine: CommandSession
    @State private var running = false
    #if NATIVE_SHELL
    @State private var nativeEngine: NativeShellBackend
    @State private var useNative = false
    #endif
    #if NATIVE_PYTHON
    @State private var usePython = false
    private static let python = PythonWorker()
    #endif
    @State private var input = ""
    @State private var history: [String] = []
    @State private var historyIndex = 0
    @State private var draft = ""
    @FocusState private var commandFocused: Bool
    @State private var terminalRenderer = true
    @State private var transcript = "Local utilities — type help. Full shell not installed."
    let beforeRun: () -> Bool
    let afterRun: () -> Void
    init(root: URL, beforeRun: @escaping () -> Bool, afterRun: @escaping () -> Void) {
        _engine = State(initialValue: CommandSession(root: root))
        #if NATIVE_SHELL
        _nativeEngine = State(initialValue: NativeShellBackend(root: root))
        #endif
        self.beforeRun = beforeRun
        self.afterRun = afterRun
    }
    var body: some View {
        VStack(alignment: .leading) {
            #if NATIVE_SHELL
            Toggle("Experimental native shell", isOn: $useNative).font(.caption).disabled(running)
            #endif
            #if NATIVE_PYTHON
            Toggle("Python code (noninteractive)", isOn: $usePython).font(.caption).disabled(running)
            if usePython {
                Button("Python smoke test") {
                    input = "import sys, math, json, sqlite3, hashlib, zlib; assert math.sqrt(81)==9; assert json.loads(json.dumps([1,2]))==[1,2]; assert sqlite3.connect(':memory:').execute('select 42').fetchone()==(42,); assert zlib.decompress(zlib.compress(b'alpha'))==b'alpha'; print(sys.version); print('PYTHON SMOKE PASS')"
                    execute()
                }.disabled(running)
            }
            #endif
            Toggle("SwiftTerm output", isOn: $terminalRenderer).font(.caption)
            if terminalRenderer { TerminalOutput(transcript: transcript, onInput: terminalInput) }
            else { ScrollView { Text(transcript).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) } }
            HStack {
                TextField("Command", text: $input).font(.system(.body, design: .monospaced)).autocorrectionDisabled().textInputAutocapitalization(.never).focused($commandFocused).onSubmit(execute)
                Button { recall(-1) } label: { Image(systemName: "chevron.up") }.disabled(running || historyIndex == 0)
                Button { recall(1) } label: { Image(systemName: "chevron.down") }.disabled(running || historyIndex >= history.count)
                Button(running ? "Running…" : "Run", action: execute).disabled(running)
                Button("Clear") { transcript = "" }
            }
        }.padding().frame(maxHeight: .infinity)
    }
    private func terminalInput(_ bytes: ArraySlice<UInt8>) {
        guard !running else { return }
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
    private func execute() {
        guard !running, !input.isEmpty, beforeRun() else { return }
        running = true
        let line = input
        if history.last != line { history.append(line) }
        if history.count > 100 { history.removeFirst(history.count - 100) }
        historyIndex = history.count
        draft = ""
        input = ""
        transcript += "\n$ " + line + "\n"
        Task { @MainActor in
            defer { running = false }
            do {
                #if NATIVE_PYTHON
                if usePython {
                    if let library = Bundle.main.resourceURL?.appendingPathComponent("python3.13"),
                       FileManager.default.fileExists(atPath: library.path) {
                        transcript += await Self.python.execute(source: line, library: library)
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
