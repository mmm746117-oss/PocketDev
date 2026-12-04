import Foundation

protocol CommandBackend: Sendable {
    func execute(_ line: String) async throws -> String
}

actor CommandSession: CommandBackend {
    private var engine: LocalCommands
    init(root: URL) { engine = LocalCommands(root: root) }
    func execute(_ line: String) async throws -> String {
        try Task.checkCancellation()
        return try engine.run(line)
    }
}
