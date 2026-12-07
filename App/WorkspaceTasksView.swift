import SwiftUI

struct WorkspaceTasksView: View {
    let root: URL
    let save: () -> Bool
    let refresh: () -> Void
    let openManifest: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var catalog: WorkspaceTaskFile.Catalog?
    @State private var missingManifest = false
    @State private var reviewed: WorkspaceTaskFile.Reviewed?
    @State private var confirmation = false
    @State private var running = false
    @State private var preparing = false
    @State private var pythonActive = false
    @State private var result: AgentTasks.Outcome?
    @State private var status = ""
    @State private var revision = UUID()

    var body: some View {
        NavigationStack {
            taskList
                .navigationTitle("Project Tasks")
                .toolbar {
                    Button("Reload", systemImage: "arrow.clockwise") {
                        if save() { revision = UUID() }
                    }.disabled(running || preparing)
                    Button("Done") { dismiss() }.disabled(running || preparing)
                }
        }
        .interactiveDismissDisabled(running || preparing)
        .task(id: revision) { await loadCatalog() }
        .confirmationDialog("Run reviewed task?", isPresented: $confirmation, titleVisibility: .visible) {
            Button("Run task") { run() }
            Button("Cancel", role: .cancel) { reviewed = nil }
        } message: {
            Text(confirmationMessage)
        }
    }

    private var taskList: some View {
        List {
            if let catalog { taskSection(catalog) }
            if missingManifest { starterSection }
            if running || preparing { ProgressView(running ? "Running task…" : "Reading task files…") }
            #if NATIVE_PYTHON
            if pythonActive { Button("Request Python interrupt", role: .cancel) { PDRequestPythonStop() } }
            #endif
            if let result { resultSection(result) }
            if !status.isEmpty { Text(status).font(.caption).textSelection(.enabled) }
        }
    }

    private var starterSection: some View {
        Section("Get started") {
            Text("Keep repeatable checks and runs in a task file at the project root.")
            Button("Create task file") { createStarter() }
                .accessibilityIdentifier("tasks.create-starter")
        }
    }

    private func createStarter() {
        guard save() else { return }
        do {
            let file = try WorkspaceTaskFile.createStarter(root: root)
            refresh()
            dismiss()
            openManifest(file)
        } catch {
            status = error.localizedDescription
        }
    }

    private func taskSection(_ catalog: WorkspaceTaskFile.Catalog) -> some View {
        Section("Tasks") {
            if catalog.tasks.isEmpty { Text("The task file has no entries.") }
            ForEach(catalog.tasks) { item in taskRow(item, catalog: catalog) }
        }
    }

    private func taskRow(_ item: WorkspaceTaskFile.Definition, catalog: WorkspaceTaskFile.Catalog) -> some View {
        let supported = AgentTasks.supports(item.step.kind, path: item.step.path, pythonAvailable: WorkspaceTaskRunner.pythonAvailable)
        return Button {
            review(item, catalog: catalog)
        } label: {
            VStack(alignment: .leading) {
                Text(item.name)
                Text(item.step.path + " · " + description(item.step.kind))
                    .font(.caption).foregroundStyle(.secondary)
                if !supported { Text("Runtime unavailable in this build").font(.caption) }
            }
        }.disabled(!supported || running || preparing)
    }

    private func resultSection(_ result: AgentTasks.Outcome) -> some View {
        let boundedOutput = String(decoding: result.output.utf8.prefix(16_384), as: UTF8.self)
        return Section(result.passed ? "Passed" : "Failed") {
            Text(result.step.path).font(.headline)
            Text(boundedOutput).font(.caption.monospaced()).textSelection(.enabled)
        }
    }

    private var confirmationMessage: String {
        guard let definition = reviewed?.definition else { return "" }
        let step = definition.step
        var text = [definition.name, step.path, description(step.kind)].joined(separator: "\n")
        if step.kind == .runPython || step.kind == .runJavaScript {
            text += "\nRun trusted code only. The runtime may access other project files and execution may not be immediately interruptible."
        }
        return text
    }

    @MainActor
    private func loadCatalog() async {
        let base = root
        catalog = nil
        missingManifest = false
        status = ""
        do {
            let loaded = try await Task.detached(priority: .utility) { try WorkspaceTaskFile.load(root: base) }.value
            if !Task.isCancelled { catalog = loaded }
        } catch WorkspaceTaskFile.Failure.missing {
            if !Task.isCancelled { missingManifest = true }
        } catch {
            if !Task.isCancelled {
                status = "Could not load " + WorkspaceTaskFile.path + ". " + error.localizedDescription
            }
        }
    }

    private func review(_ task: WorkspaceTaskFile.Definition, catalog: WorkspaceTaskFile.Catalog) {
        guard !running, !preparing, save() else { return }
        let base = root
        preparing = true
        status = ""
        Task { @MainActor in
            defer { preparing = false }
            do {
                reviewed = try await Task.detached(priority: .utility) {
                    try WorkspaceTaskFile.review(task, catalog: catalog, root: base)
                }.value
                confirmation = true
            } catch { status = error.localizedDescription }
        }
    }

    private func run() {
        guard let reviewed, !running, !preparing, save() else { return }
        self.reviewed = nil
        let base = root
        running = true
        status = ""
        result = nil
        Task { @MainActor in
            defer { running = false; refresh() }
            do {
                try await Task.detached(priority: .utility) { try WorkspaceTaskFile.verify(reviewed, root: base) }.value
                result = try await WorkspaceTaskRunner.run(reviewed.definition.step, source: reviewed.source, root: base) {
                    pythonActive = $0
                }
            } catch { status = error.localizedDescription }
        }
    }

    private func description(_ kind: AgentTasks.Kind) -> String {
        switch kind {
        case .validateJSON: return "Validate JSON syntax"
        case .runJavaScript: return "Run with JavaScriptCore"
        case .checkPython: return "Check Python syntax"
        case .runPython: return "Run with CPython"
        }
    }
}
