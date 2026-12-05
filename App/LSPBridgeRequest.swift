import Foundation

/// Explicit, single-document remote request. No automatic document synchronization.
enum LSPBridgeRequest {
    enum Method: String, CaseIterable, Sendable {
        case completion = "textDocument/completion"
        case hover = "textDocument/hover"
        case definition = "textDocument/definition"
        case references = "textDocument/references"
        var title: String {
            switch self {
            case .completion: return "Completion"
            case .hover: return "Type / documentation"
            case .definition: return "Definition"
            case .references: return "References"
            }
        }
    }
    enum Failure: Error, LocalizedError {
        case endpoint, path, token, source, response
        var errorDescription: String? {
            switch self {
            case .endpoint: return "Use an HTTPS bridge URL without credentials, query or fragment."
            case .path: return "Only ordinary relative workspace file paths are allowed."
            case .token: return "Enter a bridge token of at least 32 printable ASCII characters."
            case .source: return "Source exceeds the 256 KiB limit or cursor position is invalid."
            case .response: return "Invalid or oversized bridge response."
            }
        }
    }
    static func endpoint(_ input: String) throws -> URL {
        guard let c = URLComponents(string:input.trimmingCharacters(in:.whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path == "/lsp", let url = c.url else { throw Failure.endpoint }
        return url
    }
    static func validateToken(_ token: String) throws {
        guard (32...256).contains(token.utf8.count), token.utf8.allSatisfy({(33...126).contains($0)}) else { throw Failure.token }
    }
    static func body(path:String,source:String,cursor:Int,language:CodeIntelligence.Language,method:Method) throws -> Data {
        let components = path.split(separator:"/",omittingEmptySubsequences:false)
        guard !components.isEmpty, path.utf8.count <= 1024,
              components.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") && !$0.contains(":") && !$0.contains("\0") }) else { throw Failure.path }
        guard source.utf8.count <= 262144, !source.contains("\0"), language != .plain else { throw Failure.source }
        let position = try LanguageServerProtocol.Position.fromOffset(cursor,source:source)
        return try JSONSerialization.data(withJSONObject:["path":path,"text":source,"language":language.rawValue,"method":method.rawValue,"position":position.json])
    }
    static func result(_ data: Data) throws -> Any {
        guard data.count <= 524288, let object = try JSONSerialization.jsonObject(with:data) as? [String:Any], let result = object["result"] else { throw Failure.response }
        return result
    }
    /// Only plain, prefix-compatible identifiers. Never apply server workspace edits, snippets,
    /// additional edits, commands or textEdit ranges in this initial integration.
    static func insertionCandidates(_ result: Any,prefix:String) -> [String] {
        let envelope = result as? [String:Any]
        // Item defaults can specify inherited edits/format. Do not apply them.
        guard envelope?["itemDefaults"] == nil else { return [] }
        let items = (result as? [[String:Any]]) ?? (envelope?["items"] as? [[String:Any]]) ?? []
        var seen = Set<String>(), output:[String] = []
        for item in items.prefix(200) {
            guard item["textEdit"] == nil, item["additionalTextEdits"] == nil, item["command"] == nil,
                  item["insertTextFormat"] == nil || (item["insertTextFormat"] as? Int) == 1,
                  let name = (item["insertText"] as? String) ?? (item["label"] as? String),
                  !name.isEmpty, name.utf8.count <= 128, name.hasPrefix(prefix), name != prefix,
                  let first = name.first, first.isLetter || first == "_" || first == "$",
                  name.allSatisfy({$0.isLetter || $0.isNumber || $0 == "_" || $0 == "$"}),
                  seen.insert(name).inserted else { continue }
            output.append(name)
            if output.count == 30 { break }
        }
        return output
    }
    static func preview(_ result:Any) -> String {
        if result is NSNull { return "No result from language server." }
        guard JSONSerialization.isValidJSONObject(result),
              let bytes = try? JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]),
              let string = String(data:bytes,encoding:.utf8) else { return "Unsupported result." }
        return String(string.prefix(16000)) + (string.count > 16000 ? "\n[preview truncated]" : "")
    }
}
