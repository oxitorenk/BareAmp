#import "BASpringAudioUnit.h"

#import <AudioToolbox/AUAudioUnitImplementation.h>
#import <AVFoundation/AVFoundation.h>

#include "PocketVerbsSpring.hpp"

#include <atomic>

namespace {

static_assert(std::atomic<float>::is_always_lock_free);

struct RenderState {
    bareamp::PocketVerbsSpring spring;
    std::atomic<float> mix{0.15f};
    std::vector<float> input;
    std::array<std::vector<float>, 2> output;
};

bool supportsFormat(AVAudioFormat* format, AVAudioChannelCount channels)
{
    return format.channelCount == channels && format.sampleRate > 0
        && format.commonFormat == AVAudioPCMFormatFloat32 && !format.interleaved;
}

} // namespace

@implementation BASpringAudioUnit {
    AUAudioUnitBusArray *_inputs;
    AUAudioUnitBusArray *_outputs;
    RenderState _state;
}

+ (AudioComponentDescription)registerSpring
{
    AudioComponentDescription description = {kAudioUnitType_Effect, 'bSpg', 'BrAm', 0, 0};
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [AUAudioUnit registerSubclass:BASpringAudioUnit.class
               asComponentDescription:description name:@"BareAmp: Spring" version:1];
    });
    return description;
}

- (instancetype)initWithComponentDescription:(AudioComponentDescription)description
                                       options:(AudioComponentInstantiationOptions)options
                                         error:(NSError **)error
{
    self = [super initWithComponentDescription:description options:options error:error];
    if (!self) return nil;

    AVAudioFormat *mono = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channels:1];
    AVAudioFormat *stereo = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channels:2];
    AUAudioUnitBus *input = [[AUAudioUnitBus alloc] initWithFormat:mono error:error];
    if (!input) return nil;
    AUAudioUnitBus *output = [[AUAudioUnitBus alloc] initWithFormat:stereo error:error];
    if (!output) return nil;

    _inputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeInput busses:@[input]];
    _outputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeOutput busses:@[output]];
    return self;
}

- (AUAudioUnitBusArray *)inputBusses { return _inputs; }
- (AUAudioUnitBusArray *)outputBusses { return _outputs; }
- (NSArray<NSNumber *> *)channelCapabilities { return @[@1, @2]; }
- (float)mix { return _state.mix.load(std::memory_order_relaxed); }
- (void)setMix:(float)value { _state.mix.store(value, std::memory_order_relaxed); }

- (BOOL)shouldChangeToFormat:(AVAudioFormat *)format forBus:(AUAudioUnitBus *)bus
{
    return supportsFormat(format, bus == _inputs[0] ? 1 : 2)
        && [super shouldChangeToFormat:format forBus:bus];
}

- (BOOL)allocateRenderResourcesAndReturnError:(NSError **)error
{
    AVAudioFormat *input = _inputs[0].format;
    AVAudioFormat *output = _outputs[0].format;
    if (!supportsFormat(input, 1) || !supportsFormat(output, 2) || input.sampleRate != output.sampleRate) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain
                                               code:kAudioUnitErr_FormatNotSupported userInfo:nil];
        return NO;
    }

    try {
        const auto frames = self.maximumFramesToRender;
        _state.input.resize(frames);
        for (auto& channel : _state.output) channel.resize(frames);
        _state.spring.prepare();
    } catch (...) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain
                                               code:kAudioUnitErr_FailedInitialization userInfo:nil];
        return NO;
    }
    return [super allocateRenderResourcesAndReturnError:error];
}

- (AUInternalRenderBlock)internalRenderBlock
{
    RenderState *state = &_state;
    return ^AUAudioUnitStatus(
        AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, AUAudioFrameCount frames,
        NSInteger outputBus, AudioBufferList *output, const AURenderEvent *, AURenderPullInputBlock pull) {
        if (outputBus != 0 || output->mNumberBuffers != 2) return kAudioUnitErr_InvalidElement;
        if (!pull) return kAudioUnitErr_Uninitialized;
        if (frames > state->input.size()) return kAudioUnitErr_TooManyFramesToProcess;
        if (frames == 0) return noErr;

        const auto bytes = static_cast<UInt32>(frames * sizeof(float));
        float* destination[2];
        for (int channel = 0; channel < 2; ++channel) {
            auto& out = output->mBuffers[channel];
            if (out.mData && out.mDataByteSize < bytes) return kAudioUnitErr_InvalidPropertyValue;
            if (!out.mData) out.mData = state->output[channel].data();
            out.mDataByteSize = bytes;
            destination[channel] = static_cast<float*>(out.mData);
        }

        AudioBufferList input{1, {{1, bytes, state->input.data()}}};
        AudioUnitRenderActionFlags inputFlags = 0;
        const auto status = pull(&inputFlags, time, frames, 0, &input);
        if (status != noErr) return status;

        const bool silent = inputFlags & kAudioUnitRenderAction_OutputIsSilence;
        const auto& in = input.mBuffers[0];
        if (!silent && (!in.mData || in.mDataByteSize < bytes)) return kAudioUnitErr_InvalidPropertyValue;
        const auto* source = static_cast<const float*>(in.mData);
        const float mix = state->mix.load(std::memory_order_relaxed);
        for (AUAudioFrameCount frame = 0; frame < frames; ++frame) {
            const float dry = silent ? 0 : source[frame];
            for (int channel = 0; channel < 2; ++channel) {
                destination[channel][frame] = state->spring.process(channel, dry, mix);
            }
        }

        // Silence on the input side must still run the reverb tank and emit its tail.
        *flags &= ~kAudioUnitRenderAction_OutputIsSilence;
        return noErr;
    };
}

@end
