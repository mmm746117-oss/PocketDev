import Foundation

/// App-private recovery storage. The caller serializes workspace mutations.
enum WorkspaceTrash {
    static let limit = 200

    struct Entry: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let path: String
        let directory: Bool
        let removedAt: Date
    }

    struct Listing: Sendable {
        let entries: [Entry]
        let unreadable: Int
    }

    enum Failure: LocalizedError {
        case unavailable, full, nonempty, stale, conflict

        var errorDescription: String? {
            switch self {
            case .unavailable: return "Project Trash storage is unavailable."
            case .full: return "Project Trash holds 200 items. Restore or permanently delete an item first."
            case .nonempty: return "Only files and empty folders can be moved to Trash."
            case .stale: return "This Trash entry changed or is unavailable. Reload Trash."
            case .conflict: return "An item already exists at the original location. Move or rename it before restoring."
            }
        }
    }

    static func location(project: String) throws -> URL {
        guard project == ProjectLibrary.legacy || ProjectLibrary.validName(project) else { throw Failure.unavailable }
        let home = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true).resolvingSymlinksInPath()
        let base = home.appendingPathComponent("PocketDevTrash-v1", isDirectory: true)
        if exists(base) { try check(base, directory: true) }
        else { try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false) }
        let key = project.utf8.map { String(format: "%02x", $0) }.joined()
        return base.appendingPathComponent(key, isDirectory: true)
    }

    static func list(storage: URL) throws -> Listing {
        guard exists(storage) else { return Listing(entries: [], unreadable: 0) }
        var entries: [Entry] = []
        var unreadable = 0
        for folder in try records(storage) {
            do {
                // Missing payloads are interrupted moves or completed restores awaiting metadata cleanup.
                guard exists(payload(in: folder)) else {
                    try check(folder, directory: true)
                    continue
                }
                entries.append(try read(folder))
            } catch { unreadable += 1 }
        }
        return Listing(entries: entries.sorted { $0.removedAt > $1.removedAt }, unreadable: unreadable)
    }

    @discardableResult
    static func move(root: URL, storage: URL, path: String, directory: Bool) throws -> Entry {
        let fileManager = FileManager.default
        let item = try WorkspaceFiles.existing(root: root, path: path, directory: directory)
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        let trashPath = storage.resolvingSymlinksInPath().standardizedFileURL.path
        guard rootPath != trashPath, !trashPath.hasPrefix(rootPath + "/"), !rootPath.hasPrefix(trashPath + "/") else {
            throw Failure.unavailable
        }
        if directory, try !fileManager.contentsOfDirectory(atPath: item.path).isEmpty { throw Failure.nonempty }
        if !exists(storage) {
            try fileManager.createDirectory(at: storage, withIntermediateDirectories: false)
        }
        let folders = try records(storage)
        var count = 0
        for folder in folders {
            if exists(payload(in: folder)) { count += 1 }
            else { cleanup(folder) }
        }
        guard count < limit else { throw Failure.full }

        let entry = Entry(id: UUID(), path: path, directory: directory, removedAt: Date())
        let folder = record(entry.id, storage: storage)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            try JSONEncoder().encode(entry).write(to: metadata(in: folder), options: .withoutOverwriting)
            try fileManager.moveItem(at: item, to: payload(in: folder))
        } catch {
            // Preserve any payload whose transfer outcome is uncertain.
            cleanup(folder)
            throw error
        }
        return entry
    }

    static func restore(_ entry: Entry, root: URL, storage: URL) throws {
        let parts = try WorkspaceFiles.components(entry.path)
        let folder = try checkedRecord(entry, storage: storage)
        let parent = parts.count == 1 ? root.resolvingSymlinksInPath().standardizedFileURL
            : try WorkspaceFiles.existing(root: root, path: parts.dropLast().joined(separator: "/"), directory: true)
        let name = parts[parts.count - 1]
        let target = parent.appendingPathComponent(name)
        let siblings = try FileManager.default.contentsOfDirectory(atPath: parent.path)
        guard !exists(target), !siblings.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw Failure.conflict
        }
        try FileManager.default.moveItem(at: payload(in: folder), to: target)
        cleanup(folder)
    }

    static func purge(_ entry: Entry, storage: URL) throws {
        let folder = try checkedRecord(entry, storage: storage)
        let item = payload(in: folder)
        if entry.directory, try !FileManager.default.contentsOfDirectory(atPath: item.path).isEmpty {
            throw Failure.nonempty
        }
        try FileManager.default.removeItem(at: item)
        cleanup(folder)
    }

    private static func records(_ storage: URL) throws -> [URL] {
        try check(storage, directory: true)
        return try FileManager.default.contentsOfDirectory(at: storage, includingPropertiesForKeys: nil)
            .filter { UUID(uuidString: $0.lastPathComponent) != nil }
    }

    private static func checkedRecord(_ entry: Entry, storage: URL) throws -> URL {
        try check(storage, directory: true)
        let folder = record(entry.id, storage: storage)
        guard try read(folder) == entry else { throw Failure.stale }
        return folder
    }

    private static func read(_ folder: URL) throws -> Entry {
        try check(folder, directory: true)
        let info = metadata(in: folder)
        try check(info, directory: false)
        let handle = try FileHandle(forReadingFrom: info)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: 16_385) ?? Data()
        guard bytes.count <= 16_384 else { throw Failure.stale }
        let entry = try JSONDecoder().decode(Entry.self, from: bytes)
        guard entry.id == UUID(uuidString: folder.lastPathComponent) else { throw Failure.stale }
        _ = try WorkspaceFiles.components(entry.path)
        try check(payload(in: folder), directory: entry.directory)
        return entry
    }

    private static func check(_ url: URL, directory: Bool) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true, directory ? values.isDirectory == true : values.isRegularFile == true else {
            throw Failure.unavailable
        }
    }

    private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path) ||
            (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    private static func record(_ id: UUID, storage: URL) -> URL {
        storage.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private static func metadata(in folder: URL) -> URL { folder.appendingPathComponent("entry.json") }
    private static func payload(in folder: URL) -> URL { folder.appendingPathComponent("item") }

    private static func cleanup(_ folder: URL) {
        guard (try? check(folder, directory: true)) != nil, !exists(payload(in: folder)) else { return }
        try? FileManager.default.removeItem(at: metadata(in: folder))
        if (try? FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty) == true {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
