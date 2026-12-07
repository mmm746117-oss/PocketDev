import Foundation

struct DiagnosticResult: Codable, Identifiable {
    var id = UUID()
    let name: String
    let outcome: String
    let detail: String
    let milliseconds: Double
}

struct DiagnosticReport: Codable {
    let version: String
    let build: String
    let revision: String
    let osVersion: String
    let date: Date
    let results: [DiagnosticResult]
}

struct UXFeedback: Codable, Equatable {
    enum Workflow: String, CaseIterable, Codable {
        case unspecified = "Choose a workflow"
        case editing = "Opening or editing files"
        case running = "Running or testing code"
        case ai = "Using AI"
        case git = "Git and builds"
        case recovery = "Recovery"
        case other = "Other"
    }

    enum Result: String, CaseIterable, Codable {
        case unspecified = "Choose a result"
        case completed = "Completed independently"
        case assisted = "Completed with help"
        case blocked = "Could not finish"
    }

    enum Difficulty: String, CaseIterable, Codable {
        case unspecified = "Choose a difficulty"
        case none = "None"
        case discovery = "Finding the control"
        case understanding = "Understanding what to do"
        case responsiveness = "Waiting for the app"
        case accessibility = "Accessing or operating the control"
        case recovery = "Recovering from a problem"
    }

    var workflow: Workflow = .unspecified
    var result: Result = .unspecified
    var difficulty: Difficulty = .unspecified

    var isEmpty: Bool { self == UXFeedback() }
}

extension DiagnosticReport {
    private struct Summary: Encodable {
        struct Test: Encodable {
            let name: String
            let outcome: String
            let milliseconds: Double
        }

        let schemaVersion = 1
        let version: String
        let build: String
        let revision: String
        let osVersion: String
        let date: Date
        let results: [Test]
        let feedback: UXFeedback?
    }

    func export(detailed: Bool, feedback: UXFeedback = UXFeedback()) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if detailed { return try encoder.encode(self) }
        let tests = results.map { result in
            Summary.Test(name: result.name, outcome: result.outcome, milliseconds: result.milliseconds)
        }
        return try encoder.encode(Summary(version: version, build: build, revision: revision, osVersion: osVersion,
                                          date: date, results: tests, feedback: feedback.isEmpty ? nil : feedback))
    }
}
