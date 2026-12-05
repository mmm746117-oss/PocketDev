import Foundation

enum WorkspaceFiles {
    static func safeFile(root: URL, file: URL) throws -> Bool {
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path
        let resolved = file.resolvingSymlinksInPath().standardizedFileURL.path
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return resolved.hasPrefix(base + "/") && values.isRegularFile == true && values.isSymbolicLink != true
    }
    static func list(root: URL) throws -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let iterator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { throw CocoaError(.fileReadUnknown) }
        var result: [URL] = []
        for case let url as URL in iterator {
            try Task.checkCancellation()
            let values = try url.resourceValues(forKeys: Set(keys))
            if values.isSymbolicLink == true { iterator.skipDescendants(); continue }
            if values.isRegularFile == true, try safeFile(root: root, file: url) { result.append(url) }
        }
        return result.sorted { $0.path < $1.path }
    }
    static func create(root: URL, path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") && !$0.contains("\0") }) else { throw CocoaError(.fileWriteInvalidFileName) }
        var parent = root
        for part in parts.dropLast() {
            parent.appendPathComponent(part, isDirectory: true)
            if FileManager.default.fileExists(atPath: parent.path) {
                let values = try parent.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else { throw CocoaError(.fileWriteInvalidFileName) }
            } else { try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false) }
        }
        let file = parent.appendingPathComponent(parts.last!)
        try Data().write(to: file, options: .withoutOverwriting)
        return file
    }
}
