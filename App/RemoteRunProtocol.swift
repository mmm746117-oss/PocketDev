import Foundation

enum RemoteRunProtocol {
    enum Language:String,CaseIterable,Sendable {
        case c,cpp,rust,python,javascript
        var title:String {
            switch self { case .c:return "C";case .cpp:return "C++";case .rust:return "Rust";case .python:return "Python";case .javascript:return "JavaScript" }
        }
        var canCompile:Bool { self == .c || self == .cpp || self == .rust }
        static func detect(_ path:String)->Self? {
            switch (path as NSString).pathExtension.lowercased() {
            case "c":return .c;case "cpp","cc","cxx":return .cpp;case "rs":return .rust
            case "py":return .python;case "js","cjs","mjs":return .javascript;default:return nil
            }
        }
    }
    enum Operation:String,CaseIterable,Sendable { case compile,run }
    struct Result:Decodable,Sendable {
        let status:String
        let output:String
        let milliseconds:Int
    }
    enum Failure:LocalizedError {
        case endpoint,token,source,response
        var errorDescription:String? {
            switch self {
            case .endpoint:return "Use an HTTPS endpoint ending exactly in /run, with no credentials, query or fragment."
            case .token:return "Enter a 32–256 character worker token."
            case .source:return "Unsupported operation or source exceeds 128 KiB."
            case .response:return "Invalid or oversized worker response."
            }
        }
    }
    static func endpoint(_ input:String)throws->URL {
        guard let c=URLComponents(string:input.trimmingCharacters(in:.whitespacesAndNewlines)),
              c.scheme?.lowercased()=="https",let host=c.host,!host.isEmpty,c.user==nil,c.password==nil,c.query==nil,c.fragment==nil,
              c.path=="/run",let url=c.url else { throw Failure.endpoint }
        return url
    }
    static func body(language:Language,operation:Operation,source:String)throws->Data {
        guard source.utf8.count<=131072,!source.contains("\0"),operation == .run || language.canCompile else { throw Failure.source }
        let data=try JSONSerialization.data(withJSONObject:["version":1,"language":language.rawValue,"operation":operation.rawValue,"source":source])
        guard data.count<=524288 else { throw Failure.source }
        return data
    }
    static func validBundlePath(_ path:String,language:Language)->Bool {
        guard AgentContext.validPath(path), path.utf8.count<=240 else { return false }
        let parts = path.split(separator:"/",omittingEmptySubsequences:false)
        guard parts.allSatisfy({ part in
            guard let first=part.utf8.first, first != 45, first != 46 else { return false }
            return part.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45,46,95].contains($0) }
        }) else { return false }
        let ext=(path as NSString).pathExtension.lowercased()
        let allowed:Set<String>
        switch language {
        case .c: allowed=["c","h"]
        case .cpp: allowed=["cpp","cc","cxx","c","h","hpp","hh","hxx"]
        case .rust: allowed=["rs"]
        case .python: allowed=["py"]
        case .javascript: allowed=["js","cjs","mjs","json"]
        }
        return allowed.contains(ext)
    }
    static func projectBody(language:Language,operation:Operation,entry:String,files:[AgentContext.Snapshot]) throws -> Data {
        guard Language.detect(entry)==language, operation == .run || language.canCompile,
              (1...16).contains(files.count), files.contains(where:{$0.path == entry}) else { throw Failure.source }
        var seen=Set<String>(),total=0
        for file in files {
            let lower=file.path.lowercased()
            guard validBundlePath(file.path,language:language),!seen.contains(lower),
                  !seen.contains(where:{lower.hasPrefix($0+"/") || $0.hasPrefix(lower+"/")}),
                  !file.text.contains("\0"),file.text.utf8.count<=131072 else { throw Failure.source }
            seen.insert(lower);total+=file.text.utf8.count
            guard total<=262144 else { throw Failure.source }
        }
        let rows=files.map { ["path":$0.path,"text":$0.text] }
        let data=try JSONSerialization.data(withJSONObject:["version":2,"language":language.rawValue,"operation":operation.rawValue,"entry":entry,"files":rows])
        guard data.count<=524288 else { throw Failure.source }
        return data
    }
    static func token(_ token:String)throws {
        guard (32...256).contains(token.utf8.count),token.utf8.allSatisfy({(33...126).contains($0)}) else { throw Failure.token }
    }
    static func parse(_ data:Data)throws->Result {
        guard data.count<=524288 else { throw Failure.response }
        let result=try JSONDecoder().decode(Result.self,from:data)
        guard ["ok","failed","timeout","output_limit","unavailable"].contains(result.status),
              result.milliseconds>=0,result.milliseconds<=120000,result.output.utf8.count<=196608 else { throw Failure.response }
        return result
    }
}
