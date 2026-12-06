import Foundation

enum EditorFind {
    struct Options: Sendable, Equatable {
        var caseSensitive = false
        var wholeWord = false
        var regex = false
    }
    struct Hit: Sendable, Equatable, Identifiable {
        let range: NSRange
        let line: Int
        let preview: String
        var id: Int { range.location }
    }
    struct Result: Sendable {
        let hits: [Hit]
        let limited: Bool
    }
    enum Failure: LocalizedError {
        case limit, invalidPattern, interrupted, stale, incomplete
        var errorDescription: String? {
            switch self {
            case .limit: return "Search or replacement exceeds the editor limits."
            case .invalidPattern: return "Invalid regular expression."
            case .interrupted: return "Search cancelled or exceeded its time budget."
            case .stale: return "The file changed after the search. Search again."
            case .incomplete: return "Too many matches. Narrow the search before replacing all."
            }
        }
    }
    static let maxSource = 2_000_000
    static let maxHits = 2000
    private static func expression(_ query: String, _ options: Options) throws -> NSRegularExpression {
        guard !query.isEmpty, query.utf8.count <= 512 else { throw Failure.limit }
        let escaped = options.regex ? query : NSRegularExpression.escapedPattern(for: query)
        let pattern = options.wholeWord ? "(?<![\\p{L}\\p{N}_])(?:" + escaped + ")(?![\\p{L}\\p{N}_])" : escaped
        do { return try NSRegularExpression(pattern: pattern, options: options.caseSensitive ? [] : [.caseInsensitive]) }
        catch { throw Failure.invalidPattern }
    }
    private static func collect(_ source: String, _ query: String, _ options: Options) throws -> ([NSTextCheckingResult], Bool, NSRegularExpression) {
        guard source.utf8.count <= (options.regex ? 262144 : maxSource) else { throw Failure.limit }
        let re = try expression(query, options)
        let start = ProcessInfo.processInfo.systemUptime
        var hits: [NSTextCheckingResult] = []
        var limited = false, interrupted = false
        re.enumerateMatches(in: source, options: [.reportProgress], range: NSRange(location: 0, length: source.utf16.count)) { match, _, stop in
            if Task.isCancelled || ProcessInfo.processInfo.systemUptime - start > 0.5 {
                interrupted = true; stop.pointee = true; return
            }
            guard let match, match.range.length > 0, Range(match.range, in: source) != nil else { return }
            if hits.count >= maxHits { limited = true; stop.pointee = true; return }
            hits.append(match)
        }
        if interrupted { throw Failure.interrupted }
        return (hits, limited, re)
    }
    static func search(_ source: String, query: String, options: Options) throws -> Result {
        let (matches, limited, _) = try collect(source, query, options)
        let ns = source as NSString
        var line = 1, start = 0
        var hits: [Hit] = []
        for match in matches {
            try Task.checkCancellation()
            while start < match.range.location {
                let end = NSMaxRange(ns.lineRange(for: NSRange(location:start,length:0)))
                if end > match.range.location || end <= start { break }
                start = end; line += 1
            }
            let lineRange = ns.lineRange(for: NSRange(location:match.range.location,length:0))
            let clipped = NSRange(location:lineRange.location,length:min(lineRange.length,240))
            let preview = ns.substring(with:clipped).trimmingCharacters(in:.newlines)
            hits.append(Hit(range:match.range,line:line,preview:preview))
        }
        return Result(hits:hits,limited:limited)
    }
    static func replace(_ source: String, query: String, options: Options, replacement: String, only: NSRange? = nil, selectedRanges: Set<NSRange>? = nil) throws -> String {
        guard replacement.utf8.count <= 16384 else { throw Failure.limit }
        let (matches, limited, expression) = try collect(source, query, options)
        guard only == nil || selectedRanges == nil else { throw Failure.stale }
        if only == nil && selectedRanges == nil && limited { throw Failure.incomplete }
        let requested = selectedRanges ?? only.map { Set([$0]) }
        if let requested, requested.isEmpty { throw Failure.stale }
        let selected = requested.map { ranges in matches.filter { ranges.contains($0.range) } } ?? matches
        if let requested, selected.count != requested.count { throw Failure.stale }
        let output = NSMutableString(string:source)
        for match in selected.reversed() {
            try Task.checkCancellation()
            let value = options.regex ? expression.replacementString(for:match,in:source,offset:0,template:replacement) : replacement
            guard value.utf8.count <= maxSource, output.length - match.range.length + value.utf16.count <= maxSource else { throw Failure.limit }
            output.replaceCharacters(in:match.range,with:value)
        }
        let result = output as String
        guard result.utf8.count <= maxSource else { throw Failure.limit }
        return result
    }
    static func position(_ source: String, offset: Int) -> (line: Int, column: Int) {
        let ns = source as NSString
        let target = max(0,min(offset,ns.length))
        var start = 0, line = 1
        while start < target {
            let end = NSMaxRange(ns.lineRange(for:NSRange(location:start,length:0)))
            if end > target || end <= start { break }
            // End of a non-terminated final line is not the start of a new line.
            if end == ns.length, end > 0, ![10,13,0x2028,0x2029,0x85].contains(Int(ns.character(at:end-1))) { break }
            start = end; line += 1
        }
        return (line,target-start+1)
    }
    static func lineOffset(_ source: String, line: Int) -> Int? {
        guard line > 0 else { return nil }
        let ns = source as NSString
        var start = 0
        for _ in 1..<line {
            guard start < ns.length else { return nil }
            let end = NSMaxRange(ns.lineRange(for:NSRange(location:start,length:0)))
            guard end > start, end < ns.length || [10,13,0x2028,0x2029,0x85].contains(Int(ns.character(at:end-1))) else { return nil }
            start = end
        }
        return start
    }
}
