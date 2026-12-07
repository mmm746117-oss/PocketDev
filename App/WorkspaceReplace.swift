import Foundation

enum WorkspaceReplace {
    static let fileLimit = 262144
    static let planLimit = 4 * 1024 * 1024
    static let maxChanges = 32
    struct Change: Sendable, Identifiable {
        let path: String
        let before: String
        let after: String
        let count: Int
        var id: String { path }
    }
    struct Plan: Sendable {
        let changes: [Change]
        let scanned: Int
        let skipped: Int
        let limited: Bool
    }
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    private static let excluded: Set<String> = ["node_modules","vendor","build","dist","target","deriveddata","__pycache__"]
    private static func valid(_ path: String) -> Bool {
        let parts = path.split(separator:"/",omittingEmptySubsequences:false)
        return !path.isEmpty && path.utf8.count <= 2048 && parts.count <= 64 && parts.allSatisfy {
            !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") && !excluded.contains($0.lowercased()) &&
            !$0.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)})
        }
    }
    private static func file(root: URL, path: String) throws -> URL {
        guard valid(path) else { throw Failure(message:"Invalid replacement path: " + path) }
        let base=root.resolvingSymlinksInPath().standardizedFileURL
        var url=base
        let parts=path.split(separator:"/")
        for (i,part) in parts.enumerated() {
            url.appendPathComponent(String(part))
            let v=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey,.isRegularFileKey])
            guard v.isSymbolicLink != true, i==parts.count-1 ? v.isRegularFile==true : v.isDirectory==true else {
                throw Failure(message:"Unsafe or missing file: " + path)
            }
        }
        guard url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(base.path+"/") else { throw Failure(message:"File outside workspace.") }
        return url
    }
    private static func read(_ url: URL) throws -> Data? {
        let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max
        guard size<=fileLimit else { return nil }
        let handle=try FileHandle(forReadingFrom:url)
        defer{try? handle.close()}
        var data=Data()
        while let chunk=try handle.read(upToCount:min(65536,fileLimit-data.count+1)),!chunk.isEmpty {
            guard chunk.count<=fileLimit-data.count else{return nil}
            data.append(chunk)
        }
        return data
    }
    static func relativePath(of entry: URL, in canonicalRoot: URL) -> String? {
        let prefix = canonicalRoot.path + "/"
        let canonicalPath = entry.resolvingSymlinksInPath().standardizedFileURL.path
        guard canonicalPath.hasPrefix(prefix) else { return nil }
        return String(canonicalPath.dropFirst(prefix.count))
    }

    static func prepare(root: URL, query: String, options: EditorFind.Options, replacement: String) throws -> Plan {
        _=try EditorFind.search("",query:query,options:options)
        guard replacement.utf8.count<=16384,!replacement.contains("\0") else{throw Failure(message:"Invalid replacement.")}
        let base=root.resolvingSymlinksInPath().standardizedFileURL
        let keys:Set<URLResourceKey>=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey]
        var enumerationError:Error?
        guard let iterator=FileManager.default.enumerator(at:base,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,e in enumerationError=e;return false}) else{throw Failure(message:"Cannot enumerate workspace.")}
        var changes:[Change]=[],scanned=0,skipped=0,visited=0,bytes=0,stored=0,hitCount=0,limited=false
        let start=ProcessInfo.processInfo.systemUptime
        for case let url as URL in iterator {
            try Task.checkCancellation()
            visited+=1
            if visited>10000 || ProcessInfo.processInfo.systemUptime-start>5 {limited=true;break}
            let v=try url.resourceValues(forKeys:keys)
            guard v.isSymbolicLink != true,
                  let path = relativePath(of: url, in: base), valid(path) else {
                iterator.skipDescendants(); skipped += 1; continue
            }
            guard v.isRegularFile==true else{continue}
            guard let data=try read(try file(root:base,path:path)),!data.contains(0),let source=String(data:data,encoding:.utf8),Data(source.utf8)==data else{skipped+=1;continue}
            bytes+=data.count
            if bytes>16*1024*1024{limited=true;break}
            scanned+=1
            let result=try EditorFind.search(source,query:query,options:options)
            if result.limited {limited=true;break}
            guard !result.hits.isEmpty else{continue}
            let after=try EditorFind.replace(source,query:query,options:options,replacement:replacement)
            if Data(after.utf8)==data{continue}
            stored+=data.count+after.utf8.count;hitCount+=result.hits.count
            if changes.count>=maxChanges || stored>planLimit || after.utf8.count>fileLimit || hitCount>2000{limited=true;break}
            changes.append(.init(path:path,before:source,after:after,count:result.hits.count))
        }
        if let enumerationError{throw enumerationError}
        return Plan(changes:changes.sorted{$0.path<$1.path},scanned:scanned,skipped:skipped,limited:limited)
    }
    static func apply(root:URL,plan:Plan,selected:Set<String>,writer:(Data,URL)throws->Void={try $0.write(to:$1,options:.atomic)}) throws {
        guard !plan.limited,!selected.isEmpty,selected.isSubset(of:Set(plan.changes.map(\.path))),plan.changes.count<=maxChanges else{throw Failure(message:"Incomplete or empty replacement plan.")}
        let changes=plan.changes.filter{selected.contains($0.path)}
        guard Set(changes.map{$0.path.lowercased()}).count==changes.count,changes.reduce(0,{$0+$1.before.utf8.count+$1.after.utf8.count})<=planLimit,
              changes.allSatisfy({$0.before.utf8.count<=fileLimit && $0.after.utf8.count<=fileLimit && !$0.after.contains("\0")}) else{throw Failure(message:"Invalid replacement plan.")}
        func check(_ change:Change,_ expected:String)throws->URL {
            let url=try file(root:root,path:change.path)
            guard try read(url)==Data(expected.utf8) else{throw Failure(message:"File changed: "+change.path)}
            return url
        }
        for change in changes{_=try check(change,change.before)}
        var attempted:[Change]=[]
        do{
            for change in changes{
                let url=try check(change,change.before)
                attempted.append(change)
                try writer(Data(change.after.utf8),url)
                _=try check(change,change.after)
            }
        }catch{
            var unresolved:[String]=[]
            for change in attempted.reversed(){
                do{
                    let url=try file(root:root,path:change.path)
                    if try read(url)==Data(change.before.utf8){continue}
                    _=try check(change,change.after)
                    try Data(change.before.utf8).write(to:url,options:.atomic)
                    _=try check(change,change.before)
                }catch{unresolved.append(change.path)}
            }
            throw Failure(message:unresolved.isEmpty ? "Replacement failed; attempted writes rolled back. "+error.localizedDescription : "Manual recovery required: "+unresolved.joined(separator:", ")+". Original text is retained in this review.")
        }
    }
}
