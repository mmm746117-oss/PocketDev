import Foundation

enum EditorProductivity {
    enum Failure: LocalizedError {
        case limit, invalidJSON, invalidSnippet
        var errorDescription: String? {
            switch self {
            case .limit: return "Editor operation exceeds its size limit."
            case .invalidJSON: return "The active file is not valid JSON."
            case .invalidSnippet: return "Snippet name or body is invalid, or the name already exists."
            }
        }
    }
    struct Snippet: Codable, Equatable, Identifiable, Sendable {
        let name: String
        let body: String
        var id: String { name }
    }
    static func decodeSnippets(_ encoded: String) -> [Snippet] {
        guard encoded.utf8.count <= 262144, let rows = try? JSONDecoder().decode([Snippet].self,from:Data(encoded.utf8)),
              (try? encodeSnippets(rows)) != nil else { return [] }
        return rows
    }
    static func encodeSnippets(_ rows: [Snippet]) throws -> String {
        guard rows.count <= 64 else { throw Failure.limit }
        var names = Set<String>()
        for row in rows {
            guard !row.name.isEmpty,row.name == row.name.trimmingCharacters(in:.whitespacesAndNewlines),row.name.utf8.count<=80,
                  !row.name.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}),
                  !row.body.isEmpty,row.body.utf8.count<=4096,!row.body.contains("\0"),names.insert(row.name.lowercased()).inserted else { throw Failure.invalidSnippet }
        }
        let data=try JSONEncoder().encode(rows)
        guard data.count<=262144 else { throw Failure.limit }
        return String(decoding:data,as:UTF8.self)
    }
    /// Validate syntax first; then change only whitespace outside strings. Preserve key order,
    /// duplicate keys, numeric spelling and string escapes instead of reserializing parsed objects.
    static func formatJSON(_ source: String, indent: Int) throws -> String {
        guard source.utf8.count<=262144,(2...8).contains(indent) else { throw Failure.limit }
        guard (try? JSONSerialization.jsonObject(with:Data(source.utf8),options:[.fragmentsAllowed])) != nil else { throw Failure.invalidJSON }
        let bytes=Array(source.utf8)
        let white:Set<UInt8>=[9,10,13,32]
        var out=[UInt8](), depth=0, inString=false, escaped=false, previous:UInt8?=nil
        func newline(_ depth:Int) throws {
            guard depth>=0,depth<=128,out.count+1+depth*indent<=2_000_000 else { throw Failure.limit }
            out.append(10);out.append(contentsOf:repeatElement(UInt8(32),count:depth*indent))
        }
        for b in bytes {
            try Task.checkCancellation()
            if inString {
                out.append(b)
                if escaped { escaped=false } else if b==92 { escaped=true } else if b==34 { inString=false;previous=b }
                continue
            }
            if white.contains(b) { continue }
            if b==125 || b==93 {
                depth-=1
                if previous != 123 && previous != 91 { try newline(depth) }
            } else if previous==123 || previous==91 || previous==44 { try newline(depth) }
            if b==34 { inString=true }
            out.append(b)
            if b==123 || b==91 { depth+=1;guard depth<=128 else { throw Failure.limit } }
            if b==58 { out.append(32) }
            previous=b
            guard out.count<=2_000_000 else { throw Failure.limit }
        }
        out.append(10)
        guard out.count<=2_000_000 else { throw Failure.limit }
        return String(decoding:out,as:UTF8.self)
    }
}
