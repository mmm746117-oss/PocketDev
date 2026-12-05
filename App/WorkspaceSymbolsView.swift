import SwiftUI

struct WorkspaceSymbolsView: View {
    let database: URL
    let status: String
    let onJump: (WorkspaceIndex.Declaration) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var declarations: [WorkspaceIndex.Declaration] = []
    @State private var loading = true
    @State private var failure: String?
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("Find a workspace declaration", text: $query)
                    .textFieldStyle(.roundedBorder).padding()
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                Text(status).font(.caption).foregroundStyle(.secondary).padding(.horizontal)
                if loading { ProgressView().padding() }
                if let failure { Text(failure).font(.caption).foregroundStyle(.secondary).padding() }
                List(declarations) { declaration in
                    Button {
                        onJump(declaration)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(declaration.name).font(.body.monospaced())
                            Text(declaration.path + ":" + String(declaration.line)).font(.caption).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                }
                if !loading && declarations.isEmpty && failure == nil { Text("No matching indexed declarations").font(.caption).padding() }
            }
            .navigationTitle("Workspace symbols")
            .toolbar { Button("Done") { dismiss() } }
            .task(id: query) {
                let input = query
                loading = true
                failure = nil
                do {
                    try await Task.sleep(nanoseconds: 150_000_000)
                    let result = try await WorkspaceIndexService.shared.declarations(database: database, query: input)
                    try Task.checkCancellation()
                    declarations = result
                    loading = false
                } catch is CancellationError {} catch {
                    if !Task.isCancelled {
                        declarations = []; failure = "Index unavailable. Refresh the workspace and retry."; loading = false
                    }
                }
            }
        }
    }
}
