import Foundation
import SQLite3

enum IndexCapabilities {
    struct Report: Sendable {
        let version: String
        let fts5: Bool
        let trigram: Bool
    }
    // SQLite capabilities are immutable for the lifetime of the process.
    static let cached = probe()
    static func probe() -> Report {
        let version = String(cString: sqlite3_libversion())
        var db: OpaquePointer?
        let status = sqlite3_open(":memory:", &db)
        defer { if let db { sqlite3_close(db) } }
        guard status == SQLITE_OK, let db else {
            return Report(version: version, fts5: false, trigram: false)
        }
        func execute(_ sql: String) -> Bool {
            sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
        }
        func matches(_ sql: String) -> Bool {
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_ROW else { return false }
            return sqlite3_column_int(statement, 0) == 1
        }
        let fts = execute("CREATE VIRTUAL TABLE words USING fts5(body)") &&
            execute("INSERT INTO words VALUES ('hello world')") &&
            matches("SELECT count(*) FROM words WHERE words MATCH 'hello'")
        let trigram = fts && execute("CREATE VIRTUAL TABLE fragments USING fts5(body, tokenize='trigram')") &&
            execute("INSERT INTO fragments VALUES ('calculate_area')") &&
            matches("SELECT count(*) FROM fragments WHERE fragments MATCH 'culate'")
        return Report(version: version, fts5: fts, trigram: trigram)
    }
}
