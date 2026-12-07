import XCTest

final class PocketDevUXTests: XCTestCase {
    @MainActor
    func testWorkspaceLaunchAndAccessibility() throws {
        let app = XCUIApplication()
        app.launch()
        let palette = app.buttons["workspace.command-palette"]
        XCTAssertTrue(palette.waitForExistence(timeout: 10))
        try app.performAccessibilityAudit()
    }

    @MainActor
    func testColdProcessLaunch() {
        let app = XCUIApplication()
        measure(metrics: [XCTApplicationLaunchMetric()]) { app.launch() }
    }
}
