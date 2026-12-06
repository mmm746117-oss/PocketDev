import XCTest
@testable import PocketDev

final class EditorNavigationTests:XCTestCase {
    func testSyntaxModes(){
        XCTAssertEqual(EditorSyntax.allCases.count-1,34)
        XCTAssertEqual(EditorSyntax.detect("src/main.TSX"),.tsx)
        XCTAssertEqual(EditorSyntax.detect("src/main.mts"),.typescript)
        XCTAssertEqual(EditorSyntax.detect("Gemfile"),.ruby)
        XCTAssertEqual(EditorSyntax.detect("config.YML"),.yaml)
        XCTAssertEqual(EditorSyntax.detect("program.cxx"),.cpp)
        XCTAssertEqual(EditorSyntax.detect("Dockerfile"),.plain)
        XCTAssertEqual(EditorSyntax.detect("archive.zip"),.plain)
    }
    func testOverview()throws{
        let map=try EditorOverview.build("😀\r\n    abc\n\tfoo\n")
        XCTAssertEqual(map.lineCount,4)
        XCTAssertEqual(map.rows.map(\.indent),[0,4,4])
        XCTAssertEqual(map.rows.map(\.width),[2,3,3])
        XCTAssertEqual(map.line(at:0),1)
        XCTAssertEqual(map.line(at:1),4)
        XCTAssertEqual(map.line(at:.nan),1)
        XCTAssertEqual(try EditorOverview.build("").lineCount,1)
        let large=try EditorOverview.build(String(repeating:"    x\n",count:10000))
        XCTAssertEqual(large.lineCount,10001)
        XCTAssertLessThan(large.rows.count,512)
        XCTAssertEqual(large.rows.first?.line,1)
        XCTAssertThrowsError(try EditorOverview.build(String(repeating:"x",count:2_000_001)))
    }
}
