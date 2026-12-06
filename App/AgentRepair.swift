import Foundation

/// A repair round never widens the reviewed file or execution scope.
enum AgentRepair {
    static let maxRounds = 3
    static func targets(_ snapshots:[AgentContext.Snapshot], selected:Set<String>) throws -> [AgentContext.Snapshot] {
        guard !selected.isEmpty,selected.isSubset(of:Set(snapshots.map(\.path)) ) else {throw AgentTasks.Failure.invalid}
        let result=snapshots.filter{selected.contains($0.path)}
        try AgentProjectPlan.validateTargets(existing:result,create:[])
        return result
    }
    static func updated(_ snapshots:[AgentContext.Snapshot], plan:AgentProjectPlan.Plan, selected:Set<String>) throws -> [AgentContext.Snapshot] {
        guard !selected.isEmpty,selected.isSubset(of:Set(plan.changes.map(\.path))),selected.isSubset(of:Set(snapshots.map(\.path))) else {throw AgentTasks.Failure.invalid}
        var changed=false
        let next=snapshots.map{file -> AgentContext.Snapshot in
            guard selected.contains(file.path),let edit=plan.changes.first(where:{$0.path==file.path}) else{return file}
            if Data(file.text.utf8) != Data(edit.replacement.utf8){changed=true}
            return .init(path:file.path,text:edit.replacement)
        }
        guard changed else{throw AgentTasks.Failure.invalid}
        try AgentContext.validate(next,activePath:"",activeSource:nil)
        return next
    }
    static func complete(_ steps:[AgentTasks.Step],outcomes:[AgentTasks.Outcome])->Bool {
        !steps.isEmpty && steps == outcomes.map(\.step) && Set(steps).count==steps.count
    }
    struct Comparison:Equatable,Sendable {
        let improved:Int
        let regressed:Int
        let stillFailing:Int
        let stillPassing:Int
    }
    static func compare(_ before:[AgentTasks.Outcome],_ after:[AgentTasks.Outcome])->Comparison? {
        guard complete(before.map(\.step),outcomes:after) else{return nil}
        var better=0,worse=0,failed=0,passed=0
        for (a,b) in zip(before,after){
            switch (a.passed,b.passed){
            case (false,true):better+=1
            case (true,false):worse+=1
            case (false,false):failed+=1
            case (true,true):passed+=1
            }
        }
        return .init(improved:better,regressed:worse,stillFailing:failed,stillPassing:passed)
    }
}
