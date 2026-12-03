#include "PocketVerbsSpring.hpp"
#include <PocketVerbs.h>

#include <cstdlib>
#include <iostream>
#include <memory>
#include <new>
#include <stdexcept>

namespace {
bool trackAllocations = false;
std::size_t allocations = 0;
}

void* operator new(std::size_t bytes)
{
    if (trackAllocations) ++allocations;
    if (auto* memory = std::malloc(bytes > 0 ? bytes : 1)) return memory;
    throw std::bad_alloc();
}

void operator delete(void* memory) noexcept { std::free(memory); }

namespace {

constexpr int blockSize = 128;
constexpr double tolerance = 2e-7;

void require(bool condition, const char* message)
{
    if (!condition) throw std::runtime_error(message);
}

void compareImpulse(int rate, float mix)
{
    // The pinned VST has no sample-rate-dependent code. Render the same impulse
    // and block boundaries on both paths at the stated interpretation rate.
    std::srand(1);
    const auto reference = std::make_unique<PocketVerbs>(nullptr);
    reference->setParameter(kParamA, 0.25f);  // display index 1, DSP branch 2
    reference->setParameter(kParamB, 0.5f);
    reference->setParameter(kParamC, 0);
    reference->setParameter(kParamD, mix);

    bareamp::PocketVerbsSpring spring;
    spring.prepare();
    std::array<double, blockSize> left{}, right{}, expectedLeft{}, expectedRight{};
    double* input[] = {left.data(), right.data()};
    double* output[] = {expectedLeft.data(), expectedRight.data()};

    // The port precomputes the fixed delays. Let the unmodified upstream
    // processor complete its 26-block sizing pass on silence.
    for (int block = 0; block < 26; ++block) {
        reference->processDoubleReplacing(input, output, blockSize);
    }

    double maximumError = 0;
    double tailPeak = 0;
    allocations = 0;
    for (int block = 0; block * blockSize < rate; ++block) {
        left[0] = block == 0 ? 0.75 : 0;
        right[0] = block == 0 ? -0.5 : 0;
        reference->processDoubleReplacing(input, output, blockSize);
        for (int frame = 0; frame < blockSize; ++frame) {
            trackAllocations = true;
            const float actualLeft = spring.process(0, left[frame], mix);
            const float actualRight = spring.process(1, right[frame], mix);
            trackAllocations = false;
            maximumError = std::max({maximumError, std::abs(actualLeft - expectedLeft[frame]),
                                     std::abs(actualRight - expectedRight[frame])});
            if (block > 0) tailPeak = std::max(tailPeak, static_cast<double>(std::abs(actualLeft)));
        }
    }
    require(maximumError <= tolerance, "Spring impulse diverged from the pinned reference");
    require(tailPeak > 0.001, "Spring produced no measurable tail on silent input");
    require(allocations == 0, "Spring allocated during steady rendering");
    std::cout << rate << " Hz, Mix " << mix << ": max error " << maximumError
              << ", tail peak " << tailPeak << ", render allocations " << allocations << '\n';
}

void checkDry()
{
    bareamp::PocketVerbsSpring spring;
    spring.prepare();
    for (int frame = 0; frame < 4096; ++frame) {
        const float dry = frame == 0 ? -0.0f : std::sin(static_cast<float>(frame) * 0.1f);
        const float result = spring.process(0, dry, 0);
        require(result == dry && std::signbit(result) == std::signbit(dry), "Mix zero changed dry output");
    }
}

} // namespace

int main()
{
    try {
        checkDry();
        for (int rate : {44100, 48000}) {
            for (float mix : {0.15f, 0.5f, 1.0f}) compareImpulse(rate, mix);
        }
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return EXIT_FAILURE;
    }
}
