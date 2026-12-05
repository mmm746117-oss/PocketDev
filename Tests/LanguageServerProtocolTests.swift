import XCTest
@testable import PocketDev

final class LanguageServerProtocolTests: XCTestCase {
    func testFramingAndFragmentation() throws {
        let first = try LanguageServerProtocol.encode(["jsonrpc":"2.0","id":1,"result":"hello 🐈"])
        let second = try LanguageServerProtocol.encode(["jsonrpc":"2.0","id":2,"result":NSNull()])
        var decoder = LanguageServerProtocol.Decoder()
        XCTAssertTrue(try decoder.push(Data(first.prefix(9))).isEmpty)
        var tail = Data(first.dropFirst(9)); tail.append(second)
        let messages = try decoder.push(tail)
        XCTAssertEqual(messages.count,2)
        XCTAssertEqual(messages.first?["result"] as? String,"hello 🐈")
        XCTAssertEqual(messages.last?["id"] as? Int,2)
        var malformed = LanguageServerProtocol.Decoder()
        XCTAssertThrowsError(try malformed.push(Data("Content-Length: 4\r\nContent-Length: 5\r\n\r\n{}".utf8)))
        var huge = LanguageServerProtocol.Decoder()
        XCTAssertThrowsError(try huge.push(Data("Content-Length: 99999999\r\n\r\n".utf8)))
    }
    func testUTF16PositionsAndSession() throws {
        let source = "a🐈\r\nb"
        let p = try LanguageServerProtocol.Position.fromOffset(3,source:source)
        XCTAssertEqual(p,.init(line:0,character:3))
        XCTAssertEqual(try p.offset(in:source),3)
        XCTAssertThrowsError(try LanguageServerProtocol.Position.fromOffset(2,source:source))
        XCTAssertThrowsError(try LanguageServerProtocol.Position.fromOffset(4,source:source))
        XCTAssertEqual(try LanguageServerProtocol.Position.fromOffset(5,source:source),.init(line:1,character:0))
        var session = LanguageServerProtocol.Session()
        let uri = "file:///workspace/a.py"
        XCTAssertThrowsError(try session.open(uri:uri,language:"python",text:"x"))
        let initRequest = try session.initialize(rootURI:"file:///workspace")
        XCTAssertEqual(initRequest["method"] as? String,"initialize")
        XCTAssertEqual(try session.receive(["jsonrpc":"2.0","id":1,"result":["capabilities":[:]]]),"initialize")
        XCTAssertTrue(session.initialized)
        _ = try session.open(uri:uri,language:"python",text:"x")
        let changed = try session.change(uri:uri,text:"xy")
        let params = changed["params"] as? [String:Any]
        XCTAssertEqual((params?["textDocument"] as? [String:Any])?["version"] as? Int,2)
        let completion = try session.at("textDocument/completion",uri:uri,position:.init(line:0,character:1))
        XCTAssertEqual(completion["id"] as? Int,2)
        XCTAssertNotNil(session.cancel(id:2))
        XCTAssertNil(try session.receive(["jsonrpc":"2.0","id":2,"result":[]]))
        _ = try session.close(uri:uri)
        XCTAssertThrowsError(try session.change(uri:uri,text:"z"))
    }
}
