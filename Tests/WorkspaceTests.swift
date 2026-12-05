import XCTest
@testable import PocketDev

final class WorkspaceTests: XCTestCase {
    func testExplorerFoldersAndSafeOperations() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:root)}
        _=try WorkspaceFiles.create(root:root,path:"src/main.py")
        _=try WorkspaceFiles.createFolder(root:root,path:"empty")
        _=try WorkspaceFiles.create(root:root,path:"readme.txt")
        let listing=try WorkspaceFiles.explorer(root:root)
        XCTAssertEqual(WorkspaceFiles.visibleEntries(listing.entries,expanded:[]).map(\.path),["empty","src","readme.txt"])
        XCTAssertEqual(WorkspaceFiles.visibleEntries(listing.entries,expanded:["src"]).map(\.path),["empty","src","src/main.py","readme.txt"])
        XCTAssertThrowsError(try WorkspaceFiles.removeEntry(root:root,path:"src",directory:true))
        XCTAssertThrowsError(try WorkspaceFiles.renameFile(root:root,path:"src/main.py",newName:"../escape"))
        let moved=try WorkspaceFiles.renameFile(root:root,path:"src/main.py",newName:"app.py")
        XCTAssertEqual(moved.lastPathComponent,"app.py")
        try WorkspaceFiles.removeEntry(root:root,path:"empty",directory:true)
        XCTAssertThrowsError(try WorkspaceFiles.removeEntry(root:root,path:"../escape",directory:false))
        XCTAssertEqual(try WorkspaceFiles.explorer(root:root).files.count,2)
    }
    func testWorkspaceAndCommands() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try WorkspaceFiles.create(root: root, path: "src/main.txt")
        try "alpha".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(try WorkspaceFiles.list(root: root), [file])
        XCTAssertThrowsError(try WorkspaceFiles.create(root: root, path: "../escape"))
        XCTAssertThrowsError(try WorkspaceFiles.create(root: root, path: "src/main.txt"))
        var commands = LocalCommands(root: root)
        XCTAssertEqual(try commands.run("cd src"), "")
        XCTAssertEqual(try commands.run("pwd"), "/src")
        XCTAssertEqual(try commands.run("cat main.txt"), "alpha")
        XCTAssertThrowsError(try commands.run("cd ../../.."))
        XCTAssertThrowsError(try commands.run("unknown"))
        XCTAssertEqual(try commands.run("cd /"), "")
        XCTAssertEqual(try commands.run("pwd"), "/")
        let link = root.appendingPathComponent("outside")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.deletingLastPathComponent())
        XCTAssertThrowsError(try commands.run("ls outside"))
        XCTAssertThrowsError(try WorkspaceFiles.create(root: root, path: "outside/escape.txt"))
    }
}
