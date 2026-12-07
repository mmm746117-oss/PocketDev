import Foundation

/// Narrow client for the pinned official app-server JSON-RPC contract.
/// Transport credentials are not OpenAI inference credentials.
enum CodexHostProtocol {
    static let maximumMessageBytes = 2 * 1024 * 1024
    enum Failure: LocalizedError {
        case endpoint, credential, workspace, message, account, policy, rpc, unfinished
        var errorDescription: String? {
            switch self {
            case .endpoint:return "Enter a private, TLS-protected wss:// endpoint with a trusted certificate."
            case .credential:return "Enter a separate host capability token (at least 32 printable characters)."
            case .workspace:return "Enter the exact absolute path of the authorized host workspace."
            case .message:return "Invalid or oversized Codex protocol message."
            case .account:return "The host must be signed into ChatGPT through official Codex. No API billing fallback."
            case .policy:return "Host returned a different workspace, provider or sandbox policy. Turn blocked."
            case .rpc:return "Codex rejected a request. Check the host's local diagnostics."
            case .unfinished:return "Connection ended before completion. Check the host before retrying; do not assume rollback."
            }
        }
    }
    static func endpoint(_ value:String) throws -> URL {
        guard value.utf8.count<=2048,let c=URLComponents(string:value),c.scheme=="wss",
              let host=c.host,!host.isEmpty,c.user==nil,c.password==nil,c.query==nil,c.fragment==nil,
              let url=c.url else {throw Failure.endpoint}
        return url
    }
    static func validToken(_ token:String)->Bool {
        (32...512).contains(token.utf8.count) && token.utf8.allSatisfy{(33...126).contains($0)}
    }
    static func validWorkspace(_ path:String)->Bool {
        guard !path.isEmpty,path.utf8.count<=2048,
              !path.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else{return false}
        let normalized=path.replacingOccurrences(of:"\\",with:"/")
        let parts=normalized.split(separator:"/")
        guard !parts.contains("."),!parts.contains("..") else{return false}
        if normalized.hasPrefix("/") {return !normalized.hasPrefix("//") && !parts.isEmpty}
        let bytes=Array(normalized.utf8)
        return bytes.count>3 && ((65...90).contains(bytes[0]) || (97...122).contains(bytes[0])) && bytes[1]==58 && bytes[2]==47
    }
    static func request(_ id:Int,_ method:String,_ params:[String:Any])->[String:Any] {
        ["id":id,"method":method,"params":params]
    }
    static func encode(_ object:[String:Any]) throws -> String {
        let data=try JSONSerialization.data(withJSONObject:object)
        guard data.count<=maximumMessageBytes else{throw Failure.message}
        return String(decoding:data,as:UTF8.self)
    }
    static func decode(_ text:String) throws -> [String:Any] {
        guard text.utf8.count<=maximumMessageBytes,
              let result=try JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any] else{throw Failure.message}
        return result
    }
    static func threadParams(workspace:String,write:Bool)->[String:Any] {
        ["cwd":workspace,"approvalPolicy":"never","sandbox":write ? "workspace-write":"read-only"]
    }
    static func sandbox(workspace:String,write:Bool)->[String:Any] {
        if !write{return ["type":"readOnly","networkAccess":false]}
        return ["type":"workspaceWrite","writableRoots":[workspace],"networkAccess":false,
                "excludeTmpdirEnvVar":true,"excludeSlashTmp":true]
    }
    static func validateThread(_ result:[String:Any],workspace:String,write:Bool) throws -> String {
        guard result["cwd"] as? String==workspace,
              result["modelProvider"] as? String=="openai",
              result["approvalPolicy"] as? String=="never",
              let policy=result["sandbox"] as? [String:Any],
              policy["type"] as? String==(write ? "workspaceWrite":"readOnly"),
              policy["networkAccess"] as? Bool != true,
              let thread=result["thread"] as? [String:Any],
              let id=thread["id"] as? String,!id.isEmpty,id.utf8.count<=128 else{throw Failure.policy}
        if write {
            guard let roots=policy["writableRoots"] as? [String],roots.allSatisfy({$0==workspace}) else{throw Failure.policy}
        }
        return id
    }
    static func accountIsChatGPT(_ result:[String:Any])->Bool {
        (result["account"] as? [String:Any])?["type"] as? String=="chatgpt"
    }
    static func deny(_ id:Any)->[String:Any] {
        ["id":id,"error":["code":-32601,"message":"PocketDev does not authorize this server request."]]
    }
}
