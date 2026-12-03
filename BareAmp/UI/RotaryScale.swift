import Foundation

struct RotaryScale {
    let range: ClosedRange<Double>
    let step: Double
    let defaultValue: Double

    func dragged(from start: Double, verticalPoints: Double) -> Double {
        let span = range.upperBound - range.lowerBound
        return quantized(start - verticalPoints / 140 * span)
    }

    func adjusted(from start: Double, steps: Double) -> Double {
        quantized(start + steps * step)
    }

    func fraction(at value: Double) -> Double {
        let span = range.upperBound - range.lowerBound
        return min(1, max(0, (value - range.lowerBound) / span))
    }

    private func quantized(_ value: Double) -> Double {
        let lower = range.lowerBound
        let snapped = lower + ((value - lower) / step).rounded() * step
        return min(range.upperBound, max(lower, snapped))
    }
}
