import XCTest
@testable import PocketDev

final class AgentProtocolTests: XCTestCase {
    func testReasoningResponseAndLargerBudget() throws {
        let url="https://integrate.api.nvidia.com/v1/chat/completions"
        let payload=try AgentProtocol.payload(provider:.compatible,endpoint:url,key:"fixture-key",model:"fixture/model",mode:.explain,prompt:"Explain",path:"",source:nil,maxTokens:32768)
        let json=try XCTUnwrap(JSONSerialization.jsonObject(with:payload.body) as? [String:Any])
        XCTAssertEqual(json["max_tokens"] as? Int,32768)
        XCTAssertThrowsError(try AgentProtocol.text(provider:.compatible,data:Data(#"{"choices":[{"finish_reason":"length","message":{"content":null,"reasoning_content":"thinking"}}]}"#.utf8))) {error in XCTAssertEqual(error.localizedDescription,AgentProtocol.Failure.truncated.localizedDescription)}
        XCTAssertThrowsError(try AgentProtocol.text(provider:.compatible,data:Data(#"{"choices":[{"finish_reason":"stop","message":{"content":null,"reasoning_content":"thinking"}}]}"#.utf8)))
        XCTAssertEqual(try AgentProtocol.text(provider:.compatible,data:Data(#"{"choices":[{"finish_reason":"stop","message":{"content":[{"type":"text","text":"final"}],"reasoning_content":"hidden"}}]}"#.utf8)),"final")
    }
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
    func testCompletionUsageAcrossProviders() throws {
        let cases: [(AgentProtocol.Provider, String, AgentProtocol.Usage?)] = [
            (.compatible, #"{"choices":[{"finish_reason":"stop","message":{"content":"hello"}}],"usage":{"prompt_tokens":10,"completion_tokens":5}}"#, .init(input: 10, output: 5)),
            (.anthropic, #"{"stop_reason":"end_turn","content":[{"type":"text","text":"hello"}],"usage":{"input_tokens":10,"cache_creation_input_tokens":null,"cache_read_input_tokens":12,"output_tokens":5}}"#, .init(input: 22, output: 5)),
            (.gemini, #"{"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"hello"}]}}],"usageMetadata":{"promptTokenCount":10,"candidatesTokenCount":5,"thoughtsTokenCount":3}}"#, .init(input: 10, output: 8)),
            (.compatible, #"{"choices":[{"finish_reason":"stop","message":{"content":"hello"}}],"usage":{"prompt_tokens":true,"completion_tokens":5}}"#, nil),
            (.compatible, #"{"choices":[{"finish_reason":"stop","message":{"content":"hello"}}],"usage":{"prompt_tokens":-3,"completion_tokens":5}}"#, nil)
        ]
        for (provider, json, usage) in cases {
            let result = try AgentProtocol.completion(provider: provider, data: Data(json.utf8))
            XCTAssertEqual(result.text, "hello")
            XCTAssertEqual(result.usage, usage)
        }
    }

    func testExplicitContextAndHistory() throws {
        let file = AgentContext.Snapshot(path:"src/helper.py",text:"def helper(): pass")
        let turn = AgentContext.Turn(question:"prior question",answer:"prior answer")
        let p = try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.edit,prompt:"fix",path:"main.py",source:"old",maxTokens:1024,contextFiles:[file],history:[turn])
        let json = String(decoding:p.body,as:UTF8.self)
        XCTAssertTrue(json.contains("helper.py"))
        XCTAssertTrue(json.contains("prior question"))
        XCTAssertThrowsError(try AgentContext.validate([file,file],activePath:"main.py",activeSource:"old"))
        XCTAssertThrowsError(try AgentContext.validate([file],activePath:"src/helper.py",activeSource:"old"))
        XCTAssertFalse(AgentContext.validPath("../secret.py"))
        XCTAssertFalse(AgentContext.validPath("src/.env"))
        XCTAssertFalse(AgentContext.validPath("src/credentials.json"))
        XCTAssertEqual(AgentContext.boundedHistory(Array(repeating:turn,count:12)).count,6)
        XCTAssertTrue(AgentContext.boundedHistory([.init(question:"x",answer:String(repeating:"a",count:32769))]).isEmpty)
    }
    func testContextFilesystemBoundaries() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let file = try WorkspaceFiles.create(root:root,path:"src/main.py")
        try Data("print(42)".utf8).write(to:file)
        XCTAssertEqual(try AgentContext.read(root:root,path:"src/main.py").text,"print(42)")
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("alias.py"),withDestinationURL:file)
        XCTAssertThrowsError(try AgentContext.read(root:root,path:"alias.py"))
        try Data(repeating:65,count:65537).write(to:file)
        XCTAssertThrowsError(try AgentContext.read(root:root,path:"src/main.py"))
        try Data([0,1]).write(to:file)
        XCTAssertThrowsError(try AgentContext.read(root:root,path:"src/main.py"))
    }
    func testEscapedReplacementGuard() throws {
        XCTAssertThrowsError(try AgentProtocol.validateReplacement(#"import random\n\ndef main():\n    print(42)"#,path:"main.py"))
        XCTAssertNoThrow(try AgentProtocol.validateReplacement("import random\n\ndef main():\n    print(42)\n",path:"main.py"))
        XCTAssertNoThrow(try AgentProtocol.validateReplacement(#"print("a\nb\nc")"#,path:"main.py"))
        XCTAssertNoThrow(try AgentProtocol.validateReplacement(#"literal\ntext\nexample"#,path:"notes.txt"))
        XCTAssertThrowsError(try AgentProtocol.proposal(#"{"explanation":"fix","replacement":"import random\\n\\nprint(42)"}"#,path:"main.py"))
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
