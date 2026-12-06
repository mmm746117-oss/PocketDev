import XCTest
@testable import PocketDev

final class AgentCompletionTests:XCTestCase {
    func testContextAndInsertion()throws{
        let s="😀\r\nlet x = \n"
        let c=try AgentCompletion.context(path:"a.swift",source:s,cursor:4)
        XCTAssertEqual(c.before,"😀\r\n")
        XCTAssertEqual(c.after,"let x = \n")
        XCTAssertThrowsError(try AgentCompletion.context(path:"a",source:s,cursor:1))
        let bounded=try AgentCompletion.context(path:"a",source:String(repeating:"😀",count:4000),cursor:6000)
        XCTAssertEqual(bounded.before.utf8.count,8192)
        XCTAssertEqual(bounded.after.utf8.count,4000)
        let value=try AgentCompletion.insert(expected:s,current:s,expectedCursor:4,currentCursor:4,value:"ok")
        XCTAssertEqual(value.text,"😀\r\noklet x = \n")
        XCTAssertEqual(value.cursor,6)
        XCTAssertThrowsError(try AgentCompletion.insert(expected:s,current:s+"x",expectedCursor:4,currentCursor:4,value:"ok"))
        XCTAssertThrowsError(try AgentCompletion.insert(expected:s,current:s,expectedCursor:4,currentCursor:5,value:"ok"))
        XCTAssertThrowsError(try AgentCompletion.insert(expected:s,current:s,expectedCursor:4,currentCursor:4,value:String(repeating:"x",count:8193)))
    }
    func testStrictResponseAndPayload()throws{
        XCTAssertEqual(try AgentCompletion.parse(#"{"insertion":"  x\n"}"#),"  x\n")
        XCTAssertThrowsError(try AgentCompletion.parse(#"{"insertion":"x","command":"ls"}"#))
        XCTAssertThrowsError(try AgentCompletion.parse("not JSON"))
        let context=AgentCompletion.Context(path:"main.py",before:"def f():\n    ",after:"\n")
        for provider in AgentProtocol.Provider.allCases{
            let p=try AgentProtocol.payload(provider:provider,endpoint:provider.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"Continue code",path:"",source:nil,maxTokens:1024,completionContext:context)
            let body=String(decoding:p.body,as:UTF8.self)
            XCTAssertTrue(body.contains("cursorContext"))
            XCTAssertTrue(body.contains("main.py"))
            XCTAssertFalse(body.contains("fixture-key"))
        }
        let invalid=AgentCompletion.Context(path:"../escape",before:"",after:"")
        XCTAssertThrowsError(try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"Continue code",path:"",source:nil,maxTokens:1024,completionContext:invalid))
    }
}
