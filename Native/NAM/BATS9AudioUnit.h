#import <AudioToolbox/AudioToolbox.h>

@interface BATS9AudioUnit : AUAudioUnit
@property(nonatomic) BOOL pedalEnabled;
@property(nonatomic) float drive;
@property(nonatomic) float levelGain;
+ (AudioComponentDescription)registerTS9;
@end
