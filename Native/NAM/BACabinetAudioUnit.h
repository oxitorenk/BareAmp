#import <AudioToolbox/AudioToolbox.h>

@interface BACabinetAudioUnit : AUAudioUnit
+ (AudioComponentDescription)registerCabinet;
- (void)setImpulseData:(NSData * _Nonnull)data sampleRate:(double)rate;
@end
