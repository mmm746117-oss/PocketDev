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
    @State private var branchName = ""
    @State private var output = "Initialize a repository or refresh status."
    @State private var busy = false
    @State private var confirmStageAll = false
    @State private var confirmSwitch = false
    var afterSwitch: () -> Void = {}
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Repository") {
                    Button("Initialize repository") { run(.initialize) }.disabled(busy)
                    Button("Unstage all changes") { run(.unstageAll) }.disabled(busy)
                    Button("Stage all changes") { confirmStageAll = true }.disabled(busy)
                    Button("Refresh status") { run(.status) }.disabled(busy)
                    if let selectedPath {
                        Button("Stage " + selectedPath) { run(.stage(selectedPath)) }.disabled(busy)
                    } else {
                        Text("Select a workspace file to stage it.").foregroundStyle(.secondary)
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
                Section("Result") {
                    if busy { ProgressView("Working…") }
                    Text(output).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                        .foregroundStyle(failed ? Color.red : Color.primary)
                }
            }
            .navigationTitle("Source Control")
            .toolbar { Button("Done") { dismiss() }.disabled(busy) }
            .interactiveDismissDisabled(busy)
            .confirmationDialog("Stage all non-ignored workspace changes, including deletions?", isPresented: $confirmStageAll) {
                Button("Stage all") { run(.stageAll) }
            }
            .confirmationDialog("Switch branch? A clean working tree is required.", isPresented: $confirmSwitch) {
                Button("Switch") { run(.switchBranch(branchName)) }
            }
        }
    }

    private func run(_ operation: GitService.Operation) {
        guard !busy, beforeRun() else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            let result = await GitService(root: root).run(operation)
            failed = result.status != 0
            output = result.output
            if !failed, case .commit = operation { message = "" }
            if !failed, case .switchBranch = operation { afterSwitch() }
        }
    }
}
#endif
