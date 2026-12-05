import Foundation

/// Transport-neutral LSP wire primitives. No server process or network connection.
enum LanguageServerProtocol {
    enum Failure: Error, Equatable { case malformedHeader, oversized, invalidJSON, invalidPosition, invalidState }
    static let maxBody = 2 * 1024 * 1024
    static let maxHeader = 8192

    struct Position: Codable, Equatable, Sendable {
        let line: Int
        let character: Int
        // LSP default UTF-16 encoding, with CRLF as a single line break.
        static func fromOffset(_ offset: Int, source: String) throws -> Position {
            let units = Array(source.utf16)
            guard offset >= 0, offset <= units.count,
                  !(offset > 0 && offset < units.count && (0xD800...0xDBFF).contains(units[offset-1]) && (0xDC00...0xDFFF).contains(units[offset])) else { throw Failure.invalidPosition }
            var line = 0, character = 0, i = 0
            while i < offset {
                if units[i] == 13 {
                    if i+1 < units.count && units[i+1] == 10 {
                        guard i+1 < offset else { throw Failure.invalidPosition }
                        i += 1
                    }
                    line += 1; character = 0
                } else if units[i] == 10 { line += 1; character = 0 }
                else { character += 1 }
                i += 1
            }
            return Position(line:line,character:character)
        }
        func offset(in source: String) throws -> Int {
            guard line >= 0, character >= 0 else { throw Failure.invalidPosition }
            let units = Array(source.utf16)
            var i = 0, l = 0
            while i < units.count && l < line {
                if units[i] == 13 {
                    if i+1 < units.count && units[i+1] == 10 { i += 1 }
                    l += 1
                } else if units[i] == 10 { l += 1 }
                i += 1
            }
            guard l == line, character <= units.count-i else { throw Failure.invalidPosition }
            let end = i+character
            guard !units[i..<end].contains(10), !units[i..<end].contains(13),
                  try Self.fromOffset(end,source:source) == self else { throw Failure.invalidPosition }
            return end
        }
        var json: [String:Int] { ["line":line,"character":character] }
    }

    static func encode(_ message: [String:Any]) throws -> Data {
        guard JSONSerialization.isValidJSONObject(message), message["jsonrpc"] as? String == "2.0" else { throw Failure.invalidJSON }
        let body = try JSONSerialization.data(withJSONObject:message,options:[.sortedKeys])
        guard body.count <= maxBody else { throw Failure.oversized }
        var data = Data("Content-Length: \(body.count)\r\n\r\n".utf8)
        data.append(body)
        return data
    }
    struct Decoder {
        private var buffer = Data()
        private var expected: Int?
        /// On protocol error the caller must close/reinitialize its transport.
        mutating func push(_ data: Data) throws -> [[String:Any]] {
            guard data.count <= maxBody + maxHeader, buffer.count <= maxBody + maxHeader - data.count else { throw Failure.oversized }
            buffer.append(data)
            var messages: [[String:Any]] = []
            let delimiter = Data([13,10,13,10])
            while true {
                if expected == nil {
                    guard let boundary = buffer.range(of:delimiter) else {
                        if buffer.count > maxHeader { throw Failure.oversized }
                        break
                    }
                    let headerData = buffer[..<boundary.lowerBound]
                    guard headerData.count <= maxHeader, let header = String(data:headerData,encoding:.ascii) else { throw Failure.malformedHeader }
                    var length: Int?
                    for line in header.components(separatedBy:"\r\n") {
                        let parts = line.split(separator:":",maxSplits:1,omittingEmptySubsequences:false)
                        guard parts.count == 2 else { throw Failure.malformedHeader }
                        if parts[0].lowercased() == "content-length" {
                            let value = parts[1].trimmingCharacters(in:.whitespaces)
                            guard length == nil, !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }),
                                  let n = Int(value), n > 0 else { throw Failure.malformedHeader }
                            guard n <= maxBody else { throw Failure.oversized }
                            length = n
                        }
                    }
                    guard let length else { throw Failure.malformedHeader }
                    expected = length
                    buffer = Data(buffer[boundary.upperBound...])
                }
                guard let length = expected, buffer.count >= length else { break }
                let body = Data(buffer.prefix(length))
                guard let object = try? JSONSerialization.jsonObject(with:body) as? [String:Any],
                      object["jsonrpc"] as? String == "2.0" else { throw Failure.invalidJSON }
                messages.append(object)
                guard messages.count <= 256 else { throw Failure.oversized }
                buffer = Data(buffer.dropFirst(length)); expected = nil
            }
            return messages
        }
    }
    /// Explicit request lifecycle and full document synchronization messages.
    struct Session {
        private(set) var initialized = false
        private var nextID = 1
        private var pending: [Int:String] = [:]
        private var versions: [String:Int] = [:]
        mutating func request(_ method: String, params: [String:Any]) throws -> [String:Any] {
            guard pending.count < 64, nextID < Int.max else { throw Failure.oversized }
            if method == "initialize" {
                guard !initialized, !pending.values.contains("initialize") else { throw Failure.invalidState }
            } else { guard initialized else { throw Failure.invalidState } }
            let id = nextID; nextID += 1; pending[id] = method
            return ["jsonrpc":"2.0","id":id,"method":method,"params":params]
        }
        mutating func initialize(rootURI: String) throws -> [String:Any] {
            try request("initialize",params:["processId":NSNull(),"rootUri":rootURI,
                "capabilities":["general":["positionEncodings":["utf-16"]],"textDocument":["synchronization":["didSave":false],"completion":["completionItem":["snippetSupport":false]]]]])
        }
        mutating func receive(_ response: [String:Any]) throws -> String? {
            guard response["jsonrpc"] as? String == "2.0", response["method"] == nil,
                  let id = response["id"] as? Int, let method = pending[id],
                  (response["result"] != nil) != (response["error"] != nil) else { return nil }
            pending.removeValue(forKey:id)
            if method == "initialize", let result = response["result"] as? [String:Any],
               let capabilities = result["capabilities"] as? [String:Any] {
                let encoding = capabilities["positionEncoding"] as? String ?? "utf-16"
                guard encoding == "utf-16" else { throw Failure.invalidState }
                initialized = true
            }
            return method
        }
        func notification(_ method:String, params:[String:Any]) -> [String:Any] {
            ["jsonrpc":"2.0","method":method,"params":params]
        }
        mutating func open(uri:String,language:String,text:String) throws -> [String:Any] {
            guard initialized, versions[uri] == nil, versions.count < 32,
                  text.utf8.count <= 262144 else { throw Failure.invalidState }
            versions[uri] = 1
            return notification("textDocument/didOpen",params:["textDocument":["uri":uri,"languageId":language,"version":1,"text":text]])
        }
        mutating func change(uri:String,text:String) throws -> [String:Any] {
            guard let version = versions[uri], version < Int.max, text.utf8.count <= 262144 else { throw Failure.invalidState }
            versions[uri] = version+1
            return notification("textDocument/didChange",params:["textDocument":["uri":uri,"version":version+1],"contentChanges":[["text":text]]])
        }
        mutating func close(uri:String) throws -> [String:Any] {
            guard versions.removeValue(forKey:uri) != nil else { throw Failure.invalidState }
            return notification("textDocument/didClose",params:["textDocument":["uri":uri]])
        }
        mutating func at(_ method:String,uri:String,position:Position,extra:[String:Any] = [:]) throws -> [String:Any] {
            guard versions[uri] != nil, position.line >= 0, position.character >= 0 else { throw Failure.invalidState }
            var params = extra; params["textDocument"] = ["uri":uri]; params["position"] = position.json
            return try request(method,params:params)
        }
        mutating func cancel(id:Int) -> [String:Any]? {
            guard pending.removeValue(forKey:id) != nil else { return nil }
            return notification("$/cancelRequest",params:["id":id])
        }
    }
}
