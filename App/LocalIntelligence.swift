import Foundation

/// Bounded, conservative Python source analysis. No imports or source execution.
enum LocalIntelligence {
    struct Location: Sendable, Equatable, Identifiable {
        let line: Int
        let column: Int
        let offset: Int
        var id: Int { offset }
    }
    struct Binding: Sendable, Equatable {
        let name: String
        let kind: String
        let type: String?
        let location: Location
        let scope: Int
    }
    struct Inspection: Sendable {
        let name: String
        let binding: Binding?
        let references: [Location]
        let limited: Bool
    }
    struct Completion: Sendable {
        let override: [String]?
        let preferred: [String]
    }
    private struct Token {
        let name: String
        let range: NSRange
        let location: Location
        let scope: Int
        let attribute: Bool
    }
    private struct Analysis {
        var parents: [Int?] = [nil]
        var bindings: [Binding] = []
        var tokens: [Token] = []
        var masked: [Bool]
        var lines: [(Int, Int)] = [(0,0)]
        var limited = false
        func resolve(_ name: String, _ scope: Int) -> Binding? {
            var next: Int? = scope
            while let s = next {
                let found = bindings.filter { $0.scope == s && $0.name == name }
                if found.count == 1 { return found[0] }
                if found.count > 1 { return nil }
                next = parents[s]
            }
            return nil
        }
        func visible(_ scope: Int, _ offset: Int) -> [String] {
            var next: Int? = scope
            var seen = Set<String>(), output: [String] = []
            while let s = next {
                for b in bindings.reversed() where b.scope == s && b.location.offset < offset {
                    if seen.insert(b.name).inserted { output.append(b.name) }
                }
                next = parents[s]
            }
            return output
        }
    }
    private static let identifier = try! NSRegularExpression(pattern: #"[A-Za-z_][A-Za-z0-9_]*"#)
    private static let definition = try! NSRegularExpression(pattern: #"^\s*(?:async\s+)?(def)\s+([A-Za-z_]\w*)\s*\(([^()]*)\)\s*(?:->\s*[^:]+)?\s*:"#)
    private static let assignment = try! NSRegularExpression(pattern: #"^\s*([A-Za-z_]\w*)\s*(?::\s*([A-Za-z_]\w*)(?:\[[^]]*\])?)?\s*=(?!=)"#)
    private static let parameter = try! NSRegularExpression(pattern: #"^\s*\*{0,2}([A-Za-z_]\w*)(?:\s*:\s*([A-Za-z_]\w*))?"#)
    private static let keywords = Set("False None True and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield".split(separator:" ").map(String.init))
    private static let members: [String:[String]] = [
        "str":["capitalize","casefold","count","encode","endswith","find","format","index","isalnum","isalpha","isdigit","join","lower","lstrip","replace","rsplit","rstrip","split","splitlines","startswith","strip","upper"],
        "list":["append","clear","copy","count","extend","index","insert","pop","remove","reverse","sort"],
        "dict":["clear","copy","fromkeys","get","items","keys","pop","popitem","setdefault","update","values"],
        "set":["add","clear","copy","difference","discard","intersection","pop","remove","union","update"],
        "tuple":["count","index"], "int":["as_integer_ratio","bit_count","bit_length","denominator","numerator","to_bytes"],
        "float":["as_integer_ratio","hex","is_integer"]
    ]
    private static func literal(_ value: String) -> String? {
        let v = value.trimmingCharacters(in:.whitespaces)
        if v == "True" || v == "False" { return "bool" }
        if Int(v) != nil { return "int" }
        if v.contains("."), Double(v) != nil { return "float" }
        if let first = v.first, v.count >= 2, (first == "'" || first == "\""), v.last == first,
           !v.dropFirst().dropLast().contains(first) { return "str" }
        // Only unambiguous empty collections; explicit annotations handle other cases.
        if v == "[]" { return "list" }
        if v == "{}" { return "dict" }
        if v == "()" { return "tuple" }
        return nil
    }
    private static func analyze(_ source: String) -> Analysis? {
        guard source.utf8.count <= 262_144 else { return nil }
        let original = source as NSString
        var units = Array(source.utf16)
        var masked = Array(repeating:false,count:units.count)
        var i = 0
        func hide(_ j: Int) { masked[j] = true; if units[j] != 10 && units[j] != 13 { units[j] = 32 } }
        while i < units.count {
            if Task.isCancelled { return nil }
            let c = units[i]
            if c == 35 {
                while i < units.count && units[i] != 10 && units[i] != 13 { hide(i); i += 1 }
            } else if c == 34 || c == 39 {
                let triple = i+2 < units.count && units[i+1] == c && units[i+2] == c
                let width = triple ? 3 : 1
                for _ in 0..<width { hide(i); i += 1 }
                while i < units.count {
                    if !triple && (units[i] == 10 || units[i] == 13) { break }
                    if units[i] == 92 {
                        hide(i); i += 1
                        if i < units.count { hide(i); i += 1 }
                    } else if units[i] == c && (!triple || (i+2 < units.count && units[i+1] == c && units[i+2] == c)) {
                        for _ in 0..<width { hide(i); i += 1 }
                        break
                    } else { hide(i); i += 1 }
                }
            } else { i += 1 }
        }
        let clean = String(decoding:units,as:UTF16.self) as NSString
        var a = Analysis(masked:masked)
        var stack: [(Int,Int)] = [(-1,0)]
        var pending: (Int,Int)?
        var offset = 0, line = 0
        while offset < original.length {
            if Task.isCancelled { return nil }
            if line >= 8000 || a.tokens.count >= 12000 || a.bindings.count >= 1500 { a.limited = true; break }
            line += 1
            let range = original.lineRange(for:NSRange(location:offset,length:0))
            let raw = original.substring(with:range).trimmingCharacters(in:.newlines)
            let text = clean.substring(with:range).trimmingCharacters(in:.newlines)
            let ns = text as NSString, whole = NSRange(location:0,length:ns.length)
            var indent = 0
            for c in text.prefix(while:{$0 == " " || $0 == "\t"}) { indent += c == "\t" ? 8-indent%8 : 1 }
            if !text.trimmingCharacters(in:.whitespaces).isEmpty {
                while stack.count > 1 && indent <= stack.last!.0 { stack.removeLast() }
                if let p = pending, indent > p.0 { stack.append(p) }
                pending = nil
            }
            let scope = stack.last!.1
            a.lines.append((offset,scope))
            func loc(_ pos:Int) -> Location { Location(line:line,column:pos+1,offset:offset+pos) }
            func part(_ m:NSTextCheckingResult,_ k:Int) -> String? {
                let q = m.range(at:k)
                return q.location == NSNotFound ? nil : ns.substring(with:q)
            }
            var parameterRange: NSRange?, child: Int?
            if let m = definition.firstMatch(in:text,range:whole), let name = part(m,2) {
                a.bindings.append(Binding(name:name,kind:"function",type:nil,location:loc(m.range(at:2).location),scope:scope))
                let next = a.parents.count
                a.parents.append(scope); pending = (indent,next); child = next
                let pr = m.range(at:3)
                parameterRange = pr
                var position = pr.location
                for value in ns.substring(with:pr).components(separatedBy:",") {
                    if a.bindings.count >= 1500 { a.limited = true; break }
                    let v = value as NSString
                    if let pm = parameter.firstMatch(in:value,range:NSRange(location:0,length:v.length)) {
                        let annotation = pm.range(at:2)
                        a.bindings.append(Binding(name:v.substring(with:pm.range(at:1)),kind:"parameter",
                            type:annotation.location == NSNotFound ? nil : v.substring(with:annotation),
                            location:loc(position+pm.range(at:1).location),scope:next))
                    }
                    position += v.length+1
                }
            } else if let m = assignment.firstMatch(in:text,range:whole), let name = part(m,1) {
                let rest = (raw as NSString).substring(from:NSMaxRange(m.range))
                a.bindings.append(Binding(name:name,kind:"variable",type:part(m,2) ?? literal(rest),location:loc(m.range(at:1).location),scope:scope))
            }
            for m in identifier.matches(in:text,range:whole) {
                if a.tokens.count >= 12000 { a.limited = true; break }
                let name = ns.substring(with:m.range)
                if keywords.contains(name) { continue }
                var p = m.range.location-1
                while p >= 0 && ns.character(at:p) == 32 { p -= 1 }
                let tokenScope = parameterRange.map { NSLocationInRange(m.range.location,$0) } == true ? (child ?? scope) : scope
                a.tokens.append(Token(name:name,range:NSRange(location:offset+m.range.location,length:m.range.length),location:loc(m.range.location),scope:tokenScope,attribute:p >= 0 && ns.character(at:p) == 46))
            }
            offset = NSMaxRange(range)
        }
        return a
    }
    static func completion(source:String,cursor:Int,prefix:String,language:CodeIntelligence.Language) -> Completion {
        guard language == .python, let a = analyze(source), cursor >= 0, cursor <= a.masked.count else { return Completion(override:nil,preferred:[]) }
        if cursor > 0 && a.masked[cursor-1] { return Completion(override:[],preferred:[]) }
        let ns = source as NSString, start = cursor-prefix.utf16.count
        guard start >= 0 else { return Completion(override:nil,preferred:[]) }
        if start > 0 && ns.character(at:start-1) == 46 {
            if let receiver = a.tokens.last(where:{NSMaxRange($0.range) == start-1 && !$0.attribute}),
               let binding = a.resolve(receiver.name,receiver.scope), binding.location.offset < cursor,
               let type = binding.type, let options = members[type] {
                return Completion(override:options.filter{$0.hasPrefix(prefix) && $0 != prefix},preferred:[])
            }
            return Completion(override:[],preferred:[])
        }
        let scope = a.lines.last(where:{$0.0 <= cursor})?.1 ?? 0
        return Completion(override:nil,preferred:a.visible(scope,cursor).filter{$0.hasPrefix(prefix) && $0 != prefix})
    }
    static func inspect(source:String,cursor:Int,language:CodeIntelligence.Language) -> Inspection? {
        guard language == .python, let a = analyze(source), cursor >= 0, cursor <= a.masked.count,
              let token = a.tokens.first(where:{NSLocationInRange(cursor,$0.range) || NSMaxRange($0.range) == cursor}) else { return nil }
        let binding = token.attribute ? nil : a.resolve(token.name,token.scope)
        let refs = binding.map { b in Array(a.tokens.lazy.filter{!$0.attribute && $0.name == b.name && a.resolve($0.name,$0.scope) == b}.prefix(200).map(\.location)) } ?? []
        return Inspection(name:token.name,binding:binding,references:refs,limited:a.limited || refs.count == 200)
    }
    static func dotAtCursor(_ source:String,cursor:Int) -> Bool {
        let s = source as NSString
        return cursor > 0 && cursor <= s.length && s.character(at:cursor-1) == 46
    }
}
