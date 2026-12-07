import XCTest
@testable import PocketDev

final class WorkspaceHardeningTests: XCTestCase {
    func testTrustAllowsEditingButRequiresConsentForExecutionAndSourceTransfer() throws {
        XCTAssertNoThrow(try WorkspaceTrust.restricted.require(.inspect))
        XCTAssertNoThrow(try WorkspaceTrust.restricted.require(.edit))
        for operation: WorkspaceTrust.Operation in [.runProjectCode, .transferSource, .runAgentTools] {
            XCTAssertThrowsError(try WorkspaceTrust.restricted.require(operation))
            XCTAssertNoThrow(try WorkspaceTrust.trusted.require(operation))
        }
    }

    func testNestedCreationIsScopedAndRejectsCollisionAndSymlink() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fs.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fs.removeItem(at: root) }
        let path = try WorkspaceFiles.creationPath(parent: "src", name: "lib/main.py")
        let source = try WorkspaceFiles.create(root: root, path: path)
        XCTAssertEqual(path, "src/lib/main.py")
        XCTAssertEqual(source.lastPathComponent, "main.py")
        XCTAssertFalse(fs.fileExists(atPath: root.appendingPathComponent("main.py").path))
        XCTAssertThrowsError(try WorkspaceFiles.creationPath(parent: "src", name: "../../main.py"))
        XCTAssertThrowsError(try WorkspaceFiles.create(root: root, path: "src/lib/MAIN.PY"))
        XCTAssertThrowsError(try WorkspaceFiles.create(root: root, path: "SRC/other.py"))
        let link = root.appendingPathComponent("link")
        try fs.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("src"))
        XCTAssertThrowsError(try WorkspaceFiles.create(root: root, path: "link/other.py"))
        XCTAssertThrowsError(try WorkspaceFiles.createFolder(root: root, path: "link/module"))
    }

    func testJSONValidationKeepsEscapedDataAndRejectsDoubleEscapedStructure() throws {
        let valid = #"{"literal":"\\n","newline":"\n"}"#
        XCTAssertNoThrow(try AgentEditSyntax.validateJSON(valid))
        XCTAssertThrowsError(try AgentEditSyntax.validateJSON(#"{\n"literal":"value"\n}"#))
        XCTAssertEqual(AgentEditSyntax.Language(path: "nested/ROOT.PY"), .python)
        XCTAssertNil(AgentEditSyntax.Language(path: "source.mjs"))
    }

    func testScalePresetsAndTouchBounds() {
        XCTAssertEqual(WorkspaceScale.extraCompact.step(-1), .extraCompact)
        XCTAssertEqual(WorkspaceScale.standard.step(1), .comfortable)
        XCTAssertEqual(WorkspaceScale.extraLarge.step(1), .extraLarge)
        let points = WorkspaceScale.allCases.map { $0.points(16) }
        XCTAssertEqual(points, points.sorted())
        XCTAssertEqual(WorkspaceScale.extraCompact.target(44), 44)
        XCTAssertEqual(WorkspaceScale.extraLarge.target(44), 66)
    }
}
