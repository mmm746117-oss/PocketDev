import Foundation

/// The model may propose only these fixed operations on explicitly supplied paths.
enum AgentTasks {
    enum Kind: String, Codable, Sendable {
        case validateJSON = "validate_json"
        case runJavaScript = "run_javascript"
        case checkPython = "check_python"
        case runPython = "run_python"
    }
    struct Step: Codable, Hashable, Identifiable, Sendable {
        let kind: Kind
        let path: String
        var id: String { kind.rawValue + ":" + path }
    }
    struct Plan: Sendable {
        let explanation: String
        let steps: [Step]
    }
    struct Outcome: Sendable {
        let step: Step
        let passed: Bool
        let output: String
    }
    enum Failure: LocalizedError {
        case invalid, stale
        var errorDescription: String? {
            switch self {
            case .invalid: return "Invalid or unauthorized task proposal."
            case .stale: return "A reviewed file changed. Request a new task plan."
            }
        }
    }
    static func parse(_ text: String, allowed: [String], pythonAvailable: Bool = false) throws -> Plan {
        guard text.utf8.count <= 32768, !allowed.isEmpty, allowed.count <= 6,
              let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String:Any],
              Set(object.keys) == ["explanation", "steps"],
              let explanation = object["explanation"] as? String, explanation.utf8.count <= 8192,
              let rows = object["steps"] as? [[String:Any]], (1...6).contains(rows.count) else { throw Failure.invalid }
        var steps: [Step] = [], seen = Set<String>()
        for row in rows {
            guard Set(row.keys) == ["kind", "path"], let name = row["kind"] as? String,
                  let kind = Kind(rawValue: name), let path = row["path"] as? String,
                  allowed.contains(where: { Data($0.utf8) == Data(path.utf8) }),
                  path.utf8.count <= 1024 else { throw Failure.invalid }
            guard supports(kind, path: path, pythonAvailable: pythonAvailable) else { throw Failure.invalid }
            let step = Step(kind: kind, path: path)
            guard seen.insert(step.id.lowercased()).inserted else { throw Failure.invalid }
            steps.append(step)
        }
        return Plan(explanation: explanation, steps: steps)
    }
    static func supports(_ kind: Kind, path: String, pythonAvailable: Bool) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        switch kind {
        case .validateJSON: return ext == "json"
        case .runJavaScript: return ["js", "cjs"].contains(ext)
        case .checkPython, .runPython: return pythonAvailable && ext == "py"
        }
    }

    static func verify(expected: String, current: String) throws {
        guard Data(expected.utf8) == Data(current.utf8) else { throw Failure.stale }
    }
    static func validateJSON(_ step: Step, source: String) -> Outcome {
        guard step.kind == .validateJSON, source.utf8.count <= 65536 else {
            return Outcome(step: step, passed: false, output: "Invalid JSON task or size limit.")
        }
        do {
            _ = try JSONSerialization.jsonObject(with: Data(source.utf8), options: [.fragmentsAllowed])
            return Outcome(step: step, passed: true, output: "Foundation JSON parser accepted the file (syntax only).")
        } catch {
            return Outcome(step: step, passed: false, output: "Foundation JSON parser rejected the file: " + error.localizedDescription)
        }
    }
    /// A bounded, explicitly reviewed report; output is untrusted and never executed.
    static func report(_ outcomes: [Outcome]) -> String {
        var lines: [String] = []
        for result in outcomes.prefix(6) {
            let output = String(decoding: result.output.utf8.prefix(960), as: UTF8.self)
            lines.append("\(result.passed ? "PASS" : "FAIL") \(result.step.kind.rawValue) \(result.step.path)\n\(output)")
        }
        return String(decoding: lines.joined(separator: "\n\n").utf8.prefix(8000), as: UTF8.self)
    }
}
