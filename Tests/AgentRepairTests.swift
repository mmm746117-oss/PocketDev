import XCTest
@testable import PocketDev

final class AgentRepairTests:XCTestCase {
    func testReviewedRepairAndRetest()throws{
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:root)}
        let refs=[AgentContext.Snapshot(path:"data.json",text:"{"),.init(path:"other.json",text:"[]")]
        for ref in refs{try Data(ref.text.utf8).write(to:root.appendingPathComponent(ref.path))}
        let steps=[AgentTasks.Step(kind:.validateJSON,path:"data.json"),.init(kind:.validateJSON,path:"other.json")]
        let before=zip(steps,refs).map{AgentTasks.validateJSON($0,source:$1.text)}
        XCTAssertTrue(AgentRepair.complete(steps,outcomes:before))
        XCTAssertFalse(AgentRepair.complete(steps,outcomes:[before[0]]))
        XCTAssertThrowsError(try AgentRepair.targets(refs,selected:["unknown.json"]))
        let targets=try AgentRepair.targets(refs,selected:["data.json"])
        XCTAssertEqual(targets.count,1)
        let plan=try AgentProjectPlan.parse(#"{"explanation":"fix syntax","changes":[{"path":"data.json","replacement":"{}"}]}"#,existing:targets,create:[])
        XCTAssertThrowsError(try AgentRepair.updated(refs,plan:plan,selected:["other.json"]))
        let next=try AgentRepair.updated(refs,plan:plan,selected:["data.json"])
        XCTAssertEqual(next[1],refs[1])
        try AgentProjectPlan.apply(root:root,plan:plan,existing:targets,create:[],selected:["data.json"])
        let actual=try next.map{try AgentContext.read(root:root,path:$0.path)}
        XCTAssertEqual(actual,next)
        let after=zip(steps,actual).map{AgentTasks.validateJSON($0,source:$1.text)}
        XCTAssertEqual(AgentRepair.compare(before,after),.init(improved:1,regressed:0,stillFailing:0,stillPassing:1))
        XCTAssertEqual(AgentRepair.compare(after,before),.init(improved:0,regressed:1,stillFailing:0,stillPassing:1))
        XCTAssertNil(AgentRepair.compare(before,Array(after.reversed())))
        XCTAssertThrowsError(try AgentProjectPlan.apply(root:root,plan:plan,existing:targets,create:[],selected:["data.json"]))
    }
}
