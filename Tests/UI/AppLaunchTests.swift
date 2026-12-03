import XCTest

final class AppLaunchTests: XCTestCase {
    func testLaunchShowsAppTitle() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["app-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Twin Clean model unavailable"].exists)
    }
}
