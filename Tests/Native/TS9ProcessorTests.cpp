#include "TS9Processor.hpp"

#include <cmath>
#include <cstdlib>
#include <iostream>
#include <numbers>
#include <stdexcept>
#include <vector>

namespace {

using Signal = std::vector<float>;

void require(bool condition, const char* message)
{
    if (!condition) throw std::runtime_error(message);
}

void render(bareamp::TS9Processor& pedal, Signal& signal, bool enabled, float drive, float level)
{
    for (std::size_t offset = 0; offset < signal.size(); offset += 128) {
        float* plane = signal.data() + offset;
        pedal.process(&plane, 1, std::min<std::size_t>(128, signal.size() - offset), enabled, drive, level);
    }
}

Signal guitarDI(double rate)
{
    Signal signal(static_cast<std::size_t>(rate / 2));
    for (std::size_t i = 0; i < signal.size(); ++i) {
        const double t = i / rate;
        const double phase = 2 * std::numbers::pi * 220 * t;
        const double envelope = (1 - std::exp(-t * 400)) * std::exp(-t * 3);
        signal[i] = envelope * (0.055 * std::sin(phase) + 0.012 * std::sin(2 * phase)
                                + 0.006 * std::sin(4 * phase + 0.2));
    }
    return signal;
}

double rms(const Signal& signal)
{
    double squared = 0;
    for (double sample : signal) squared += sample * sample;
    return std::sqrt(squared / signal.size());
}

double harmonic(const Signal& signal, double frequency, double rate)
{
    double real = 0, imaginary = 0;
    for (std::size_t i = 0; i < signal.size(); ++i) {
        const double phase = 2 * std::numbers::pi * frequency * i / rate;
        const double window = 0.5 - 0.5 * std::cos(2 * std::numbers::pi * i / (signal.size() - 1));
        real += signal[i] * window * std::cos(phase);
        imaginary += signal[i] * window * std::sin(phase);
    }
    return 4 * std::hypot(real, imaginary) / signal.size();
}

void checkVoicing(double rate)
{
    const Signal dry = guitarDI(rate);
    auto run = [&](float drive, float level, bool enabled = true) {
        bareamp::TS9Processor pedal;
        pedal.prepare(rate, enabled, level);
        auto output = dry;
        render(pedal, output, enabled, drive, level);
        return output;
    };

    const auto low = run(0, 1);
    const auto high = run(1, 1);
    const auto half = run(1, 0.5);
    const auto muted = run(1, 0);
    require(run(1, 0, false) == dry, "Settled bypass changed the dry DI");
    for (std::size_t i = 0; i < high.size(); ++i) {
        require(std::abs(high[i] * 0.5f - half[i]) < 1e-7f, "Level changed more than amplitude");
        require(muted[i] == 0, "Level minimum was not silent");
    }

    const double lowHarmonic = harmonic(low, 3 * 220, rate) / rms(low);
    const double highHarmonic = harmonic(high, 3 * 220, rate) / rms(high);
    require(highHarmonic > lowHarmonic * 1.5, "Drive did not increase matched-RMS third harmonic");
    std::cout << rate << " Hz, third harmonic / RMS: Drive 0 = " << lowHarmonic
              << ", Drive 10 = " << highHarmonic << '\n';
}

void checkToggleAndExtremes()
{
    constexpr int rate = 48000;
    constexpr int ramp = 240;
    bareamp::TS9Processor pedal;
    pedal.prepare(rate, false, 2);
    float previous = 0.1f;
    for (int toggle = 0; toggle < 12; ++toggle) {
        const bool enabled = toggle % 2 == 0;
        Signal output(2 * ramp, 0.1f);
        render(pedal, output, enabled, 1, 2);
        for (float sample : output) {
            require(std::isfinite(sample), "Toggle produced a nonfinite sample");
            require(std::abs(sample - previous) < 0.015f, "Toggle caused a sample discontinuity");
            previous = sample;
        }
        if (!enabled) {
            for (std::size_t i = ramp - 1; i < output.size(); ++i) {
                require(output[i] == 0.1f, "Bypass did not settle within 5 ms");
            }
        }
    }

    for (double sampleRate : {44100, 48000, 96000, 192000}) {
        pedal.prepare(sampleRate, true, 4);
        Signal left(1024);
        Signal right(left.size(), 0);
        for (std::size_t i = 0; i < left.size(); ++i) {
            left[i] = i % 2 == 0 ? -16 : 16;
        }
        float* lanes[] = {left.data(), right.data()};
        pedal.process(lanes, 2, left.size(), true, 1, 4);
        for (std::size_t i = 0; i < left.size(); ++i) {
            require(std::isfinite(left[i]), "Extreme input produced a nonfinite sample");
            require(right[i] == 0, "Signal leaked into the silent stereo lane");
        }
    }
}

} // namespace

int main()
{
    try {
        for (double rate : {44100, 48000, 96000}) checkVoicing(rate);
        checkToggleAndExtremes();
        std::cout << "Level, exact bypass, 5 ms toggles, silence and extreme input passed.\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return EXIT_FAILURE;
    }
}
