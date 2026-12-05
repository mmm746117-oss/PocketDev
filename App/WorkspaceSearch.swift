import Foundation

enum WorkspaceSearch {
    struct Match: Identifiable, Sendable {
        let file: URL
        let line: Int
        let preview: String
        var id: String { file.path + ":" + String(line) }
    }
    struct Result: Sendable {
        let matches: [Match]
        let limited: Bool
    }
    static func find(root: URL, query: String, caseSensitive: Bool = false) throws -> Result {
        guard !query.isEmpty, query.utf8.count <= 512 else { return Result(matches: [], limited: false) }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .fileSizeKey]
        guard let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            throw CocoaError(.fileReadUnknown)
        }
        var matches: [Match] = []
        var visited = 0
        var bytes = 0
        var limited = false
        for case let file as URL in entries {
            try Task.checkCancellation()
            visited += 1
            if visited > 10000 { limited = true; break }
            guard let values = try? file.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true || (values.isDirectory == true && ["node_modules", "build", "target", "DerivedData", "__pycache__"].contains(file.lastPathComponent)) {
                entries.skipDescendants()
                continue
            }
            guard values.isRegularFile == true, let size = values.fileSize, size <= 1_048_576, (try? WorkspaceFiles.safeFile(root: root, file: file)) == true else { continue }
            if bytes + size > 32 * 1024 * 1024 { limited = true; break }
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            let data = try? handle.read(upToCount: 1_048_577)
            try? handle.close()
            guard let data, data.count <= 1_048_576 else { continue }
            bytes += data.count
            if bytes > 32 * 1024 * 1024 { limited = true; break }
            guard !data.contains(0), let source = String(data: data, encoding: .utf8) else { continue }
            var line = 0
            source.enumerateLines { text, stop in
                line += 1
                if Task.isCancelled { stop = true; return }
                if text.range(of: query, options: caseSensitive ? [.literal] : [.literal, .caseInsensitive]) != nil {
                    matches.append(Match(file: file, line: line, preview: String(text.prefix(240))))
                    if matches.count >= 300 { stop = true }
                }
            }
            try Task.checkCancellation()
            if matches.count >= 300 { limited = true; break }
        }
        return Result(matches: matches, limited: limited)
    }
}
