import XCTest
@testable import PocketDev

final class LSPBridgeRequestTests: XCTestCase {
    func testEndpointAndPayload() throws {
        XCTAssertEqual(try LSPBridgeRequest.endpoint("https://localhost:8765/lsp").host,"localhost")
        for endpoint in ["http://localhost/lsp","https://user:pass@localhost/lsp","https://localhost/lsp?token=x","https://localhost/other"] {
            XCTAssertThrowsError(try LSPBridgeRequest.endpoint(endpoint))
        }
        XCTAssertThrowsError(try LSPBridgeRequest.validateToken("short"))
        XCTAssertThrowsError(try LSPBridgeRequest.body(path:"../outside.py",source:"x",cursor:1,language:.python,method:.hover))
        let data = try LSPBridgeRequest.body(path:"src/a.py",source:"🐈\r\nx",cursor:5,language:.python,method:.completion)
        let value = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertEqual(value["position"] as? [String:Int],["line":1,"character":1])
    }
    func testSafeInsertionOnly() {
        let items:[[String:Any]] = [
            ["label":"print"],["label":"process","insertTextFormat":1],
            ["label":"project","insertTextFormat":2],["label":"proxy","command":["command":"run"]],
            ["label":"private","additionalTextEdits":[]],["label":"prefix","textEdit":[:]],["label":"print"],
            ["label":"pr()"],["label":"different"]
        ]
        XCTAssertEqual(LSPBridgeRequest.insertionCandidates(items,prefix:"pr"),["print","process"])
        XCTAssertEqual(LSPBridgeRequest.insertionCandidates(["items":items,"itemDefaults":[:]],prefix:"pr"),[])
    }
}
