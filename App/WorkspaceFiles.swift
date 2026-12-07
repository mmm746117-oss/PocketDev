import Foundation

enum WorkspaceFiles {
    struct Entry: Sendable, Identifiable, Equatable {
        let path: String
        let directory: Bool
        var id: String { path }
        var name: String { String(path.split(separator:"/").last ?? "") }
    }
    struct Listing: Sendable {
        let entries: [Entry]
        let files: [URL]
        let limited: Bool
    }
    /// One pass; directories are real filesystem entries, including empty folders.
    static func explorer(root:URL) throws -> Listing {
        let base=root.resolvingSymlinksInPath().standardizedFileURL
        let prefix=base.path+"/"
        let keys:Set<URLResourceKey>=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey]
        guard let it=FileManager.default.enumerator(at:base,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles]) else { throw CocoaError(.fileReadUnknown) }
        var entries:[Entry]=[], files:[URL]=[], visited=0, limited=false
        for case let url as URL in it {
            try Task.checkCancellation()
            visited+=1
            if visited>20000 { limited=true;break }
            guard let values=try? url.resourceValues(forKeys:keys) else { continue }
            if values.isSymbolicLink==true { it.skipDescendants();continue }
            let canonical=url.resolvingSymlinksInPath().standardizedFileURL
            guard canonical.path.hasPrefix(prefix) else { it.skipDescendants();continue }
            let path=String(canonical.path.dropFirst(prefix.count))
            guard path.split(separator:"/").count<=64 else { it.skipDescendants();limited=true;continue }
            if values.isDirectory==true { entries.append(.init(path:path,directory:true)) }
            else if values.isRegularFile==true { entries.append(.init(path:path,directory:false));files.append(canonical) }
        }
        return Listing(entries:entries,files:files.sorted{$0.path<$1.path},limited:limited)
    }
    struct ExplorerTree: Sendable {
        private let children: [String: [Entry]]
        let folders: Set<String>

        init(_ entries: [Entry] = []) {
            var grouped: [String: [Entry]] = [:]
            var directories = Set<String>()
            for entry in entries {
                let parent = entry.path.split(separator: "/").dropLast().joined(separator: "/")
                grouped[parent, default: []].append(entry)
                if entry.directory { directories.insert(entry.path) }
            }
            children = grouped.mapValues { siblings in
                siblings.sorted {
                    if $0.directory != $1.directory { return $0.directory }
                    let order = $0.name.localizedStandardCompare($1.name)
                    return order == .orderedSame ? $0.path < $1.path : order == .orderedAscending
                }
            }
            folders = directories
        }

        func visibleEntries(expanded: Set<String>) -> [Entry] {
            var result: [Entry] = []
            func visit(_ parent: String) {
                for item in children[parent] ?? [] {
                    result.append(item)
                    if item.directory && expanded.contains(item.path) { visit(item.path) }
                }
            }
            visit("")
            return result
        }
    }

    static func visibleEntries(_ entries: [Entry], expanded: Set<String>) -> [Entry] {
        ExplorerTree(entries).visibleEntries(expanded: expanded)
    }
    static func components(_ path:String)throws->[String] {
        let parts=path.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
        guard path.utf8.count<=2048,!parts.isEmpty,parts.count<=64,
              parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") && !$0.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) }) else { throw CocoaError(.fileWriteInvalidFileName) }
        return parts
    }
    static func existing(root:URL,path:String,directory:Bool)throws->URL {
        let base=root.resolvingSymlinksInPath().standardizedFileURL
        var item=base
        let parts=try components(path)
        for (i,part) in parts.enumerated() {
            item.appendPathComponent(part)
            let v=try item.resourceValues(forKeys:[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey])
            guard v.isSymbolicLink != true,
                  i == parts.count-1 ? (directory ? v.isDirectory==true : v.isRegularFile==true) : v.isDirectory==true else { throw CocoaError(.fileWriteInvalidFileName) }
        }
        guard item.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(base.path+"/") else { throw CocoaError(.fileWriteInvalidFileName) }
        return item
    }
    static func creationPath(parent:String,name:String)throws->String {
        let leaf=name.trimmingCharacters(in:.whitespacesAndNewlines)
        let parts=try components(leaf)
        let prefix=parent.isEmpty ? [] : try components(parent)
        let result=(prefix+parts).joined(separator:"/")
        _=try components(result)
        return result
    }
    static func createFolder(root:URL,path:String)throws->URL {
        let result=try vacantDestination(root:root,path:path,directory:true)
        guard !FileManager.default.fileExists(atPath:result.path), (try? result.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true else {throw CocoaError(.fileWriteFileExists)}
        try FileManager.default.createDirectory(at:result,withIntermediateDirectories:false)
        return result
    }
    static func renameFile(root: URL, path: String, newName: String) throws -> URL {
        try renameEntry(root: root, path: path, newName: newName, directory: false)
    }

    static func renameEntry(root: URL, path: String, newName: String, directory: Bool) throws -> URL {
        let names = try components(newName)
        guard names.count == 1 else { throw CocoaError(.fileWriteInvalidFileName) }
        let parent = try components(path).dropLast()
        return try moveEntry(root: root, path: path, destination: (Array(parent) + names).joined(separator: "/"), directory: directory)
    }

    static func moveEntry(root: URL, path: String, destination: String, directory: Bool) throws -> URL {
        let item = try existing(root: root, path: path, directory: directory)
        let target = try vacantDestination(root: root, path: destination, directory: directory)
        let parentPath = target.deletingLastPathComponent().path
        guard !directory || (parentPath != item.path && !parentPath.hasPrefix(item.path + "/")) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try FileManager.default.moveItem(at: item, to: target)
        return target
    }

    private static func vacantDestination(root: URL, path: String, directory: Bool) throws -> URL {
        let parts = try components(path)
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let parent = parts.count == 1 ? base : try existing(root: base, path: parts.dropLast().joined(separator: "/"), directory: true)
        let name = parts[parts.count - 1]
        let siblings = try FileManager.default.contentsOfDirectory(atPath: parent.path)
        guard !siblings.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw CocoaError(.fileWriteFileExists)
        }
        return parent.appendingPathComponent(name, isDirectory: directory)
    }

    static func copyFile(root: URL, path: String, destination: String) throws -> URL {
        let source = try existing(root: root, path: path, directory: false)
        let target = try vacantDestination(root: root, path: destination, directory: false)
        let staging = target.deletingLastPathComponent().appendingPathComponent(".pocketdev-copy-" + UUID().uuidString)
        let manager = FileManager.default
        defer { try? manager.removeItem(at: staging) }
        try manager.copyItem(at: source, to: staging)
        let checkedTarget = try vacantDestination(root: root, path: destination, directory: false)
        try manager.moveItem(at: staging, to: checkedTarget)
        return checkedTarget
    }

    static func suggestedCopyPath(_ path: String) -> String {
        let original = path as NSString
        let ext = original.pathExtension
        return ext.isEmpty ? path + " copy" : original.deletingPathExtension + " copy." + ext
    }

    static func relocatedURL(_ file: URL, from original: URL, to destination: URL, directory: Bool) -> URL {
        if file.path == original.path { return destination }
        let prefix = original.path + "/"
        guard directory, file.path.hasPrefix(prefix) else { return file }
        return destination.appendingPathComponent(String(file.path.dropFirst(prefix.count)), isDirectory: false)
    }

    static func removeEntry(root:URL,path:String,directory:Bool)throws {
        let item=try existing(root:root,path:path,directory:directory)
        if directory {
            guard try FileManager.default.contentsOfDirectory(atPath:item.path).isEmpty else { throw CocoaError(.fileWriteUnknown) }
        }
        try FileManager.default.removeItem(at:item)
    }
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
