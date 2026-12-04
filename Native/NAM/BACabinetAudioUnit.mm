#import "BACabinetAudioUnit.h"

#import <AudioToolbox/AUAudioUnitImplementation.h>
#import <AVFoundation/AVFoundation.h>

#include "CabinetImpulseResponse.hpp"

namespace {

struct RenderState {
    bareamp::CabinetImpulseResponse cabinet;
    std::vector<float> input;
    std::vector<float> output;
};

bool supportsFormat(AVAudioFormat *format)
{
    return format.channelCount == 1 && format.commonFormat == AVAudioPCMFormatFloat32
        && !format.interleaved && format.sampleRate > 0;
}

} // namespace

@implementation BACabinetAudioUnit {
    AUAudioUnitBusArray *_inputs;
    AUAudioUnitBusArray *_outputs;
    RenderState _state;
    NSData *_impulse;
    double _sourceRate;
}

+ (AudioComponentDescription)registerCabinet
{
    AudioComponentDescription description = {kAudioUnitType_Effect, 'bCab', 'BrAm', 0, 0};
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [AUAudioUnit registerSubclass:BACabinetAudioUnit.class
               asComponentDescription:description name:@"BareAmp: Cabinet" version:1];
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
- (void)setImpulseData:(NSData *)data sampleRate:(double)rate
{
    _impulse = [data copy];
    _sourceRate = rate;
}

- (void)reset
{
    [super reset];
    _state.cabinet.reset();
}

- (BOOL)shouldChangeToFormat:(AVAudioFormat *)format forBus:(AUAudioUnitBus *)bus
{
    return supportsFormat(format) && [super shouldChangeToFormat:format forBus:bus];
}

- (BOOL)allocateRenderResourcesAndReturnError:(NSError **)error
{
    AVAudioFormat *format = _inputs[0].format;
    if (!supportsFormat(format) || ![format isEqual:_outputs[0].format]
        || _impulse.length < sizeof(float) || _sourceRate <= 0) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain
                                               code:kAudioUnitErr_FormatNotSupported userInfo:nil];
        return NO;
    }

    try {
        const auto frames = self.maximumFramesToRender;
        _state.input.resize(frames);
        _state.output.resize(frames);
        _state.cabinet.prepare(static_cast<const float*>(_impulse.bytes), _impulse.length / sizeof(float),
                               _sourceRate, format.sampleRate, frames);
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
        if (outputBus != 0 || output->mNumberBuffers != 1) return kAudioUnitErr_InvalidElement;
        if (!pull) return kAudioUnitErr_Uninitialized;
        if (frames > state->input.size()) return kAudioUnitErr_TooManyFramesToProcess;
        if (frames == 0) return noErr;

        const auto bytes = static_cast<UInt32>(frames * sizeof(float));
        auto& out = output->mBuffers[0];
        if (out.mData && out.mDataByteSize < bytes) return kAudioUnitErr_InvalidPropertyValue;
        if (!out.mData) out.mData = state->output.data();
        out.mDataByteSize = bytes;

        AudioBufferList input{1, {{1, bytes, state->input.data()}}};
        AudioUnitRenderActionFlags inputFlags = 0;
        const auto status = pull(&inputFlags, time, frames, 0, &input);
        if (status != noErr) return status;

        const auto& in = input.mBuffers[0];
        const bool silent = inputFlags & kAudioUnitRenderAction_OutputIsSilence;
        if (!silent && (!in.mData || in.mDataByteSize < bytes)) return kAudioUnitErr_InvalidPropertyValue;
        state->cabinet.process(static_cast<const float*>(in.mData), silent, static_cast<float*>(out.mData), frames);

        // An input marked silent can still leave a cabinet tail in history.
        *flags &= ~kAudioUnitRenderAction_OutputIsSilence;
        return noErr;
    };
}

@end
