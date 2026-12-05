import XCTest
@testable import PocketDev

final class AgentProtocolTests: XCTestCase {
    func testProviderPayloadAndContextConsent() throws {
        for provider in AgentProtocol.Provider.allCases {
            let result = try AgentProtocol.payload(provider:provider,endpoint:provider.defaultEndpoint,key:"fixture-key",model:"fixture-model",mode:.explain,prompt:"Explain",path:"secret.py",source:nil,maxTokens:1024)
            XCTAssertEqual(result.url.scheme,"https")
            let body = String(decoding:result.body,as:UTF8.self)
            XCTAssertFalse(body.contains("fixture-key"))
            XCTAssertFalse(body.contains("secret.py"))
            XCTAssertTrue(body.contains("Explain"))
        }
        XCTAssertThrowsError(try AgentProtocol.endpoint(provider:.compatible,input:"http://example.invalid/v1/chat/completions",model:"m"))
        XCTAssertThrowsError(try AgentProtocol.endpoint(provider:.compatible,input:"https://user:pass@example.invalid/chat/completions",model:"m"))
        XCTAssertThrowsError(try AgentProtocol.endpoint(provider:.gemini,input:"https://example.invalid/v1beta/models/",model:"m"))
        XCTAssertThrowsError(try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.edit,prompt:"edit",path:"x",source:nil,maxTokens:1024))
    }
    func testResponseAdaptersAndTruncation() throws {
        let fixtures:[(AgentProtocol.Provider,[String:Any])] = [
            (.compatible,["choices":[["finish_reason":"stop","message":["content":"hello"]]]]),
            (.anthropic,["stop_reason":"end_turn","content":[["type":"text","text":"hello"]]]),
            (.gemini,["candidates":[["finishReason":"STOP","content":["parts":[["text":"hello"]]]]]])
        ]
        for (provider,object) in fixtures {
            XCTAssertEqual(try AgentProtocol.text(provider:provider,data:JSONSerialization.data(withJSONObject:object)),"hello")
        }
        XCTAssertThrowsError(try AgentProtocol.text(provider:.compatible,data:Data(#"{"choices":[{"finish_reason":"length","message":{"content":"partial"}}]}"#.utf8)))
        XCTAssertThrowsError(try AgentProtocol.text(provider:.gemini,data:Data(#"{"candidates":[{"finishReason":"MAX_TOKENS","content":{"parts":[{"text":"partial"}]}}]}"#.utf8)))
    }
    func testEditValidationAndPreview() throws {
        let p = try AgentProtocol.proposal(#"{"explanation":"fix","replacement":"a\nc\n"}"#)
        XCTAssertEqual(p.replacement,"a\nc\n")
        XCTAssertThrowsError(try AgentProtocol.proposal(#"{"explanation":"fix","replacement":"x","command":"rm"}"#))
        XCTAssertThrowsError(try AgentProtocol.proposal("not JSON"))
        XCTAssertThrowsError(try AgentProtocol.validateEdit(expected:"old",current:"new",replacement:"x"))
        XCTAssertThrowsError(try AgentProtocol.validateEdit(expected:"é",current:"e\u{301}",replacement:"x"))
        XCTAssertNoThrow(try AgentProtocol.validateEdit(expected:"old",current:"old",replacement:"new"))
        XCTAssertTrue(AgentProtocol.preview(before:"a\nb\n",after:p.replacement).contains("- b"))
        XCTAssertTrue(AgentProtocol.preview(before:"a\nb\n",after:p.replacement).contains("+ c"))
        let longLine = String(repeating:"x",count:400)
        XCTAssertTrue(AgentProtocol.preview(before:"old",after:longLine).contains("Preview truncated"))
    }
}
