import Foundation

enum EditorLineEdit {
    enum Operation: Sendable { case duplicate, delete, indent, outdent, comment }
    struct Edit: Sendable {
        let range: NSRange
        let replacement: String
        let selection: NSRange
    }
    static func commentPrefix(_ syntax: String) -> String? {
        switch syntax {
        case "python", "bash", "ruby", "perl", "r", "julia", "yaml", "toml", "elixir": return "#"
        case "javascript", "typescript", "tsx", "swift", "rust", "c", "cpp", "csharp", "java", "go", "php", "scss": return "//"
        case "sql", "lua", "haskell", "elm": return "--"
        default: return nil
        }
    }
    static func prepare(_ source: String, selection: NSRange, operation: Operation, indent: Int, prefix: String?) throws -> Edit? {
        let ns = source as NSString
        guard source.utf8.count <= 2_000_000, [2,4,8].contains(indent), selection.location >= 0, selection.length >= 0,
              selection.location <= ns.length, selection.length <= ns.length-selection.location,
              Range(selection,in:source) != nil else { throw CocoaError(.fileWriteUnknown) }
        let probe = NSRange(location: selection.location, length: max(0,selection.length-1))
        let range = ns.lineRange(for: probe)
        guard Range(range,in:source) != nil else { throw CocoaError(.fileWriteUnknown) }
        let block = ns.substring(with:range)
        var lines:[(String,String)] = []
        let b = block as NSString
        var pos = 0
        while pos < b.length {
            var start = 0, end = 0, contentEnd = 0
            b.getLineStart(&start,end:&end,contentsEnd:&contentEnd,for:NSRange(location:pos,length:0))
            guard end>pos else { break }
            lines.append((b.substring(with:NSRange(location:pos,length:contentEnd-pos)),b.substring(with:NSRange(location:contentEnd,length:end-contentEnd))))
            pos=end
        }
        if lines.isEmpty { lines=[("", "")] }
        let value:String
        let target:NSRange
        switch operation {
        case .duplicate:
            let terminator = lines.last?.1 ?? ""
            let separator = terminator.isEmpty ? (source.contains("\r\n") ? "\r\n" : "\n") : ""
            value=block+separator+block
            target=NSRange(location:range.location+block.utf16.count+separator.utf16.count,length:block.utf16.count)
        case .delete:
            value="";target=NSRange(location:range.location,length:0)
        case .indent, .outdent, .comment:
            let padding=String(repeating:" ",count:indent)
            let nonblank=lines.filter{!$0.0.trimmingCharacters(in:.whitespaces).isEmpty}
            if operation == .comment, prefix == nil {return nil}
            let uncomment = prefix.map{p in !nonblank.isEmpty && nonblank.allSatisfy{$0.0.drop(while:{$0==" " || $0=="\t"}).hasPrefix(p)}} ?? false
            value=lines.map{line,ending in
                switch operation {
                case .indent:return padding+line+ending
                case .outdent:
                    if line.hasPrefix("\t") {return String(line.dropFirst())+ending}
                    let spaces=line.prefix(while:{$0==" "}).count
                    return String(line.dropFirst(min(indent,spaces)))+ending
                case .comment:
                    guard let prefix,!line.trimmingCharacters(in:.whitespaces).isEmpty else{return line+ending}
                    let leading=line.prefix(while:{$0==" " || $0=="\t"})
                    let rest=line.dropFirst(leading.count)
                    if uncomment {
                        let stripped=rest.dropFirst(prefix.count)
                        return String(leading)+String(stripped.hasPrefix(" ") ? stripped.dropFirst():stripped)+ending
                    }
                    return String(leading)+prefix+" "+rest+ending
                default:return line+ending
                }
            }.joined()
            target=NSRange(location:range.location,length:value.utf16.count)
        }
        guard source.utf8.count-block.utf8.count+value.utf8.count<=2_000_000 else {throw CocoaError(.fileWriteOutOfSpace)}
        if Data(value.utf8)==Data(block.utf8){return nil}
        return Edit(range:range,replacement:value,selection:target)
    }
}
