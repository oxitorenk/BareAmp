#pragma once

// Circuit and solver adapted from AudioTK at dba42eea68534501efe74692b74edf4792cca231:
// ATK/Distortion/TS9OverdriveFilter.cpp and ATK/Utility/ScalarNewtonRaphson.h.
// Copyright (c) 2013-2018, Matthieu Brucher. All rights reserved.
// SPDX-License-Identifier: BSD-3-Clause
// Full license: ThirdPartyNotices/AudioTK-BSD-3-Clause.txt.

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <numbers>

namespace bareamp {

class TS9OverdriveFilter {
public:
    void prepare(double sampleRate) noexcept
    {
        *this = {};
        capacitance = 2 * 0.047e-6 * sampleRate;
    }

    void set_drive(double normalized) noexcept
    {
        driveResistance = 51e3 + normalized * 500e3;
    }

    double process(double input) noexcept
    {
        const double current = (capacitance * input - equivalentCurrent)
            / (1 + 4.7e3 * capacitance);
        const double previousDrop = previousOutput - previousInput;
        const double previousDiode = saturationCurrent * (positiveExponential - negativeExponential);
        const double previousDerivative = saturationCurrent * (positiveExponential + negativeExponential)
            / thermalVoltage;
        double drop = (current - (previousDiode - previousDrop * previousDerivative))
            / (previousDerivative + 1 / driveResistance);

        // The affine estimate can overshoot after a large input jump. Bound the
        // starting diode voltage, outside its operating range at BareAmp's input levels.
        drop = std::clamp(drop, -1.0, 1.0);
        double output = previousOutput;
        for (int iteration = 0; iteration < 30; ++iteration) {
            positiveExponential = std::exp(drop / thermalVoltage);
            negativeExponential = 1 / positiveExponential;
            const double residual = drop / driveResistance
                + saturationCurrent * (positiveExponential - negativeExponential) - current;
            const double derivative = 1 / driveResistance
                + saturationCurrent * (positiveExponential + negativeExponential) / thermalVoltage;
            const double step = std::clamp(residual / derivative, -1.0, 1.0);
            drop -= step;
            if (std::abs(step) < 1.4901161193847656e-8) { // sqrt(double epsilon)
                output = input + drop;
                break;
            }
        }

        equivalentCurrent = 2 * capacitance * (input - 4.7e3 * current) - equivalentCurrent;
        previousInput = input;
        previousOutput = output;
        return output;
    }

private:
    static constexpr double saturationCurrent = 1e-12;
    static constexpr double thermalVoltage = 26e-3;
    double capacitance = 0;
    double driveResistance = 51e3;
    double equivalentCurrent = 0;
    double previousInput = 0;
    double previousOutput = 0;
    double positiveExponential = 1;
    double negativeExponential = 1;
};

class TS9Processor {
public:
    void prepare(double sampleRate, bool enabled, float level) noexcept
    {
        rate = sampleRate;
        mixFrames = std::max(1L, std::lround(rate * 0.005));
        wetFrames = enabled ? mixFrames : 0;
        levelCoefficient = 1 - std::exp(-1 / (rate * 0.01));
        renderLevel = level;
        // Bilinear first-order low-pass with a 4.5 kHz corner.
        const double warped = std::tan(std::numbers::pi * std::min(4500.0, rate * 0.45) / rate);
        toneCoefficient = warped / (1 + warped);
        resetLanes();
    }

    void process(float* const* audio, int channels, int frames,
                 bool enabled, float drive, float level) noexcept
    {
        if (!enabled && wetFrames == 0) return;
        if (wetFrames == 0) resetLanes();
        for (int channel = 0; channel < channels; ++channel) {
            lanes[channel].clipper.set_drive(drive);
        }

        for (int frame = 0; frame < frames; ++frame) {
            if (enabled) {
                wetFrames = std::min(wetFrames + 1, mixFrames);
            } else if (--wetFrames == 0) {
                return; // Remaining samples are already dry in the in-place buffer.
            }

            renderLevel += levelCoefficient * (level - renderLevel);
            if (std::abs(renderLevel - level) < 1e-8) renderLevel = level;
            const double mix = static_cast<double>(wetFrames) / mixFrames;
            for (int channel = 0; channel < channels; ++channel) {
                auto& lane = lanes[channel];
                const double dry = audio[channel][frame];
                const double clipped = lane.clipper.process(dry);
                const double shaped = (clipped - lane.toneState) * toneCoefficient;
                const double filtered = lane.toneState + shaped;
                lane.toneState = filtered + shaped;
                audio[channel][frame] = static_cast<float>(dry + mix * (filtered * renderLevel - dry));
            }
        }
    }

private:
    struct Lane {
        TS9OverdriveFilter clipper;
        double toneState = 0;
    };

    void resetLanes() noexcept
    {
        for (auto& lane : lanes) {
            lane.clipper.prepare(rate);
            lane.toneState = 0;
        }
    }

    std::array<Lane, 2> lanes;
    double rate = 48000;
    long wetFrames = 0;
    long mixFrames = 1;
    double toneCoefficient = 0;
    double levelCoefficient = 0;
    double renderLevel = 1;
};

} // namespace bareamp
