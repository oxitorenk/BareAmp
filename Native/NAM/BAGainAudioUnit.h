#import <AudioToolbox/AudioToolbox.h>

@interface BAGainAudioUnit : AUAudioUnit
@property(nonatomic) float targetGain;
@property(nonatomic, readonly) float peakDecibels;
+ (AudioComponentDescription)registerGain;
@end
