import SwiftUI

struct CodingAgentView: View {
    let path: String
    let source: String
    let root: URL
    let availablePaths: [String]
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
    @State private var referenceFiles: [AgentContext.Snapshot] = []
    @State private var chosenPath = ""
    @State private var history: [AgentContext.Turn] = []
    @State private var includeHistory = false
    @State private var keyStatus = ""
    @State private var contextStatus = ""
    @State private var loadingContext = false
    private var eligiblePaths: [String] { Array(availablePaths.lazy.filter { $0 != path && AgentContext.validPath($0) }.prefix(512)) }
    private var contextBytes: Int { referenceFiles.reduce(includeFile ? source.utf8.count : 0) { $0 + $1.text.utf8.count } }
    var body: some View {
        NavigationStack {
            Form {
                Section("Bring your own API key") {
                    Picker("Provider",selection:$provider) {
                        ForEach(AgentProtocol.Provider.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.onChange(of:provider) { _,value in endpoint = value.defaultEndpoint; key = ""; model = ""; consent = false; history = []; includeHistory = false; keyStatus = "" }
                    TextField("HTTPS endpoint",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(provider != .compatible)
                        .onChange(of:endpoint) { _,_ in consent = false; key = ""; history = []; includeHistory = false; keyStatus = "" }
                    SecureField("API key",text:$key).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of:key) { _,_ in consent = false }
                    HStack {
                        Button("Load saved key") { credential(.load) }.buttonStyle(.borderless)
                        Button("Save key") { credential(.save) }.buttonStyle(.borderless).disabled(key.isEmpty)
                        Button("Forget key",role:.destructive) { credential(.remove) }.buttonStyle(.borderless)
                    }
                    if !keyStatus.isEmpty { Text(keyStatus).font(.caption).foregroundStyle(.secondary) }
                    TextField("Model identifier",text:$model).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of:model) { _,_ in consent = false }
                    Stepper("Maximum output tokens: \(maxTokens)",value:$maxTokens,in:256...8192,step:256)
                        .onChange(of:maxTokens) { _,_ in consent = false }
                    Text("API requests may incur charges or consume provider quota. Keys are session-only unless you explicitly save them in the device Keychain for this endpoint. ChatGPT subscriptions do not supply API credits.").font(.caption).foregroundStyle(.secondary)
                }.disabled(busy)
                Section("Read-only reference files") {
                    Picker("Workspace file",selection:$chosenPath) {
                        Text("Choose a file").tag("")
                        ForEach(eligiblePaths,id:\.self) { Text($0).tag($0) }
                    }
                    Button("Add selected snapshot") { addReference() }
                        .disabled(chosenPath.isEmpty || referenceFiles.count >= AgentContext.maxFiles || loadingContext)
                    ForEach(referenceFiles) { file in
                        VStack(alignment:.leading) {
                            HStack {
                                Text(file.path).font(.caption.monospaced())
                                Spacer()
                                Button("Remove",role:.destructive) {
                                    referenceFiles.removeAll { $0.path == file.path }; consent = false
                                }.buttonStyle(.borderless)
                            }
                            DisclosureGroup("Review \(file.text.utf8.count) bytes") {
                                Text(file.text).font(.caption.monospaced()).textSelection(.enabled)
                            }
                        }
                    }
                    Text("\(contextBytes) / \(AgentContext.maxBytes) source bytes · \(referenceFiles.count) / 6 reference files").font(.caption)
                    if !contextStatus.isEmpty { Text(contextStatus).font(.caption).foregroundStyle(.secondary) }
                    Text("References are exact snapshots, not live files. Hidden and common credential paths are rejected, but secrets can exist in ordinary source. Review every file before sharing.").font(.caption).foregroundStyle(.secondary)
                }.disabled(busy || loadingContext)
                Section("Conversation memory") {
                    Toggle("Include previous conversation",isOn:$includeHistory)
                        .onChange(of:includeHistory) { _,_ in consent = false }
                    ForEach(Array(history.enumerated()),id:\.offset) { item in
                        DisclosureGroup(String(item.element.question.prefix(80))) {
                            Text(item.element.answer).textSelection(.enabled)
                        }
                    }
                    Button("Clear conversation",role:.destructive) { history = []; consent = false }.disabled(history.isEmpty)
                    Text("Up to 6 recent explanation turns, 32 KiB total, in memory only. Turn off to omit all previous conversation from the request.").font(.caption).foregroundStyle(.secondary)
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
                    Text("Sends your task, selected file if enabled, listed reference snapshots, and previous conversation only if enabled. Review the exact context and remove secrets. No shell execution or background requests.").font(.caption).foregroundStyle(.secondary)
                    Button("Send request") { run() }.disabled(!consent || loadingContext || prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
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
            .onDisappear { task?.cancel(); key = ""; history = []; referenceFiles = [] }
            .interactiveDismissDisabled(busy)
        }
    }
    private enum CredentialAction { case load, save, remove }
    private func credential(_ action:CredentialAction) {
        do {
            switch action {
            case .load:
                key = try AgentKeychain.load(provider:provider,endpoint:endpoint) ?? ""
                keyStatus = key.isEmpty ? "No saved credential for this endpoint." : "Credential loaded."
            case .save:
                try AgentKeychain.save(key,provider:provider,endpoint:endpoint)
                keyStatus = "Saved on this device for this endpoint."
            case .remove:
                try AgentKeychain.remove(provider:provider,endpoint:endpoint)
                key = ""; keyStatus = "Credential removed."
            }
            consent = false
        } catch { keyStatus = error.localizedDescription }
    }
    private func addReference() {
        let selected = chosenPath, base = root
        guard !selected.isEmpty, !referenceFiles.contains(where:{$0.path == selected}) else { return }
        loadingContext = true; consent = false; contextStatus = ""
        Task { @MainActor in
            defer { loadingContext = false; consent = false }
            do {
                let file = try await Task.detached(priority:.userInitiated) { try AgentContext.read(root:base,path:selected) }.value
                let next = referenceFiles + [file]
                try AgentContext.validate(next,activePath:path,activeSource:includeFile ? source : nil)
                referenceFiles = next; chosenPath = ""
            } catch { contextStatus = "Cannot include file: " + error.localizedDescription }
        }
    }
    private func run() {
        let p = provider, operation = mode
        let question = prompt, references = referenceFiles, previous = includeHistory ? history : []
        consent = false; busy = true; response = ""; proposed = nil; approve = false; showFull = false
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let payload = try AgentProtocol.payload(provider:p,endpoint:endpoint,key:key,model:model,mode:operation,
                    prompt:question,path:path,source:includeFile ? source : nil,maxTokens:maxTokens,contextFiles:references,history:previous)
                let data = try await AgentHTTPClient().send(payload)
                try Task.checkCancellation()
                let text = try AgentProtocol.text(provider:p,data:data)
                if operation == .edit { proposed = try AgentProtocol.proposal(text) }
                else { response = text; history = AgentContext.boundedHistory(history + [.init(question:question,answer:text)]) }
            } catch is CancellationError { response = "Cancelled." }
            catch let error as AgentProtocol.Failure { response = error.localizedDescription }
            catch let error as AgentHTTPClient.HTTPFailure { response = error.localizedDescription }
            catch { response = "Request failed or cancelled. Check connection and TLS trust. No file was changed." }
        }
    }
}
