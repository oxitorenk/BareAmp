import XCTest
@testable import BareAmp

final class AudioInterruptionTests: XCTestCase {
    func testRetryDuringSystemInterruptionCannotReactivate() {
        var state = AudioInterruption.clear
        state.began()
        state.retryAfterInterruption()
        XCTAssertFalse(state.allowsActivation)
        state.ended(shouldResume: true)
        XCTAssertTrue(state.allowsActivation)
    }

    func testEndWithoutResumeRequiresExplicitUserAction() {
        var state = AudioInterruption.clear
        state.began()
        state.ended(shouldResume: false)
        XCTAssertFalse(state.allowsActivation)
        state.ended(shouldResume: true)
        XCTAssertFalse(state.allowsActivation)
        state.retryAfterInterruption()
        XCTAssertTrue(state.allowsActivation)
    }
}
