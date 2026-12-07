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
