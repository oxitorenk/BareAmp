#import "BANAMAudioUnit.h"

#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AUAudioUnitImplementation.h>

#include "NAMProcessor.hpp"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <exception>
#include <limits>
#include <vector>

namespace {

static_assert(std::atomic<float>::is_always_lock_free);

struct RenderState {
    std::unique_ptr<bareamp::NAMProcessor> processor;
    std::vector<float> input;
    std::vector<float> output;
    std::atomic<float> outputGain{1};
    float renderGain = 1;
    float gainCoefficient = 0;
};

bool fail(NSError **error, OSStatus code, NSString *reason)
{
    if (error) {
        *error = [NSError errorWithDomain:@"org.bareamp.nam"
                                    code:code
                                userInfo:@{NSLocalizedDescriptionKey: reason}];
    }
    return false;
}

bool supportsFormat(AVAudioFormat *format, double sampleRate)
{
    return format.channelCount == 1 && format.commonFormat == AVAudioPCMFormatFloat32
        && !format.interleaved && (sampleRate == 0 || format.sampleRate == sampleRate);
}

} // namespace

@implementation BANAMAudioUnit {
    AUAudioUnitBusArray *_inputs;
    AUAudioUnitBusArray *_outputs;
    RenderState _renderState;
}

+ (AudioComponentDescription)registerNAM
{
    AudioComponentDescription description = {
        kAudioUnitType_Effect, 'bNAM', 'BrAm', 0, 0
    };
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [AUAudioUnit registerSubclass:BANAMAudioUnit.class
               asComponentDescription:description name:@"BareAmp: NAM" version:1];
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

- (double)modelSampleRate
{
    return _renderState.processor ? _renderState.processor->sampleRate() : 0;
}

- (float)outputGain
{
    return _renderState.outputGain.load(std::memory_order_relaxed);
}

- (void)setOutputGain:(float)gain
{
    _renderState.outputGain.store(gain, std::memory_order_relaxed);
}

- (BOOL)loadModelAtURL:(NSURL *)url quality:(BANAMQuality)quality error:(NSError **)error
{
    if (self.renderResourcesAllocated) {
        return fail(error, kAudioUnitErr_Initialized, @"Stop rendering before loading a NAM model.");
    }

    _renderState.processor.reset();
    if (!url.isFileURL || !url.fileSystemRepresentation) {
        return fail(error, kAudioUnitErr_InvalidFile, @"Expected a local NAM model file.");
    }

    try {
        auto selectedQuality = quality == BANAMQualityLite ? bareamp::NAMQuality::lite : bareamp::NAMQuality::full;
        auto processor = std::make_unique<bareamp::NAMProcessor>(url.fileSystemRepresentation, selectedQuality);
        AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:processor->sampleRate() channels:1];
        if (!format) {
            return fail(error, kAudioUnitErr_FormatNotSupported, @"Unsupported native NAM sample rate.");
        }
        if (![_inputs[0] setFormat:format error:error] || ![_outputs[0] setFormat:format error:error]) {
            return NO;
        }
        _renderState.processor = std::move(processor);
        return YES;
    } catch (const std::exception& exception) {
        NSString *reason = [NSString stringWithUTF8String:exception.what()];
        return fail(error, kAudioUnitErr_InvalidFile, reason ?: @"Could not read the NAM model.");
    }
}

- (BOOL)shouldChangeToFormat:(AVAudioFormat *)format forBus:(AUAudioUnitBus *)bus
{
    return supportsFormat(format, self.modelSampleRate) && [super shouldChangeToFormat:format forBus:bus];
}

- (BOOL)allocateRenderResourcesAndReturnError:(NSError **)error
{
    if (!_renderState.processor) {
        return fail(error, kAudioUnitErr_Uninitialized, @"Load a NAM model before rendering.");
    }
    if (!supportsFormat(_inputs[0].format, self.modelSampleRate)
        || !supportsFormat(_outputs[0].format, self.modelSampleRate)) {
        return fail(error, kAudioUnitErr_FormatNotSupported, @"NAM requires mono Float32 at the model sample rate.");
    }

    const auto frames = self.maximumFramesToRender;
    if (frames == 0 || frames > std::numeric_limits<UInt32>::max() / sizeof(float)) {
        return fail(error, kAudioUnitErr_TooManyFramesToProcess, @"Invalid NAM maximum render slice.");
    }

    try {
        _renderState.input.resize(frames);
        _renderState.output.resize(frames);
        _renderState.processor->prepare(frames);
        _renderState.renderGain = self.outputGain;
        _renderState.gainCoefficient = static_cast<float>(1 - std::exp(-1.0 / (self.modelSampleRate * 0.01)));
    } catch (const std::exception& exception) {
        NSString *reason = [NSString stringWithUTF8String:exception.what()];
        return fail(error, kAudioUnitErr_FailedInitialization, reason ?: @"Could not prepare the NAM model.");
    }
    return [super allocateRenderResourcesAndReturnError:error];
}

- (AUInternalRenderBlock)internalRenderBlock
{
    RenderState *state = &_renderState;
    return ^AUAudioUnitStatus(
        AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, AUAudioFrameCount frames,
        NSInteger outputBus, AudioBufferList *output, const AURenderEvent *, AURenderPullInputBlock pull) {
        if (outputBus != 0 || output->mNumberBuffers != 1 || output->mBuffers[0].mNumberChannels != 1) {
            return kAudioUnitErr_InvalidElement;
        }
        if (!pull || !state->processor) return kAudioUnitErr_Uninitialized;
        if (frames > state->input.size()) return kAudioUnitErr_TooManyFramesToProcess;
        if (frames == 0) return noErr;

        const auto bytes = static_cast<UInt32>(frames * sizeof(float));
        AudioBufferList input = {1, {{1, bytes, state->input.data()}}};
        AudioUnitRenderActionFlags inputFlags = 0;
        const auto status = pull(&inputFlags, time, frames, 0, &input);
        if (status != noErr) return status;

        auto& out = output->mBuffers[0];
        if (out.mData && out.mDataByteSize < bytes) return kAudioUnitErr_InvalidPropertyValue;
        if (!out.mData) out.mData = state->output.data();
        out.mDataByteSize = bytes;
        auto* outSamples = static_cast<float*>(out.mData);

        const AudioBuffer in = input.mBuffers[0];
        if (in.mNumberChannels != 1 || in.mDataByteSize < bytes || !in.mData) {
            return kAudioUnitErr_InvalidPropertyValue;
        }
        if (!state->processor->process(static_cast<float*>(in.mData), outSamples, frames)) {
            std::fill_n(outSamples, frames, 0.0f);
            *flags |= kAudioUnitRenderAction_OutputIsSilence;
            return kAudioUnitErr_CannotDoInCurrentContext;
        }

        const float target = state->outputGain.load(std::memory_order_relaxed);
        if (state->renderGain != 1.0f || target != 1.0f) {
            for (AUAudioFrameCount index = 0; index < frames; ++index) {
                const float delta = target - state->renderGain;
                state->renderGain = std::abs(delta) < 1e-6f
                    ? target : state->renderGain + delta * state->gainCoefficient;
                outSamples[index] *= state->renderGain;
            }
        }

        // A silent input may still drive model history or a bias.
        *flags &= ~kAudioUnitRenderAction_OutputIsSilence;
        return noErr;
    };
}

@end
