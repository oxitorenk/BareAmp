#import "BAGainAudioUnit.h"

#import <AudioToolbox/AUAudioUnitImplementation.h>
#import <AVFoundation/AVFoundation.h>

#include "NoiseGate.hpp"
#include "TunerCapture.hpp"
#include <memory>
#include <algorithm>
#include <array>
#include <atomic>
#include <bit>
#include <cmath>
#include <cstdint>
#include <vector>

namespace {

static_assert(std::atomic<float>::is_always_lock_free);
static_assert(std::atomic<bool>::is_always_lock_free);
static_assert(std::atomic<uint64_t>::is_always_lock_free);

constexpr uint64_t gateEnabledBit = 1ULL << 63;
constexpr uint64_t gateGenerationMask = 0x7fffffffULL << 32;

struct GateRenderState {
    bareamp::NoiseGate processor;
    bareamp::NoiseGate::Params params;
    std::atomic<uint64_t> command{0};
    uint64_t appliedCommand = 0;

    // The main actor is the only writer. Publish the threshold and reset generation together.
    void set(bool enabled, float thresholdDB)
    {
        const auto previous = command.load(std::memory_order_relaxed);
        auto generation = previous & gateGenerationMask;
        if (enabled && !(previous & gateEnabledBit)) {
            generation = (generation + (1ULL << 32)) & gateGenerationMask;
        }
        command.store(generation | (enabled ? gateEnabledBit : 0)
            | std::bit_cast<uint32_t>(thresholdDB), std::memory_order_relaxed);
    }

    void prepare(double sampleRate)
    {
        processor.prepare(sampleRate);
        appliedCommand = 0;
    }

    void process(float* const* output, int channels, int frames)
    {
        const auto current = command.load(std::memory_order_relaxed);
        if (!(current & gateEnabledBit)) return;
        if ((current ^ appliedCommand) & gateGenerationMask) processor.reset();
        if (current != appliedCommand) {
            params.thresholdDb = std::bit_cast<float>(static_cast<uint32_t>(current));
            processor.setParams(params);
            appliedCommand = current;
        }
        processor.process(output, channels, frames);
    }
};

struct GainRamp {
    float gain = 1;
    float target = 1;
    float step = 0;
    AUAudioFrameCount remaining = 0;

    void retarget(float next, AUAudioFrameCount frames)
    {
        if (target == next) return;
        target = next;
        remaining = frames;
        step = (target - gain) / frames;
    }

    float advance()
    {
        if (remaining > 0) gain = --remaining == 0 ? target : gain + step;
        return gain;
    }
};

struct GainRenderState {
    std::array<std::vector<float>, 2> input, output;
    std::atomic<float> target{1};
    std::atomic<float> peak{0};
    GateRenderState gate;
    std::unique_ptr<bareamp::TunerCapture> tuner;
    std::atomic<bool> muted{false};
    GainRamp trim, mute;
    AUAudioFrameCount rampFrames = 0;
    AUAudioFrameCount capacity = 0;
    UInt32 channels = 0;
    double sampleRate = 0;
};

// AudioBufferList declares a trailing array of one buffer.
struct StereoBufferList {
    UInt32 count;
    AudioBuffer buffers[2];
};
static_assert(offsetof(StereoBufferList, buffers) == offsetof(AudioBufferList, mBuffers));

bool supportsFormat(AVAudioFormat *format)
{
    return (format.channelCount == 1 || format.channelCount == 2)
        && format.commonFormat == AVAudioPCMFormatFloat32 && !format.interleaved
        && format.sampleRate > 0;
}

} // namespace

@implementation BAGainAudioUnit {
    AUAudioUnitBusArray *_inputs;
    AUAudioUnitBusArray *_outputs;
    GainRenderState _state;
}

+ (AudioComponentDescription)registerGain
{
    AudioComponentDescription description = {kAudioUnitType_Effect, 'bGan', 'BrAm', 0, 0};
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [AUAudioUnit registerSubclass:BAGainAudioUnit.class
               asComponentDescription:description name:@"BareAmp: Gain" version:1];
    });
    return description;
}

- (instancetype)initWithComponentDescription:(AudioComponentDescription)description
                                       options:(AudioComponentInstantiationOptions)options
                                         error:(NSError **)error
{
    self = [super initWithComponentDescription:description options:options error:error];
    if (!self) return nil;

    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channels:1];
    AUAudioUnitBus *input = [[AUAudioUnitBus alloc] initWithFormat:format error:error];
    if (!input) return nil;
    AUAudioUnitBus *output = [[AUAudioUnitBus alloc] initWithFormat:format error:error];
    if (!output) return nil;

    _inputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeInput busses:@[input]];
    _outputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeOutput busses:@[output]];
    return self;
}

- (AUAudioUnitBusArray *)inputBusses { return _inputs; }
- (AUAudioUnitBusArray *)outputBusses { return _outputs; }

- (float)targetGain { return _state.target.load(std::memory_order_relaxed); }
- (void)setTargetGain:(float)gain { _state.target.store(gain, std::memory_order_relaxed); }

- (BOOL)isMuted { return _state.muted.load(std::memory_order_relaxed); }
- (void)setMuted:(BOOL)muted { _state.muted.store(muted, std::memory_order_relaxed); }

// Configured once on the mono input instance before the engine connects it.
- (void)prepareTunerCapture
{
    if (!_state.tuner) _state.tuner = std::make_unique<bareamp::TunerCapture>();
}

- (uint64_t)setTunerCaptureEnabled:(BOOL)enabled
{
    return _state.tuner ? _state.tuner->setEnabled(enabled) : 0;
}

- (int)readTunerSamples:(float *)samples capacity:(uint32_t)capacity session:(uint64_t)session
{
    return _state.tuner ? _state.tuner->pop(samples, capacity, session) : 0;
}

- (void)setGateEnabled:(BOOL)enabled thresholdDB:(float)thresholdDB
{
    _state.gate.set(enabled, thresholdDB);
}

- (float)peakDecibels
{
    return 20 * std::log10(std::max(0.001f, _state.peak.load(std::memory_order_relaxed)));
}

- (BOOL)shouldChangeToFormat:(AVAudioFormat *)format forBus:(AUAudioUnitBus *)bus
{
    return supportsFormat(format) && [super shouldChangeToFormat:format forBus:bus];
}

- (BOOL)allocateRenderResourcesAndReturnError:(NSError **)error
{
    AVAudioFormat *format = _inputs[0].format;
    if (!supportsFormat(format) || ![format isEqual:_outputs[0].format]) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain
                                               code:kAudioUnitErr_FormatNotSupported userInfo:nil];
        return NO;
    }

    _state.channels = format.channelCount;
    _state.sampleRate = format.sampleRate;
    _state.gate.prepare(format.sampleRate);
    _state.capacity = self.maximumFramesToRender;
    _state.rampFrames = std::max(1L, std::lround(format.sampleRate * 0.01));
    _state.trim = {self.targetGain, self.targetGain};
    const float muteGain = self.isMuted ? 0 : 1;
    _state.mute = {muteGain, muteGain};
    _state.peak.store(0, std::memory_order_relaxed);
    try {
        for (UInt32 channel = 0; channel < _state.channels; ++channel) {
            _state.input[channel].resize(_state.capacity);
            _state.output[channel].resize(_state.capacity);
        }
    } catch (...) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain
                                               code:kAudioUnitErr_FailedInitialization userInfo:nil];
        return NO;
    }
    return [super allocateRenderResourcesAndReturnError:error];
}

- (AUInternalRenderBlock)internalRenderBlock
{
    GainRenderState *state = &_state;
    return ^AUAudioUnitStatus(
        AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, AUAudioFrameCount frames,
        NSInteger outputBus, AudioBufferList *output, const AURenderEvent *, AURenderPullInputBlock pull) {
        if (outputBus != 0 || output->mNumberBuffers != state->channels) return kAudioUnitErr_InvalidElement;
        if (!pull) return kAudioUnitErr_Uninitialized;
        if (frames > state->capacity) return kAudioUnitErr_TooManyFramesToProcess;
        if (frames == 0) return noErr;

        const auto bytes = static_cast<UInt32>(frames * sizeof(float));
        StereoBufferList input{state->channels, {}};
        for (UInt32 channel = 0; channel < state->channels; ++channel) {
            input.buffers[channel] = {1, bytes, state->input[channel].data()};
        }

        AudioUnitRenderActionFlags inputFlags = 0;
        const auto status = pull(&inputFlags, time, frames, 0, reinterpret_cast<AudioBufferList *>(&input));
        if (status != noErr) return status;

        const bool silent = inputFlags & kAudioUnitRenderAction_OutputIsSilence;
        const float *source[2] = {};
        float *destination[2] = {};
        for (UInt32 channel = 0; channel < state->channels; ++channel) {
            const auto& in = input.buffers[channel];
            auto& out = output->mBuffers[channel];
            if ((!silent && (!in.mData || in.mDataByteSize < bytes))
                || (out.mData && out.mDataByteSize < bytes)) return kAudioUnitErr_InvalidPropertyValue;
            if (!out.mData) out.mData = state->output[channel].data();
            out.mDataByteSize = bytes;
            source[channel] = static_cast<const float *>(in.mData);
            destination[channel] = static_cast<float *>(out.mData);
        }

        state->trim.retarget(state->target.load(std::memory_order_relaxed), state->rampFrames);
        state->mute.retarget(state->muted.load(std::memory_order_relaxed) ? 0 : 1, state->rampFrames);

        float peak = 0;
        for (AUAudioFrameCount frame = 0; frame < frames; ++frame) {
            const float gain = state->trim.advance() * state->mute.advance();
            for (UInt32 channel = 0; channel < state->channels; ++channel) {
                const float sample = silent || gain == 0 ? 0 : source[channel][frame] * gain;
                destination[channel][frame] = sample;
                peak = std::max(peak, std::abs(sample));
            }
        }

        // Hold short peaks between display reads, releasing at 120 dB per second.
        const float release = std::exp(-6 * std::log(10.0) * frames / state->sampleRate);
        const float previous = state->peak.load(std::memory_order_relaxed);
        state->peak.store(std::max(peak, previous * release), std::memory_order_relaxed);
        // The meter observes post-trim signal; only the samples sent to the amp are gated.
        if (state->tuner) state->tuner->push(destination[0], frames);
        state->gate.process(destination, state->channels, frames);
        if (peak == 0) *flags |= kAudioUnitRenderAction_OutputIsSilence;
        else *flags &= ~kAudioUnitRenderAction_OutputIsSilence;
        return noErr;
    };
}
@end
