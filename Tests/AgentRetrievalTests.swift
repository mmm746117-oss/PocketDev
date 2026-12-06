import XCTest
@testable import PocketDev

final class AgentRetrievalTests:XCTestCase {
    func testLocalRankingAndExclusions()throws{
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:root)}
        for (path,text) in [("auth.py","login handler"),("main.py","auth login"),("other.py","unrelated"),("secret.py","auth login")]{
            try Data(text.utf8).write(to:root.appendingPathComponent(path))
        }
        let r=try AgentRetrieval.suggest(root:root,paths:["main.py","auth.py","other.py","secret.py"],prompt:"Please fix auth login",excluded:[])
        XCTAssertEqual(r.suggestions.map(\.path),["auth.py","main.py"])
        XCTAssertEqual(r.suggestions.first?.matched,["auth","login"])
        let e=try AgentRetrieval.suggest(root:root,paths:["auth.py","main.py"],prompt:"auth login",excluded:["AUTH.PY"])
        XCTAssertEqual(e.suggestions.map(\.path),["main.py"])
        XCTAssertTrue(AgentRetrieval.terms("please fix the code").isEmpty)
    }
    func testSeparateDiffHunks(){
        let before="a\nold\nkeep\nold2\nz",after="a\nnew\nkeep\nnew2\nz"
        let d=AgentDiff.preview(before:before,after:after)
        XCTAssertTrue(d.contains("− 2 / + 2 lines"))
        XCTAssertTrue(d.contains("- old\n+ new"))
        XCTAssertTrue(d.contains("- old2\n+ new2"))
        XCTAssertEqual(AgentDiff.preview(before:"x",after:"x"),"No changes.")
        let large=String(repeating:"x\n",count:501)
        XCTAssertEqual(AgentDiff.preview(before:large,after:"x"),AgentProtocol.preview(before:large,after:"x"))
    }
}
