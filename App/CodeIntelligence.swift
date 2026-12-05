import Foundation

enum CodeIntelligence {
    enum Language: String, Sendable {
        case python, javascript, swift, rust, c, cpp, html, css, json, plain
        static func detect(_ url: URL) -> Self {
            switch url.pathExtension.lowercased() {
            case "py": return .python
            case "js", "mjs", "cjs": return .javascript
            case "swift": return .swift
            case "rs": return .rust
            case "c", "h": return .c
            case "cpp", "cc", "hpp": return .cpp
            case "html", "htm": return .html
            case "css": return .css
            case "json": return .json
            default: return .plain
            }
        }
    }
    struct Symbol: Sendable, Equatable {
        let name: String
        let line: Int
    }
    static func symbols(in source: String, language: Language) -> [Symbol] {
        guard source.utf8.count <= 1_048_576 else { return [] }
        let pattern: String
        switch language {
        case .python: pattern = #"^\s*(?:async\s+)?(?:def|class)\s+([A-Za-z_]\w*)"#
        case .javascript: pattern = #"^\s*(?:export\s+)?(?:default\s+)?(?:async\s+)?(?:function|class|const|let|var)\s+([A-Za-z_$][\w$]*)"#
        case .swift: pattern = #"^\s*(?:(?:public|private|internal|static|final|open|async)\s+)*(?:func|class|struct|enum|protocol|let|var)\s+([A-Za-z_]\w*)"#
        case .rust: pattern = #"^\s*(?:pub\s+)?(?:async\s+)?(?:fn|struct|enum|trait|const)\s+([A-Za-z_]\w*)"#
        default: return []
        }
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var result: [Symbol] = []
        var index = 0
        source.enumerateLines { line, stop in
            index += 1
            if Task.isCancelled || result.count >= 2000 { stop = true; return }
            if let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(match.range(at: 1), in: line) {
                result.append(Symbol(name: String(line[range]), line: index))
            }
        }
        return result
    }
    static func completions(prefix: String, symbols: [Symbol], language: Language, workspace: [String] = []) -> [String] {
        guard !prefix.isEmpty, prefix.count <= 128 else { return [] }
        let keywords: [String]
        switch language {
        case .python: keywords = ["def","class","import","from","return","print","for","while","if","elif","else","try","except","with","async","await","yield"]
        case .javascript: keywords = ["const","let","var","function","class","return","import","export","async","await","console","require","throw","try","catch"]
        case .swift: keywords = ["func","struct","class","enum","protocol","import","let","var","guard","return","async","await","throws"]
        case .rust: keywords = ["fn","struct","enum","trait","impl","let","mut","pub","use","match","return","async","await"]
        default: keywords = []
        }
        var seen = Set<String>()
        let ranked = symbols.map(\.name).sorted() + workspace.sorted() + keywords.sorted()
        return Array(ranked.filter { $0.hasPrefix(prefix) && $0 != prefix && seen.insert($0).inserted }.prefix(30))
    }
}
