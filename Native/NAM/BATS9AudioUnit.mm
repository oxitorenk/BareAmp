#import "BATS9AudioUnit.h"

#import <AudioToolbox/AUAudioUnitImplementation.h>
#import <AVFoundation/AVFoundation.h>

#include "TS9Processor.hpp"

#include <atomic>
#include <vector>

namespace {

static_assert(std::atomic<bool>::is_always_lock_free);
static_assert(std::atomic<float>::is_always_lock_free);

struct RenderState {
    bareamp::TS9Processor pedal;
    std::atomic<bool> enabled{false};
    std::atomic<float> drive{0.25f};
    std::atomic<float> level{1};
    std::vector<float> buffer;
};

bool supportsFormat(AVAudioFormat *format)
{
    return format.channelCount == 1 && format.commonFormat == AVAudioPCMFormatFloat32
        && !format.interleaved && format.sampleRate > 0;
}

} // namespace

@implementation BATS9AudioUnit {
    AUAudioUnitBusArray *_inputs;
    AUAudioUnitBusArray *_outputs;
    RenderState _state;
}

+ (AudioComponentDescription)registerTS9
{
    AudioComponentDescription description = {kAudioUnitType_Effect, 'bTS9', 'BrAm', 0, 0};
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [AUAudioUnit registerSubclass:BATS9AudioUnit.class
               asComponentDescription:description name:@"BareAmp: TS-9" version:1];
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
- (BOOL)pedalEnabled { return _state.enabled.load(std::memory_order_relaxed); }
- (void)setPedalEnabled:(BOOL)value { _state.enabled.store(value, std::memory_order_relaxed); }
- (float)drive { return _state.drive.load(std::memory_order_relaxed); }
- (void)setDrive:(float)value { _state.drive.store(value, std::memory_order_relaxed); }
- (float)levelGain { return _state.level.load(std::memory_order_relaxed); }
- (void)setLevelGain:(float)value { _state.level.store(value, std::memory_order_relaxed); }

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

    try {
        _state.buffer.resize(self.maximumFramesToRender);
    } catch (...) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain
                                               code:kAudioUnitErr_FailedInitialization userInfo:nil];
        return NO;
    }

    _state.pedal.prepare(format.sampleRate, self.pedalEnabled, self.levelGain);
    return [super allocateRenderResourcesAndReturnError:error];
}

- (AUInternalRenderBlock)internalRenderBlock
{
    RenderState *state = &_state;
    return ^AUAudioUnitStatus(
        AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, AUAudioFrameCount frames,
        NSInteger outputBus, AudioBufferList *output, const AURenderEvent *, AURenderPullInputBlock pull) {
        if (outputBus != 0 || output->mNumberBuffers != 1) return kAudioUnitErr_InvalidElement;
        if (!pull) return kAudioUnitErr_Uninitialized;
        if (frames > state->buffer.size()) return kAudioUnitErr_TooManyFramesToProcess;
        if (frames == 0) return noErr;

        const auto bytes = static_cast<UInt32>(frames * sizeof(float));
        auto& out = output->mBuffers[0];
        if (out.mData && out.mDataByteSize < bytes) return kAudioUnitErr_InvalidPropertyValue;
        if (!out.mData) out.mData = state->buffer.data();
        out.mDataByteSize = bytes;

        AudioBufferList input{1, {{1, bytes, out.mData}}};
        AudioUnitRenderActionFlags inputFlags = 0;
        const auto status = pull(&inputFlags, time, frames, 0, &input);
        if (status != noErr) return status;

        auto* samples = static_cast<float*>(out.mData);
        const auto& in = input.mBuffers[0];
        if (inputFlags & kAudioUnitRenderAction_OutputIsSilence) {
            std::fill_n(samples, frames, 0.0f);
        } else {
            if (!in.mData || in.mDataByteSize < bytes) return kAudioUnitErr_InvalidPropertyValue;
            if (in.mData != out.mData) std::copy_n(static_cast<const float*>(in.mData), frames, samples);
        }

        state->pedal.process(&samples, 1, static_cast<int>(frames),
            state->enabled.load(std::memory_order_relaxed), state->drive.load(std::memory_order_relaxed),
            state->level.load(std::memory_order_relaxed));

        // The pedal may still have filter history when the input becomes silent.
        *flags &= ~kAudioUnitRenderAction_OutputIsSilence;
        return noErr;
    };
}

@end
