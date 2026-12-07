import XCTest
@testable import PocketDev

final class AgentProjectPlanTests:XCTestCase {
    func testReviewedMoveAndTrashProtectChangedContents() throws {
        let container = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let root = container.appendingPathComponent("project", isDirectory: true)
        let trash = container.appendingPathComponent("trash", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: container) }
        let file = root.appendingPathComponent("a.py")
        try Data("before".utf8).write(to: file)
        let snapshot = try AgentContext.read(root: root, path: "a.py")
        try Data("newer".utf8).write(to: file)
        XCTAssertThrowsError(try AgentFileOperation.apply(.trash, snapshot: snapshot, root: root, trashStorage: { trash }))
        XCTAssertEqual(try Data(contentsOf: file), Data("newer".utf8))
        try Data("before".utf8).write(to: file)
        XCTAssertThrowsError(try AgentFileOperation.apply(.move(to: "../escape.py"), snapshot: snapshot, root: root, trashStorage: { trash }))
        let moved = try AgentFileOperation.apply(.move(to: "b.py"), snapshot: snapshot, root: root, trashStorage: { trash })
        XCTAssertEqual(moved?.lastPathComponent, "b.py")
        let reviewed = try AgentContext.read(root: root, path: "b.py")
        XCTAssertNil(try AgentFileOperation.apply(.trash, snapshot: reviewed, root: root, trashStorage: { trash }))
        let entry = try XCTUnwrap(try WorkspaceTrash.list(storage: trash).entries.first)
        try WorkspaceTrash.restore(entry, root: root, storage: trash)
        XCTAssertEqual(try AgentContext.read(root: root, path: "b.py"), reviewed)
    }

    func testCreateAndRollback()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:root)}
        let old=root.appendingPathComponent("old.py"),new=root.appendingPathComponent("new.py")
        try Data("old".utf8).write(to:old)
        let snapshots=[AgentContext.Snapshot(path:"old.py",text:"old")],create=["new.py"]
        let plan=try AgentProjectPlan.parse(#"{"explanation":"test","changes":[{"path":"new.py","replacement":"new"},{"path":"old.py","replacement":"changed"}]}"#,existing:snapshots,create:create)
        XCTAssertThrowsError(try AgentProjectPlan.parse(#"{"explanation":"bad","changes":[{"path":"../escape","replacement":"x"}]}"#,existing:snapshots,create:create))
        XCTAssertThrowsError(try AgentProjectPlan.preflight(root:root,existing:snapshots,create:["OLD.PY"]))
        XCTAssertThrowsError(try AgentProjectPlan.preflight(root:root,existing:snapshots,create:["missing/new.py"]))
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("alias"),withDestinationURL:root)
        XCTAssertThrowsError(try AgentProjectPlan.preflight(root:root,existing:snapshots,create:["alias/new.py"]))
        XCTAssertThrowsError(try AgentProjectPlan.apply(root:root,plan:plan,existing:snapshots,create:create,selected:["new.py","old.py"],writer:{_,_ in throw CocoaError(.fileWriteUnknown)}))
        XCTAssertFalse(FileManager.default.fileExists(atPath:new.path))
        XCTAssertEqual(try String(contentsOf:old,encoding:.utf8),"old")
        try AgentProjectPlan.apply(root:root,plan:plan,existing:snapshots,create:create,selected:["new.py"])
        XCTAssertEqual(try String(contentsOf:new,encoding:.utf8),"new")
        XCTAssertThrowsError(try AgentProjectPlan.apply(root:root,plan:plan,existing:snapshots,create:create,selected:["old.py"]))
        try FileManager.default.removeItem(at:new)
        try Data("external".utf8).write(to:old)
        XCTAssertThrowsError(try AgentProjectPlan.apply(root:root,plan:plan,existing:snapshots,create:create,selected:["new.py"]))
        XCTAssertFalse(FileManager.default.fileExists(atPath:new.path))
    }
    func testAuthorizedCreationPayload()throws{
        let p=try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"Create",path:"",source:nil,maxTokens:1024,projectCreatePaths:["main.py"])
        XCTAssertTrue(String(decoding:p.body,as:UTF8.self).contains("authorizedNewPaths"))
        XCTAssertThrowsError(try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"Create",path:"",source:nil,maxTokens:1024,projectCreatePaths:["../bad"]))
    }
}
