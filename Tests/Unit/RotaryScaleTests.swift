import SwiftUI
import XCTest
@testable import BareAmp

final class RotaryScaleTests: XCTestCase {
    func testEachParameterSpansItsRangeIn140Points() {
        let amp = AmpDefinition.twin
        let specs = amp.blocks.flatMap { block in
            block.kind.parameters.values
        } + [GlobalSettings.trim, GlobalSettings.activeGate]

        for case let .number(_, range, step) in specs {
            let center = (range.lowerBound + range.upperBound) / 2
            let scale = RotaryScale(range: range, step: step, defaultValue: center)
            for start in [range.lowerBound, center, range.upperBound] {
                XCTAssertEqual(scale.dragged(from: start, verticalPoints: -140), range.upperBound)
                XCTAssertEqual(scale.dragged(from: start, verticalPoints: 140), range.lowerBound)
            }
            XCTAssertEqual(scale.adjusted(from: range.lowerBound, steps: 1), range.lowerBound + step, accuracy: 1e-9)
            XCTAssertEqual(scale.adjusted(from: range.upperBound, steps: -1), range.upperBound - step, accuracy: 1e-9)
        }
    }

    @MainActor
    func testAccessibilityActionsUpdateTheBindingAndFinishEachEdit() {
        var displayed = -81.0
        var committed: [Double] = []
        let knob = RotaryKnob(
            title: "Gate", scale: RotaryScale(range: -81 ... -20, step: 1, defaultValue: -81),
            value: Binding(get: { displayed }, set: { displayed = $0 }),
            formatted: { $0 == -81 ? "Off" : "\($0) dB" },
            finishEdit: { committed.append(displayed) }
        )
        knob.adjust(.increment)
        knob.adjust(.increment)
        knob.adjust(.decrement)
        knob.adjust(.decrement)
        XCTAssertEqual(committed, [-80, -79, -80, -81])
        XCTAssertEqual(displayed, -81)
    }

    func testGateStepCrossesBetweenOffAndFullThresholdRange() {
        guard case let .number(_, range, step) = GlobalSettings.activeGate else {
            return XCTFail("Gate threshold must have a numeric range")
        }

        let off = range.lowerBound - step
        let scale = RotaryScale(range: off...range.upperBound, step: step, defaultValue: off)
        XCTAssertEqual(scale.adjusted(from: off, steps: 1), -80)
        XCTAssertEqual(scale.adjusted(from: -80, steps: -1), off)
        XCTAssertEqual(scale.adjusted(from: -80, steps: 1), -79)
        XCTAssertEqual(scale.dragged(from: -20, verticalPoints: 140), off)
        XCTAssertEqual(GlobalSettings.activeGate.displayText(for: .number(-80)), "-80 dB")
        XCTAssertEqual(GlobalSettings.trim.displayText(for: .number(0)), "0 dB")
    }
}
