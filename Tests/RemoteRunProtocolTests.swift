import XCTest
@testable import PocketDev
final class RemoteRunProtocolTests:XCTestCase {
    func testEndpointAndToken()throws {
        XCTAssertEqual(try RemoteRunProtocol.endpoint("https://localhost:8444/run").path,"/run")
        for bad in ["http://localhost/run","https://a:b@localhost/run","https://localhost/run?q=x","https://localhost/lsp"] {
            XCTAssertThrowsError(try RemoteRunProtocol.endpoint(bad))
        }
        XCTAssertThrowsError(try RemoteRunProtocol.token("short"))
        XCTAssertNoThrow(try RemoteRunProtocol.token(String(repeating:"a",count:32)))
    }
    func testJobAndResponseBounds()throws {
        let body=try RemoteRunProtocol.body(language:.rust,operation:.compile,source:"fn main() {}")
        let obj=try XCTUnwrap(JSONSerialization.jsonObject(with:body) as? [String:Any])
        XCTAssertEqual(Set(obj.keys),Set(["version","language","operation","source"]))
        XCTAssertThrowsError(try RemoteRunProtocol.body(language:.python,operation:.compile,source:"pass"))
        XCTAssertThrowsError(try RemoteRunProtocol.body(language:.c,operation:.run,source:String(repeating:"x",count:131073)))
        let result=try RemoteRunProtocol.parse(Data(#"{"status":"ok","output":"42","milliseconds":12}"#.utf8))
        XCTAssertEqual(result.output,"42")
        XCTAssertThrowsError(try RemoteRunProtocol.parse(Data(#"{"status":"unknown","output":"","milliseconds":12}"#.utf8)))
    }
}
