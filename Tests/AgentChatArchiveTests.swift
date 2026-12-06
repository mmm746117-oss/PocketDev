import XCTest
@testable import PocketDev

final class AgentChatArchiveTests:XCTestCase {
    let scope=AgentChatArchive.Scope(provider:"compatible",endpoint:"https://example.test/v1/chat/completions",model:"m")
    func testScopesAndBoundedArchive()throws {
        var session=AgentChatArchive.Session(scope:scope,turns:[.init(question:"hello",answer:"😀 answer")])
        let data=try AgentChatArchive.encode(session)
        XCTAssertEqual(try AgentChatArchive.decode(data,scope:scope),session)
        let other=AgentChatArchive.Scope(provider:scope.provider,endpoint:scope.endpoint,model:"n")
        XCTAssertThrowsError(try AgentChatArchive.decode(data,scope:other))
        session.select(scope);XCTAssertEqual(session.turns.count,1)
        session.select(other);XCTAssertTrue(session.turns.isEmpty)
        XCTAssertNotEqual(try AgentChatArchive.fileName(project:"a/b"),try AgentChatArchive.fileName(project:"a-b"))
        XCTAssertFalse(try AgentChatArchive.fileName(project:"a/b").contains("/"))
        let large=AgentChatArchive.Session(scope:scope,turns:(0..<12).map{.init(question:"q\($0)",answer:String(repeating:"x",count:131072))})
        let bounded=try AgentChatArchive.encode(large)
        XCTAssertLessThanOrEqual(bounded.count,AgentChatArchive.limit)
        let trimmed=try AgentChatArchive.decode(bounded,scope:scope)
        XCTAssertLessThan(trimmed.turns.count,12);XCTAssertEqual(trimmed.turns.last?.question,"q11")
    }
    func testSaveRestoreRemove()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:root)}
        let url=root.appendingPathComponent(try AgentChatArchive.fileName(project:"Demo"))
        let session=AgentChatArchive.Session(scope:scope,turns:[.init(question:"q",answer:"a")])
        try AgentChatArchive.save(session,at:url)
        XCTAssertEqual(try AgentChatArchive.load(at:url,scope:scope),session)
        let alias=root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at:alias,withDestinationURL:url)
        XCTAssertThrowsError(try AgentChatArchive.load(at:alias,scope:scope))
        try AgentChatArchive.remove(at:url)
        XCTAssertFalse(FileManager.default.fileExists(atPath:url.path))
    }
}
