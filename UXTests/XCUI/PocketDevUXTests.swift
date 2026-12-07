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
    func testPaletteFindsFuzzyCommandAndRecoversFromEmptyResults() {
        let app = XCUIApplication()
        app.launch()
        let palette = app.buttons["workspace.command-palette"]
        XCTAssertTrue(palette.waitForExistence(timeout: 10))
        palette.tap()

        let search = app.textFields["command-palette.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("zkk")
        XCTAssertTrue(app.staticTexts["No matching commands"].exists)
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        search.typeText("g a")
        XCTAssertTrue(app.buttons.containing(.staticText, identifier: "GitHub Actions").firstMatch.exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(palette.exists)
    }

    @MainActor
    func testColdProcessLaunch() {
        let app = XCUIApplication()
        measure(metrics: [XCTApplicationLaunchMetric()]) { app.launch() }
    }
}
