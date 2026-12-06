import Foundation

enum EditorSession {
    struct State: Codable, Equatable, Sendable {
        let tabs:[String]
        let active:String?
    }
    private struct Record: Codable { let project:String; let state:State }
    private static func decode(_ data:String)->[Record] {
        guard data.utf8.count<=262144,let records=try? JSONDecoder().decode([Record].self,from:Data(data.utf8)),records.count<=16 else{return []}
        return records
    }
    static func restore(_ data:String,project:String,available:Set<String>)->State {
        let saved=decode(data).first{$0.project==project}?.state
        var seen=Set<String>()
        let tabs=Array((saved?.tabs ?? []).filter{available.contains($0) && seen.insert($0).inserted}.prefix(32))
        let active=saved?.active.flatMap{tabs.contains($0) ? $0:nil}
        return .init(tabs:tabs,active:active)
    }
    static func store(_ data:String,project:String,tabs:[String],active:String?)->String {
        guard project.utf8.count<=80 else{return data}
        var seen=Set<String>()
        let paths=Array(tabs.filter{!$0.isEmpty && $0.utf8.count<=2048 && seen.insert($0).inserted}.prefix(32))
        var records=decode(data).filter{$0.project != project}
        records.append(.init(project:project,state:.init(tabs:paths,active:active.flatMap{paths.contains($0) ? $0:nil})))
        records=Array(records.suffix(16))
        while !records.isEmpty {
            if let value=try? JSONEncoder().encode(records),value.count<=262144{return String(decoding:value,as:UTF8.self)}
            records.removeFirst()
        }
        return "[]"
    }
}
