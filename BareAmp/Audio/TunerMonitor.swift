import Foundation

struct TunerReading: Equatable {
    let midi: Int
    let cents: Double

    private static let names = ["C", "C♯/D♭", "D", "D♯/E♭", "E", "F", "F♯/G♭", "G", "G♯/A♭", "A", "A♯/B♭", "B"]

    static func name(for note: Int) -> String { names[(note % 12 + 12) % 12] }
    var note: String { Self.name(for: midi) }
    var octave: Int { Int(floor(Double(midi) / 12)) - 1 }
    var position: Double { min(1, max(0, cents / 100 + 0.5)) }
    var inTune: Bool { abs(cents) <= 3 }
    var direction: String { inTune ? "In tune" : cents < 0 ? "Flat" : "Sharp" }
}

@MainActor
final class TunerMonitor {
    private let input: BAGainAudioUnit
    private let rate: Double
    private let queue = DispatchQueue(label: "org.bareamp.tuner", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var worker: Worker?

    init(input: BAGainAudioUnit, rate: Double) {
        self.input = input
        self.rate = rate
        input.prepareTunerCapture()
    }

    deinit { timer?.cancel() }

    func setOpen(_ open: Bool) {
        guard open != (worker != nil) else { return }
        let token = input.setTunerCaptureEnabled(open)
        if open {
            let worker = Worker(input: input, rate: rate, session: token)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(2))
            timer.setEventHandler { worker.processAvailableSamples() }
            self.worker = worker
            self.timer = timer
            timer.resume()
        } else {
            timer?.cancel()
            timer = nil
            worker = nil
        }
    }

    var reading: TunerReading? { worker?.reading }

    private final class Worker: @unchecked Sendable {
        private let input: BAGainAudioUnit
        private let rate: Double
        private let session: UInt64
        // Detector, samples and frame bookkeeping are confined to the serial analysis queue.
        private var detector: BATunerDetector?
        private var samples = [Float](repeating: 0, count: 1024)
        private var lastFrame: UInt64 = 0
        private let lock = NSLock()
        private var latest: (reading: TunerReading, expires: UInt64)?

        init(input: BAGainAudioUnit, rate: Double, session: UInt64) {
            self.input = input
            self.rate = rate
            self.session = session
        }

        var reading: TunerReading? {
            lock.withLock {
                guard let latest, DispatchTime.now().uptimeNanoseconds < latest.expires else { return nil }
                return latest.reading
            }
        }

        func processAvailableSamples() {
            for _ in 0..<8 {
                let count = samples.withUnsafeMutableBufferPointer {
                    input.readTunerSamples($0.baseAddress!, capacity: UInt32($0.count), session: session)
                }
                if count < 0 {
                    detector = nil
                    lastFrame = 0
                    lock.withLock { latest = nil }
                    return
                }
                guard count > 0 else { return }
                let detector = self.detector ?? BATunerDetector(sampleRate: rate)
                self.detector = detector
                let result = samples.withUnsafeBufferPointer {
                    detector.process($0.baseAddress!, count: UInt32(count))
                }
                lock.withLock {
                    if result.midi < 0 {
                        latest = nil
                    } else if result.lastSignalFrame != lastFrame {
                        latest = (TunerReading(midi: Int(result.midi), cents: result.cents),
                                  DispatchTime.now().uptimeNanoseconds + 300_000_000)
                    }
                }
                lastFrame = result.lastSignalFrame
            }
        }
    }
}
