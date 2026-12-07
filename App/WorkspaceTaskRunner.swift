import Foundation

/// Executes only the fixed operations shared by project tasks and reviewed AI tasks.
enum WorkspaceTaskRunner {
    static let pythonAvailable: Bool = {
        #if NATIVE_PYTHON
        if let library = Bundle.main.resourceURL?.appendingPathComponent("python3.13") {
            return FileManager.default.fileExists(atPath: library.path)
        }
        #endif
        return false
    }()

    @MainActor
    static func run(_ step: AgentTasks.Step, source: String, root: URL,
                    pythonActive: (Bool) -> Void = { _ in }) async throws -> AgentTasks.Outcome {
        try Task.checkCancellation()
        guard AgentContext.validPath(step.path), AgentTasks.supports(step.kind, path: step.path, pythonAvailable: pythonAvailable) else {
            throw WorkspaceTaskFile.Failure.unavailable
        }
        switch step.kind {
        case .validateJSON:
            return await Task.detached(priority: .utility) { AgentTasks.validateJSON(step, source: source) }.value
        case .runJavaScript:
            let result = await JavaScriptRuntime(root: root).execute(source, entryPath: step.path)
            guard result.accepted else { throw WorkspaceTaskFile.Failure.busy }
            return .init(step: step, passed: result.succeeded, output: result.output)
        case .checkPython, .runPython:
            #if NATIVE_PYTHON
            guard let library = Bundle.main.resourceURL?.appendingPathComponent("python3.13") else {
                throw WorkspaceTaskFile.Failure.unavailable
            }
            let wrapped = try AgentPythonTask.wrapper(source: source, file: root.appendingPathComponent(step.path), kind: step.kind)
            guard let lease = RuntimeGate.shared.acquire() else { throw WorkspaceTaskFile.Failure.busy }
            PDResetPythonConsole()
            pythonActive(true)
            defer { pythonActive(false); RuntimeGate.shared.release(lease) }
            let result = await CommandPanel.python.executeResult(source: wrapped, library: library)
            let output = PDDrainPythonOutput() + result.output
            return .init(step: step, passed: result.status == 0, output: output + "\n[exit \(result.status)]")
            #else
            throw WorkspaceTaskFile.Failure.unavailable
            #endif
        }
    }
}
