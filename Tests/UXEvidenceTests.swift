import XCTest
@testable import PocketDev

final class UXEvidenceTests: XCTestCase {
    func testFileRunSelectionAndRuntimeAvailability() {
        let js = URL(fileURLWithPath: "/workspace/main.CJS")
        let python = URL(fileURLWithPath: "/workspace/main.py")
        let wasm = URL(fileURLWithPath: "/workspace/main.wasm")
        XCTAssertEqual(LocalFileRun(file: js).runtime(selected: js, pythonAvailable: false), .javaScript)
        XCTAssertNil(LocalFileRun(file: js).runtime(selected: python, pythonAvailable: true))
        XCTAssertNil(LocalFileRun(file: js).runtime(selected: nil, pythonAvailable: true))
        XCTAssertNil(LocalFileRun(file: python).runtime(selected: python, pythonAvailable: false))
        XCTAssertEqual(LocalFileRun(file: python).runtime(selected: python, pythonAvailable: true), .python)
        XCTAssertNil(LocalFileRun(file: wasm).runtime(selected: wasm, pythonAvailable: true))
        XCTAssertNotEqual(LocalFileRun(file: js), LocalFileRun(file: js))
    }

    func testSummaryUsesAnAllowlistAndPreservesTheExplicitDetailedExport() throws {
        let detail = "private runtime output containing a token and a path"
        let sample = DiagnosticResult(name: "Fixture", outcome: "FAIL", detail: detail, milliseconds: 3)
        let report = DiagnosticReport(version: "1", build: "53", revision: "test", osVersion: "test",
                                      date: Date(timeIntervalSince1970: 0), results: [sample])
        let summary = try report.export(detailed: false, feedback: .init(workflow: .running, result: .assisted))
        let summaryFields = try XCTUnwrap(JSONSerialization.jsonObject(with: summary) as? [String: Any])
        let tests = try XCTUnwrap(summaryFields["results"] as? [[String: Any]])
        XCTAssertEqual(Set(try XCTUnwrap(tests.first).keys), ["name", "outcome", "milliseconds"])
        XCTAssertNotNil(summaryFields["feedback"])
        XCTAssertFalse(String(decoding: summary, as: UTF8.self).contains(detail))
        let noFeedback = try report.export(detailed: false)
        XCTAssertFalse(String(decoding: noFeedback, as: UTF8.self).contains("\"feedback\""))
        let detailed = try report.export(detailed: true)
        XCTAssertTrue(String(decoding: detailed, as: UTF8.self).contains(detail))
    }
}
