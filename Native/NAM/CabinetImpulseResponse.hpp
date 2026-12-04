#pragma once

// Adapted from AudioDSPTools dsp/ImpulseResponse.cpp (0827c6c2fc0deced568536142ea86f189e0b98a1).
// Copyright (c) 2023 Steven Atkinson. MIT license: ThirdPartyNotices/AudioDSPTools-MIT.txt.

#include "Resample.h"
#include <Eigen/Core>
#include <algorithm>
#include <cstring>
#include <vector>

namespace bareamp {

class CabinetImpulseResponse {
public:
    static constexpr int maximumTaps = 8192;

    void prepare(const float* source, int count, double sourceRate, double renderRate, int maximumFrames)
    {
        const auto length = static_cast<int>(std::min<double>(maximumTaps, std::ceil(count * renderRate / sourceRate)));
        weights.resize(length);
        history.assign(length - 1 + maximumFrames, 0);
        if (sourceRate == renderRate) {
            std::reverse_copy(source, source + length, weights.data());
            return;
        }

        const auto sample = [&](int index) -> double {
            return index >= 0 && index < count ? source[index] : 0;
        };
        for (int i = 0; i < length; ++i) {
            const double position = i * sourceRate / renderRate;
            const int index = static_cast<int>(position);
            double window[] = {sample(index - 1), sample(index), sample(index + 1), sample(index + 2)};
            weights[length - 1 - i] = dsp::_CubicInterpolation(window, position - index);
        }
    }

    void reset() noexcept { std::fill(history.begin(), history.end(), 0); }

    void process(const float* input, bool silent, float* output, int frames) noexcept
    {
        const auto length = weights.size();
        auto* current = history.data() + length - 1;
        if (silent) std::fill_n(current, frames, 0);
        else std::copy_n(input, frames, current);
        for (int i = 0; i < frames; ++i) {
            output[i] = weights.dot(Eigen::Map<const Eigen::VectorXf>(history.data() + i, length));
        }
        std::memmove(history.data(), history.data() + frames, (length - 1) * sizeof(float));
    }

private:
    Eigen::VectorXf weights;
    std::vector<float> history;
};

} // namespace bareamp
