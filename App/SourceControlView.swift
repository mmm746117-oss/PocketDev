#if NATIVE_GIT
import SwiftUI

struct SourceControlView: View {
    let root: URL
    let selectedPath: String?
    let beforeRun: () -> Bool
    @Environment(\.dismiss) private var dismiss
    @AppStorage("git.author.name") private var author = ""
    @AppStorage("git.author.email") private var email = ""
    @State private var message = ""
    @State private var remoteURL = ""
    @State private var remoteUsername = ""
    @State private var remoteToken = ""
    @State private var cloneFolder = ""
    @State private var repositoryFolder = ""
    @State private var repositories: [String] = []
    private var activeRoot: URL {
        repositoryFolder.isEmpty ? root : root.appendingPathComponent(repositoryFolder, isDirectory: true)
    }
    private var activeSelectedPath: String? {
        guard let selectedPath else { return nil }
        if repositoryFolder.isEmpty { return selectedPath }
        let prefix = repositoryFolder + "/"
        return selectedPath.hasPrefix(prefix) ? String(selectedPath.dropFirst(prefix.count)) : nil
    }
    private func refreshRepositories() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? []
        repositories = urls.filter { url in
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true else { return false }
            let metadata = url.appendingPathComponent(".git", isDirectory: true)
            let attrs = try? FileManager.default.attributesOfItem(atPath: metadata.path)
            return attrs?[.type] as? FileAttributeType == .typeDirectory
        }.map(\.lastPathComponent).sorted()
        if !repositoryFolder.isEmpty && !repositories.contains(repositoryFolder) { repositoryFolder = "" }
    }
    @State private var branchName = ""
    @State private var output = "Initialize a repository or refresh status."
    @State private var busy = false
    @State private var showRemote = false
    @State private var confirmStageAll = false
    @State private var confirmSwitch = false
    @State private var confirmPush = false
    var afterSwitch: () -> Void = {}
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Repository") {
                    Picker("Active repository", selection: $repositoryFolder) {
                        Text("Workspace root").tag("")
                        ForEach(repositories, id: \.self) { folder in Text(folder).tag(folder) }
                    }.disabled(busy)
                    Button("Refresh repository list") { refreshRepositories() }.disabled(busy)
                    Button("Initialize repository") { run(.initialize) }.disabled(busy)
                    Button("Unstage all changes") { run(.unstageAll) }.disabled(busy)
                    Button("Stage all changes") { confirmStageAll = true }.disabled(busy)
                    Button("Refresh status") { run(.status) }.disabled(busy)
                    if let path = activeSelectedPath {
                        Button("Stage " + path) { run(.stage(path)) }.disabled(busy)
                    } else {
                        Text("Open a file in the active repository to stage it.").foregroundStyle(.secondary)
                    }
                }
                Section("Changes") {
                    Button("Unstaged diff") { run(.diff(false)) }.disabled(busy)
                    Button("Staged diff") { run(.diff(true)) }.disabled(busy)
                }
                Section("Branches") {
                    Button("List branches") { run(.branches) }.disabled(busy)
                    TextField("New branch name", text: $branchName).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Create branch") { run(.createBranch(branchName)) }.disabled(busy || branchName.isEmpty)
                    Button("Switch to named branch") { confirmSwitch = true }.disabled(busy || branchName.isEmpty)
                }
                Section("Commit staged changes") {
                    TextField("Author name", text: $author)
                    TextField("Author email", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Commit message", text: $message, axis: .vertical)
                    Button("Commit") { run(.commit(name: author, email: email, message: message)) }
                        .disabled(busy || [author, email, message].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                }
                Section {
                    DisclosureGroup("Remote Git · network", isExpanded: $showRemote) { remoteControls }
                }
                Section("Result") {
                    if busy { ProgressView("Working…") }
                    Text(output).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                        .foregroundStyle(failed ? Color.red : Color.primary)
                }
            }
            .navigationTitle("Source Control")
            .onAppear { refreshRepositories() }
            .toolbar { Button("Done") { dismiss() }.disabled(busy) }
            .interactiveDismissDisabled(busy)
            .confirmationDialog("Push committed changes to the entered HTTPS URL?", isPresented: $confirmPush) {
                Button("Push") { run(.push(remoteUsername, remoteToken, remoteURL)) }
            }
            .confirmationDialog("Stage all non-ignored workspace changes, including deletions?", isPresented: $confirmStageAll) {
                Button("Stage all") { run(.stageAll) }
            }
            .confirmationDialog("Switch branch? A clean working tree is required.", isPresented: $confirmSwitch) {
                Button("Switch") { run(.switchBranch(branchName)) }
            }
        }
    }

    private var remoteControls: some View {
        Group {
            TextField("HTTPS repository URL", text: $remoteURL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("Git username (optional for public repositories)", text: $remoteUsername).textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("Access token (session only)", text: $remoteToken).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Clear credentials") { remoteToken = ""; remoteUsername = "" }.disabled(busy)
            Button("Show origin") { run(.origin) }.disabled(busy)
            Button("Add origin (new only)") { run(.addOrigin(remoteURL)) }.disabled(busy || remoteURL.isEmpty)
            Button("Check connection") { run(.remoteProbe(remoteURL)) }.disabled(busy || remoteURL.isEmpty)
            TextField("New clone folder", text: $cloneFolder).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Clone into workspace") { run(.clone(remoteURL, cloneFolder, remoteUsername, remoteToken)) }.disabled(busy || remoteURL.isEmpty || cloneFolder.isEmpty)
            Button("Fetch origin") { run(.fetch(remoteUsername, remoteToken, remoteURL)) }.disabled(busy)
            Button("Pull (fast-forward only)") { run(.pull(remoteUsername, remoteToken, remoteURL)) }.disabled(busy)
            Button("Push current branch") { confirmPush = true }.disabled(busy)
        }
    }

    private func run(_ operation: GitService.Operation) {
        guard !busy, beforeRun() else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            let target: URL
            if case .clone = operation { target = root } else { target = activeRoot }
            let result = await GitService(root: target).run(operation)
            failed = result.status != 0
            output = remoteToken.isEmpty ? result.output : result.output.replacingOccurrences(of: remoteToken, with: "[redacted]")
            if !failed, case .commit = operation { message = "" }
            if !failed, case .switchBranch = operation { afterSwitch() }
            if !failed, case .pull = operation { afterSwitch() }
            if !failed, case .clone(_, let folder, _, _) = operation { refreshRepositories(); repositoryFolder = folder; afterSwitch() }
        }
    }
}
#endif
