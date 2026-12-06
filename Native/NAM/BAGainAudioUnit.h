#import <AudioToolbox/AudioToolbox.h>

@interface BAGainAudioUnit : AUAudioUnit
@property(nonatomic) float targetGain;
@property(nonatomic, getter=isMuted) BOOL muted;
- (void)prepareTunerCapture;
- (uint64_t)setTunerCaptureEnabled:(BOOL)enabled;
- (int)readTunerSamples:(float *)samples capacity:(uint32_t)capacity session:(uint64_t)session
    NS_SWIFT_NAME(readTunerSamples(_:capacity:session:));
@property(nonatomic, readonly) float peakDecibels;
- (void)setGateEnabled:(BOOL)enabled thresholdDB:(float)thresholdDB;
+ (AudioComponentDescription)registerGain;
@end
