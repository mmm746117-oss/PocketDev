import Foundation

enum EditorSession {
    struct State: Codable, Equatable, Sendable {
        let tabs:[String]
        let active:String?
        var layout: WorkspaceLayout? = nil
        var split: String? = nil
        var splitVertical: Bool? = nil
        var positions: [String: WorkspaceReadingPosition]? = nil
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
        let split = saved?.split.flatMap { available.contains($0) && $0 != active && active != nil ? $0 : nil }
        let positions = cleanPositions(saved?.positions ?? [:], tabs: tabs + [split].compactMap { $0 })
        return .init(tabs: tabs, active: active, layout: saved?.layout?.sanitized,
                     split: split, splitVertical: saved?.splitVertical, positions: positions.isEmpty ? nil : positions)
    }
    private static func cleanPositions(_ positions: [String: WorkspaceReadingPosition], tabs: [String]) -> [String: WorkspaceReadingPosition] {
        var result: [String: WorkspaceReadingPosition] = [:]
        for path in tabs {
            if let position = positions[path]?.sanitized { result[path] = position }
        }
        return result
    }

    static func store(_ data:String,project:String,tabs:[String],active:String?,
                      layout: WorkspaceLayout? = nil, split: String? = nil, splitVertical: Bool? = nil,
                      positions: [String: WorkspaceReadingPosition] = [:])->String {
        guard project.utf8.count<=80 else{return data}
        var seen=Set<String>()
        let paths=Array(tabs.filter{!$0.isEmpty && $0.utf8.count<=2048 && seen.insert($0).inserted}.prefix(32))
        var records=decode(data).filter{$0.project != project}
        let active = active.flatMap { paths.contains($0) ? $0 : nil }
        let split = split.flatMap { !$0.isEmpty && $0.utf8.count <= 2048 && $0 != active && active != nil ? $0 : nil }
        let positions = cleanPositions(positions, tabs: paths + [split].compactMap { $0 })
        let state = State(tabs: paths, active: active, layout: layout?.sanitized, split: split,
                          splitVertical: splitVertical, positions: positions.isEmpty ? nil : positions)
        records.append(.init(project: project, state: state))
        records=Array(records.suffix(16))
        while !records.isEmpty {
            if let value=try? JSONEncoder().encode(records),value.count<=262144{return String(decoding:value,as:UTF8.self)}
            records.removeFirst()
        }
        return "[]"
    }
}
