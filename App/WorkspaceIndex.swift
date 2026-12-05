import Foundation
import SQLite3

/// Derived, disposable lexical index. Never stores full source or modifies the workspace.
enum WorkspaceIndex {
    struct Declaration: Sendable, Identifiable {
        let path: String
        let name: String
        let line: Int
        let language: String
        var id: String { path + ":" + String(line) + ":" + name }
    }
    struct Stats: Sendable {
        let files: Int
        let parsed: Int
        let reused: Int
        let removed: Int
        let limited: Bool
        let fts5: Bool
        let trigram: Bool
        let preparedStatements: Int
    }
    static func cacheURL() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PocketDevIndex-v3", isDirectory: true)
            .appendingPathComponent("symbols.sqlite")
    }
    private final class Database {
        let db: OpaquePointer
        private var statements: [String: OpaquePointer] = [:]
        private let reuseStatements: Bool
        private(set) var preparedStatements = 0
        var lastRowID: Int64 { sqlite3_last_insert_rowid(db) }
        init(_ url: URL, create: Bool, reuseStatements: Bool = true) throws {
            self.reuseStatements = reuseStatements
            var handle: OpaquePointer?
            if create {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            }
            let flags = create ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY
            guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let handle else {
                if let handle { sqlite3_close(handle) }
                throw CocoaError(.fileReadUnknown)
            }
            db = handle
            sqlite3_busy_timeout(db, 250)
        }
        deinit {
            for statement in statements.values { sqlite3_finalize(statement) }
            sqlite3_close(db)
        }
        private func error() -> NSError {
            NSError(domain: "PocketDev.Index", code: Int(sqlite3_errcode(db)),
                    userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
        @discardableResult
        func query(_ sql: String, _ args: [String] = []) throws -> [[String]] {
            // Cache only repetitive data mutations, not DDL or transaction statements.
            let cacheable = reuseStatements && (sql.hasPrefix("INSERT INTO ") || sql.hasPrefix("DELETE FROM ") && !args.isEmpty)
            let statement: OpaquePointer
            let cached: Bool
            if cacheable, let existing = statements[sql] {
                statement = existing; cached = true
            } else {
                var handle: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &handle, nil) == SQLITE_OK, let handle else {
                    if let handle { sqlite3_finalize(handle) }
                    throw error()
                }
                preparedStatements += 1
                statement = handle
                cached = cacheable && statements.count < 32
                if cached { statements[sql] = statement }
            }
            defer {
                if cached { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }
                else { sqlite3_finalize(statement) }
            }
            for (i, arg) in args.enumerated() {
                let status = arg.withCString {
                    sqlite3_bind_text(statement, Int32(i + 1), $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                }
                guard status == SQLITE_OK else { throw error() }
            }
            var rows: [[String]] = []
            while true {
                let status = sqlite3_step(statement)
                if status == SQLITE_DONE { return rows }
                guard status == SQLITE_ROW else { throw error() }
                rows.append((0..<sqlite3_column_count(statement)).map { i in
                    sqlite3_column_text(statement, i).map { String(cString: $0) } ?? ""
                })
            }
        }
    }

    static func refresh(root: URL, database: URL, reuseStatements: Bool = true) throws -> Stats {
        let root = root.resolvingSymlinksInPath().standardizedFileURL
        let db = try Database(database, create: true, reuseStatements: reuseStatements)
        try db.query("PRAGMA page_size=4096")
        try db.query("PRAGMA max_page_count=16384")
        try db.query("CREATE TABLE IF NOT EXISTS files(path TEXT PRIMARY KEY, stamp TEXT NOT NULL, truncated INTEGER NOT NULL)")
        try db.query("CREATE TABLE IF NOT EXISTS symbols(path TEXT NOT NULL, name TEXT NOT NULL, line INTEGER NOT NULL, language TEXT NOT NULL)")
        try db.query("CREATE INDEX IF NOT EXISTS symbol_prefix ON symbols(language,name,path)")
        try db.query("CREATE INDEX IF NOT EXISTS symbol_file ON symbols(path)")
        try db.query("CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)")
        let capabilities = IndexCapabilities.cached
        let mode = capabilities.trigram ? "trigram" : capabilities.fts5 ? "unicode61" : "none"
        try db.query("BEGIN IMMEDIATE")
        var committed = false
        defer { if !committed { _ = try? db.query("ROLLBACK") } }
        let previousRoot = try db.query("SELECT value FROM meta WHERE key='root'").first?.first
        let previousMode = try db.query("SELECT value FROM meta WHERE key='mode'").first?.first
        let previousLayout = try db.query("SELECT value FROM meta WHERE key='layout'").first?.first
        if previousRoot != root.path || previousMode != mode || previousLayout != "rowid-v3" {
            try db.query("DELETE FROM files")
            try db.query("DELETE FROM symbols")
            try db.query("DROP TABLE IF EXISTS symbol_fts")
        }
        if mode != "none" {
            // Only known constant tokenizer names are interpolated.
            try db.query("CREATE VIRTUAL TABLE IF NOT EXISTS symbol_fts USING fts5(name, path UNINDEXED, line UNINDEXED, language UNINDEXED, tokenize='\(mode)')")
        }
        if previousRoot != root.path { try db.query("INSERT OR REPLACE INTO meta VALUES ('root',?)", [root.path]) }
        if previousMode != mode { try db.query("INSERT OR REPLACE INTO meta VALUES ('mode',?)", [mode]) }
        if previousLayout != "rowid-v3" { try db.query("INSERT OR REPLACE INTO meta VALUES ('layout','rowid-v3')") }
        let old = Dictionary(uniqueKeysWithValues: try db.query("SELECT path,stamp,truncated FROM files").map { ($0[0], ($0[1], $0[2] == "1")) })
        func remove(_ path: String) throws {
            // FTS rowids correspond exactly to the indexed symbols rowids.
            if mode != "none" {
                try db.query("DELETE FROM symbol_fts WHERE rowid IN (SELECT rowid FROM symbols WHERE path=?)", [path])
            }
            try db.query("DELETE FROM symbols WHERE path=?", [path])
            try db.query("DELETE FROM files WHERE path=?", [path])
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            throw CocoaError(.fileReadUnknown)
        }
        let excluded = Set(["node_modules", "build", "target", "DerivedData", "__pycache__"])
        let prefix = root.path + "/"
        var seen = Set<String>()
        var visited = 0, bytes = 0, parsed = 0, reused = 0
        var limited = false
        for case let file as URL in entries {
            try Task.checkCancellation()
            visited += 1
            if visited > 10000 { limited = true; break }
            guard let values = try? file.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true || (values.isDirectory == true && excluded.contains(file.lastPathComponent)) {
                entries.skipDescendants()
                continue
            }
            let language = CodeIntelligence.Language.detect(file)
            guard values.isRegularFile == true, [.python,.javascript,.swift,.rust].contains(language),
                  let size = values.fileSize, size >= 0,
                  let date = values.contentModificationDate,
                  (try? WorkspaceFiles.safeFile(root: root, file: file)) == true else { continue }
            if size > 1_048_576 { limited = true; continue }
            if seen.count >= 512 || bytes + size > 32 * 1024 * 1024 { limited = true; break }
            let canonical = file.resolvingSymlinksInPath().standardizedFileURL.path
            guard canonical.hasPrefix(prefix) else { continue }
            let relative = String(canonical.dropFirst(prefix.count))
            guard !relative.contains("\u{0}"), !seen.contains(relative) else { continue }
            let stamp = String(size) + ":" + String(date.timeIntervalSinceReferenceDate)
            bytes += size
            if let previous = old[relative], previous.0 == stamp {
                if previous.1 { limited = true }
                seen.insert(relative); reused += 1; continue
            }
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            let data = try? handle.read(upToCount: 1_048_577)
            try? handle.close()
            guard let data, data.count <= 1_048_576, data.count == size,
                  !data.contains(0), let source = String(data: data, encoding: .utf8) else { continue }
            let declarations = CodeIntelligence.symbols(in: source, language: language)
            let truncated = declarations.count > 128 || declarations.contains { $0.name.utf8.count > 256 }
            if truncated { limited = true }
            if old[relative] != nil { try remove(relative) }
            for symbol in declarations.prefix(128) where symbol.name.utf8.count <= 256 {
                let fields = [relative, symbol.name, String(symbol.line), language.rawValue]
                try db.query("INSERT INTO symbols(path,name,line,language) VALUES (?,?,?,?)", fields)
                if mode != "none" {
                    let rowID = String(db.lastRowID)
                    try db.query("INSERT INTO symbol_fts(rowid,path,name,line,language) VALUES (?,?,?,?,?)", [rowID] + fields)
                }
            }
            try db.query("INSERT INTO files VALUES (?,?,?)", [relative, stamp, truncated ? "1" : "0"])
            seen.insert(relative); parsed += 1
        }
        let removed = old.keys.filter { !seen.contains($0) }
        for path in removed { try Task.checkCancellation(); try remove(path) }
        try Task.checkCancellation()
        try db.query("COMMIT")
        committed = true
        return Stats(files: seen.count, parsed: parsed, reused: reused, removed: removed.count, limited: limited, fts5: capabilities.fts5, trigram: capabilities.trigram, preparedStatements: db.preparedStatements)
    }

    static func completions(database: URL, prefix: String, language: CodeIntelligence.Language, excluding path: String) throws -> [String] {
        guard !prefix.isEmpty, prefix.utf8.count <= 512 else { return [] }
        let db = try Database(database, create: false)
        // Binary prefix bounds are indexable. substr also verifies the literal prefix.
        return try db.query("""
            SELECT DISTINCT name FROM symbols WHERE language=? AND name>=? AND name<? AND
            substr(name,1,length(?))=? AND path<>? AND name<>? ORDER BY name LIMIT 30
            """, [language.rawValue, prefix, prefix + "\u{10FFFF}", prefix, prefix, path, prefix]).map { $0[0] }
    }

    static func declarations(database: URL, query: String) throws -> [Declaration] {
        guard query.utf8.count <= 256 else { return [] }
        let db = try Database(database, create: false)
        let mode = try db.query("SELECT value FROM meta WHERE key='mode'").first?.first
        let ascii = query.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
        let rows: [[String]]
        if mode == "trigram", query.count >= 3, ascii {
            rows = try db.query("SELECT path,name,line,language FROM symbol_fts WHERE symbol_fts MATCH ? AND instr(lower(name),lower(?))>0 ORDER BY name,path,CAST(line AS INTEGER) LIMIT 200", ["\"" + query + "\"",query])
        } else {
            rows = try db.query("SELECT path,name,line,language FROM symbols WHERE instr(lower(name),lower(?))>0 OR ?='' ORDER BY name,path,line LIMIT 200", [query,query])
        }
        return rows.compactMap { row in
            guard let line = Int(row[2]), line > 0 else { return nil }
            return Declaration(path: row[0], name: row[1], line: line, language: row[3])
        }
    }
}

/// Serialize writes and reads, keeping SQLite work off the UI actor.
actor WorkspaceIndexService {
    static let shared = WorkspaceIndexService()
    func refresh(root: URL, database: URL) throws -> WorkspaceIndex.Stats {
        try WorkspaceIndex.refresh(root: root, database: database)
    }
    func completions(database: URL, prefix: String, language: CodeIntelligence.Language, excluding path: String) -> [String] {
        guard !Task.isCancelled else { return [] }
        return (try? WorkspaceIndex.completions(database: database, prefix: prefix, language: language, excluding: path)) ?? []
    }
    func declarations(database: URL, query: String) throws -> [WorkspaceIndex.Declaration] {
        try Task.checkCancellation()
        return try WorkspaceIndex.declarations(database: database, query: query)
    }
}
