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
    func testOverviewViewportGeometry() {
        let middle=EditorOverview.Viewport(offset:400,content:1000,visible:200)
        XCTAssertEqual(middle.progress,0.5)
        XCTAssertEqual(middle.visibleFraction,0.2)
        XCTAssertEqual(middle.topFraction,0.4,accuracy:0.0001)
        XCTAssertEqual(EditorOverview.Viewport(offset:999,content:1000,visible:200).progress,1)
        XCTAssertEqual(EditorOverview.Viewport(offset:-20,content:1000,visible:200).progress,0)
        XCTAssertEqual(EditorOverview.Viewport(offset:0,content:100,visible:200).visibleFraction,1)
        XCTAssertEqual(EditorOverview.Viewport(offset:.nan,content:0,visible:0).progress,0)
        XCTAssertEqual(EditorOverview.Viewport.seek(y:50,height:100,marker:20,anchor:10),0.5)
        XCTAssertEqual(EditorOverview.Viewport.seek(y:999,height:100,marker:20,anchor:10),1)
        XCTAssertEqual(EditorOverview.Viewport.seek(y:50,height:100,marker:100,anchor:50),0)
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
