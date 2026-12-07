import XCTest
@testable import PocketDev

final class WorkspaceTaskFileTests: XCTestCase {
    private let manifest = #"{"version":1,"tasks":[{"id":"check-config","name":"Check configuration","kind":"validate_json","path":"config.json"}]}"#

    func testStrictVersionAndTaskAuthorization() throws {
        let definitions = try WorkspaceTaskFile.parse(manifest)
        XCTAssertEqual(definitions.map(\.id), ["check-config"])
        XCTAssertEqual(definitions.first?.step.kind, .validateJSON)
        XCTAssertThrowsError(try WorkspaceTaskFile.parse(manifest.replacingOccurrences(of: #""version":1"#, with: #""version":true"#)))
        XCTAssertThrowsError(try WorkspaceTaskFile.parse(manifest.replacingOccurrences(of: #""version":1"#, with: #""version":2"#)))
        XCTAssertThrowsError(try WorkspaceTaskFile.parse(manifest.replacingOccurrences(of: "config.json", with: "../config.json")))
        XCTAssertThrowsError(try WorkspaceTaskFile.parse(manifest.replacingOccurrences(of: "config.json", with: "src/.env")))
        XCTAssertThrowsError(try WorkspaceTaskFile.parse(manifest.replacingOccurrences(of: "config.json", with: "main.py")))
        XCTAssertThrowsError(try WorkspaceTaskFile.parse(manifest.replacingOccurrences(of: "validate_json", with: "shell")))
        XCTAssertThrowsError(try WorkspaceTaskFile.parse(#"{"version":1,"tasks":[{"id":"task","name":"A","kind":"check_python","path":"app.py"},{"id":"TASK","name":"B","kind":"run_python","path":"app.py"}]}"#))
    }

    func testStarterCreatesAnExecutableValidationTaskAndPreservesExistingFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        XCTAssertThrowsError(try WorkspaceTaskFile.load(root: root)) { error in
            guard case WorkspaceTaskFile.Failure.missing = error else {
                return XCTFail("Expected a missing task file")
            }
        }
        let file = try WorkspaceTaskFile.createStarter(root: root)
        let catalog = try WorkspaceTaskFile.load(root: root)
        let task = try XCTUnwrap(catalog.tasks.first)
        let review = try WorkspaceTaskFile.review(task, catalog: catalog, root: root)
        XCTAssertTrue(AgentTasks.validateJSON(task.step, source: review.source).passed)
        XCTAssertThrowsError(try WorkspaceTaskFile.createStarter(root: root))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), catalog.source)
    }

    func testReviewBatchRefusesDuplicateOrUnavailableEntries() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let manifest = #"{"version":1,"tasks":[{"id":"a","name":"A","kind":"validate_json","path":"a.json"},{"id":"b","name":"B","kind":"validate_json","path":"b.json"}]}"#
        try Data(manifest.utf8).write(to: root.appendingPathComponent(WorkspaceTaskFile.path))
        let a = root.appendingPathComponent("a.json"), b = root.appendingPathComponent("b.json")
        try Data("true".utf8).write(to: a)
        let catalog = try WorkspaceTaskFile.load(root: root)
        XCTAssertThrowsError(try WorkspaceTaskFile.review(catalog.tasks, catalog: catalog, root: root))
        XCTAssertThrowsError(try WorkspaceTaskFile.review([catalog.tasks[0], catalog.tasks[0]], catalog: catalog, root: root))
        try Data("false".utf8).write(to: b)
        let reviewed = try WorkspaceTaskFile.review(catalog.tasks, catalog: catalog, root: root)
        XCTAssertEqual(reviewed.map { $0.definition.id }, ["a", "b"])
        XCTAssertEqual(reviewed.map(\.source), ["true", "false"])
        try Data("null".utf8).write(to: b)
        XCTAssertThrowsError(try WorkspaceTaskFile.verify(reviewed[1], root: root))
    }

    func testSavedReviewRejectsManifestAndDiskChanges() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let manifestFile = try WorkspaceFiles.create(root: root, path: WorkspaceTaskFile.path)
        let config = try WorkspaceFiles.create(root: root, path: "config.json")
        try Data(manifest.utf8).write(to: manifestFile)
        try Data(#"{"test":true}"#.utf8).write(to: config)

        let catalog = try WorkspaceTaskFile.load(root: root)
        let task = try XCTUnwrap(catalog.tasks.first)
        let review = try WorkspaceTaskFile.review(task, catalog: catalog, root: root)
        try WorkspaceTaskFile.verify(review, root: root)
        XCTAssertTrue(AgentTasks.validateJSON(task.step, source: review.source).passed)
        try Data("{".utf8).write(to: config)
        XCTAssertThrowsError(try WorkspaceTaskFile.verify(review, root: root))
        XCTAssertFalse(AgentTasks.validateJSON(task.step, source: "{").passed)

        try Data((manifest + "\n").utf8).write(to: manifestFile)
        XCTAssertThrowsError(try WorkspaceTaskFile.review(task, catalog: catalog, root: root))
        let current = try WorkspaceTaskFile.load(root: root)
        try FileManager.default.removeItem(at: config)
        let alternate = try WorkspaceFiles.create(root: root, path: "other.json")
        try FileManager.default.createSymbolicLink(at: config, withDestinationURL: alternate)
        XCTAssertThrowsError(try WorkspaceTaskFile.review(task, catalog: current, root: root))
    }
}
