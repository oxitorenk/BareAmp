#pragma once

#include <cstdint>
#include <filesystem>
#include <memory>

namespace nam {
class DSP;
}

namespace bareamp {

enum class NAMQuality { full, lite };

class NAMProcessor {
public:
    NAMProcessor(const std::filesystem::path& path, NAMQuality quality);
    ~NAMProcessor();

    double sampleRate() const noexcept;
    void prepare(std::uint32_t maximumFrames);
    bool process(float* input, float* output, std::uint32_t frames) noexcept;

private:
    std::unique_ptr<nam::DSP> model;
    NAMQuality quality;
    std::uint32_t maximumFrames = 0;
};

} // namespace bareamp
