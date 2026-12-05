import SwiftUI

struct CodingAgentView: View {
    let path: String
    let source: String
    let apply: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var provider = AgentProtocol.Provider.compatible
    @State private var endpoint = AgentProtocol.Provider.compatible.defaultEndpoint
    @State private var key = ""
    @State private var model = ""
    @State private var mode = AgentProtocol.Mode.explain
    @State private var prompt = ""
    @State private var includeFile = false
    @State private var consent = false
    @State private var maxTokens = 2048
    @State private var busy = false
    @State private var response = ""
    @State private var proposed: AgentProtocol.Proposal?
    @State private var showFull = false
    @State private var approve = false
    @State private var task: Task<Void,Never>?
    var body: some View {
        NavigationStack {
            Form {
                Section("Bring your own API key") {
                    Picker("Provider",selection:$provider) {
                        ForEach(AgentProtocol.Provider.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.onChange(of:provider) { _,value in endpoint = value.defaultEndpoint; key = ""; model = ""; consent = false }
                    TextField("HTTPS endpoint",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(provider != .compatible)
                        .onChange(of:endpoint) { _,_ in consent = false; key = "" }
                    SecureField("API key (session only)",text:$key).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of:key) { _,_ in consent = false }
                    TextField("Model identifier",text:$model).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of:model) { _,_ in consent = false }
                    Stepper("Maximum output tokens: \(maxTokens)",value:$maxTokens,in:256...8192,step:256)
                        .onChange(of:maxTokens) { _,_ in consent = false }
                    Text("API requests may incur charges or consume provider quota. No key is stored. ChatGPT subscriptions do not supply API credits.").font(.caption).foregroundStyle(.secondary)
                }.disabled(busy)
                Section("Task") {
                    Picker("Mode",selection:$mode) {
                        ForEach(AgentProtocol.Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.onChange(of:mode) { _,value in if value == .edit { includeFile = true }; consent = false; proposed = nil; approve = false }
                    TextEditor(text:$prompt).frame(minHeight:100)
                        .onChange(of:prompt) { _,_ in consent = false }
                    Toggle("Include selected file (\(source.utf8.count) bytes)",isOn:$includeFile).disabled(mode == .edit)
                        .onChange(of:includeFile) { _,_ in consent = false }
                    if includeFile { Text(path).font(.caption.monospaced()) }
                    Toggle("Authorize sending this request to provider",isOn:$consent)
                    Text("Only your task and optionally this entire file snapshot are sent. Remove secrets before sharing. No automatic file reads, shell execution or background requests.").font(.caption).foregroundStyle(.secondary)
                    Button("Send request") { run() }.disabled(!consent || prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }.disabled(busy)
                if busy {
                    Section { ProgressView("Requesting model…"); Button("Cancel",role:.cancel) { task?.cancel() } }
                }
                if !response.isEmpty {
                    Section("Response") { Text(response).textSelection(.enabled) }
                }
                if let proposed {
                    Section("Review proposed file") {
                        Text(proposed.explanation).textSelection(.enabled)
                        Text(AgentProtocol.preview(before:source,after:proposed.replacement)).font(.caption.monospaced()).textSelection(.enabled)
                        Toggle("Show complete proposed file",isOn:$showFull)
                            .onChange(of:showFull) { _,_ in approve = false }
                        if showFull { Text(proposed.replacement.isEmpty ? "(empty file)" : proposed.replacement).font(.caption.monospaced()).textSelection(.enabled) }
                        Toggle("I reviewed the complete replacement",isOn:$approve)
                        Button("Apply to editor (not saved yet)") {
                            if apply(proposed.replacement) { dismiss() }
                            else { response = "Editor changed; reopen agent to retry."; self.proposed = nil; approve = false }
                        }.disabled(!approve || !showFull || busy || Data(source.utf8) == Data(proposed.replacement.utf8))
                    }
                }
            }
            .navigationTitle("Coding Agent")
            .toolbar { Button("Done") { task?.cancel(); dismiss() } }
            .onDisappear { task?.cancel(); key = "" }
            .interactiveDismissDisabled(busy)
        }
    }
    private func run() {
        let p = provider, operation = mode
        consent = false; busy = true; response = ""; proposed = nil; approve = false; showFull = false
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let payload = try AgentProtocol.payload(provider:p,endpoint:endpoint,key:key,model:model,mode:operation,
                    prompt:prompt,path:path,source:includeFile ? source : nil,maxTokens:maxTokens)
                let data = try await AgentHTTPClient().send(payload)
                try Task.checkCancellation()
                let text = try AgentProtocol.text(provider:p,data:data)
                if operation == .edit { proposed = try AgentProtocol.proposal(text) }
                else { response = text }
            } catch is CancellationError { response = "Cancelled." }
            catch let error as AgentProtocol.Failure { response = error.localizedDescription }
            catch let error as AgentHTTPClient.HTTPFailure { response = error.localizedDescription }
            catch { response = "Request failed or cancelled. Check connection and TLS trust. No file was changed." }
        }
    }
}
