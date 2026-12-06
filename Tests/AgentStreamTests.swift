import XCTest
@testable import PocketDev

final class AgentStreamTests:XCTestCase {
    private func parse(_ wire:String, provider:AgentProtocol.Provider = .compatible)throws->AgentProtocol.Completion {
        var s=AgentStream(provider:provider)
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
        XCTAssertEqual((body["stream_options"] as? [String: Bool])?["include_usage"], true)
        let custom = try AgentProtocol.payload(provider:.compatible,endpoint:"https://provider.example/v1/chat/completions",key:"fixture-key",model:"m",mode:.explain,prompt:"hello",path:"",source:nil,maxTokens:1024,stream:true)
        let customBody = try XCTUnwrap(JSONSerialization.jsonObject(with: custom.body) as? [String: Any])
        XCTAssertNil(customBody["stream_options"])
        let claude = try AgentProtocol.payload(provider:.anthropic,endpoint:AgentProtocol.Provider.anthropic.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"hello",path:"",source:nil,maxTokens:1024,stream:true)
        let claudeBody = try XCTUnwrap(JSONSerialization.jsonObject(with: claude.body) as? [String: Any])
        XCTAssertEqual(claude.url.path, "/v1/messages")
        XCTAssertEqual(claude.headers["Accept"], "text/event-stream")
        XCTAssertEqual(claudeBody["stream"] as? Bool, true)

        let gemini = try AgentProtocol.payload(provider:.gemini,endpoint:AgentProtocol.Provider.gemini.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"hello",path:"",source:nil,maxTokens:1024,stream:true)
        XCTAssertEqual(gemini.url.absoluteString, "https://generativelanguage.googleapis.com/v1beta/models/m:streamGenerateContent?alt=sse")
        XCTAssertEqual(gemini.headers["Accept"], "text/event-stream")
        XCTAssertEqual(gemini.headers["x-goog-api-key"], "fixture-key")
        let original = try AgentProtocol.payload(provider:.gemini,endpoint:AgentProtocol.Provider.gemini.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"hello",path:"",source:nil,maxTokens:1024)
        XCTAssertEqual(original.url.absoluteString, "https://generativelanguage.googleapis.com/v1beta/models/m:generateContent")
        XCTAssertNil(original.headers["Accept"])
    }
    func testClaudeStreamingTracksBlockOrderAndFinalUsage() throws {
        let start = event(#"{"type":"message_start","message":{"role":"assistant","content":[],"usage":{"input_tokens":22,"output_tokens":1}}}"#)
        let thinking = event(#"{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#)
            + event(#"{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"private"}}"#)
            + event(#"{"type":"content_block_stop","index":0}"#)
        let text = event(#"{"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}"#)
            + event(#"{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"hello 😀"}}"#)
            + event(#"{"type":"content_block_stop","index":1}"#)
        let finish = event(#"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":8}}"#)
        let done = event(#"{"type":"message_stop"}"#)
        let value = try parse(start + thinking + text + finish + done, provider: .anthropic)
        XCTAssertEqual(value.text, "hello 😀")
        XCTAssertEqual(value.usage, .init(input: 22, output: 8))
        XCTAssertThrowsError(try parse(start + thinking + text + finish, provider: .anthropic))
        XCTAssertThrowsError(try parse(start + text + finish + done, provider: .anthropic))
        XCTAssertThrowsError(try parse(start + event(#"{"type":"content_block_start","index":0,"content_block":{"type":"tool_use"}}"#), provider: .anthropic))
        XCTAssertThrowsError(try parse(start + thinking + text + finish.replacingOccurrences(of: "end_turn", with: "max_tokens") + done, provider: .anthropic)) {
            XCTAssertEqual($0 as? AgentStream.Failure, .truncated)
        }
    }

    func testGeminiStreamingRequiresCleanStopAndHidesThoughts() throws {
        let thought = event(#"{"candidates":[{"content":{"parts":[{"text":"private","thought":true}]}}]}"#)
        let text = event(#"{"candidates":[{"index":0,"content":{"parts":[{"text":"hello 😀"}]}}]}"#)
        let finish = event(#"{"candidates":[{"index":0,"finishReason":"STOP"}]}"#)
        let usage = event(#"{"usageMetadata":{"promptTokenCount":16,"candidatesTokenCount":5,"thoughtsTokenCount":4}}"#)
        let value = try parse(thought + text + finish + usage, provider: .gemini)
        XCTAssertEqual(value.text, "hello 😀")
        XCTAssertEqual(value.usage, .init(input: 16, output: 9))
        XCTAssertThrowsError(try parse(text + usage, provider: .gemini))
        XCTAssertThrowsError(try parse(text + finish + "data: {", provider: .gemini))
        XCTAssertThrowsError(try parse(text + finish + text, provider: .gemini))
        XCTAssertThrowsError(try parse(text + event(#"{"candidates":[{"content":{"parts":[{"functionCall":{"name":"tool"}}]}}]}"#), provider: .gemini))
        XCTAssertThrowsError(try parse(event(#"{"promptFeedback":{"blockReason":"SAFETY"}}"#), provider: .gemini))
        XCTAssertThrowsError(try parse(text + finish.replacingOccurrences(of: "STOP", with: "MAX_TOKENS"), provider: .gemini)) {
            XCTAssertEqual($0 as? AgentStream.Failure, .truncated)
        }
    }

}
