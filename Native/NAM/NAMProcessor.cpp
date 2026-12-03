#include "NAMProcessor.hpp"

#include "get_dsp.h"
#include "slimmable.h"
#include <cmath>
#include <limits>
#include <stdexcept>

namespace bareamp {

NAMProcessor::NAMProcessor(const std::filesystem::path& path, NAMQuality requestedQuality)
    : quality(requestedQuality)
{
    if (!std::filesystem::is_regular_file(path)) {
        throw std::runtime_error("NAM model file is missing.");
    }
    if (path.extension() != ".nam") {
        throw std::runtime_error("Expected a .nam model file.");
    }

    model = nam::get_dsp(path, {.prewarm = false});
    if (model->NumInputChannels() != 1 || model->NumOutputChannels() != 1) {
        throw std::runtime_error("The NAM stage requires a mono input and output.");
    }
    if (!std::isfinite(sampleRate()) || sampleRate() <= 0) {
        throw std::runtime_error("The NAM model must declare a positive sample rate.");
    }
    if (quality == NAMQuality::lite
        && dynamic_cast<nam::SlimmableModel*>(model.get()) == nullptr) {
        throw std::runtime_error("This NAM model has no selectable Lite lane.");
    }
}

NAMProcessor::~NAMProcessor() = default;

double NAMProcessor::sampleRate() const noexcept
{
    return model->GetExpectedSampleRate();
}

void NAMProcessor::prepare(std::uint32_t frames)
{
    maximumFrames = 0;
    if (frames == 0 || frames > static_cast<std::uint32_t>(std::numeric_limits<int>::max())) {
        throw std::invalid_argument("Invalid NAM maximum render slice.");
    }

    model->Reset(sampleRate(), static_cast<int>(frames));
    if (auto* slimmable = dynamic_cast<nam::SlimmableModel*>(model.get())) {
        slimmable->SetSlimmableSize(quality == NAMQuality::full ? 1.0 : 0.0);
    }
    maximumFrames = frames;
}

bool NAMProcessor::process(float* input, float* output, std::uint32_t frames) noexcept
{
    if (maximumFrames == 0 || frames > maximumFrames || !input || !output) {
        return false;
    }
    if (frames == 0) {
        return true;
    }

    float* inputs[] = {input};
    float* outputs[] = {output};
    try {
        model->process(inputs, outputs, static_cast<int>(frames));
        return true;
    } catch (...) {
        return false;
    }
}

} // namespace bareamp
