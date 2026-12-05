import XCTest
@testable import PocketDev

final class LocalIntelligenceTests: XCTestCase {
    func testMemberCompletionAndScope() {
        let source = "items = []\ndef work(items: str):\n    items.up"
        XCTAssertEqual(LocalIntelligence.completion(source:source,cursor:source.utf16.count,prefix:"up",language:.python).override,["upper"])
        let outer = source + "\nitems.ap"
        XCTAssertEqual(LocalIntelligence.completion(source:outer,cursor:outer.utf16.count,prefix:"ap",language:.python).override,["append"])
        let dot = "name: str = 'test'\nname."
        XCTAssertTrue(LocalIntelligence.completion(source:dot,cursor:dot.utf16.count,prefix:"",language:.python).override?.contains("strip") == true)
    }
    func testReferencesAndMasking() {
        let text = "value = 1\r\ndef work(value: str):\r\n    print(value)\r\n# value\r\nprint('value')\r\nprint(value)"
        let cursor = (text as NSString).range(of:"value",options:.backwards).location
        let result = LocalIntelligence.inspect(source:text,cursor:cursor,language:.python)
        XCTAssertEqual(result?.binding?.type,"int")
        XCTAssertEqual(result?.references.map(\.line),[1,6])
        let comment = "value = 1\n# val"
        XCTAssertEqual(LocalIntelligence.completion(source:comment,cursor:comment.utf16.count,prefix:"val",language:.python).override,[])
        let quote = "'''hidden\nname = 1\n'''\nname"
        XCTAssertNil(LocalIntelligence.inspect(source:quote,cursor:quote.utf16.count,language:.python)?.binding)
    }
    func testUnknownAndAmbiguousTypes() {
        let text = "x = []\nx = 'new'\nx."
        XCTAssertEqual(LocalIntelligence.completion(source:text,cursor:text.utf16.count,prefix:"",language:.python).override,[])
        let unknown = "x = make()\nx."
        XCTAssertEqual(LocalIntelligence.completion(source:unknown,cursor:unknown.utf16.count,prefix:"",language:.python).override,[])
        XCTAssertNil(LocalIntelligence.completion(source:"foo",cursor:3,prefix:"foo",language:.swift).override)
    }
}
