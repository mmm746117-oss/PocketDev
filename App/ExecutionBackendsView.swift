import SwiftUI

struct ExecutionBackendsView: View {
    @Environment(\.dismiss) private var dismiss
    let file: URL?
    let projectTools: [ExecutionCapabilities.ProjectTool]
    let select: (ExecutionRouter.Backend) -> Void
    @State private var intent = ExecutionRouter.Intent.script

    private var choices: [ExecutionRouter.Choice] {
        ExecutionRouter.choices(file: file, pythonAvailable: WorkspaceTaskRunner.pythonAvailable)
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("I want to", selection: $intent) {
                    ForEach(ExecutionRouter.Intent.allCases) { option in Text(option.rawValue).tag(option) }
                }
                if !projectTools.isEmpty {
                    Section("Detected project tools") {
                        Text(projectTools.map(\.rawValue).joined(separator: " · "))
                        Text("Project builds use a configured workflow or remote development environment.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                let recommended = ExecutionRouter.recommendation(for: intent, choices: choices)
                if let choice = choices.first(where: { $0.backend == recommended }) {
                    Section("Recommended") { backendRow(choice) }
                } else {
                    Section {
                        Text("Open a supported file to see a runtime recommendation.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Other backends") {
                    ForEach(choices.filter { $0.backend != recommended }, content: backendRow)
                }
            }
            .navigationTitle("Execution backends")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func backendRow(_ choice: ExecutionRouter.Choice) -> some View {
        Button {
            select(choice.backend)
            dismiss()
        } label: {
            VStack(alignment: .leading) {
                Text(choice.backend.rawValue).font(.headline)
                Text(choice.reason).font(.caption).foregroundStyle(.secondary)
            }
        }
        .disabled(!choice.available)
    }

}
