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
            case "py":return .python;case "js","cjs":return .javascript;default:return nil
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
