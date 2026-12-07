import XCTest
@testable import PocketDev

final class WorkspaceTests: XCTestCase {
    func testNestedFolderCreationWithSeparateParent() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:root)}
        _=try WorkspaceFiles.createFolder(root:root,path:"parent")
        let child=try WorkspaceFiles.creationPath(parent:"parent",name:"  child  ")
        XCTAssertEqual(child,"parent/child")
        _=try WorkspaceFiles.createFolder(root:root,path:child)
        _=try WorkspaceFiles.createFolder(root:root,path:WorkspaceFiles.creationPath(parent:child,name:"deep"))
        let listing=try WorkspaceFiles.explorer(root:root)
        XCTAssertEqual(WorkspaceFiles.visibleEntries(listing.entries,expanded:["parent",child]).map(\.path),
                       ["parent","parent/child","parent/child/deep"])
        XCTAssertThrowsError(try WorkspaceFiles.createFolder(root:root,path:"parent/CHILD"))
        XCTAssertThrowsError(try WorkspaceFiles.creationPath(parent:"parent",name:"../escape"))
        XCTAssertThrowsError(try WorkspaceFiles.creationPath(parent:"parent",name:""))
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("alias"),withDestinationURL:root.appendingPathComponent("parent"))
        XCTAssertThrowsError(try WorkspaceFiles.createFolder(root:root,path:"alias/no"))
    }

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
    func testDuplicatePreservesBinarySourceAndRejectsConflicts() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let source = try WorkspaceFiles.create(root: root, path: "src/asset.bin")
        let bytes = Data([0, 255, 9, 0, 10])
        try bytes.write(to: source)
        XCTAssertEqual(WorkspaceFiles.suggestedCopyPath("src/asset.bin"), "src/asset copy.bin")
        let copy = try WorkspaceFiles.copyFile(root: root, path: "src/asset.bin", destination: "src/asset copy.bin")
        XCTAssertEqual(try Data(contentsOf: copy), bytes)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertThrowsError(try WorkspaceFiles.copyFile(root: root, path: "src/asset.bin", destination: "src/ASSET COPY.bin"))
        XCTAssertThrowsError(try WorkspaceFiles.copyFile(root: root, path: "src/asset.bin", destination: "../escape.bin"))
        try manager.createSymbolicLink(at: root.appendingPathComponent("linked"), withDestinationURL: source.deletingLastPathComponent())
        XCTAssertThrowsError(try WorkspaceFiles.copyFile(root: root, path: "linked/asset.bin", destination: "copy.bin"))
        XCTAssertThrowsError(try WorkspaceFiles.copyFile(root: root, path: "src/asset.bin", destination: "linked/copy.bin"))
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: source.deletingLastPathComponent().path).sorted(),
                       ["asset copy.bin", "asset.bin"])
    }

    func testMoveDirectoryRetargetsOpenPathsAndPreservesBytes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = try WorkspaceFiles.create(root: root, path: "src/nested/main.py")
        try Data("print(42)".utf8).write(to: source)
        let unrelated = try WorkspaceFiles.create(root: root, path: "src-other/main.py")
        _ = try WorkspaceFiles.createFolder(root: root, path: "archive")
        let alias = root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: root.appendingPathComponent("archive"))

        XCTAssertThrowsError(try WorkspaceFiles.moveEntry(root: root, path: "src", destination: "src/nested/child", directory: true))
        XCTAssertThrowsError(try WorkspaceFiles.moveEntry(root: root, path: "src", destination: "alias/src", directory: true))
        XCTAssertThrowsError(try WorkspaceFiles.moveEntry(root: root, path: "src", destination: "ARCHIVE", directory: true))
        XCTAssertThrowsError(try WorkspaceFiles.moveEntry(root: root, path: "src", destination: "missing/src", directory: true))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))

        let target = try WorkspaceFiles.moveEntry(root: root, path: "src", destination: "archive/src", directory: true)
        let original = root.appendingPathComponent("src", isDirectory: true)
        let remapped = WorkspaceFiles.relocatedURL(source, from: original, to: target, directory: true)
        XCTAssertEqual(remapped.path, target.appendingPathComponent("nested/main.py").path)
        XCTAssertEqual(try String(contentsOf: remapped, encoding: .utf8), "print(42)")
        XCTAssertEqual(WorkspaceFiles.relocatedURL(unrelated, from: original, to: target, directory: true), unrelated)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))

        let renamed = try WorkspaceFiles.renameEntry(root: root, path: "archive/src", newName: "code", directory: true)
        let renamedFile = renamed.appendingPathComponent("nested/main.py")
        XCTAssertEqual(try String(contentsOf: renamedFile, encoding: .utf8), "print(42)")
        let movedFile = try WorkspaceFiles.moveEntry(root: root, path: "archive/code/nested/main.py", destination: "main.py", directory: false)
        XCTAssertEqual(try String(contentsOf: movedFile, encoding: .utf8), "print(42)")
        XCTAssertThrowsError(try WorkspaceFiles.moveEntry(root: root, path: "main.py", destination: "../outside.py", directory: false))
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
