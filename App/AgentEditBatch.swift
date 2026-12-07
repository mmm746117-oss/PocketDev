import Foundation

/// Only existing, explicitly supplied UTF-8 files. No creation, deletion, command or rename.
enum AgentEditBatch {
    struct Change: Codable, Sendable, Identifiable {
        let path: String
        let replacement: String
        var id: String { path }
    }
    struct Plan: Sendable {
        let explanation: String
        let changes: [Change]
    }
    struct Entry: Sendable, Identifiable {
        let before: AgentContext.Snapshot
        let after: Change
        var id: String { before.path }
    }
    struct Failure: LocalizedError {
        let message: String
        var errorDescription:String? { message }
    }
    static func parse(_ text:String, allowed:[AgentContext.Snapshot]) throws -> Plan {
        let data = Data(text.utf8)
        guard data.count <= 131072,
              let obj = try JSONSerialization.jsonObject(with:data) as? [String:Any],
              Set(obj.keys) == Set(["explanation","changes"]),
              let explanation = obj["explanation"] as? String, explanation.utf8.count <= 8192,
              let rows = obj["changes"] as? [[String:Any]], !rows.isEmpty, rows.count <= 7 else {
            throw AgentProtocol.Failure.proposal
        }
        var changes:[Change] = []
        for row in rows {
            guard Set(row.keys) == Set(["path","replacement"]),
                  let path = row["path"] as? String, let replacement = row["replacement"] as? String else {
                throw AgentProtocol.Failure.proposal
            }
            changes.append(Change(path:path,replacement:replacement))
        }
        let plan = Plan(explanation:explanation,changes:changes)
        _ = try entries(plan,allowed:allowed)
        return plan
    }
    static func entries(_ plan:Plan,allowed:[AgentContext.Snapshot]) throws -> [Entry] {
        guard !plan.changes.isEmpty, plan.changes.count <= 7, allowed.count <= 7 else {
            throw AgentProtocol.Failure.proposal
        }
        var seen = Set<String>(), total = 0, result:[Entry] = []
        for change in plan.changes {
            guard AgentContext.validPath(change.path), seen.insert(change.path.lowercased()).inserted,
                  let before = allowed.first(where:{Data($0.path.utf8) == Data(change.path.utf8)}),
                  change.replacement.utf8.count <= 65536, !change.replacement.contains("\0") else {
                throw AgentProtocol.Failure.proposal
            }
            try AgentProtocol.validateReplacement(change.replacement,path:change.path)
            total += change.replacement.utf8.count
            guard total <= AgentContext.maxBytes else { throw AgentProtocol.Failure.limit }
            if Data(before.text.utf8) != Data(change.replacement.utf8) {
                result.append(Entry(before:before,after:change))
            }
        }
        guard !result.isEmpty else { throw Failure(message:"No actual file changes.") }
        return result
    }
    /// Per-file atomic replacement, with preflight and best-effort rollback on ordinary errors.
    /// Not an atomic multi-file transaction; concurrent external writes/crashes are not covered.
    static func apply(root:URL,plan:Plan,allowed:[AgentContext.Snapshot],
                      writer:(Data,URL)throws->Void = { data,url in try data.write(to:url,options:.atomic) }) throws {
        let entries = try entries(plan,allowed:allowed)
        // Every shared snapshot must still match; related unchanged files may affect correctness.
        for snapshot in allowed {
            let actual = try AgentContext.read(root:root,path:snapshot.path)
            guard Data(actual.text.utf8) == Data(snapshot.text.utf8) else {
                throw Failure(message:"Stale snapshot: " + snapshot.path + ". No changes written.")
            }
        }
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        var attempted:[Entry] = []
        do {
            for entry in entries {
                let current = try AgentContext.read(root:base,path:entry.id)
                guard Data(current.text.utf8) == Data(entry.before.text.utf8) else {
                    throw Failure(message:"File changed during apply: " + entry.id)
                }
                attempted.append(entry)
                try writer(Data(entry.after.replacement.utf8),base.appendingPathComponent(entry.id))
                let written = try AgentContext.read(root:base,path:entry.id)
                guard Data(written.text.utf8) == Data(entry.after.replacement.utf8) else {
                    throw Failure(message:"Could not verify replacement: " + entry.id)
                }
            }
        } catch {
            var unresolved:[String] = []
            for entry in attempted.reversed() {
                do {
                    let current = try AgentContext.read(root:base,path:entry.id)
                    let actual = Data(current.text.utf8)
                    if actual == Data(entry.before.text.utf8) { continue }
                    guard actual == Data(entry.after.replacement.utf8) else {
                        unresolved.append(entry.id); continue
                    }
                    try Data(entry.before.text.utf8).write(to:base.appendingPathComponent(entry.id),options:.atomic)
                    let restored = try AgentContext.read(root:base,path:entry.id)
                    if Data(restored.text.utf8) != Data(entry.before.text.utf8) { unresolved.append(entry.id) }
                } catch { unresolved.append(entry.id) }
            }
            if unresolved.isEmpty {
                throw Failure(message:"Apply failed. Attempted changes rolled back. " + error.localizedDescription)
            }
            throw Failure(message:"Apply failed; manual recovery required for: " + unresolved.joined(separator:", ") + ". Original snapshots remain in the review screen. Do not overwrite external changes blindly.")
        }
    }
}
