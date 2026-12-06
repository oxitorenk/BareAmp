#include "TunerCapture.hpp"
#include "TunerPitch.hpp"

#include <algorithm>
#include <array>
#include <cassert>
#include <iostream>
#include <limits>
#include <numbers>

namespace {
double frequency(double midi)
{
    return 440 * std::exp2((midi - 69) / 12);
}

template <std::size_t N>
void checkTones(const std::array<int, N>& notes, int limitMS, double centsError)
{
    double slowestMS = 0;
    double worstError = 0;
    for (int rate : {44100, 48000}) {
        for (int note : notes) {
            for (int cents : {-25, 0, 25}) {
                bareamp::TunerPitch detector(rate);
                const double hz = frequency(note + cents / 100.0);
                int acquired = -1;
                for (int frame = 0; frame < rate / 2; ++frame) {
                    const double phase = 2 * std::numbers::pi * hz * frame / rate;
                    const double attack = std::min(1.0, frame / (rate * 0.005));
                    const float sample = attack * (0.28 * std::sin(phase) + 0.48 * std::sin(2 * phase));
                    detector.process(&sample, 1);
                    const auto result = detector.reading();
                    assert(result.midi == -1 || result.midi == note);
                    if (result.midi == note && acquired < 0) acquired = frame;
                    if (frame * 1000 >= rate * limitMS) {
                        assert(result.midi == note);
                        const double error = std::abs(result.cents - cents);
                        worstError = std::max(worstError, error);
                        assert(error <= centsError);
                    }
                }
                assert(acquired >= 0 && acquired * 1000 <= rate * limitMS);
                slowestMS = std::max(slowestMS, 1000.0 * acquired / rate);

                const float silence = 0;
                for (int i = 0; i <= rate * 3 / 10; ++i) detector.process(&silence, 1);
                assert(detector.reading().midi == -1);
            }
        }
    }
    std::cout << N * 6 << " tones: worst acquisition " << slowestMS
              << " ms, worst deviation " << worstError << " cents\n";
}

void checkNoteDecisions()
{
    bareamp::TunerNoteTracker notes(48000);
    notes.detect(frequency(42), 1, 1);
    notes.detect(frequency(40 - 0.25), 1, 2);
    notes.detect(frequency(40 - 0.25), 1, 3);
    assert(notes.reading.midi == -1);
    notes.detect(frequency(40 - 0.25), 1, 4);
    assert(notes.reading.midi == 40 && std::abs(notes.reading.cents + 25) < 1e-6);

    notes.detect(frequency(40), 0.89f, 1000);
    notes.detect(std::numeric_limits<double>::quiet_NaN(), 1, 1100);
    notes.detect(30.87, 1, 1200);
    notes.detect(1401, 1, 1300);
    notes.expire(14403);
    assert(notes.reading.midi == 40);
    notes.expire(14404);
    assert(notes.reading.midi == -1);

    const auto boundary = frequency(59.5);
    for (uint64_t frame = 14500; frame < 14503; ++frame) notes.detect(boundary, 0.90f, frame);
    assert(notes.reading.midi == 60 && std::abs(notes.reading.cents + 50) < 1e-6);
}

void checkCaptureSessionsAndOverflow()
{
    bareamp::TunerCapture capture;
    std::array<float, 8192> samples{};
    samples[0] = 0.25f;
    std::array<float, 2> result{};
    capture.push(samples.data(), 1);
    const auto first = capture.setEnabled(true);
    assert(capture.pop(result.data(), result.size(), first) == 0);
    capture.push(samples.data(), 1);
    capture.setEnabled(false);
    const auto next = capture.setEnabled(true);
    assert(capture.pop(result.data(), result.size(), first) == 0);
    assert(capture.pop(result.data(), result.size(), next) == 0);
    capture.push(samples.data(), samples.size());
    capture.push(samples.data(), 1);
    assert(capture.pop(result.data(), result.size(), next) == -1);
    assert(capture.pop(result.data(), result.size(), next) == 0);
    capture.push(samples.data(), 1);
    assert(capture.pop(result.data(), result.size(), next) == 1 && result[0] == samples[0]);
}
} // namespace

int main()
{
    checkNoteDecisions();
    checkCaptureSessionsAndOverflow();
    checkTones(std::array{38, 40, 45, 50, 55, 59, 64}, 200, 2);
    checkTones(std::array{28, 33, 38, 43}, 300, 3);
}
