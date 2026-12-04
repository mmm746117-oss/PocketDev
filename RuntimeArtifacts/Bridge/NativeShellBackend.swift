import Foundation

// Experimental, not in application target until runtime activation.
final class NativeShellBackend: CommandBackend, @unchecked Sendable {
    private static let queue = DispatchQueue(label: "PocketDev.NativeShell")
    private let root: URL
    init(root: URL) { self.root = root }
    func execute(_ line: String) async throws -> String {
        try Task.checkCancellation()
        return await withCheckedContinuation { continuation in
            Self.queue.async { [root] in
                var status: Int32 = 0
                let output = PDRunNativeCommand(line, root, &status)
                continuation.resume(returning: status == 0 ? output : output + "\n[exit \(status)]")
            }
        }
    }
}
