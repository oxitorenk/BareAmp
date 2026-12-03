import XCTest

final class AppBundleTests: XCTestCase {
    func testHostedAppBundleIdentifier() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "org.bareamp.practice")
    }
}
