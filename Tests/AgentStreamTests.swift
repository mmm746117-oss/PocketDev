import XCTest
@testable import PocketDev

final class AgentStreamTests:XCTestCase {
    private func parse(_ wire:String)throws->AgentStream.Result {
        var s=AgentStream()
        for b in wire.utf8{try s.feed(b)}
        return try s.finish()
    }
    private func event(_ json:String)->String{"data: "+json+"\r\n\r\n"}
    func testCompleteStreamAndUsage()throws{
        let first=event(#"{"choices":[{"index":0,"delta":{"reasoning_content":"private","content":null},"finish_reason":null}]}"#)
        let answer=event(#"{"choices":[{"index":0,"delta":{"content":"😀 hello"},"finish_reason":null}]}"#)
        let stop=event(#"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#)
        let usage=event(#"{"choices":[],"usage":{"prompt_tokens":12,"completion_tokens":4}}"#)
        let value=try parse(": ping\n\n"+first+answer+stop+usage+event("[DONE]"))
        XCTAssertEqual(value.text,"😀 hello")
        XCTAssertEqual(value.usage,.init(input:12,output:4))
    }
    func testFailClosed()throws{
        let answer=event(#"{"choices":[{"delta":{"content":"partial"},"finish_reason":null}]}"#)
        let stop=event(#"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#)
        let done=event("[DONE]")
        XCTAssertThrowsError(try parse(answer+stop))
        XCTAssertThrowsError(try parse(answer+done))
        XCTAssertThrowsError(try parse(event(#"{"choices":[{"delta":{"reasoning_content":"private"},"finish_reason":null}]}"#)+stop+done))
        XCTAssertThrowsError(try parse(answer+event(#"{"choices":[{"delta":{},"finish_reason":"length"}]}"#)))
        XCTAssertThrowsError(try parse(event(#"{"choices":[{"delta":{"tool_calls":[{}]},"finish_reason":null}]}"#)))
        XCTAssertThrowsError(try parse(event("not json")))
        XCTAssertThrowsError(try parse("data: "+String(repeating:"x",count:262145)))
    }
    func testStreamingPayload()throws{
        let p=try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"hello",path:"",source:nil,maxTokens:1024,stream:true)
        let body=try XCTUnwrap(JSONSerialization.jsonObject(with:p.body) as? [String:Any])
        XCTAssertEqual(body["stream"] as? Bool,true)
        XCTAssertEqual(p.headers["Accept"],"text/event-stream")
        XCTAssertThrowsError(try AgentProtocol.payload(provider:.anthropic,endpoint:AgentProtocol.Provider.anthropic.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"hello",path:"",source:nil,maxTokens:1024,stream:true))
    }
}
