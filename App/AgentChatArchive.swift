import Foundation

/// Completed turns only; no credentials, pending requests, attachment snapshots or edit approvals.
enum AgentChatArchive {
    struct Scope: Codable, Equatable, Sendable {
        let provider: String
        let endpoint: String
        let model: String
    }
    struct Session: Codable, Equatable, Sendable {
        var scope: Scope? = nil
        var turns: [AgentContext.Turn] = []
        mutating func select(_ next: Scope) {
            if scope != next { scope = next; turns = [] }
        }
    }
    enum Failure: LocalizedError {
        case invalid, mismatch, oversized
        var errorDescription: String? {
            switch self {
            case .invalid: return "Invalid or missing saved conversation."
            case .mismatch: return "Saved conversation belongs to another provider, endpoint or model."
            case .oversized: return "Saved conversation exceeds its size limit."
            }
        }
    }
    static let limit = 524288
    static func fileName(project: String) throws -> String {
        guard !project.isEmpty, project.utf8.count <= 80 else { throw Failure.invalid }
        return project.utf8.map { String(format:"%02x",Int($0)) }.joined() + ".json"
    }
    private static func valid(_ scope: Scope) -> Bool {
        !scope.provider.isEmpty && scope.provider.utf8.count <= 64 &&
        !scope.model.isEmpty && scope.model.utf8.count <= 128 &&
        scope.endpoint.utf8.count <= 2048 &&
        URLComponents(string:scope.endpoint).map { $0.scheme?.lowercased() == "https" && $0.host != nil && $0.user == nil && $0.password == nil && $0.query == nil && $0.fragment == nil } == true
    }
    static func encode(_ session: Session) throws -> Data {
        guard let scope=session.scope,valid(scope) else { throw Failure.invalid }
        var copy=session
        copy.turns=Array(session.turns.suffix(12))
        guard copy.turns.allSatisfy({$0.question.utf8.count<=16384 && $0.answer.utf8.count<=131072}) else {throw Failure.oversized}
        let encoder=JSONEncoder()
        while true {
            let data=try encoder.encode(copy)
            if data.count<=limit{return data}
            guard !copy.turns.isEmpty else{throw Failure.oversized}
            copy.turns.removeFirst()
        }
    }
    static func decode(_ data:Data,scope:Scope)throws->Session {
        guard data.count<=limit else{throw Failure.oversized}
        guard let session=try? JSONDecoder().decode(Session.self,from:data),let saved=session.scope,valid(saved),session.turns.count<=12,session.turns.allSatisfy({$0.question.utf8.count<=16384 && $0.answer.utf8.count<=131072}) else{throw Failure.invalid}
        guard saved==scope else{throw Failure.mismatch}
        return session
    }
    static func location(project:String)throws->URL {
        let base=try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        var dir=base.appendingPathComponent("PocketDevChatArchives",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let info=try dir.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard info.isDirectory==true,info.isSymbolicLink != true else{throw Failure.invalid}
        #if os(iOS)
        var values=URLResourceValues();values.isExcludedFromBackup=true;try dir.setResourceValues(values)
        #endif
        return dir.appendingPathComponent(try fileName(project:project))
    }
    static func save(_ session:Session,at url:URL)throws {
        let data=try encode(session)
        if (try? url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==true {throw Failure.invalid}
        #if os(iOS)
        try data.write(to:url,options:[.atomic,.completeFileProtection])
        #else
        try data.write(to:url,options:.atomic)
        #endif
    }
    static func load(at url:URL,scope:Scope)throws->Session {
        let values=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard values.isRegularFile==true,values.isSymbolicLink != true else{throw Failure.invalid}
        guard let size=values.fileSize,size<=limit else{throw Failure.oversized}
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        var data=Data()
        while let chunk=try handle.read(upToCount:min(65536,limit-data.count+1)),!chunk.isEmpty {
            guard chunk.count<=limit-data.count else{throw Failure.oversized}
            data.append(chunk)
        }
        return try decode(data,scope:scope)
    }
    static func remove(at url:URL)throws {
        if FileManager.default.fileExists(atPath:url.path){try FileManager.default.removeItem(at:url)}
    }
}
