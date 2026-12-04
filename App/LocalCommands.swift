import Foundation

// Interim native utilities; not a POSIX shell or ios_system replacement.
struct LocalCommands {
    let root: URL
    private(set) var cwd: URL
    init(root: URL) { self.root = root; cwd = root }
    mutating func run(_ line: String) throws -> String {
        let args = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let command = args.first else { return "" }
        let rest = Array(args.dropFirst())
        switch command {
        case "help": return "Native utilities: pwd, ls, cd, cat, mkdir, echo. Whitespace-separated arguments only; no shell quoting, pipes or flags."
        case "pwd": return "/" + relative(cwd)
        case "echo": return rest.joined(separator: " ")
        case "ls":
            guard rest.count <= 1 else { throw Failure.usage }
            let url = try resolve(rest.first ?? ".")
            return try FileManager.default.contentsOfDirectory(atPath: url.path).sorted().joined(separator: "\n")
        case "cd":
            guard rest.count <= 1 else { throw Failure.usage }
            let url = try resolve(rest.first ?? "/")
            guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw Failure.path }
            cwd = url
            return ""
        case "cat":
            guard rest.count == 1 else { throw Failure.usage }
            let url = try resolve(rest[0])
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true, (values.fileSize ?? Int.max) <= 65536 else { throw Failure.path }
            return try String(contentsOf: url, encoding: .utf8)
        case "mkdir":
            guard rest.count == 1 else { throw Failure.usage }
            let url = try resolve(rest[0])
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            return ""
        default: throw Failure.unsupported
        }
    }
    private func relative(_ url: URL) -> String {
        let base = root.resolvingSymlinksInPath().path
        return String(url.resolvingSymlinksInPath().path.dropFirst(base.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
    private func resolve(_ path: String) throws -> URL {
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        var url = path.hasPrefix("/") ? base : cwd.resolvingSymlinksInPath()
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." {
                guard url.path != base.path else { throw Failure.path }
                url.deleteLastPathComponent()
            } else {
                url.appendPathComponent(String(part))
                url = url.resolvingSymlinksInPath().standardizedFileURL
            }
            guard url.path == base.path || url.path.hasPrefix(base.path + "/") else { throw Failure.path }
        }
        return url
    }
    enum Failure: LocalizedError {
        case usage, path, unsupported
        var errorDescription: String? {
            switch self {
            case .usage: return "Invalid arguments. Type help."
            case .path: return "Invalid or inaccessible workspace path."
            case .unsupported: return "Command not available in this native utility subset."
            }
        }
    }
}
