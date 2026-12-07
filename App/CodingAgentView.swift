import SwiftUI

struct CodingAgentView: View {
    let path: String
    let source: String
    let root: URL
    let availablePaths: [String]
    let apply: (String) async throws -> Void
    let applyBatch: (AgentEditBatch.Plan,[AgentContext.Snapshot]) async throws -> Void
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
    @State private var streaming = false
    @State private var partial = ""
    @State private var usage: AgentProtocol.Usage?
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
    @State private var batchPlan: AgentEditBatch.Plan?
    @State private var batchAllowed: [AgentContext.Snapshot] = []
    @State private var reviewed: Set<String> = []
    @State private var batchApproved = false
    @State private var diagnosticSummary = ""
    @State private var includeDiagnostics = false
    @State private var runningDiagnostics = false
    @State private var confirmDiagnostics = false
    private var eligiblePaths: [String] { Array(availablePaths.lazy.filter { $0 != path && AgentContext.validPath($0) }.prefix(512)) }
    private var contextBytes: Int { referenceFiles.reduce(includeFile ? source.utf8.count : 0) { $0 + $1.text.utf8.count } }
    @State private var validatingEdit = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Bring your own API key") {
                    Picker("Provider",selection:$provider) {
                        ForEach(AgentProtocol.Provider.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.onChange(of:provider) { _,value in endpoint = value.defaultEndpoint; key = ""; model = ""; invalidateProposal(); history = []; includeHistory = false; keyStatus = "" }
                    TextField("HTTPS endpoint",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(provider != .compatible)
                        .onChange(of:endpoint) { _,_ in invalidateProposal(); key = ""; history = []; includeHistory = false; keyStatus = "" }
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
                        AgentModelPicker(provider: $provider, endpoint: $endpoint, key: $key, model: $model)
                    Stepper("Maximum output tokens: \(maxTokens)",value:$maxTokens,in:256...32768,step:1024)
                        .onChange(of:maxTokens) { _,_ in consent = false }
                    Text("API requests may incur charges or consume provider quota. Keys are session-only unless you explicitly save them in the device Keychain for this endpoint. ChatGPT subscriptions do not supply API credits.").font(.caption).foregroundStyle(.secondary)
                }.disabled(busy)
                Section(mode == .batch ? "Authorized edit context" : "Read-only reference files") {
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
                Section("Approved local operation") {
                    Button("Run PocketDev offline diagnostics") { confirmDiagnostics = true }.disabled(busy || runningDiagnostics)
                    if runningDiagnostics { ProgressView("Running disposable fixture tests…") }
                    if !diagnosticSummary.isEmpty {
                        Text(diagnosticSummary).font(.caption.monospaced()).textSelection(.enabled)
                        Toggle("Attach this summary to next request",isOn:$includeDiagnostics)
                            .onChange(of:includeDiagnostics) { _,_ in consent = false }
                        Button("Clear diagnostic summary") { diagnosticSummary = ""; includeDiagnostics = false; consent = false }
                    }
                    Text("Runs built-in tests in temporary storage, not your project or model-generated commands. No network or credentials. Sharing is separate and optional.").font(.caption).foregroundStyle(.secondary)
                }.disabled(busy || runningDiagnostics)
                Section("Task") {
                    Picker("Mode",selection:$mode) {
                        ForEach(AgentProtocol.Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.onChange(of:mode) { _,value in if value != .explain { includeFile = true }; consent = false; proposed = nil; approve = false; batchPlan = nil; reviewed = []; batchApproved = false }
                    TextEditor(text:$prompt).frame(minHeight:100)
                        .onChange(of:prompt) { _,_ in consent = false }
                    Toggle("Include selected file (\(source.utf8.count) bytes)",isOn:$includeFile).disabled(mode != .explain)
                        .onChange(of:includeFile) { _,_ in consent = false }
                    if includeFile { Text(path).font(.caption.monospaced()) }
                    Toggle("Authorize sending this request to provider",isOn:$consent)
                    Text("Sends your task, selected file if enabled, listed reference snapshots, and previous conversation or diagnostic summary only if enabled. Review the exact context and remove secrets. No shell execution or background requests.").font(.caption).foregroundStyle(.secondary)
                    Button("Send request") { run() }.disabled(!consent || loadingContext || runningDiagnostics || prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }.disabled(busy)
                if busy {
                    Section {
                        ProgressView("Requesting model…")
                        if !partial.isEmpty {
                            if mode == .explain {
                                Text(partial).textSelection(.enabled)
                            } else {
                                Text("Receiving proposal (\(partial.utf8.count) bytes)")
                            }
                        }
                        Button("Cancel",role:.cancel) { task?.cancel() }
                    }
                }
                if !response.isEmpty {
                    Section("Response") { Text(response).textSelection(.enabled) }
                }
                if let usage {
                    Text(usage.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let plan = batchPlan {
                    Section("Review multi-file proposal") {
                        Text(plan.explanation).textSelection(.enabled)
                        ForEach((try? AgentEditBatch.entries(plan,allowed:batchAllowed)) ?? []) { entry in
                            VStack(alignment:.leading,spacing:8) {
                                Text(entry.id).font(.headline)
                                Text(AgentDiff.preview(before:entry.before.text,after:entry.after.replacement)).font(.caption.monospaced()).textSelection(.enabled)
                                DisclosureGroup("Original snapshot (recovery)") {
                                    Text(entry.before.text).font(.caption.monospaced()).textSelection(.enabled)
                                }
                                DisclosureGroup("Complete replacement") {
                                    Text(entry.after.replacement.isEmpty ? "(empty file)" : entry.after.replacement).font(.caption.monospaced()).textSelection(.enabled)
                                    Button(reviewed.contains(entry.id) ? "Mark unreviewed" : "Mark this file reviewed") {
                                        if reviewed.contains(entry.id) { reviewed.remove(entry.id) } else { reviewed.insert(entry.id) }
                                        batchApproved = false
                                    }
                                }
                            }
                        }
                        Toggle("Approve writing all reviewed changes to disk",isOn:$batchApproved)
                        Button("Apply reviewed batch",role:.destructive) {
                            validateAndApply { try await applyBatch(plan, batchAllowed) }
                        }.disabled(!batchApproved || !allReviewed(plan) || busy || runningDiagnostics)
                        Text("Active editor must already be saved. All supplied snapshots are rechecked, each file is written atomically, and ordinary failures trigger best-effort rollback. Not crash-atomic; commit or back up important work first.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let proposed {
                    Section("Review proposed file") {
                        Text(proposed.explanation).textSelection(.enabled)
                        Text(AgentDiff.preview(before:source,after:proposed.replacement)).font(.caption.monospaced()).textSelection(.enabled)
                        Toggle("Show complete proposed file",isOn:$showFull)
                            .onChange(of:showFull) { _,_ in approve = false }
                        if showFull { Text(proposed.replacement.isEmpty ? "(empty file)" : proposed.replacement).font(.caption.monospaced()).textSelection(.enabled) }
                        Toggle("I reviewed the complete replacement",isOn:$approve)
                        Button("Apply to editor (not saved yet)") {
                            validateAndApply { try await apply(proposed.replacement) }
                        }.disabled(!approve || !showFull || busy || Data(source.utf8) == Data(proposed.replacement.utf8))
                    }
                }
            }
            .disabled(validatingEdit)
            .overlay { if validatingEdit { ProgressView("Validating edit…").padding().background(.regularMaterial) } }
            .navigationTitle("Coding Agent")
            .toolbar { Button("Done") { task?.cancel(); dismiss() }.disabled(runningDiagnostics || validatingEdit) }
            .confirmationDialog("Run disposable offline runtime tests?",isPresented:$confirmDiagnostics,titleVisibility:.visible) {
                Button("Run offline tests") { runDiagnostics() }
                Button("Cancel",role:.cancel) {}
            }
            .onDisappear { task?.cancel(); key = ""; history = []; referenceFiles = [] }
            .interactiveDismissDisabled(busy || runningDiagnostics || validatingEdit)
        }
    }
    private func validateAndApply(_ action: @escaping @MainActor () async throws -> Void) {
        guard !validatingEdit else { return }
        validatingEdit = true
        Task { @MainActor in
            defer { validatingEdit = false }
            do {
                try await action()
                dismiss()
            } catch {
                response = error.localizedDescription
                approve = false
                batchApproved = false
            }
        }
    }

    private func allReviewed(_ plan:AgentEditBatch.Plan) -> Bool {
        guard let entries = try? AgentEditBatch.entries(plan,allowed:batchAllowed), !entries.isEmpty else { return false }
        return entries.allSatisfy { reviewed.contains($0.id) }
    }
    private func runDiagnostics() {
        runningDiagnostics = true; includeDiagnostics = false; consent = false; diagnosticSummary = ""
        Task { @MainActor in
            let results = await DiagnosticSuite.run()
            // Only test names/status, never raw output or private filesystem paths.
            let lines = results.map { "\($0.outcome): \($0.name)" }
            diagnosticSummary = String(lines.joined(separator:"\n").prefix(2048))
            runningDiagnostics = false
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
    private func invalidateProposal() {
        consent = false
        proposed = nil
        approve = false
        batchPlan = nil
        batchAllowed = []
        reviewed = []
        batchApproved = false
    }

    private func run() {
        guard consent, !busy else { return }
        let p = provider, operation = mode, useStream = streaming
        let url = endpoint, modelID = model, credential = key, budget = maxTokens
        let question = prompt, references = referenceFiles, previous = includeHistory ? history : []
        let diagnostic = includeDiagnostics ? diagnosticSummary : nil
        let active = includeFile ? source : nil
        batchPlan = nil; batchAllowed = []; reviewed = []; batchApproved = false
        consent = false; busy = true; response = ""; proposed = nil; approve = false; showFull = false
        partial = ""; usage = nil
        task = Task { @MainActor in
            defer { busy = false; partial = "" }
            do {
                let payload = try AgentProtocol.payload(provider:p,endpoint:url,key:credential,model:modelID,mode:operation,
                    prompt:question,path:path,source:active,maxTokens:budget,contextFiles:references,history:previous,diagnosticSummary:diagnostic,stream:useStream)
                let completion = try await AgentHTTPClient().complete(payload) { partial = $0 }
                try Task.checkCancellation()
                let text = completion.text
                usage = completion.usage
                if operation == .edit { proposed = try AgentProtocol.proposal(text,path:path) }
                else if operation == .batch {
                    guard let active else { throw AgentProtocol.Failure.proposal }
                    let snapshots = [AgentContext.Snapshot(path:path,text:active)] + references
                    batchPlan = try AgentEditBatch.parse(text,allowed:snapshots)
                    batchAllowed = snapshots
                } else { response = text; history = AgentContext.boundedHistory(history + [.init(question:question,answer:text)]) }
            } catch is CancellationError { response = "Cancelled." }
            catch let error as AgentProtocol.Failure { response = error.localizedDescription }
            catch let error as AgentHTTPClient.HTTPFailure { response = error.localizedDescription }
            catch let error as AgentStream.Failure { response = error.localizedDescription }
            catch { response = "Request failed or cancelled. Check connection and TLS trust. No file was changed." }
        }
    }
}
