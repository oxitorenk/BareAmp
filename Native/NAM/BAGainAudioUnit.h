#import <AudioToolbox/AudioToolbox.h>

@interface BAGainAudioUnit : AUAudioUnit
@property(nonatomic) float targetGain;
@property(nonatomic, readonly) float peakDecibels;
- (void)setGateEnabled:(BOOL)enabled thresholdDB:(float)thresholdDB;
+ (AudioComponentDescription)registerGain;
@end
