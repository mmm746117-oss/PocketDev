import XCTest
@testable import PocketDev

final class EditorFindTests: XCTestCase {
    func testLiteralWordAndUTF16() throws {
        let source = "😀 cat CAT scatter\r\ncat\n"
        let options = EditorFind.Options(caseSensitive:false,wholeWord:true)
        let hits = try EditorFind.search(source,query:"cat",options:options).hits
        XCTAssertEqual(hits.map(\.range.location),[3,7,20])
        XCTAssertEqual(hits.map(\.line),[1,1,2])
        XCTAssertEqual(try EditorFind.replace(source,query:"cat",options:options,replacement:"$1",only:hits[1].range),"😀 cat $1 scatter\r\ncat\n")
        XCTAssertEqual(try EditorFind.replace(source,query:"cat",options:options,replacement:"dog"),"😀 dog dog scatter\r\ndog\n")
        XCTAssertThrowsError(try EditorFind.replace(source,query:"cat",options:options,replacement:"dog",only:NSRange(location:0,length:1)))
    }
    func testRegexCapturesAndBounds() throws {
        let options = EditorFind.Options(regex:true)
        XCTAssertEqual(try EditorFind.replace("x=42 y=7",query:#"(\w)=(\d+)"#,options:options,replacement:"$1: $2"),"x: 42 y: 7")
        XCTAssertThrowsError(try EditorFind.search("a",query:"[",options:options))
        let long = String(repeating:"x ",count:2001)
        XCTAssertTrue(try EditorFind.search(long,query:"x",options:.init()).limited)
        XCTAssertThrowsError(try EditorFind.replace(long,query:"x",options:.init(),replacement:"y"))
        XCTAssertEqual(try EditorFind.search("abc",query:"^",options:options).hits.count,0)
    }
    func testLineNavigation() {
        let source="😀\r\nabc\n"
        XCTAssertEqual(EditorFind.lineOffset(source,line:2),4)
        XCTAssertEqual(EditorFind.lineOffset(source,line:3),8)
        XCTAssertNil(EditorFind.lineOffset(source,line:4))
        XCTAssertNil(EditorFind.lineOffset("abc",line:2))
        XCTAssertEqual(EditorFind.position("abc",offset:3).line,1)
        XCTAssertEqual(EditorFind.position(source,offset:8).line,3)
    }
}
