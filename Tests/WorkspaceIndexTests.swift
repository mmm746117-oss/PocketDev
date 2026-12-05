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
