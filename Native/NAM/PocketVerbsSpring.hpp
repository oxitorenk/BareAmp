#pragma once

// PocketVerbs Spring, adapted from Airwindows commit 3db867bb543dc19a334e77736873a3010e7ffa97.
// PocketVerbsProc.cpp: display index 1 maps to the internal Spring branch 2.
// Copyright (c) 2016 airwindows, Airwindows uses the MIT license.
// SPDX-License-Identifier: MIT
// Full license: ThirdPartyNotices/Airwindows-MIT.txt.

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace bareamp {

class PocketVerbsSpring {
public:
    void prepare()
    {
        for (auto& lane : lanes) {
            for (std::size_t i = 0; i < delayCount; ++i) {
                const int length = delayAtFixedSize(maximumDelays[i]);
                lane.first[i].prepare(length);
                lane.second[i].prepare(length);
            }
        }
    }

    float process(std::size_t channel, float dry, double mix) noexcept
    {
        // C=0 keeps the upstream wetness envelope at unity.
        const double gain = 0.5 + mix * 0.5;
        double wet = std::sin(static_cast<double>(dry) * gain);
        auto& lane = lanes[channel];
        for (auto& stage : lane.first) {
            stage.push(stage.allpass(wet));
            wet = (stage.recent[0] + stage.recent[1] + stage.recent[2]) / 3.0;
        }
        for (std::size_t i = 0; i < delayCount - 1; ++i) {
            auto& stage = lane.second[i];
            stage.push(stage.allpass(wet));
            wet = (lane.first[taps[i]].recent[0] + stage.recent[1] + stage.recent[2]) / 3.0;
        }
        auto& last = lane.second.back();
        last.push(last.allpass(wet));
        wet = last.recent[1] + last.recent[2];
        const double rectified = 1 - std::cos(std::abs(wet));
        wet = (wet > 0 ? wet - rectified : wet + rectified) / gain;
        return mix == 0 ? dry : static_cast<float>(wet * mix + dry * (1 - mix));
    }

private:
    static constexpr std::array maximumDelays{
        7573, 7307, 7177, 6907, 6779, 6521, 5981, 5563, 5297, 4903, 4759, 4489, 4391,
        4229, 4153, 3989, 3659, 3407, 3251, 2999, 2917, 2749, 2503, 2423, 2146, 2088
    };
    static constexpr std::size_t delayCount = maximumDelays.size();
    // First-bank taps into the second bank, including upstream's swapped A/B taps near the end.
    static constexpr std::array taps{
        24, 23, 22, 21, 20, 19, 18, 17, 16, 15, 14, 13, 12,
        11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 0, 1
    };
    static_assert(taps.size() + 1 == delayCount);

    static int delayAtFixedSize(int maximum) noexcept
    {
        // Run the original B=.5 sizing pass before rendering, including its
        // divisor restart rule. No block-dependent startup resizing is needed.
        constexpr double roomSize = 0.5 * 0.5 * 1.9 + 0.1;
        int delay = static_cast<int>(maximum * roomSize);
        for (int divisor = 2; divisor <= 70; ++divisor) {
            if (delay != divisor && delay % divisor == 0) {
                ++delay;
                divisor = 2;
            }
        }
        return std::min(delay, maximum);
    }

    struct Stage {
        std::vector<double> delay;
        std::array<double, 3> recent{};
        std::size_t cursor = 1;

        void prepare(int length)
        {
            delay.assign(length + 1, 0);
            recent = {};
            cursor = 1;
        }

        double allpass(double sample) noexcept
        {
            constexpr double coefficient = 0.618033988749894848204586;
            const auto tap = cursor == 0 ? delay.size() - 1 : cursor - 1;
            sample -= delay[tap] * coefficient;
            // Suppress inaudible residuals in the tank instead of injecting
            // the upstream random denormal-prevention signal.
            delay[cursor] = std::abs(sample) < 1.18e-23 ? 0 : sample;
            cursor = tap;
            return sample * coefficient + delay[tap];
        }

        void push(double sample) noexcept
        {
            recent[2] = recent[1];
            recent[1] = recent[0];
            recent[0] = sample;
        }
    };

    struct Lane {
        std::array<Stage, delayCount> first;
        std::array<Stage, delayCount> second;
    };

    std::array<Lane, 2> lanes;
};

} // namespace bareamp
