import SwiftUI

struct WorkspaceTasksView: View {
    let root: URL
    let save: () -> Bool
    let refresh: () -> Void
    let openManifest: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var catalog: WorkspaceTaskFile.Catalog?
    @State private var missingManifest = false
    @State private var reviewed: [WorkspaceTaskFile.Reviewed] = []
    @State private var confirmation = false
    @State private var running = false
    @State private var preparing = false
    @State private var pythonActive = false
    @State private var results: [TaskResult] = []
    @State private var stopAfterTask = false
    @State private var problemsOnly = false

    private struct TaskResult: Identifiable {
        let id: String
        let name: String
        let outcome: AgentTasks.Outcome
    }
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
        .sheet(isPresented: $confirmation) { reviewForm }
    }

    private var reviewForm: some View {
        NavigationStack {
            List {
                Section("Run in this order") {
                    ForEach(reviewed, id: \.definition.id) { item in
                        VStack(alignment: .leading) {
                            Text(item.definition.name)
                            Text(item.definition.step.path + " · " + description(item.definition.step.kind))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if reviewed.contains(where: {
                    $0.definition.step.kind == .runPython || $0.definition.step.kind == .runJavaScript
                }) {
                    Text("Run trusted code only. A script can access other project files.").font(.caption)
                }
                Button(reviewed.count == 1 ? "Run task" : "Run tasks") {
                    confirmation = false
                    run()
                }.disabled(reviewed.isEmpty)
            }
            .navigationTitle("Review project tasks")
            .toolbar {
                Button("Cancel") { reviewed = []; confirmation = false }
            }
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
            if running && !stopAfterTask {
                Button("Stop after current task", role: .cancel) { stopAfterTask = true }
            }
            if !results.isEmpty { resultSection }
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
        let available = catalog.tasks.filter(isAvailable)
        return Section("Tasks") {
            if available.count > 1 {
                Button("Run all available tasks (\(available.count))") { review(available, catalog: catalog) }
                    .disabled(running || preparing)
            }
            if catalog.tasks.isEmpty { Text("The task file has no entries.") }
            ForEach(catalog.tasks) { item in taskRow(item, catalog: catalog) }
        }
    }

    private func taskRow(_ item: WorkspaceTaskFile.Definition, catalog: WorkspaceTaskFile.Catalog) -> some View {
        let supported = isAvailable(item)
        return Button {
            review([item], catalog: catalog)
        } label: {
            VStack(alignment: .leading) {
                Text(item.name)
                Text(item.step.path + " · " + description(item.step.kind))
                    .font(.caption).foregroundStyle(.secondary)
                if !supported { Text("Runtime unavailable in this build").font(.caption) }
            }
        }.disabled(!supported || running || preparing)
    }

    private func isAvailable(_ task: WorkspaceTaskFile.Definition) -> Bool {
        AgentTasks.supports(task.step.kind, path: task.step.path, pythonAvailable: WorkspaceTaskRunner.pythonAvailable)
    }

    private var resultSection: some View {
        let failed = results.filter { !$0.outcome.passed }
        return Section("Task results") {
            Text("\(results.count - failed.count) passed · \(failed.count) failed").font(.headline)
            Toggle("Show failures only", isOn: $problemsOnly)
            ForEach(problemsOnly ? failed : results) { item in
                DisclosureGroup((item.outcome.passed ? "Pass: " : "Fail: ") + item.name) {
                    Text(item.outcome.step.path).font(.caption.monospaced())
                    Text(item.outcome.output).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
        }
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

    private func review(_ tasks: [WorkspaceTaskFile.Definition], catalog: WorkspaceTaskFile.Catalog) {
        guard !running, !preparing, save() else { return }
        let base = root
        preparing = true
        status = ""
        Task { @MainActor in
            defer { preparing = false }
            do {
                reviewed = try await Task.detached(priority: .utility) {
                    try WorkspaceTaskFile.review(tasks, catalog: catalog, root: base)
                }.value
                confirmation = true
            } catch { status = error.localizedDescription }
        }
    }

    private func run() {
        guard !reviewed.isEmpty, !running, !preparing, save() else { return }
        let batch = reviewed
        reviewed = []
        let base = root
        running = true
        stopAfterTask = false
        status = ""
        results = []
        Task { @MainActor in
            defer { running = false; refresh() }
            do {
                try await Task.detached(priority: .utility) {
                    for item in batch { try WorkspaceTaskFile.verify(item, root: base) }
                }.value
                for item in batch {
                    if stopAfterTask { status = "Stopped before " + item.definition.name; break }
                    try await Task.detached(priority: .utility) {
                        try WorkspaceTaskFile.verify(item, root: base)
                    }.value
                    let result = try await WorkspaceTaskRunner.run(item.definition.step, source: item.source, root: base) {
                        pythonActive = $0
                    }
                    let bounded = String(decoding: result.output.utf8.prefix(16_384), as: UTF8.self)
                    results.append(TaskResult(id: item.definition.id, name: item.definition.name,
                                              outcome: .init(step: result.step, passed: result.passed, output: bounded)))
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
