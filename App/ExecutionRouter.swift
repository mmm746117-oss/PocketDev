import Foundation

enum ExecutionRouter {
    enum Backend: String, Identifiable {
        case local = "Local runtime"
        case remoteWorker = "Trusted remote worker"
        case githubActions = "GitHub Actions"
        case codespaces = "GitHub Codespaces"
        var id: Self { self }
    }

    enum Intent: String, CaseIterable, Identifiable {
        case script = "Run a file"
        case workflow = "Build or test on GitHub"
        case environment = "Open a remote workspace"
        var id: Self { self }
    }

    static func recommendation(for intent: Intent, choices: [Choice]) -> Backend? {
        let preferences: [Backend]
        switch intent {
        case .script: preferences = [.local, .remoteWorker]
        case .workflow: preferences = [.githubActions]
        case .environment: preferences = [.codespaces]
        }
        return preferences.first { backend in choices.contains { $0.backend == backend && $0.available } }
    }

    struct Choice: Identifiable {
        let backend: Backend
        let available: Bool
        let reason: String
        var id: Backend { backend }
    }

    static func choices(file: URL?, pythonAvailable: Bool) -> [Choice] {
        let local = file.flatMap { LocalFileRun.Runtime.resolve($0, pythonAvailable: pythonAvailable) }
        let remote = file.flatMap { RemoteRunProtocol.Language.detect($0.lastPathComponent) }
        return [
            .init(backend: .local, available: local != nil, reason: local == nil
                  ? "Select a JavaScript file or a Python file with a bundled runtime."
                  : "Runs the saved file on this device and opens Terminal."),
            .init(backend: .remoteWorker, available: remote != nil, reason: remote == nil
                  ? "Select a file supported by the remote worker."
                  : "Review the source bundle and authorize sending it to your trusted server."),
            .init(backend: .githubActions, available: true, reason: "Inspect or dispatch a workflow from a GitHub repository. Uses the repository's remote files and Actions allowance."),
            .init(backend: .codespaces, available: true, reason: "List existing sessions for a repository and open one in your browser.")
        ]
    }
}
