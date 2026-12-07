import Foundation

enum AgentFileOperation {
    enum Action {
        case move(to: String)
        case trash
    }

    /// Operate on a single reviewed snapshot. The workspace view serializes the mutation.
    static func apply(_ action: Action, snapshot: AgentContext.Snapshot, root: URL,
                      trashStorage: () throws -> URL) throws -> URL? {
        switch action {
        case .move(let path):
            try AgentProjectPlan.preflight(root: root, existing: [snapshot], create: [path])
            return try WorkspaceFiles.moveEntry(root: root, path: snapshot.path, destination: path, directory: false)
        case .trash:
            let storage = try trashStorage()
            try AgentProjectPlan.preflight(root: root, existing: [snapshot], create: [])
            try WorkspaceTrash.move(root: root, storage: storage, path: snapshot.path, directory: false)
            return nil
        }
    }
}
