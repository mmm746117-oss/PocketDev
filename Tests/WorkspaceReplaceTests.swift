import XCTest
@testable import PocketDev

final class WorkspaceReplaceTests:XCTestCase {
    func testReviewApplyAndRollback()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:root)}
        let a=root.appendingPathComponent("a.py"),b=root.appendingPathComponent("b.py")
        try Data("cat CAT scatter".utf8).write(to:a);try Data("cat".utf8).write(to:b)
        try Data("cat".utf8).write(to:root.appendingPathComponent(".hidden"))
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("alias.py"),withDestinationURL:a)
        let plan=try WorkspaceReplace.prepare(root:root,query:"cat",options:.init(wholeWord:true),replacement:"dog")
        XCTAssertFalse(plan.limited);XCTAssertEqual(plan.changes.map(\.path),["a.py","b.py"])
        XCTAssertEqual(plan.changes.map(\.count),[2,1]);XCTAssertEqual(plan.changes[0].after,"dog dog scatter")
        try Data("external".utf8).write(to:b)
        XCTAssertThrowsError(try WorkspaceReplace.apply(root:root,plan:plan,selected:["a.py","b.py"]))
        XCTAssertEqual(try String(contentsOf:a,encoding:.utf8),"cat CAT scatter")
        try Data("cat".utf8).write(to:b)
        XCTAssertThrowsError(try WorkspaceReplace.apply(root:root,plan:plan,selected:["a.py","b.py"],writer:{data,url in
            if url==b{throw CocoaError(.fileWriteUnknown)}
            try data.write(to:url,options:.atomic)
        }))
        XCTAssertEqual(try String(contentsOf:a,encoding:.utf8),"cat CAT scatter")
        try WorkspaceReplace.apply(root:root,plan:plan,selected:["a.py"])
        XCTAssertEqual(try String(contentsOf:a,encoding:.utf8),"dog dog scatter")
        XCTAssertEqual(try String(contentsOf:b,encoding:.utf8),"cat")
    }
    func testCanonicalEntryPathAcrossAncestorAliases() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = directory.appendingPathComponent("Project")
        let alias = directory.appendingPathComponent("Alias")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: root)
        let file = root.appendingPathComponent("main.py")
        try Data("cat".utf8).write(to: file)
        let canonicalRoot = root.resolvingSymlinksInPath().standardizedFileURL
        XCTAssertEqual(WorkspaceReplace.relativePath(of: alias.appendingPathComponent("main.py"), in: canonicalRoot), "main.py")
        XCTAssertNil(WorkspaceReplace.relativePath(of: directory.appendingPathComponent("Project-other/main.py"), in: canonicalRoot))
        let plan = try WorkspaceReplace.prepare(root: alias, query: "cat", options: .init(), replacement: "dog")
        XCTAssertEqual(plan.changes.map(\.path), ["main.py"])
    }

    func testSessionIsolationAndMissingPaths(){
        var saved=EditorSession.store("[]",project:"One",tabs:["a.py","b.py","a.py"],active:"a.py")
        saved=EditorSession.store(saved,project:"Two",tabs:["other.py"],active:"other.py")
        XCTAssertEqual(EditorSession.restore(saved,project:"One",available:["b.py"]),.init(tabs:["b.py"],active:nil))
        XCTAssertEqual(EditorSession.restore(saved,project:"Two",available:["other.py"]),.init(tabs:["other.py"],active:"other.py"))
        XCTAssertEqual(EditorSession.restore("invalid",project:"One",available:["a.py"]),.init(tabs:[],active:nil))
    }
}
