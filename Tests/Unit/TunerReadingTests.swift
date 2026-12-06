import XCTest
@testable import BareAmp

final class TunerReadingTests: XCTestCase {
    func testChromaticNamesAndTravel() {
        XCTAssertEqual([39, 40, 41].map(TunerReading.name(for:)), ["D♯/E♭", "E", "F"])
        XCTAssertEqual([59, 60].map(TunerReading.name(for:)), ["B", "C"])
        XCTAssertEqual(TunerReading(midi: 28, cents: 0).octave, 1)
        XCTAssertEqual(TunerReading(midi: 59, cents: 0).octave, 3)
        XCTAssertEqual(TunerReading(midi: 60, cents: 0).octave, 4)

        let offsets: [Double] = [-50, -25, 0, 25, 50]
        XCTAssertEqual(offsets.map { TunerReading(midi: 40, cents: $0).position }, [0, 0.25, 0.5, 0.75, 1])
        XCTAssertEqual([-4, -3, 0, 3, 4].map { TunerReading(midi: 40, cents: $0).direction },
                       ["Flat", "In tune", "In tune", "In tune", "Sharp"])
    }
}
