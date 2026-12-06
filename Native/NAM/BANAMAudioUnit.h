#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BANAMQuality) {
    BANAMQualityFull,
    BANAMQualityLite,
};

@interface BANAMAudioUnit : AUAudioUnit
@property(nonatomic, readonly) double modelSampleRate;
@property(nonatomic) float outputGain;

+ (AudioComponentDescription)registerNAM;

- (BOOL)loadModelAtURL:(NSURL *)url
              quality:(BANAMQuality)quality
                error:(NSError **)error NS_SWIFT_NAME(loadModel(at:quality:));
@end

NS_ASSUME_NONNULL_END

#import "BAGainAudioUnit.h"
#import "BATS9AudioUnit.h"
#import "BASpringAudioUnit.h"
#import "BACabinetAudioUnit.h"
#import "BATunerDetector.h"
