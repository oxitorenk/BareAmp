#include "NAMProcessor.hpp"
#include "get_dsp.h"
#include "slimmable.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <numbers>
#include <span>
#include <stdexcept>
#include <vector>

namespace {

constexpr std::uint32_t maximumFrames = 512;

void renderReference(std::unique_ptr<nam::DSP>& reference, std::span<float> input,
                     std::span<float> output)
{
    for (std::size_t offset = 0; offset < input.size(); offset += maximumFrames) {
        const auto frames = std::min<std::size_t>(maximumFrames, input.size() - offset);
        float* inputs[] = {input.data() + offset};
        float* outputs[] = {output.data() + offset};
        reference->process(inputs, outputs, static_cast<int>(frames));
    }
}

void renderRuntime(bareamp::NAMProcessor& runtime, std::span<float> input, std::span<float> output)
{
    constexpr std::array sizes{128u, 257u, 17u, maximumFrames, 63u};
    for (std::size_t offset = 0, slice = 0; offset < input.size(); ++slice) {
        const auto frames = std::min<std::size_t>(sizes[slice % sizes.size()], input.size() - offset);
        if (!runtime.process(input.data() + offset, output.data() + offset, static_cast<std::uint32_t>(frames))) {
            throw std::runtime_error("Runtime rejected a prepared render slice.");
        }
        offset += frames;
    }
}

void verify(const std::filesystem::path& path, bareamp::NAMQuality quality)
{
    bareamp::NAMProcessor runtime(path, quality);
    runtime.prepare(maximumFrames);

    auto reference = nam::get_dsp(path, {.prewarm = false});
    const double rate = runtime.sampleRate();
    if (reference->GetExpectedSampleRate() != rate) {
        throw std::runtime_error("Reference and runtime disagree on the native sample rate.");
    }
    reference->Reset(rate, maximumFrames);
    if (auto* slimmable = dynamic_cast<nam::SlimmableModel*>(reference.get())) {
        slimmable->SetSlimmableSize(quality == bareamp::NAMQuality::full ? 1.0 : 0.0);
    }

    // A deterministic, decaying two-tone DI at unity input and output trim.
    const auto length = static_cast<std::size_t>(rate / 4) + 19;
    std::vector<float> input(length), expected(length), actual(length);
    for (std::size_t i = 0; i < length; ++i) {
        const double seconds = static_cast<double>(i) / rate;
        const double envelope = (1.0 - std::exp(-180.0 * seconds)) * std::exp(-7.0 * seconds);
        input[i] = static_cast<float>(envelope * (0.28 * std::sin(2 * std::numbers::pi * 110 * seconds)
                                              + 0.09 * std::sin(2 * std::numbers::pi * 220 * seconds)));
    }
    if (runtime.process(input.data(), actual.data(), maximumFrames + 1)) {
        throw std::runtime_error("Runtime accepted a slice larger than its prepared maximum.");
    }

    renderReference(reference, input, expected);
    Eigen::internal::set_is_malloc_allowed(false);
    Eigen::internal::set_is_free_allowed(false);
    renderRuntime(runtime, input, actual);
    Eigen::internal::set_is_free_allowed(true);
    Eigen::internal::set_is_malloc_allowed(true);

    float maximumDifference = 0;
    float peak = 0;
    for (std::size_t i = 0; i < length; ++i) {
        if (!std::isfinite(expected[i]) || !std::isfinite(actual[i])) {
            throw std::runtime_error("NAM output was not finite.");
        }
        maximumDifference = std::max(maximumDifference, std::abs(expected[i] - actual[i]));
        peak = std::max(peak, std::abs(actual[i]));
    }
    if (peak == 0 || maximumDifference > 1e-4f) {
        throw std::runtime_error("NAM parity failed: peak " + std::to_string(peak)
                                 + ", difference " + std::to_string(maximumDifference));
    }

    std::cout << path.filename().string() << " "
              << (quality == bareamp::NAMQuality::full ? "Full" : "Lite")
              << ", " << rate << " Hz, " << length << " frames, max difference "
              << maximumDifference << ", peak " << peak << ", Eigen heap disabled during runtime render\n";
}

} // namespace

int main(int argc, char** argv)
{
    if (argc != 2 && argc != 3) return 2;
    try {
        verify(argv[1], bareamp::NAMQuality::full);
        if (argc == 3) {
            verify(argv[2], bareamp::NAMQuality::full);
            verify(argv[2], bareamp::NAMQuality::lite);
        }
        return 0;
    } catch (const std::exception& exception) {
        std::cerr << exception.what() << '\n';
        return 1;
    }
}
