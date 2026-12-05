import XCTest
@testable import PocketDev

final class ProjectLibraryTests:XCTestCase {
    func testSeparateProjectsAndStagedImport() throws {
        let home=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:home)}
        let docs=home.appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at:docs,withIntermediateDirectories:true)
        let legacy=try ProjectLibrary.root(documents:docs,name:ProjectLibrary.legacy)
        try Data("legacy".utf8).write(to:legacy.appendingPathComponent("main.py"))
        try ProjectLibrary.create(documents:docs,name:"Second")
        let second=try ProjectLibrary.root(documents:docs,name:"Second")
        XCTAssertFalse(FileManager.default.fileExists(atPath:second.appendingPathComponent("main.py").path))
        XCTAssertThrowsError(try ProjectLibrary.create(documents:docs,name:"second"))
        XCTAssertThrowsError(try ProjectLibrary.create(documents:docs,name:"../escape"))
        let source=home.appendingPathComponent("Source")
        try FileManager.default.createDirectory(at:source.appendingPathComponent("empty"),withIntermediateDirectories:true)
        try Data("print(42)".utf8).write(to:source.appendingPathComponent("main.py"))
        try Data("private".utf8).write(to:source.appendingPathComponent(".env"))
        try ProjectLibrary.importFolder(source,documents:docs,name:"Imported")
        let copied=try ProjectLibrary.root(documents:docs,name:"Imported")
        XCTAssertEqual(try String(contentsOf:copied.appendingPathComponent("main.py"),encoding:.utf8),"print(42)")
        XCTAssertTrue(FileManager.default.fileExists(atPath:copied.appendingPathComponent("empty").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath:copied.appendingPathComponent(".env").path))
        _=try ProjectLibrary.importFile(source.appendingPathComponent("main.py"),into:second)
        XCTAssertThrowsError(try ProjectLibrary.importFile(source.appendingPathComponent("main.py"),into:second))
        XCTAssertEqual(try String(contentsOf:legacy.appendingPathComponent("main.py"),encoding:.utf8),"legacy")
        try FileManager.default.createSymbolicLink(at:source.appendingPathComponent("alias"),withDestinationURL:legacy)
        XCTAssertThrowsError(try ProjectLibrary.importFolder(source,documents:docs,name:"Rejected"))
        XCTAssertFalse(try ProjectLibrary.names(documents:docs).contains("Rejected"))
        XCTAssertEqual(Set(try ProjectLibrary.names(documents:docs)),Set(["Workspace","Second","Imported"]))
    }
}
