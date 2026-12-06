import XCTest
@testable import PocketDev

final class EditorLineEditTests:XCTestCase {
    private func apply(_ s:String,_ sel:NSRange,_ op:EditorLineEdit.Operation,_ prefix:String?=nil)throws->String {
        guard let e=try EditorLineEdit.prepare(s,selection:sel,operation:op,indent:4,prefix:prefix) else{return s}
        return (s as NSString).replacingCharacters(in:e.range,with:e.replacement)
    }
    func testLineOperations()throws {
        let a="😀\r\n    cat\r\nlast"
        let range=NSRange(location:4,length:9)
        XCTAssertEqual(try apply(a,range,.duplicate),"😀\r\n    cat\r\n    cat\r\nlast")
        XCTAssertEqual(try apply(a,range,.outdent),"😀\r\ncat\r\nlast")
        XCTAssertEqual(try apply(a,range,.comment,"#"),"😀\r\n    # cat\r\nlast")
        XCTAssertEqual(try apply("    # cat\r\n    # dog",NSRange(location:0,length:20),.comment,"#"),"    cat\r\n    dog")
        XCTAssertEqual(try apply("abc",NSRange(location:3,length:0),.duplicate),"abc\nabc")
        XCTAssertEqual(try apply("abc\n",NSRange(location:4,length:0),.indent),"abc\n    ")
        XCTAssertEqual(try apply("a\nb\n",NSRange(location:0,length:2),.delete),"b\n")
        XCTAssertThrowsError(try EditorLineEdit.prepare("😀",selection:NSRange(location:1,length:0),operation:.delete,indent:4,prefix:nil))
        XCTAssertNil(EditorLineEdit.commentPrefix("json"))
    }
    func testSelectiveOccurrences()throws {
        let s="😀 cat cat cat"
        let matches=try EditorFind.search(s,query:"cat",options:.init()).hits
        XCTAssertEqual(try EditorFind.replace(s,query:"cat",options:.init(),replacement:"dog",selectedRanges:Set([matches[0].range,matches[2].range])),"😀 dog cat dog")
        XCTAssertThrowsError(try EditorFind.replace(s,query:"cat",options:.init(),replacement:"dog",selectedRanges:[NSRange(location:0,length:1)]))
        XCTAssertThrowsError(try EditorFind.replace(s,query:"cat",options:.init(),replacement:"dog",selectedRanges:[]))
    }
}
