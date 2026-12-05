import Foundation

enum AgentContext {
    struct Snapshot: Codable, Equatable, Sendable, Identifiable {
        let path: String
        let text: String
        var id: String { path }
    }
    struct Turn: Codable, Equatable, Sendable {
        let question: String
        let answer: String
    }
    static let maxFiles = 6
    static let maxBytes = 131072
    static let maxHistoryBytes = 32768
    static let maxTurns = 6
    static func validPath(_ path:String) -> Bool {
        guard !path.isEmpty, path.utf8.count <= 1024 else { return false }
        let components = path.split(separator:"/",omittingEmptySubsequences:false)
        guard !components.isEmpty, components.allSatisfy({ part in
            !part.isEmpty && !part.hasPrefix(".") && !part.contains("\\") && !part.contains(":") &&
                !part.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        }) else { return false }
        let denied = Set(["node_modules","vendor","build","dist","target","__pycache__","credentials","secrets"])
        guard !components.contains(where:{denied.contains($0.lowercased())}) else { return false }
        let leaf = components.last!.lowercased()
        guard !leaf.contains("secret"), !leaf.contains("credential"), !leaf.contains("password"),
              !leaf.contains("token"), !leaf.hasSuffix(".pem"), !leaf.hasSuffix(".key"), !leaf.hasSuffix(".p12"),
              !leaf.hasSuffix(".pfx"), !leaf.hasSuffix(".env") else { return false }
        return true
    }
    static func read(root:URL,path:String) throws -> Snapshot {
        guard validPath(path) else { throw AgentProtocol.Failure.limit }
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        var file = base
        for component in path.split(separator:"/") {
            file.appendPathComponent(String(component))
            guard try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else {
                throw AgentProtocol.Failure.limit
            }
        }
        guard try WorkspaceFiles.safeFile(root:base,file:file) else { throw AgentProtocol.Failure.limit }
        let handle = try FileHandle(forReadingFrom:file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount:65537) ?? Data()
        guard data.count <= 65536, let text = String(data:data,encoding:.utf8), !text.contains("\0") else {
            throw AgentProtocol.Failure.limit
        }
        return Snapshot(path:path,text:text)
    }
    static func validate(_ files:[Snapshot],activePath:String,activeSource:String?) throws {
        guard files.count <= maxFiles else { throw AgentProtocol.Failure.limit }
        var seen = Set<String>(), size = activeSource?.utf8.count ?? 0
        if activeSource != nil {
            guard validPath(activePath), let activeSource, activeSource.utf8.count <= 65536, !activeSource.contains("\0") else { throw AgentProtocol.Failure.limit }
            seen.insert(activePath.lowercased())
        }
        for file in files {
            guard validPath(file.path), seen.insert(file.path.lowercased()).inserted,
                  file.text.utf8.count <= 65536, !file.text.contains("\0") else { throw AgentProtocol.Failure.limit }
            size += file.text.utf8.count
            guard size <= maxBytes else { throw AgentProtocol.Failure.limit }
        }
    }
    static func boundedHistory(_ turns:[Turn]) -> [Turn] {
        var result:[Turn] = [], bytes = 0
        for turn in turns.suffix(maxTurns).reversed() {
            let n = turn.question.utf8.count + turn.answer.utf8.count
            guard n <= maxHistoryBytes-bytes else { break }
            bytes += n; result.append(turn)
        }
        return Array(result.reversed())
    }
}
