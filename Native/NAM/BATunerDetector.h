#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    int midi;
    double cents;
    uint64_t lastSignalFrame;
} BATunerReading;

@interface BATunerDetector : NSObject
- (instancetype)initWithSampleRate:(double)sampleRate;
- (BATunerReading)processSamples:(const float *)samples count:(uint32_t)count
    NS_SWIFT_NAME(process(_:count:));
@end

NS_ASSUME_NONNULL_END
