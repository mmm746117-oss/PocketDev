import XCTest
@testable import PocketDev

final class WorkspaceTrashTests: XCTestCase {
    private func fixture() throws -> (container: URL, project: URL, trash: URL) {
        let container = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let project = container.appendingPathComponent("Project", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        return (container, project, container.appendingPathComponent("Trash", isDirectory: true))
    }

    func testRestorePreservesBytesAndRefusesCollision() throws {
        let (container, project, trash) = try fixture()
        defer { try? FileManager.default.removeItem(at: container) }
        let source = try WorkspaceFiles.create(root: project, path: "src/Café.bin")
        let bytes = Data([0, 0xff, 1, 2])
        try bytes.write(to: source)
        let removed = try WorkspaceTrash.move(root: project, storage: trash, path: "src/Café.bin", directory: false)

        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try WorkspaceTrash.list(storage: trash).entries, [removed])
        let conflict = source.deletingLastPathComponent().appendingPathComponent("CAFÉ.bin")
        try Data("new".utf8).write(to: conflict)
        XCTAssertThrowsError(try WorkspaceTrash.restore(removed, root: project, storage: trash))
        XCTAssertEqual(try WorkspaceTrash.list(storage: trash).entries, [removed])
        XCTAssertEqual(try Data(contentsOf: conflict), Data("new".utf8))

        try FileManager.default.removeItem(at: conflict)
        try WorkspaceTrash.restore(removed, root: project, storage: trash)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertTrue(try WorkspaceTrash.list(storage: trash).entries.isEmpty)
        XCTAssertThrowsError(try WorkspaceTrash.restore(removed, root: project, storage: trash))
    }

    func testEmptyDirectoryAndExplicitPurge() throws {
        let (container, project, trash) = try fixture()
        defer { try? FileManager.default.removeItem(at: container) }
        let directory = try WorkspaceFiles.createFolder(root: project, path: "docs")
        let child = try WorkspaceFiles.create(root: project, path: "docs/readme.txt")
        XCTAssertThrowsError(try WorkspaceTrash.move(root: project, storage: trash, path: "docs", directory: true))
        XCTAssertTrue(FileManager.default.fileExists(atPath: child.path))

        let fileEntry = try WorkspaceTrash.move(root: project, storage: trash, path: "docs/readme.txt", directory: false)
        let folderEntry = try WorkspaceTrash.move(root: project, storage: trash, path: "docs", directory: true)
        XCTAssertThrowsError(try WorkspaceTrash.restore(fileEntry, root: project, storage: trash))
        try WorkspaceTrash.restore(folderEntry, root: project, storage: trash)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.path))
        try WorkspaceTrash.purge(fileEntry, storage: trash)
        XCTAssertTrue(try WorkspaceTrash.list(storage: trash).entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: child.path))
    }

    func testUnsafePathsAndDamagedMetadataKeepPayload() throws {
        let (container, project, trash) = try fixture()
        defer { try? FileManager.default.removeItem(at: container) }
        let file = try WorkspaceFiles.create(root: project, path: "data.txt")
        let alias = project.appendingPathComponent("alias.txt")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
        XCTAssertThrowsError(try WorkspaceTrash.move(root: project, storage: trash, path: "alias.txt", directory: false))
        XCTAssertThrowsError(try WorkspaceTrash.move(root: project, storage: project.appendingPathComponent("trash"), path: "data.txt", directory: false))
        let removed = try WorkspaceTrash.move(root: project, storage: trash, path: "data.txt", directory: false)
        let otherTrash = container.appendingPathComponent("OtherProjectTrash", isDirectory: true)
        XCTAssertThrowsError(try WorkspaceTrash.restore(removed, root: project, storage: otherTrash))

        let record = trash.appendingPathComponent(removed.id.uuidString)
        try Data("invalid".utf8).write(to: record.appendingPathComponent("entry.json"))
        let listing = try WorkspaceTrash.list(storage: trash)
        XCTAssertEqual(listing.unreadable, 1)
        XCTAssertTrue(listing.entries.isEmpty)
        XCTAssertThrowsError(try WorkspaceTrash.purge(removed, storage: trash))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.appendingPathComponent("item").path))
    }
}
