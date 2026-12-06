import XCTest
@testable import PocketDev

final class AgentTasksTests: XCTestCase {
    let wire = #"{"explanation":"check","steps":[{"kind":"validate_json","path":"data.json"},{"kind":"run_javascript","path":"test.js"}]}"#
    func testAuthorizationAndSyntax() throws {
        let plan = try AgentTasks.parse(wire, allowed:["data.json","test.js"])
        XCTAssertEqual(plan.steps.count,2)
        XCTAssertThrowsError(try AgentTasks.parse(wire,allowed:["data.json"]))
        XCTAssertThrowsError(try AgentTasks.parse(wire.replacingOccurrences(of:"run_javascript",with:"shell"),allowed:["data.json","test.js"]))
        XCTAssertThrowsError(try AgentTasks.parse(wire.replacingOccurrences(of:"test.js",with:"test.py"),allowed:["data.json","test.py"]))
        XCTAssertThrowsError(try AgentTasks.parse(wire.replacingOccurrences(of:"test.js",with:"TEST.js"),allowed:["data.json","test.js"]))
        XCTAssertThrowsError(try AgentTasks.parse(wire.replacingOccurrences(of:"\"path\":\"test.js\"",with:"\"path\":\"test.js\",\"command\":\"anything\""),allowed:["data.json","test.js"]))
        XCTAssertTrue(AgentTasks.validateJSON(plan.steps[0],source:#"{"x":1}"#).passed)
        XCTAssertFalse(AgentTasks.validateJSON(plan.steps[0],source:"{").passed)
        XCTAssertThrowsError(try AgentTasks.verify(expected:"é",current:"e\u{301}"))
        XCTAssertNoThrow(try AgentTasks.verify(expected:"hello",current:"hello"))
        let report=AgentTasks.report(Array(repeating:.init(step:plan.steps[0],passed:false,output:String(repeating:"😀",count:3000)),count:6))
        XCTAssertLessThanOrEqual(report.utf8.count,8002)
        XCTAssertTrue(report.contains("FAIL validate_json data.json"))
    }
    func testPythonAvailabilityAndWrapper() throws {
        let wire = #"{"explanation":"verify","steps":[{"kind":"check_python","path":"a.py"},{"kind":"run_python","path":"a.py"}]}"#
        XCTAssertThrowsError(try AgentTasks.parse(wire,allowed:["a.py"]))
        let plan=try AgentTasks.parse(wire,allowed:["a.py"],pythonAvailable:true)
        XCTAssertEqual(plan.steps.map(\.kind),[.checkPython,.runPython])
        XCTAssertThrowsError(try AgentTasks.parse(wire,allowed:["b.py"],pythonAvailable:true))
        let url=URL(fileURLWithPath:"/tmp/weird'😀.py")
        let source="print('😀')"
        let check=try AgentPythonTask.wrapper(source:source,file:url,kind:.checkPython)
        let run=try AgentPythonTask.wrapper(source:source,file:url,kind:.runPython)
        XCTAssertTrue(check.contains("compile("))
        XCTAssertFalse(check.contains("exec(_pd_code"))
        XCTAssertTrue(run.contains("exec(_pd_code"))
        XCTAssertTrue(run.contains("StringIO('')"))
        XCTAssertFalse(run.contains(source))
        XCTAssertThrowsError(try AgentPythonTask.wrapper(source:"\0",file:url,kind:.runPython))
        XCTAssertThrowsError(try AgentPythonTask.wrapper(source:source,file:url,kind:.validateJSON))
    }
    func testTaskPayload() throws {
        let refs=[AgentContext.Snapshot(path:"data.json",text:"{}")]
        let payload=try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"Check",path:"",source:nil,maxTokens:1024,contextFiles:refs,taskPlan:true)
        let body=String(decoding:payload.body,as:UTF8.self)
        XCTAssertTrue(body.contains("validate_json"))
        XCTAssertTrue(body.contains("data.json"))
        XCTAssertThrowsError(try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"m",mode:.explain,prompt:"Check",path:"",source:nil,maxTokens:1024,taskPlan:true))
    }
}
