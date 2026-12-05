import XCTest
@testable import PocketDev
final class RemoteRunProtocolTests:XCTestCase {
    func testProjectBundle()throws {
        let files:[AgentContext.Snapshot]=[.init(path:"src/main.c",text:"int main(){}"),.init(path:"src/helper.h",text:"int answer(void);")]
        let data=try RemoteRunProtocol.projectBody(language:.c,operation:.compile,entry:"src/main.c",files:files)
        let obj=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertEqual(obj["version"] as? Int,2)
        XCTAssertEqual((obj["files"] as? [[String:String]])?.count,2)
        for path in ["../bad.c","-flag.c","src/.hidden.c","token.c","src/main.C","src/main.c/a.c"] {
            XCTAssertThrowsError(try RemoteRunProtocol.projectBody(language:.c,operation:.run,entry:"src/main.c",files:files+[.init(path:path,text:"")]))
        }
        XCTAssertThrowsError(try RemoteRunProtocol.projectBody(language:.c,operation:.run,entry:"missing.c",files:files))
    }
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
