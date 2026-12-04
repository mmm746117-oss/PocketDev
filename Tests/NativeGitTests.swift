#if NATIVE_GIT
import XCTest
@testable import PocketDev

final class NativeGitTests: XCTestCase {
    func testOfflineLifecycle() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let git = GitService(root: root)
        let initial = await git.run(.initialize)
        XCTAssertEqual(initial.status, 0, initial.output)
        let file = root.appendingPathComponent("main.py")
        try Data("print(42)\n".utf8).write(to: file)
        let status = await git.run(.status)
        XCTAssertEqual(status.status, 0, status.output)
        XCTAssertTrue(status.output.contains("main.py"))
        let invalid = await git.run(.stage("../outside"))
        XCTAssertNotEqual(invalid.status, 0)
        let staged = await git.run(.stage("main.py"))
        XCTAssertEqual(staged.status, 0, staged.output)
        let commit = await git.run(.commit(name: "PocketDev Test", email: "test@example.invalid", message: "Initial commit"))
        XCTAssertEqual(commit.status, 0, commit.output)
        let clean = await git.run(.status)
        XCTAssertEqual(clean.status, 0, clean.output)
        XCTAssertEqual(clean.output, "Working tree clean.")
        let empty = await git.run(.commit(name: "PocketDev Test", email: "test@example.invalid", message: "Empty"))
        XCTAssertNotEqual(empty.status, 0)
        try Data("print(43)\n".utf8).write(to: file)
        let secondStage = await git.run(.stage("main.py"))
        XCTAssertEqual(secondStage.status, 0, secondStage.output)
        let secondCommit = await git.run(.commit(name: "PocketDev Test", email: "test@example.invalid", message: "Second commit"))
        XCTAssertEqual(secondCommit.status, 0, secondCommit.output)
        XCTAssertNotEqual(commit.output, secondCommit.output)
    }
}
#endif
