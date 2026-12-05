import XCTest
@testable import PocketDev

final class WorkspaceIndexTests: XCTestCase {
    private func fixture(_ body: (URL, URL) throws -> Void) throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = temporary.appendingPathComponent("workspace")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try body(root, temporary.appendingPathComponent("cache/symbols.sqlite"))
    }

    func testPersistentIncrementalIndexAndRanking() throws {
        try fixture { root, db in
            let a = try WorkspaceFiles.create(root: root, path: "a.py")
            let b = try WorkspaceFiles.create(root: root, path: "nested/b.py")
            let js = try WorkspaceFiles.create(root: root, path: "mixed.js")
            let ignored = try WorkspaceFiles.create(root: root, path: "node_modules/ignored.py")
            try Data("# header\r\ndef process(): pass\r\n".utf8).write(to: a)
            try Data("def project(): pass\n".utf8).write(to: b)
            try Data("function promise() {}".utf8).write(to: js)
            try Data("def prohibited(): pass".utf8).write(to: ignored)
            try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("alias.py"), withDestinationURL: a)
            let initial = try WorkspaceIndex.refresh(root: root, database: db)
            XCTAssertEqual(initial.parsed, 3)
            XCTAssertEqual(initial.reused, 0)
            let start = Date()
            let warm = try WorkspaceIndex.refresh(root: root, database: db)
            print("Unchanged index: \(Date().timeIntervalSince(start)*1000) ms; FTS5=\(warm.fts5), trigram=\(warm.trigram)")
            XCTAssertEqual(warm.parsed, 0)
            XCTAssertEqual(warm.reused, 3)
            XCTAssertEqual(try WorkspaceIndex.completions(database: db, prefix: "pr", language: .python, excluding: "a.py"), ["project"])
            let matches = try WorkspaceIndex.declarations(database: db, query: "CESS")
            XCTAssertEqual(matches.map(\.name), ["process"])
            XCTAssertEqual(matches.map(\.line), [2])
            XCTAssertEqual(matches.map(\.path), ["a.py"])
            XCTAssertEqual(try WorkspaceIndex.declarations(database: db, query: "%' OR 1=1 --").count, 0)
            XCTAssertEqual(CodeIntelligence.completions(prefix: "pr", symbols: [.init(name: "process", line: 2)], language: .python, workspace: ["project", "process"]), ["process", "project", "print"])
            try Data("def updated(): pass".utf8).write(to: a, options: .atomic)
            try FileManager.default.removeItem(at: b)
            let updated = try WorkspaceIndex.refresh(root: root, database: db)
            XCTAssertEqual(updated.parsed, 1)
            XCTAssertEqual(updated.removed, 1)
            XCTAssertEqual(try WorkspaceIndex.declarations(database: db, query: "").map(\.name), ["promise", "updated"])
        }
    }

    func testPreparedStatementBenchmarkAndRowIDUpdates() throws {
        try fixture { root, db in
            let alternate = db.deletingLastPathComponent().appendingPathComponent("uncached.sqlite")
            for i in 0..<48 {
                let url = try WorkspaceFiles.create(root:root,path:"file\(i).py")
                let source = (0..<64).map { "def symbol_\(i)_\($0)(): pass" }.joined(separator:"\n")
                try Data(source.utf8).write(to:url)
            }
            // Warm capability probe, then compare same fixture and schema in fresh DBs.
            _ = IndexCapabilities.cached
            let startA = Date()
            let uncached = try WorkspaceIndex.refresh(root:root,database:alternate,reuseStatements:false)
            let oldMS = Date().timeIntervalSince(startA)*1000
            let startB = Date()
            let cached = try WorkspaceIndex.refresh(root:root,database:db)
            let newMS = Date().timeIntervalSince(startB)*1000
            print("INDEX_BENCHMARK files=48 symbols=3072 uncached_ms=\(oldMS) cached_ms=\(newMS) uncached_prepares=\(uncached.preparedStatements) cached_prepares=\(cached.preparedStatements)")
            XCTAssertEqual(cached.parsed,48)
            XCTAssertEqual(uncached.parsed,cached.parsed)
            XCTAssertLessThan(cached.preparedStatements,uncached.preparedStatements/10)
            let query = "symbol_12_"
            let a = try WorkspaceIndex.declarations(database:alternate,query:query).map(\.id)
            let b = try WorkspaceIndex.declarations(database:db,query:query).map(\.id)
            XCTAssertEqual(a,b)
            XCTAssertEqual(b.count,64)
            let changed = root.appendingPathComponent("file12.py")
            try Data("def unique_replacement(): pass".utf8).write(to:changed,options:.atomic)
            try FileManager.default.removeItem(at:root.appendingPathComponent("file13.py"))
            let refreshed = try WorkspaceIndex.refresh(root:root,database:db)
            XCTAssertEqual(refreshed.parsed,1)
            XCTAssertEqual(refreshed.removed,1)
            XCTAssertTrue(try WorkspaceIndex.declarations(database:db,query:query).isEmpty)
            XCTAssertTrue(try WorkspaceIndex.declarations(database:db,query:"symbol_13_").isEmpty)
            XCTAssertEqual(try WorkspaceIndex.declarations(database:db,query:"replacement").map(\.name),["unique_replacement"])
            XCTAssertEqual(try WorkspaceIndex.declarations(database:db,query:"symbol_14_").count,64)
        }
    }
    func testLimitsPersistAcrossUnchangedRefresh() throws {
        try fixture { root, db in
            let a = try WorkspaceFiles.create(root: root, path: "many.py")
            let source = (0..<150).map { "def symbol_\($0)(): pass" }.joined(separator: "\n")
            try Data(source.utf8).write(to: a)
            let first = try WorkspaceIndex.refresh(root: root, database: db)
            XCTAssertTrue(first.limited)
            XCTAssertEqual(try WorkspaceIndex.declarations(database: db, query: "symbol_").count, 128)
            let warm = try WorkspaceIndex.refresh(root: root, database: db)
            XCTAssertTrue(warm.limited)
            XCTAssertEqual(warm.reused, 1)
            XCTAssertEqual(warm.parsed, 0)
        }
    }
}
