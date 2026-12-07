import XCTest
@testable import PocketDev

final class CodexHostProtocolTests:XCTestCase {
    func testConnectionBoundaries() throws {
        XCTAssertNoThrow(try CodexHostProtocol.endpoint("wss://host.example/codex"))
        for endpoint in ["ws://host.example","https://host.example","wss://user:pass@host.example","wss://host.example/?token=abc","wss://host.example/#abc"] {
            XCTAssertThrowsError(try CodexHostProtocol.endpoint(endpoint))
        }
        XCTAssertTrue(CodexHostProtocol.validToken(String(repeating:"a",count:32)))
        XCTAssertFalse(CodexHostProtocol.validToken("a short token"))
        XCTAssertTrue(CodexHostProtocol.validWorkspace("/home/user/project"))
        XCTAssertTrue(CodexHostProtocol.validWorkspace("C:\\Users\\user\\project"))
        XCTAssertFalse(CodexHostProtocol.validWorkspace("/home/../secret"))
        XCTAssertFalse(CodexHostProtocol.validWorkspace("/"))
        XCTAssertFalse(CodexHostProtocol.validWorkspace("project"))
    }
    func testVerifiedHostPolicy() throws {
        var response:[String:Any]=["cwd":"/workspace","modelProvider":"openai","approvalPolicy":"never",
            "sandbox":["type":"readOnly","networkAccess":false],"thread":["id":"thread-1"]]
        XCTAssertEqual(try CodexHostProtocol.validateThread(response,workspace:"/workspace",write:false),"thread-1")
        XCTAssertThrowsError(try CodexHostProtocol.validateThread(response,workspace:"/wrong",write:false))
        response["sandbox"]=["type":"dangerFullAccess"]
        XCTAssertThrowsError(try CodexHostProtocol.validateThread(response,workspace:"/workspace",write:false))
        response["sandbox"]=["type":"workspaceWrite","writableRoots":["/workspace","/other"],"networkAccess":false]
        XCTAssertThrowsError(try CodexHostProtocol.validateThread(response,workspace:"/workspace",write:true))
        response["sandbox"]=["type":"workspaceWrite","writableRoots":["/workspace"],"networkAccess":false]
        XCTAssertEqual(try CodexHostProtocol.validateThread(response,workspace:"/workspace",write:true),"thread-1")
        XCTAssertTrue(CodexHostProtocol.accountIsChatGPT(["account":["type":"chatgpt"]]))
        XCTAssertFalse(CodexHostProtocol.accountIsChatGPT(["account":["type":"apiKey"]]))
        XCTAssertFalse(CodexHostProtocol.accountIsChatGPT(["account":NSNull()]))
    }
    func testWireBoundsAndDeny() throws {
        let req=CodexHostProtocol.request(7,"turn/interrupt",["threadId":"t","turnId":"u"])
        XCTAssertEqual(try CodexHostProtocol.decode(CodexHostProtocol.encode(req))["id"] as? Int,7)
        XCTAssertThrowsError(try CodexHostProtocol.decode("[]"))
        XCTAssertThrowsError(try CodexHostProtocol.decode(String(repeating:"x",count:CodexHostProtocol.maximumMessageBytes+1)))
        XCTAssertNotNil(CodexHostProtocol.deny(8)["error"])
    }
}
