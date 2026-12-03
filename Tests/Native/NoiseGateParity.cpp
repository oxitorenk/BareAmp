#include "NoiseGate.hpp"
#include <NoiseGate.h> // Unmodified TONE3000 header supplied by the test runner.

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdlib>
#include <iostream>
#include <numbers>
#include <stdexcept>
#include <vector>

static_assert(JUCE_MAJOR_VERSION == 9 && JUCE_MINOR_VERSION == 0 && JUCE_BUILDNUMBER == 6);

namespace {

constexpr float parityTolerance = 1e-7f;
float maximumError = 0;

using Signal = std::vector<float>;

void require(bool condition, const char* message)
{
    if (!condition) throw std::runtime_error(message);
}

int milliseconds(double rate, double duration)
{
    return static_cast<int>(std::lround(rate * duration / 1000));
}

Signal burstThenFloor(double rate, double duration, float floor, double frequency, bool burst = true)
{
    Signal signal(milliseconds(rate, duration));
    const auto burstEnd = static_cast<std::size_t>(milliseconds(rate, 200));
    for (std::size_t i = 0; i < signal.size(); ++i) {
        const float amplitude = burst && i < burstEnd ? 0.5f : floor;
        signal[i] = amplitude * std::sin(2 * std::numbers::pi * frequency * i / rate);
    }
    return signal;
}

std::array<Signal, 2> compare(
    double rate, int blockSize, const std::array<Signal, 2>& input,
    const bareamp::NoiseGate::Params& params, int channels)
{
    bareamp::NoiseGate gate;
    ::NoiseGate reference;
    gate.prepare(rate);
    reference.prepare(rate);
    gate.setParams(params);
    reference.setParams({params.thresholdDb, params.releaseMs, params.holdMs, params.rangeDb});
    auto output = input;

    for (int offset = 0; offset < static_cast<int>(input[0].size()); offset += blockSize) {
        const int frames = std::min(blockSize, static_cast<int>(input[0].size()) - offset);
        juce::AudioBuffer<float> buffer(channels, frames);
        float* lanes[2] = {output[0].data() + offset, nullptr};
        for (int channel = 0; channel < channels; ++channel) {
            lanes[channel] = output[channel].data() + offset;
            buffer.copyFrom(channel, 0, input[channel].data() + offset, frames);
        }
        gate.process(lanes, channels, frames);
        reference.process(buffer);
        for (int channel = 0; channel < channels; ++channel) {
            const auto* expected = buffer.getReadPointer(channel);
            for (int i = 0; i < frames; ++i) {
                const float error = std::abs(lanes[channel][i] - expected[i]);
                require(error <= parityTolerance, "Port differs from pinned reference");
                maximumError = std::max(maximumError, error);
            }
        }
    }
    return output;
}

double gainDB(const Signal& output, const Signal& input, int start, int window)
{
    double inputEnergy = 0;
    double outputEnergy = 0;
    for (int i = start; i < start + window; ++i) {
        const double before = input[i];
        const double after = output[i];
        inputEnergy += before * before;
        outputEnergy += after * after;
    }
    return 10 * std::log10(outputEnergy / inputEnergy);
}

int firstBelow(const Signal& output, const Signal& input, double rate, double dB)
{
    const int window = milliseconds(rate, 2);
    for (int i = milliseconds(rate, 200); i + window <= static_cast<int>(output.size());
         i += milliseconds(rate, 0.5)) {
        if (gainDB(output, input, i, window) < dB) return i;
    }
    throw std::runtime_error("Gain never crossed threshold");
}

void checkTimingAndRange()
{
    constexpr double rate = 48000;
    const std::array<Signal, 2> burst{burstThenFloor(rate, 3200, 0.0005f, 1000), {}};
    bareamp::NoiseGate::Params params{-40, 5, 0, 80};
    auto renderClose = [&] {
        return compare(rate, 256, burst, params, 1)[0];
    };
    auto closeAt = [&](const Signal& output) {
        return firstBelow(output, burst[0], rate, -3);
    };

    const int noHold = closeAt(renderClose());
    for (float hold : {20, 150}) {
        params.holdMs = hold;
        const int extra = closeAt(renderClose()) - noHold;
        require(std::abs(extra - milliseconds(rate, hold)) <= milliseconds(rate, 3),
                "Hold did not delay the close by its configured duration");
    }

    params.holdMs = 0;
    for (float release : {5, 50, 100, 500}) {
        params.releaseMs = release;
        const auto result = renderClose();
        const auto span = firstBelow(result, burst[0], rate, -20) - closeAt(result);
        const double tau = span * 1000.0 / rate / (std::log(10.0) - 0.36);
        require(release == 5 ? tau > 0 && tau < 10 : std::abs(tau - release) <= release * 0.25,
                "Measured release time fell outside the upstream tolerance");
    }

    const std::array<Signal, 2> floor{burstThenFloor(rate, 500, 0.001f, 1000, false), {}};
    params = {-20, 50, 20, 80};
    for (float range : {20, 40, 80}) {
        params.rangeDb = range;
        const auto result = compare(rate, 256, floor, params, 1);
        require(std::abs(gainDB(result[0], floor[0], milliseconds(rate, 400), milliseconds(rate, 2))
                         + range) < 0.5, "Closed gain missed its attenuation floor");
    }
}

} // namespace

int main()
{
    try {
        checkTimingAndRange();
        for (double rate : {44100, 48000, 96000}) {
            const std::array<Signal, 2> input{
                burstThenFloor(rate, 1000, 0.001f, 1000),
                burstThenFloor(rate, 1000, 0.002f, 2300, false)
            };
            for (int block : {1, 128, 256, 511}) {
                for (float threshold : {-80, -40, -20}) {
                    bareamp::NoiseGate::Params params;
                    params.thresholdDb = threshold;
                    compare(rate, block, input, params, 2);
                }
            }
        }
        std::cout << "Hold, release, range and parity passed. Maximum absolute sample error: "
                  << maximumError << " (tolerance " << parityTolerance << ")\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return EXIT_FAILURE;
    }
}
