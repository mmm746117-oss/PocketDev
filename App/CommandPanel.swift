import SwiftUI

struct CommandPanel: View {
    @State private var engine: CommandSession
    @State private var running = false
    #if NATIVE_SHELL
    @State private var nativeEngine: NativeShellBackend
    @State private var useNative = false
    #endif
    @State private var input = ""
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
            Toggle("SwiftTerm output", isOn: $terminalRenderer).font(.caption)
            if terminalRenderer { TerminalOutput(transcript: transcript) }
            else { ScrollView { Text(transcript).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) } }
            HStack {
                TextField("Command", text: $input).font(.system(.body, design: .monospaced)).autocorrectionDisabled().textInputAutocapitalization(.never).onSubmit(execute)
                Button(running ? "Running…" : "Run", action: execute).disabled(running)
                Button("Clear") { transcript = "" }
            }
        }.padding().frame(maxHeight: .infinity)
    }
    private func execute() {
        guard !running, !input.isEmpty, beforeRun() else { return }
        running = true
        let line = input
        input = ""
        transcript += "\n$ " + line + "\n"
        Task { @MainActor in
            defer { running = false }
            do {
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
