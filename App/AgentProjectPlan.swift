import Foundation

/// A bounded project edit. Existing and new paths must have been explicitly authorized.
enum AgentProjectPlan {
    struct Change: Sendable, Identifiable {
        let path: String
        let replacement: String
        var id: String { path }
    }
    struct Plan: Sendable {
        let explanation: String
        let changes: [Change]
    }
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    static func validateTargets(existing: [AgentContext.Snapshot], create: [String]) throws {
        try AgentContext.validate(existing,activePath:"",activeSource:nil)
        guard existing.count+create.count<=8,create.count<=6,!existing.isEmpty || !create.isEmpty else { throw Failure(message:"Choose one to eight authorized files, up to six new files.") }
        var seen=Set<String>()
        for path in existing.map(\.path)+create {
            guard AgentContext.validPath(path),seen.insert(path.lowercased()).inserted else { throw Failure(message:"Invalid or duplicate target path: "+path) }
        }
    }
    /// Check every ancestor, reject case-insensitive collisions, require existing parent directories.
    private static func destination(root:URL,path:String)throws->URL {
        guard AgentContext.validPath(path) else {throw Failure(message:"Invalid path.")}
        let base=root.resolvingSymlinksInPath().standardizedFileURL
        var parent=base
        let parts=path.split(separator:"/").map(String.init)
        for part in parts.dropLast(){
            let names=try FileManager.default.contentsOfDirectory(atPath:parent.path)
            guard names.filter({$0.lowercased()==part.lowercased()})==[part] else{throw Failure(message:"Missing or ambiguous parent directory: "+path)}
            parent.appendPathComponent(part,isDirectory:true)
            let v=try parent.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard v.isDirectory==true,v.isSymbolicLink != true else{throw Failure(message:"Unsafe parent directory: "+path)}
        }
        guard parent==base || parent.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(base.path+"/") else{throw Failure(message:"Destination outside project.")}
        let leaf=parts.last!
        guard !(try FileManager.default.contentsOfDirectory(atPath:parent.path)).contains(where:{$0.lowercased()==leaf.lowercased()}) else{throw Failure(message:"New file already exists: "+path)}
        return parent.appendingPathComponent(leaf,isDirectory:false)
    }
    private static func checkedExisting(root:URL,snapshot:AgentContext.Snapshot)throws->URL {
        let actual=try AgentContext.read(root:root,path:snapshot.path)
        let url=root.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent(snapshot.path)
        let handle=try FileHandle(forReadingFrom:url)
        defer{try? handle.close()}
        let raw=try handle.read(upToCount:65537) ?? Data()
        guard Data(actual.text.utf8)==Data(snapshot.text.utf8),raw==Data(snapshot.text.utf8) else{throw Failure(message:"Stale file: "+snapshot.path)}
        return url
    }
    static func preflight(root:URL,existing:[AgentContext.Snapshot],create:[String])throws {
        try validateTargets(existing:existing,create:create)
        for snapshot in existing{_=try checkedExisting(root:root,snapshot:snapshot)}
        for path in create{_=try destination(root:root,path:path)}
    }
    static func parse(_ response:String,existing:[AgentContext.Snapshot],create:[String])throws->Plan {
        guard response.utf8.count<=131072,let obj=(try? JSONSerialization.jsonObject(with:Data(response.utf8))) as? [String:Any],Set(obj.keys)==["explanation","changes"],let explanation=obj["explanation"] as? String,let rows=obj["changes"] as? [[String:Any]],rows.count<=8 else{throw Failure(message:"Invalid project proposal.")}
        var changes:[Change]=[]
        for row in rows{
            guard Set(row.keys)==["path","replacement"],let path=row["path"] as? String,let replacement=row["replacement"] as? String else{throw Failure(message:"Invalid change.")}
            changes.append(.init(path:path,replacement:replacement))
        }
        let plan=Plan(explanation:explanation,changes:changes)
        try validate(plan,existing:existing,create:create)
        return plan
    }
    private static func validate(_ plan:Plan,existing:[AgentContext.Snapshot],create:[String])throws {
        try validateTargets(existing:existing,create:create)
        let allowed=Set((existing.map(\.path)+create).map{Data($0.utf8)})
        var seen=Set<String>(),bytes=0
        guard !plan.changes.isEmpty,plan.changes.count<=8,plan.explanation.utf8.count<=8192 else{throw Failure(message:"Empty or oversized project proposal.")}
        for change in plan.changes{
            guard allowed.contains(Data(change.path.utf8)),seen.insert(change.path.lowercased()).inserted,change.replacement.utf8.count<=65536,!change.replacement.contains("\0") else{throw Failure(message:"Unauthorized or invalid change: "+change.path)}
            try AgentProtocol.validateReplacement(change.replacement,path:change.path)
            bytes+=change.replacement.utf8.count
            guard bytes<=131072 else{throw Failure(message:"Proposal exceeds size limit.")}
        }
    }
    /// Per-file atomic existing writes; new files staged and moved without replacing an existing destination.
    /// Roll back only changes this call successfully created or attempted to replace, if bytes still match.
    static func apply(root:URL,plan:Plan,existing:[AgentContext.Snapshot],create:[String],selected:Set<String>,writer:(Data,URL)throws->Void={try $0.write(to:$1,options:.atomic)})throws {
        try validate(plan,existing:existing,create:create)
        guard !selected.isEmpty,selected.isSubset(of:Set(plan.changes.map(\.path))) else{throw Failure(message:"Select reviewed changes first.")}
        try preflight(root:root,existing:existing,create:create)
        var attempted:[(Change,AgentContext.Snapshot?)]=[]
        do{
            for change in plan.changes where selected.contains(change.path){
                let bytes=Data(change.replacement.utf8)
                if let before=existing.first(where:{$0.path==change.path}){
                    let url=try checkedExisting(root:root,snapshot:before)
                    if bytes==Data(before.text.utf8){continue}
                    attempted.append((change,before))
                    try writer(bytes,url)
                }else{
                    let url=try destination(root:root,path:change.path)
                    let stage=url.deletingLastPathComponent().appendingPathComponent(".pocketdev-stage-"+UUID().uuidString)
                    defer{try? FileManager.default.removeItem(at:stage)}
                    try bytes.write(to:stage,options:.withoutOverwriting)
                    _=try destination(root:root,path:change.path)
                    try FileManager.default.moveItem(at:stage,to:url)
                    attempted.append((change,nil))
                }
                _=try checkedExisting(root:root,snapshot:.init(path:change.path,text:change.replacement))
            }
        }catch{
            var unresolved:[String]=[]
            for (change,before) in attempted.reversed(){
                do{
                    if let before,(try? checkedExisting(root:root,snapshot:before)) != nil{continue}
                    let url=try checkedExisting(root:root,snapshot:.init(path:change.path,text:change.replacement))
                    if let before{try Data(before.text.utf8).write(to:url,options:.atomic);_=try checkedExisting(root:root,snapshot:before)}
                    else{try FileManager.default.removeItem(at:url)}
                }catch{unresolved.append(change.path)}
            }
            throw Failure(message:unresolved.isEmpty ? "Apply failed; attempted changes rolled back. "+error.localizedDescription : "Manual recovery required: "+unresolved.joined(separator:", ")+". Original snapshots remain available.")
        }
    }
}
