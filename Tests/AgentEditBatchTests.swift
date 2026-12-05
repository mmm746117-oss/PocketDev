import XCTest
@testable import PocketDev

final class AgentEditBatchTests: XCTestCase {
    private func workspace() throws -> (URL,[AgentContext.Snapshot]) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        var files:[AgentContext.Snapshot] = []
        for name in ["a.py","b.py"] {
            let url = try WorkspaceFiles.create(root:root,path:name)
            try Data("old".utf8).write(to:url)
            files.append(.init(path:name,text:"old"))
        }
        return (root,files)
    }
    private let json = #"{"explanation":"fix","changes":[{"path":"a.py","replacement":"new a"},{"path":"b.py","replacement":"new b"}]}"#
    func testBatchAllowlistAndApply() throws {
        let (root,files) = try workspace()
        defer { try? FileManager.default.removeItem(at:root) }
        let plan = try AgentEditBatch.parse(json,allowed:files)
        XCTAssertThrowsError(try AgentEditBatch.parse(json,allowed:[files[0]]))
        XCTAssertThrowsError(try AgentEditBatch.parse(#"{"explanation":"bad","changes":[{"path":"../x","replacement":"a"}]}"#,allowed:files))
        XCTAssertThrowsError(try AgentEditBatch.parse(#"{"explanation":"bad","changes":[{"path":"a.py","replacement":"x"},{"path":"a.py","replacement":"y"}]}"#,allowed:files))
        try AgentEditBatch.apply(root:root,plan:plan,allowed:files)
        XCTAssertEqual(try AgentContext.read(root:root,path:"a.py").text,"new a")
        XCTAssertEqual(try AgentContext.read(root:root,path:"b.py").text,"new b")
    }
    func testStalePreflightAndRollback() throws {
        let (root,files) = try workspace()
        defer { try? FileManager.default.removeItem(at:root) }
        let plan = try AgentEditBatch.parse(json,allowed:files)
        let b = root.appendingPathComponent("b.py")
        try Data("external".utf8).write(to:b)
        XCTAssertThrowsError(try AgentEditBatch.apply(root:root,plan:plan,allowed:files))
        XCTAssertEqual(try AgentContext.read(root:root,path:"a.py").text,"old")
        try Data("old".utf8).write(to:b)
        XCTAssertThrowsError(try AgentEditBatch.apply(root:root,plan:plan,allowed:files) { data,url in
            if url.lastPathComponent == "b.py" { throw CocoaError(.fileWriteNoPermission) }
            try data.write(to:url,options:.atomic)
        })
        XCTAssertEqual(try AgentContext.read(root:root,path:"a.py").text,"old")
        XCTAssertEqual(try AgentContext.read(root:root,path:"b.py").text,"old")
    }
    func testBatchProtocolAndExplicitDiagnosticContext() throws {
        let reference = AgentContext.Snapshot(path:"b.py",text:"old")
        let payload = try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.batch,prompt:"fix",path:"a.py",source:"old",maxTokens:1024,contextFiles:[reference],diagnosticSummary:"PASS: Offline fixture")
        let text = String(decoding:payload.body,as:UTF8.self)
        XCTAssertTrue(text.contains("pocketDevOfflineDiagnostics"))
        XCTAssertTrue(text.contains("PASS: Offline fixture"))
        XCTAssertThrowsError(try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.batch,prompt:"fix",path:"a.py",source:"old",maxTokens:1024))
    }
}
