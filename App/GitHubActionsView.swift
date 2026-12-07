import SwiftUI
import UniformTypeIdentifiers

struct GitHubActionsView: View {
    let allowDispatch: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var repositoryText = ""
    @State private var token = ""
    @State private var loadedRepository: GitHubActionsProtocol.Repository?
    @State private var workflows: [GitHubActionsProtocol.Workflow] = []
    @State private var runs: [GitHubActionsProtocol.Run] = []
    @State private var workflowID: Int?
    @State private var gitRef = ""
    @State private var inputJSON = ""
    @State private var approvedInputs: [String: String] = [:]
    @State private var busy = false
    @State private var requestTask: Task<Void, Never>?
    @State private var confirmDispatch = false
    @State private var status = ""
    @State private var dispatchedRun: Int?

    var body: some View {
        NavigationStack {
            Form {
                if !allowDispatch { Text("Restricted workspace · workflow dispatch disabled").font(.caption).foregroundStyle(.secondary) }
                connectionSection
                if let repository = loadedRepository {
                    dispatchSection(repository)
                    recentRuns(repository)
                }
                if busy {
                    ProgressView("Contacting GitHub…")
                    Button("Stop waiting", role: .cancel) { requestTask?.cancel() }
                }
                if !status.isEmpty { Text(status).font(.caption).textSelection(.enabled) }
            }
            .navigationTitle("GitHub Actions")
            .toolbar { Button("Done") { dismiss() }.disabled(busy) }
        }
        .interactiveDismissDisabled(busy)
        .onDisappear { requestTask?.cancel() }
        .onChange(of: repositoryText) { _, _ in clearResults() }
        .onChange(of: token) { _, _ in clearResults() }
        .confirmationDialog("Dispatch GitHub workflow?", isPresented: $confirmDispatch, titleVisibility: .visible) {
            Button("Dispatch workflow") { dispatch() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(dispatchDescription)
        }
    }

    private var connectionSection: some View {
        Section("Repository") {
            TextField("owner/repository", text: $repositoryText)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("GitHub token (optional for public metadata)", text: $token)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Load workflows and runs") { load() }
            Text("Use a repository-scoped token with Actions read access to browse private runs. Dispatch and cancel require Actions write. The token stays in this session.")
                .font(.caption)
        }.disabled(busy)
    }

    private func dispatchSection(_ repository: GitHubActionsProtocol.Repository) -> some View {
        Section("Dispatch") {
            Picker("Workflow", selection: $workflowID) {
                Text("Choose a workflow").tag(nil as Int?)
                ForEach(workflows.filter { $0.state == "active" }) { workflow in
                    Text(workflow.name).tag(Optional(workflow.id))
                }
            }
            TextField("Branch or tag", text: $gitRef)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            DisclosureGroup("Workflow inputs (optional)") {
                TextEditor(text: $inputJSON).font(.caption.monospaced()).frame(minHeight: 90)
                Text("Enter a JSON object with string values, such as {\"configuration\":\"Release\"}. Configure secrets in GitHub.")
                    .font(.caption)
            }
            Button("Review dispatch") { reviewDispatch() }
                .disabled(!allowDispatch || workflowID == nil || token.isEmpty || !GitHubActionsProtocol.validRef(gitRef))
            Text("Runs a manual workflow from GitHub. Check the workflow's required inputs before dispatch.")
                .font(.caption)
            if let dispatchedRun, let link = repository.webRun(dispatchedRun) {
                Link("Open dispatched run", destination: link)
            }
        }.disabled(busy)
    }

    private func recentRuns(_ repository: GitHubActionsProtocol.Repository) -> some View {
        Section("Recent runs (up to 30)") {
            if runs.isEmpty { Text("No recent runs returned.") }
            ForEach(runs) { run in
                NavigationLink {
                    GitHubRunView(repository: repository, token: token, initial: run)
                } label: {
                    VStack(alignment: .leading) {
                        Text((run.name ?? "Workflow") + " #\(run.runNumber)")
                        Text([run.headBranch ?? "Unknown ref", run.conclusion ?? run.status,
                              String(run.headSha.prefix(12))].joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.disabled(busy)
    }

    private var dispatchDescription: String {
        let name = workflows.first { $0.id == workflowID }?.name ?? "Workflow"
        let keys = approvedInputs.keys.sorted().joined(separator: ", ")
        let inputSummary = keys.isEmpty ? "Workflow defaults" : "Inputs: " + keys
        return [name, loadedRepository?.name ?? "", gitRef, inputSummary,
                "GitHub may use your Actions allowance or bill this workload. Local changes are never uploaded by dispatch."]
            .joined(separator: "\n")
    }

    private func clearResults() {
        loadedRepository = nil
        workflows = []
        runs = []
        workflowID = nil
        inputJSON = ""
        approvedInputs = [:]
        dispatchedRun = nil
        status = ""
    }

    private func load() {
        guard !busy else { return }
        do {
            let repository = try GitHubActionsProtocol.Repository(repositoryText.trimmingCharacters(in: .whitespacesAndNewlines))
            let credential = token
            busy = true
            status = ""
            requestTask = Task { @MainActor in
                defer { busy = false; requestTask = nil }
                do {
                    let api = GitHubActionsClient()
                    let workflows = try await api.metadata(GitHubActionsProtocol.Workflows.self, operation: .workflows,
                                                           repository: repository, token: credential)
                    let runs = try await api.metadata(GitHubActionsProtocol.Runs.self, operation: .recentRuns,
                                                     repository: repository, token: credential)
                    self.workflows = workflows.workflows
                    self.runs = runs.workflowRuns
                    loadedRepository = repository
                } catch {
                    status = GitHubRunView.message(for: error)
                }
            }
        } catch { status = GitHubRunView.message(for: error) }
    }

    private func reviewDispatch() {
        do {
            approvedInputs = try GitHubActionsProtocol.parseInputs(inputJSON)
            confirmDispatch = true
        } catch { status = GitHubRunView.message(for: error) }
    }

    private func dispatch() {
        guard allowDispatch, !busy, let repository = loadedRepository, let workflowID else { return }
        let ref = gitRef, credential = token, inputs = approvedInputs
        busy = true
        status = ""
        dispatchedRun = nil
        requestTask = Task { @MainActor in
            defer { busy = false; requestTask = nil }
            do {
                dispatchedRun = try await GitHubActionsClient().dispatch(workflow: workflowID, ref: ref, inputs: inputs,
                                                                         repository: repository, token: credential)
                status = "GitHub accepted dispatch. Reload to see the latest run status."
            } catch {
                status = GitHubRunView.message(for: error) + " Check recent runs before retrying."
            }
        }
    }
}

struct GitHubRunView: View {
    let repository: GitHubActionsProtocol.Repository
    let token: String
    let initial: GitHubActionsProtocol.Run
    @State private var current: GitHubActionsProtocol.Run?
    @State private var jobs: [GitHubActionsProtocol.Job] = []
    @State private var artifacts: [GitHubActionsProtocol.Artifact] = []
    @State private var status = ""
    @State private var busy = false
    @State private var requestTask: Task<Void, Never>?
    @State private var confirmCancel = false
    @State private var exporting = false
    @State private var archive = GitHubArchiveDocument(data: Data())
    @State private var log: JobLog?

    private struct JobLog: Identifiable {
        let id: Int
        let title: String
        let text: String
        let truncated: Bool
    }

    private var run: GitHubActionsProtocol.Run { current ?? initial }

    var body: some View {
        List {
            identity
            jobSection
            artifactSection
            if busy {
                ProgressView("Contacting GitHub…")
                Button("Stop waiting", role: .cancel) { requestTask?.cancel() }
            }
            if !status.isEmpty { Text(status).font(.caption).textSelection(.enabled) }
        }
        .navigationTitle("Run #\(run.runNumber)")
        .toolbar { Button("Refresh") { refresh() }.disabled(busy) }
        .task { refresh() }
        .onDisappear { requestTask?.cancel() }
        .confirmationDialog("Cancel this run on GitHub?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Cancel GitHub run", role: .destructive) { cancel() }
            Button("Keep running", role: .cancel) {}
        } message: { Text(repository.name + " · #\(run.runNumber)") }
        .sheet(item: $log) { log in jobLogSheet(log) }
        .fileExporter(isPresented: $exporting, document: archive, contentType: .zip,
                      defaultFilename: "GitHub-run-\(run.runNumber)-artifact") { result in
            archive = GitHubArchiveDocument(data: Data())
            if case .failure = result { status = "The verified archive could not be saved." }
        }
    }

    private var identity: some View {
        Section("Run") {
            LabeledContent("Repository", value: repository.name)
            LabeledContent("Commit", value: run.headSha).textSelection(.enabled)
            LabeledContent("Status", value: run.conclusion ?? run.status)
            if let link = repository.webRun(run.id) { Link("Open full logs on GitHub", destination: link) }
            if run.mayCancel && !token.isEmpty {
                Button("Review cancellation", role: .destructive) { confirmCancel = true }.disabled(busy)
            }
        }
    }

    private var jobSection: some View {
        Section("Jobs (up to 50)") {
            ForEach(jobs) { job in
                VStack(alignment: .leading) {
                    LabeledContent(job.name, value: job.conclusion ?? job.status)
                    if job.status == "completed" {
                        Button("Load job log") { loadLog(job) }.disabled(busy)
                    }
                }
            }
        }
    }

    private var artifactSection: some View {
        Section("Artifacts (up to 50)") {
            ForEach(artifacts) { artifact in
                VStack(alignment: .leading) {
                    Text(artifact.name)
                    Text(artifact.expired ? "Expired" : ByteCountFormatter.string(fromByteCount: Int64(artifact.sizeInBytes), countStyle: .file))
                        .font(.caption).foregroundStyle(.secondary)
                    if artifact.mayExport {
                        Button("Verify and export ZIP") { download(artifact) }.disabled(busy || exporting)
                    } else if !artifact.expired {
                        Text("Requires a GitHub digest and an archive of at most 64 MiB.").font(.caption)
                    }
                }
            }
        }
    }

    private func refresh() {
        let id = run.id
        perform {
            let api = GitHubActionsClient()
            current = try await api.metadata(GitHubActionsProtocol.Run.self, operation: .run(id), repository: repository, token: token)
            let jobs = try await api.metadata(GitHubActionsProtocol.Jobs.self, operation: .jobs(id), repository: repository, token: token)
            self.jobs = jobs.jobs
            let artifacts = try await api.metadata(GitHubActionsProtocol.Artifacts.self, operation: .artifacts(id), repository: repository, token: token)
            self.artifacts = artifacts.artifacts
        }
    }

    private func cancel() {
        let id = run.id
        guard run.mayCancel else { return }
        perform {
            try await GitHubActionsClient().cancel(run: id, repository: repository, token: token)
            status = "GitHub accepted cancellation. Refresh to check the final status."
        }
    }

    private func loadLog(_ job: GitHubActionsProtocol.Job) {
        perform {
            let result = try await GitHubActionsClient().jobLog(job.id, repository: repository, token: token)
            log = JobLog(id: job.id, title: job.name, text: result.text, truncated: result.truncated)
        }
    }

    private func jobLogSheet(_ log: JobLog) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if log.truncated {
                        Text("Showing the first 128 KiB. Open full logs on GitHub to see the rest.")
                            .font(.caption)
                    }
                    Text(verbatim: log.text).font(.caption.monospaced()).textSelection(.enabled)
                }.frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle(log.title)
            .toolbar { Button("Done") { self.log = nil } }
        }
    }

    private func download(_ artifact: GitHubActionsProtocol.Artifact) {
        perform {
            let data = try await GitHubActionsClient().export(artifact, repository: repository, token: token)
            archive = GitHubArchiveDocument(data: data)
            exporting = true
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        status = ""
        requestTask = Task { @MainActor in
            defer { busy = false; requestTask = nil }
            do { try await action() } catch { status = Self.message(for: error) }
        }
    }

    static func message(for error: Error) -> String {
        // Never surface a signed redirect URL, server body or credential in the UI.
        if Task.isCancelled || error is CancellationError { return "Stopped waiting for GitHub." }
        return (error as? GitHubActionsProtocol.Failure)?.errorDescription ?? "The GitHub request did not complete. Check connectivity and try again."
    }
}

private struct GitHubArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
