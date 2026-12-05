import SwiftUI

struct LiveIntelligenceView: View {
    let source: String
    let cursor: Int
    let path: String
    let language: CodeIntelligence.Language
    let onInsert: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var endpoint = ""
    @State private var token = ""
    @State private var method = LSPBridgeRequest.Method.completion
    @State private var consent = false
    @State private var busy = false
    @State private var output = ""
    @State private var suggestions: [String] = []
    @State private var task: Task<Void,Never>?
    private var prefix: String { CompletionPrefix.extract(source,cursor:cursor) ?? "" }
    var body: some View {
        NavigationStack {
            Form {
                Section("Optional user-hosted language server") {
                    TextField("https://host:8765/lsp",text:$endpoint)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of:endpoint) { _,_ in consent = false }
                    SecureField("Bridge token (session only)",text:$token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of:token) { _,_ in consent = false }
                    Picker("Operation",selection:$method) {
                        ForEach(LSPBridgeRequest.Method.allCases,id:\.self) { value in Text(value.title).tag(value) }
                    }
                    Toggle("Send this file snapshot to this server",isOn:$consent)
                    Text("Sends the entire selected file (including unsaved edits), relative path and cursor only after you press Request. Use a trusted server with a valid TLS certificate. No automatic uploads, saved token, or workspace edits. Offline suggestions remain available.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Request " + method.title) { run() }
                        .disabled(!consent || busy || language == .plain)
                    if busy { Button("Cancel",role:.cancel) { task?.cancel() }; ProgressView() }
                }
                if !suggestions.isEmpty {
                    Section("Insert plain identifier") {
                        ForEach(suggestions,id:\.self) { value in
                            Button(value) { onInsert(value); dismiss() }
                        }
                    }
                }
                if !output.isEmpty {
                    Section("Server result (read-only)") {
                        Text(output).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Live language intelligence")
            .toolbar { Button("Done") { task?.cancel(); dismiss() } }
            .onDisappear { task?.cancel(); token = "" }
            .interactiveDismissDisabled(busy)
        }
    }
    private func run() {
        let destination = endpoint, credential = token, operation = method
        consent = false; busy = true; output = ""; suggestions = []
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let body = try LSPBridgeRequest.body(path:path,source:source,cursor:cursor,language:language,method:operation)
                let data = try await LSPBridgeClient().request(endpoint:destination,token:credential,body:body)
                try Task.checkCancellation()
                let result = try LSPBridgeRequest.result(data)
                output = LSPBridgeRequest.preview(result)
                if operation == .completion { suggestions = LSPBridgeRequest.insertionCandidates(result,prefix:prefix) }
            } catch is CancellationError { output = "Cancelled." }
            catch { output = "Request failed. Check the bridge URL, token, TLS trust and server support. " + (error is LSPBridgeRequest.Failure ? error.localizedDescription : "") }
        }
    }
}
