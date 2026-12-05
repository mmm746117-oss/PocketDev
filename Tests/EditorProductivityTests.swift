import XCTest
@testable import PocketDev

final class EditorProductivityTests: XCTestCase {
    func testSnippets() throws {
        let rows=[EditorProductivity.Snippet(name:"Print",body:"print(\"😀\")\n")]
        XCTAssertEqual(EditorProductivity.decodeSnippets(try EditorProductivity.encodeSnippets(rows)),rows)
        XCTAssertThrowsError(try EditorProductivity.encodeSnippets(rows+[.init(name:"PRINT",body:"x")]))
        XCTAssertThrowsError(try EditorProductivity.encodeSnippets([.init(name:"x",body:String(repeating:"a",count:4097))]))
        XCTAssertTrue(EditorProductivity.decodeSnippets("invalid").isEmpty)
    }
    func testJSONPreservesTokens() throws {
        let source = #"{"a":1e+03,"a":-0,"s":"x, {} \" 😀","empty":[],"n":[true,{"x":null}]}"#
        let formatted=try EditorProductivity.formatJSON(source,indent:2)
        XCTAssertEqual(formatted,"""
        {
          "a": 1e+03,
          "a": -0,
          "s": "x, {} \\" 😀",
          "empty": [],
          "n": [
            true,
            {
              "x": null
            }
          ]
        }

        """)
        XCTAssertEqual(try EditorProductivity.formatJSON(formatted,indent:2),formatted)
        XCTAssertEqual(try EditorProductivity.formatJSON(" 42 ",indent:4),"42\n")
        XCTAssertThrowsError(try EditorProductivity.formatJSON("{bad}",indent:2))
        XCTAssertThrowsError(try EditorProductivity.formatJSON("{}",indent:0))
    }
}
