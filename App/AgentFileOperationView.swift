import SwiftUI

struct AgentFileOperationView: View {
    let snapshot: AgentContext.Snapshot
    let apply: (AgentFileOperation.Action, AgentContext.Snapshot) throws -> Void
    let finished: () -> Void

    @State private var destination = ""
    @State private var confirmTrash = false
    @State private var failure: String?

    var body: some View {
        Form {
            Section("Reviewed file") {
                Text(snapshot.path).font(.callout.monospaced())
                DisclosureGroup("Saved contents") {
                    Text(snapshot.text.isEmpty ? "(Empty file)" : snapshot.text)
                        .font(.caption.monospaced()).textSelection(.enabled)
                }
            }
            Section("Move or rename") {
                TextField("New relative path", text: $destination)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Move to this path") { perform(.move(to: destination)) }
                    .disabled(!AgentContext.validPath(destination) || destination == snapshot.path)
            }
            Section("Recovery") {
                Button("Move to Project Trash", role: .destructive) { confirmTrash = true }
                Text("You can restore this file from Project Trash.").font(.caption)
            }
            if let failure { Text(failure).foregroundStyle(.red).textSelection(.enabled) }
        }
        .navigationTitle("Local file operations")
        .confirmationDialog("Move reviewed file to Trash?", isPresented: $confirmTrash, titleVisibility: .visible) {
            Button("Move to Project Trash", role: .destructive) { perform(.trash) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(snapshot.path)
        }
    }

    private func perform(_ action: AgentFileOperation.Action) {
        do {
            try apply(action, snapshot)
            finished()
        } catch {
            failure = error.localizedDescription
        }
    }
}
