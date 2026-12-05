import Foundation

/// Managed project roots. The legacy workspace remains untouched and is always available.
enum ProjectLibrary {
    static let legacy = "Workspace"
    static let maxFiles = 2000
    static let maxBytes = 64 * 1024 * 1024
    static let maxFileBytes = 16 * 1024 * 1024
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    static func validName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 80 && name == name.trimmingCharacters(in:.whitespacesAndNewlines) &&
        !name.hasPrefix(".") && name.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [32,45,46,95].contains($0) } &&
        name.lowercased() != legacy.lowercased()
    }
    private static func base(_ documents: URL) throws -> URL {
        let dir = documents.appendingPathComponent("Projects",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let values = try dir.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw Failure(message:"Invalid projects directory.") }
        return dir
    }
    static func names(documents: URL) throws -> [String] {
        let dir = try base(documents)
        let keys: Set<URLResourceKey> = [.isDirectoryKey,.isSymbolicLinkKey]
        let items = try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles])
        return [legacy] + items.filter { url in
            guard validName(url.lastPathComponent), let v = try? url.resourceValues(forKeys:keys) else { return false }
            return v.isDirectory == true && v.isSymbolicLink != true
        }.map(\.lastPathComponent).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    static func root(documents: URL, name: String) throws -> URL {
        let url: URL
        if name == legacy {
            url = documents.appendingPathComponent(legacy,isDirectory:true)
            try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        } else {
            guard validName(name) else { throw Failure(message:"Invalid project name.") }
            url = try base(documents).appendingPathComponent(name,isDirectory:true)
        }
        let v = try url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard v.isDirectory == true, v.isSymbolicLink != true else { throw Failure(message:"Project is unavailable.") }
        return url.resolvingSymlinksInPath().standardizedFileURL
    }
    private static func destination(documents: URL, name: String) throws -> URL {
        guard validName(name) else { throw Failure(message:"Use a project name with letters, numbers, spaces, dots, hyphens or underscores.") }
        guard !(try names(documents:documents)).contains(where:{$0.lowercased()==name.lowercased()}) else { throw Failure(message:"A project with this name already exists.") }
        let url = try base(documents).appendingPathComponent(name,isDirectory:true)
        guard !FileManager.default.fileExists(atPath:url.path), (try? url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true else { throw Failure(message:"Destination already exists.") }
        return url
    }
    static func create(documents: URL, name: String) throws {
        let url = try destination(documents:documents,name:name)
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:false)
    }
    /// Copy a visible regular file without overwriting; cap actual bytes read.
    private static func copy(_ source: URL, to target: URL, limit: Int) throws -> Int {
        let v = try source.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard v.isRegularFile == true, v.isSymbolicLink != true, let size=v.fileSize, size>=0, size<=limit else { throw Failure(message:"File is unsupported or exceeds the import limit.") }
        let handle = try FileHandle(forReadingFrom:source)
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount:min(65536,limit-data.count+1)), !chunk.isEmpty {
            try Task.checkCancellation()
            guard chunk.count<=limit-data.count else { throw Failure(message:"File exceeds the import limit.") }
            data.append(chunk)
        }
        try data.write(to:target,options:.withoutOverwriting)
        return data.count
    }
    static func importFile(_ source: URL, into root: URL) throws -> URL {
        let name=source.lastPathComponent
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("\\"),
              !name.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else { throw Failure(message:"Unsupported file name.") }
        let target=root.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath:target.path), (try? target.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true else { throw Failure(message:"A file with this name already exists.") }
        _=try copy(source,to:target,limit:maxFileBytes)
        return target
    }
    /// Stage an entire source folder in an app-owned sibling before publishing.
    /// Hidden entries (including .git) are omitted. Symlinks are rejected, not followed.
    static func importFolder(_ source: URL, documents: URL, name: String) throws {
        let target=try destination(documents:documents,name:name)
        let sourceValues=try source.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard sourceValues.isDirectory==true,sourceValues.isSymbolicLink != true else { throw Failure(message:"Choose a real folder.") }
        let canonical=source.resolvingSymlinksInPath().standardizedFileURL
        let staging=target.deletingLastPathComponent().appendingPathComponent(".import-"+UUID().uuidString,isDirectory:true)
        // Importing a parent of our own destination would enumerate the staging directory.
        guard !staging.path.hasPrefix(canonical.path+"/") else { throw Failure(message:"Cannot import a parent of the projects directory.") }
        try FileManager.default.createDirectory(at:staging,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:staging) }
        let keys:Set<URLResourceKey>=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey]
        var enumerationError: Error?
        guard let iterator=FileManager.default.enumerator(at:canonical,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles],errorHandler:{_,error in enumerationError=error;return false}) else { throw Failure(message:"Cannot read folder.") }
        let prefix=canonical.path+"/"
        var count=0, bytes=0
        for case let item as URL in iterator {
            try Task.checkCancellation()
            count+=1
            let values=try item.resourceValues(forKeys:keys)
            guard count<=maxFiles, values.isSymbolicLink != true, item.path.hasPrefix(prefix) else { throw Failure(message:"Folder contains a symbolic link or too many entries.") }
            let relative=String(item.path.dropFirst(prefix.count))
            let parts=relative.split(separator:"/",omittingEmptySubsequences:false)
            guard parts.count<=32, parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") && !$0.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) }) else { throw Failure(message:"Invalid or deeply nested import path.") }
            let out=staging.appendingPathComponent(relative,isDirectory:values.isDirectory==true)
            if values.isDirectory==true { try FileManager.default.createDirectory(at:out,withIntermediateDirectories:false) }
            else if values.isRegularFile==true { bytes+=try copy(item,to:out,limit:min(maxFileBytes,maxBytes-bytes)) }
            else { throw Failure(message:"Unsupported filesystem entry.") }
        }
        if let enumerationError { throw enumerationError }
        try Task.checkCancellation()
        try FileManager.default.moveItem(at:staging,to:target)
    }
}
