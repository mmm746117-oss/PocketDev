import Foundation

/// Local lexical suggestions only. No network access or automatic attachment.
enum AgentRetrieval {
    struct Suggestion: Identifiable, Sendable {
        let path: String
        let score: Int
        let matched: [String]
        var id: String { path }
    }
    struct Result: Sendable {
        let suggestions: [Suggestion]
        let scanned: Int
        let skipped: Int
        let limited: Bool
    }
    private static let stop: Set<String> = ["the","and","for","with","this","that","from","into","please","could","should","would","have","make","fix","add","file","code","project","need","want","what","how","can","you","are","not","all","use","using","change","update"]
    static func terms(_ prompt: String) -> [String] {
        let words = prompt.prefix(4096).lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "_" }
        var seen = Set<String>()
        return Array(words.map(String.init).filter { $0.count >= 3 && $0.count <= 64 && !stop.contains($0) && seen.insert($0).inserted }.prefix(12))
    }
    static func suggest(root: URL, paths: [String], prompt: String, excluded: Set<String>) throws -> Result {
        let tokens = terms(prompt)
        guard !tokens.isEmpty else { return .init(suggestions:[],scanned:0,skipped:0,limited:false) }
        let denied = Set(excluded.map { $0.lowercased() })
        var seen = Set<String>()
        let candidates = paths.prefix(20000).filter { AgentContext.validPath($0) && !denied.contains($0.lowercased()) && seen.insert($0.lowercased()).inserted }
        func pathScore(_ path: String) -> Int {
            let p = path.lowercased()
            return tokens.reduce(0) { $0 + (p.contains($1) ? 8 : 0) }
        }
        let ranked = candidates.map { ($0,pathScore($0)) }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        var found: [Suggestion] = [], scanned = 0, skipped = 0, bytes = 0
        var limited = paths.count > 20000 || ranked.count > 256
        let start = ProcessInfo.processInfo.systemUptime
        for (path,baseScore) in ranked.prefix(256) {
            try Task.checkCancellation()
            if ProcessInfo.processInfo.systemUptime-start > 3 || bytes >= 4*1024*1024 { limited=true;break }
            guard let snapshot = try? AgentContext.read(root:root,path:path) else { skipped+=1;continue }
            guard snapshot.text.utf8.count <= 4*1024*1024-bytes else { limited=true;break }
            bytes += snapshot.text.utf8.count; scanned += 1
            let body = snapshot.text.lowercased(), name = path.lowercased()
            let matches = tokens.filter { name.contains($0) || body.contains($0) }
            let score = baseScore + tokens.reduce(0) { $0 + (body.contains($1) ? 2 : 0) }
            if score > 0 { found.append(.init(path:path,score:score,matched:matches)) }
        }
        return .init(suggestions:Array(found.sorted { $0.score == $1.score ? $0.path < $1.path : $0.score > $1.score }.prefix(20)),scanned:scanned,skipped:skipped,limited:limited)
    }
}
