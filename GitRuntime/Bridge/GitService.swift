import Foundation

final class GitService: @unchecked Sendable {
    enum Operation: Sendable {
        case origin, addOrigin(String)
        case remoteProbe(String), clone(String, String, String, String), fetch(String, String, String), pull(String, String, String), push(String, String, String)
        case diff(Bool), branches, createBranch(String), switchBranch(String), stageAll, unstageAll
        case initialize, status, stage(String), commit(name: String, email: String, message: String)
    }
    struct Result: Sendable {
        let output: String
        let status: Int32
    }
    private static let queue = DispatchQueue(label: "PocketDev.Git", qos: .userInitiated)
    private let root: URL
    init(root: URL) { self.root = root.resolvingSymlinksInPath().standardizedFileURL }
    func run(_ operation: Operation) async -> Result {
        guard !Task.isCancelled, let lease = RuntimeGate.shared.acquire() else {
            return Result(output: "Another runtime is busy or operation cancelled.", status: -1)
        }
        defer { RuntimeGate.shared.release(lease) }
        return await withCheckedContinuation { continuation in
            Self.queue.async { [root] in
                var status: Int32 = 0
                let output: String
                switch operation {
                case .clone(let url, let folder, let username, let token): output = PDGitClone(root, url, folder, username, token, &status)
                case .pull(let username, let token, let expectedURL): output = PDGitPull(root, username, token, expectedURL, &status)
                case .push(let username, let token, let expectedURL): output = PDGitPush(root, username, token, expectedURL, &status)
                case .fetch(let username, let token, let expectedURL): output = PDGitFetch(root, username, token, expectedURL, &status)
                case .origin: output = PDGitOrigin(root, &status)
                case .addOrigin(let url): output = PDGitAddOrigin(root, url, &status)
                case .remoteProbe(let url): output = PDGitRemoteProbe(url, &status)
                case .diff(let staged): output = PDGitDiff(root, staged, &status)
                case .branches: output = PDGitBranches(root, &status)
                case .createBranch(let name): output = PDGitCreateBranch(root, name, &status)
                case .switchBranch(let name): output = PDGitSwitchBranch(root, name, &status)
                case .unstageAll: output = PDGitUnstageAll(root, &status)
                case .stageAll: output = PDGitStageAll(root, &status)
                case .initialize: output = PDGitInitialize(root, &status)
                case .status: output = PDGitStatus(root, &status)
                case .stage(let path): output = PDGitStage(root, path, &status)
                case .commit(let name, let email, let message):
                    output = PDGitCommit(root, name, email, message, &status)
                }
                continuation.resume(returning: Result(output: output, status: status))
            }
        }
    }
}
