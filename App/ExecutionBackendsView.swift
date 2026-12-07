import SwiftUI

struct ExecutionBackendsView: View {
    @Environment(\.dismiss) private var dismiss
    let file: URL?
    let select: (ExecutionRouter.Backend) -> Void

    var body: some View {
        NavigationStack {
            List(ExecutionRouter.choices(file: file, pythonAvailable: WorkspaceTaskRunner.pythonAvailable)) { choice in
                Button {
                    select(choice.backend)
                    dismiss()
                } label: {
                    VStack(alignment: .leading) {
                        Text(choice.backend.rawValue).font(.headline)
                        Text(choice.reason).font(.caption).foregroundStyle(.secondary)
                    }
                }.disabled(!choice.available)
            }
            .navigationTitle("Execution backends")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
