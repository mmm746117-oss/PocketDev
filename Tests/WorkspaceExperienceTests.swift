import XCTest
@testable import PocketDev

final class WorkspaceExperienceTests: XCTestCase {
    func testPanelsLeaveRoomForTheEditor() {
        XCTAssertNil(WorkspaceLayout.assistantWidth(preferred: 300, detailWidth: 565, compact: false))
        XCTAssertNil(WorkspaceLayout.assistantWidth(preferred: 300, detailWidth: 800, compact: true))
        XCTAssertEqual(WorkspaceLayout.assistantWidth(preferred: 460, detailWidth: 600, compact: false), 274)
        XCTAssertEqual(WorkspaceLayout.terminalHeight(preferred: 580, editorColumnHeight: 240, compact: false), 112)
        XCTAssertEqual(WorkspaceLayout.terminalHeight(preferred: 580, editorColumnHeight: 500, compact: true), 240)
        XCTAssertEqual(WorkspaceLayout.terminalHeight(preferred: 580, editorColumnHeight: .infinity, compact: true), 0)
    }

    func testLayoutAndReadingPositionsRestorePerProject() {
        let old = #"[{"project":"one","state":{"tabs":["a"],"active":"a"}}]"#
        XCTAssertEqual(EditorSession.restore(old, project: "one", available: ["a"]).active, "a")
        var layout = WorkspaceLayout(mode: .focus)
        layout.terminalHeight = .infinity
        layout.explorerWidth = -40
        let updated = EditorSession.store(old, project: "two", tabs: ["b", "c"], active: "b", layout: layout,
                                          positions: ["b": .init(cursor: 3, scrollX: -30, scrollY: 160),
                                                      "c": .init(cursor: 5), "a": .init(cursor: 8)])
        let restored = EditorSession.restore(updated, project: "two", available: ["a", "b"])
        XCTAssertEqual(restored.layout?.mode, .focus)
        XCTAssertEqual(restored.layout?.explorerWidth, 180)
        XCTAssertEqual(restored.layout?.terminalHeight, 245)
        XCTAssertEqual(restored.positions, ["b": .init(cursor: 3, scrollX: 0, scrollY: 160)])
        XCTAssertNil(EditorSession.restore(updated, project: "one", available: ["a"]).positions)
    }

    func testRestoresSplitOnlyWhenBothEditorsAreAvailable() {
        let saved = EditorSession.store("", project: "one", tabs: ["a"], active: "a", split: "b",
                                        splitVertical: true, positions: ["b": .init(cursor: 9)])
        let restored = EditorSession.restore(saved, project: "one", available: ["a", "b"])
        XCTAssertEqual(restored.split, "b")
        XCTAssertEqual(restored.splitVertical, true)
        XCTAssertEqual(restored.positions?["b"]?.cursor, 9)
        XCTAssertNil(EditorSession.restore(saved, project: "one", available: ["a"]).split)
        XCTAssertNil(EditorSession.restore(saved, project: "one", available: ["b"]).positions)
    }

    func testCursorRestoreClampsStaleOffsetsAndUnicodeBoundaries() {
        XCTAssertEqual(WorkspaceReadingPosition(cursor: 99).cursorRange(in: "hello").location, 5)
        XCTAssertEqual(WorkspaceReadingPosition(cursor: 2).cursorRange(in: "a😀b").location, 1)
        XCTAssertEqual(WorkspaceReadingPosition(cursor: -1).cursorRange(in: "hello").location, 0)
    }

    func testFuzzyRankingAndKeywords() throws {
        XCTAssertEqual(WorkspaceFuzzyQuery("zkk").score(primary: "GitHub Actions"), nil)
        XCTAssertEqual(WorkspaceFuzzyQuery("ga").score(primary: "GitHub Actions"), 400)
        XCTAssertEqual(WorkspaceFuzzyQuery("artif").score(primary: "GitHub Actions", detail: "build artifact"), 500)
        let finder = WorkspaceFuzzyQuery("résumé")
        XCTAssertEqual(finder.score(primary: "resume"), 1000)
        XCTAssertEqual(WorkspaceFuzzyQuery("main.swift").rankPaths(["Docs/main.swiftguide", "App/main.swift", "Other.swift"]),
                       ["App/main.swift", "Docs/main.swiftguide"])
        XCTAssertEqual(WorkspaceFuzzyQuery("main").rankPaths((0..<210).map { "\($0)/main.swift" }).count, 200)
    }

    func testCommandHistoryKeepsCountAndMostRecentWithinBound() {
        var history = WorkspaceCommandHistory()
        for command in WorkspaceCommand.allCases { history.record(command) }
        history.record(.focus)
        history.record(.quickOpen)
        let restored = WorkspaceCommandHistory(history.encoded)
        XCTAssertEqual(restored.entries.count, 24)
        XCTAssertEqual(restored.entries.first?.id, .quickOpen)
        XCTAssertEqual(restored.entries[1].id, .focus)
        XCTAssertEqual(restored.entries[1].count, 2)
        XCTAssertTrue(WorkspaceCommandHistory(String(repeating: "a", count: 4097)).entries.isEmpty)
    }
}
