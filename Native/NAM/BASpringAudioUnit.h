#import <AudioToolbox/AudioToolbox.h>

@interface BASpringAudioUnit : AUAudioUnit
@property(nonatomic) float mix;
+ (AudioComponentDescription)registerSpring;
@end
